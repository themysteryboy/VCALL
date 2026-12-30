import CallState
import Accelerate
import Dispatch

/// Confined to one capture queue. Buffers are bounded and never leave this process.
final class StreamingDetector {
    private let model: KeywordSpotter
    private let tuning: PersonalTuning?
    private var gate: AcousticGate
    var settled: Bool { gate.settled }
    var practiceSample: PracticeSample? {
        PracticeSample(span: model.tokenSpan ?? 0, level: gate.peakLevel)
    }
    private var frame = [Float](repeating: 0, count: 160)
    private var streamSamples = 0
    private(set) var lookback: Int?
    private var filled = 0
    private var pre = [Float](repeating: 0, count: 6240)
    private var cursor = 0
    private var stored = 0
    private var prefix: [Float] = []
    private var reviewing = false
    private var recoveredOnset: Int?
    private var rumble: RumbleFilter?
    private var filtered = [Float](repeating: 0, count: 160)
    private var lead = 0
    private let speaker: SpeakerFilter?
    private var history: FirstTurn?
    private(set) var rejected = false
    private(set) var signature: VoicePrint?
    private(set) var verificationNS: UInt64 = 0
    private let quick: Bool
    private static let tail = [Float](repeating: 0, count: 12_800)

    init(_ model: KeywordSpotter, quick: Bool, tuning: PersonalTuning? = nil, speaker: SpeakerFilter? = nil) {
        self.tuning = tuning
        self.speaker = speaker
        gate = AcousticGate(tuning: tuning)
        self.model = model
        self.quick = quick
    }

    // A mismatch should not reopen the microphone or reload ONNX weights.
    func rearmed() -> StreamingDetector? {
        guard rejected, let speaker, model.restart() else { return nil }
        return StreamingDetector(model, quick: quick, tuning: tuning, speaker: speaker)
    }

    func accept(_ pcm: UnsafeBufferPointer<Float>, rate: Int32) -> Bool {
        if speaker != nil {
            guard rate == 16000, !rejected else { rejected = true; return false }
        }
        guard rate == 16000 else { return model.accept(pcm, rate: rate) }
        var index = 0
        while index < pcm.count {
            if filled == 0 && pcm.count-index >= 160 {
                let block = UnsafeBufferPointer(start: pcm.baseAddress! + index, count: 160)
                index += 160
                if process(block) { return matched(remainder: pcm.count - index) }
                continue
            }
            let count = min(pcm.count - index, 160 - filled)
            frame.withUnsafeMutableBufferPointer { buffer in
                (buffer.baseAddress! + filled).update(from: pcm.baseAddress! + index, count: count)
            }
            index += count
            filled += count
            if filled == 160 {
                filled = 0
                if frame.withUnsafeBufferPointer(process) { return matched(remainder: pcm.count - index) }
            }
        }
        return false
    }

    private func matched(remainder: Int) -> Bool {
        defer { recoveredOnset = nil }
        if let onset = recoveredOnset ?? model.onset, onset <= streamSamples {
            lookback = streamSamples - onset + remainder
        }
        if let speaker {
            let start = DispatchTime.now().uptimeNanoseconds
            defer { verificationNS = DispatchTime.now().uptimeNanoseconds - start }
            guard let lookback, let count = history?.count, lookback > remainder,
                  lookback - remainder <= count, history?.trigger(lookback: count) == true,
                  let raw = history?.take() else { rejected = true; return false }
            let offset = count - (lookback - remainder)
            let clean = NoiseReview.clean(raw, lead: min(lead, offset)) ?? raw
            guard let value = VoicePrint(Array(clean.dropFirst(max(0, offset-2560)).prefix(10400))) else {
                rejected = true
                return false
            }
            signature = value
            if speaker.ready && !speaker.accepts(value) { rejected = true; return false }
        }
        return true
    }

    private func process(_ frame: UnsafeBufferPointer<Float>) -> Bool {
        var rms: Float = 0
        vDSP_rmsqv(frame.baseAddress!, 1, &rms, 160)
        let step = gate.step(rms: rms)
        switch step {
        case .keep:
            pre.withUnsafeMutableBufferPointer {
                ($0.baseAddress! + cursor).update(from: frame.baseAddress!, count: 160)
            }
            cursor = (cursor + 160) % pre.count
            stored = min(pre.count, stored + 160)
            return false
        case .open:
            reviewing = quick
            prefix.removeAll(keepingCapacity: true)
            if stored == pre.count { prefix.append(contentsOf: pre[cursor...]) }
            prefix.append(contentsOf: pre[..<cursor])
            lead = stored
            stored = 0
            cursor = 0
            streamSamples = prefix.count
            if speaker != nil {
                history = FirstTurn()
                prefix.withUnsafeBufferPointer { history?.append($0) }
            }
            rumble = quick ? RumbleFilter(prefix) : nil
            if var filter = rumble {
                for i in prefix.indices { prefix[i] = filter.apply(prefix[i]) }
                rumble = filter
            }
            if !prefix.isEmpty, model.accept(prefix, rate: 16000) { return true }
        case .close:
            history = nil
            prefix.removeAll(keepingCapacity: false)
            reviewing = false
            _ = model.restart()
            return false
        default: break
        }
        history?.append(frame)
        if var filter = rumble {
            for i in frame.indices { filtered[i] = filter.apply(frame[i]) }
            rumble = filter
            return filtered.withUnsafeBufferPointer { decode($0, step: step) }
        }
        return decode(frame, step: step)
    }

    private func decode(_ frame: UnsafeBufferPointer<Float>, step: AcousticGate.Step) -> Bool {
        streamSamples += 160
        if model.accept(frame, rate: 16000) { return true }
        guard reviewing else { return false }
        if prefix.count >= 38240 {
            reviewing = false
            prefix.removeAll(keepingCapacity: false)
            return false
        }
        prefix.append(contentsOf: frame)
        if gate.runningPhrase {
            // Different frame boundaries can resolve a consonant masked by
            // the next word. Only revisit the opening once, never the live queue.
            reviewing = false
            defer { prefix.removeAll(keepingCapacity: false) }
            for shift in [960, 1600] {
                let input = shift == 1600 ? NoiseReview.clean(prefix, lead: lead) ?? prefix : prefix
                if let index = model.review(input, leading: shift) {
                    recoveredOnset = index
                    return true
                }
            }
            return false
        }
        if gate.recoveryPoint {
            if let clean = NoiseReview.clean(prefix, lead: lead) {
                reviewing = false
                prefix.removeAll(keepingCapacity: false)
                recoveredOnset = model.review(clean, leading: 0, trailing: Self.tail)
                return recoveredOnset != nil
            }
            guard let alternate = PhraseRecovery.samples(prefix) else { return false }
            reviewing = false
            prefix.removeAll(keepingCapacity: false)
            if let index = model.review(alternate.pcm, leading: 0, trailing: Self.tail),
               let original = alternate.originalOffset(index) {
                recoveredOnset = original
                return true
            }
            return false
        }
        guard step == .checkEnd || step == .preview else { return false }
        if model.accept(Self.tail, rate: 16000) { return true }
        guard model.restart() else { return false }
        return model.accept(prefix, rate: 16000)
    }
}
