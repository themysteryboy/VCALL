import AVFoundation
import CallState
import CoreAudio

extension StandbyInput {
    static func connected() -> [Self] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external],
            mediaType: .audio, position: .unspecified).devices.filter { $0.isConnected && $0.uniqueID != "local.vcall.voice.stream.v1" && !$0.uniqueID.hasPrefix("local.vcall.taplab.") }.map { device in
            let kind: Kind
            switch UInt32(bitPattern: device.transportType) {
            case kAudioDeviceTransportTypeBuiltIn: kind = .builtIn
            case kAudioDeviceTransportTypeContinuityCaptureWired,
                 kAudioDeviceTransportTypeContinuityCaptureWireless: kind = .continuity
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: kind = .bluetooth
            default: kind = .other
            }
            return Self(id: device.uniqueID, name: device.localizedName, kind: kind)
        }.sorted { $0.id < $1.id }
    }
}

// AVFoundation calls and decoder state are confined to this input's serial queue.
final class StandbyCapture: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Event: Sendable { case utterance([Float]), samples(Int32, Int, Bool), rejected, hit(Double, PracticeSample?, VoicePrint?), failure(String) }
    let input: StandbyInput
    private let speaker: SpeakerFilter?
    private let tuning: PersonalTuning?
    private let relay: VoiceStream?
    private var buffer: FirstTurn?
    private var collecting = false
    private let queue = DispatchQueue(label: "local.vcall.standby", qos: .userInitiated)
    private let notify: @Sendable (Event) -> Void
    private var session: AVCaptureSession?
    private var decoder: StreamingDetector?
    private let released = DispatchGroup()
    private var lastReport = 0.0
    private var finished = false

    init(_ input: StandbyInput, continuous: Bool = false, relay: VoiceStream? = nil, tuning: PersonalTuning? = nil, speaker: SpeakerFilter? = nil, notify: @escaping @Sendable (Event) -> Void) {
        self.speaker = speaker
        self.tuning = tuning
        self.relay = relay
        buffer = continuous ? FirstTurn() : nil
        self.input = input
        self.notify = notify
        released.enter()
    }

    func start(_ tokens: String, _ sensitivity: Sensitivity) {
        queue.async { self.open(tokens, sensitivity) }
    }

    private func open(_ tokens: String, _ sensitivity: Sensitivity) {
        guard !finished, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              let device = AVCaptureDevice(uniqueID: input.id), device.isConnected,
              let source = try? AVCaptureDeviceInput(device: device) else {
            return finish(.failure("无法打开指定麦克风"))
        }
        guard let model = KeywordSpotter(tokens, sensitivity: sensitivity) else { return finish(.failure("模型加载失败")) }
        decoder = StreamingDetector(model, quick: tokens == WakePhrase.chat.tokens, tuning: tuning, speaker: speaker)
        let capture = AVCaptureSession()
        let audio = AVCaptureAudioDataOutput()
        audio.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
        guard capture.canAddInput(source) else { return finish(.failure("输入不可用")) }
        capture.addInput(source)
        guard capture.canAddOutput(audio) else { return finish(.failure("无法接收音频")) }
        capture.addOutput(audio)
        audio.setSampleBufferDelegate(self, queue: queue)
        session = capture
        capture.startRunning()
        if !capture.isRunning { finish(.failure("麦克风启动失败")) }
    }

    func stop() {
        queue.async { self.finish(nil) }
    }

    func drained() async {
        await withCheckedContinuation { done in
            released.notify(queue: .main) { done.resume() }
        }
    }

    private func finish(_ result: Event?) {
        guard !finished else { return }
        finished = true
        buffer?.stop()
        // Ask the coordinator to stop the other input immediately. It waits for
        // every session to release the mic, but not for ONNX destruction.
        if let result, case .hit = result { notify(result) }
        session?.stopRunning()
        session = nil
        released.leave()
        decoder = nil
        if let result, case .failure = result { notify(result) }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard !finished, decoder != nil || collecting else { return }
        guard let desc = sample.formatDescription,
              let f = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee,
              f.mFormatID == kAudioFormatLinearPCM, f.mSampleRate >= 8000,
              f.mFormatFlags & kAudioFormatFlagIsBigEndian == 0 else {
            return finish(.failure("输入格式不可用"))
        }
        let frames = sample.numSamples
        guard frames > 0 else { return }
        let rate = Int32(f.mSampleRate)
        guard (buffer == nil && relay == nil && speaker == nil) || rate == 16000 else { return finish(.failure("连续模式需要 16 kHz")) }
        func process(_ pcm: UnsafeBufferPointer<Float>) -> Bool {
            let hit = decoder?.accept(pcm, rate: rate) ?? false
            if let relay {
                if !relay.feed(pcm, hit: hit, lookback: decoder?.lookback) {
                    finish(.failure("首句定位失败或连续语音缓冲已满"))
                }
                return hit
            }
            buffer?.append(pcm)
            if hit, buffer?.trigger(lookback: decoder?.lookback ?? 0) == false { buffer?.stop() }
            return hit
        }
        let matched: Bool? = try? sample.withAudioBufferList { list, _ -> Bool? in
            guard let first = list.first, let data = first.mData,
                  Int(first.mDataByteSize) >= frames * Int(f.mBytesPerFrame) else { return nil }
            let step = Int(f.mBytesPerFrame)
            if f.mFormatFlags & kAudioFormatFlagIsFloat != 0, f.mBitsPerChannel == 32, step >= 4 {
                if step == 4, Int(bitPattern: data).isMultiple(of: MemoryLayout<Float>.alignment) {
                    let raw = UnsafeRawBufferPointer(start: data, count: frames * 4)
                    return process(raw.bindMemory(to: Float.self))
                }
                let values = (0..<frames).map { data.loadUnaligned(fromByteOffset: $0 * step, as: Float.self) }
                return values.withUnsafeBufferPointer(process)
            }
            if f.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0, f.mBitsPerChannel == 16, step >= 2 {
                let values = (0..<frames).map { Float(data.loadUnaligned(fromByteOffset: $0 * step, as: Int16.self)) / 32768 }
                return values.withUnsafeBufferPointer(process)
            }
            return nil
        }
        guard let matched else { return finish(.failure("不支持的麦克风格式")) }
        guard !finished else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if decoder?.rejected == true {
            relay?.discardRejectedInput()
            guard let fresh = decoder?.rearmed() else { return finish(.failure("声纹筛选重置失败")) }
            decoder = fresh
            notify(.rejected)
        }
        if buffer?.stage == .stopped { return finish(.failure("连续语音缓冲失败")) }
        if matched {
            guard buffer != nil || relay != nil else { return finish(.hit(now, decoder?.practiceSample, decoder?.signature)) }
            collecting = true
            notify(.hit(now, decoder?.practiceSample, decoder?.signature))
            decoder = nil
        }
        if buffer?.ended == true, let audio = buffer?.take() {
            finish(nil)
            notify(.utterance(audio))
            return
        }
        if now - lastReport >= 1.5 {
            lastReport = now
            notify(.samples(rate, frames, decoder?.settled == true))
        }
    }
}
