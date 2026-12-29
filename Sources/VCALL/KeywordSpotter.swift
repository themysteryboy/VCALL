import AVFoundation
import CSherpa

import CallState

extension WakePhrase {
    private static let vocabulary: [String: Double] = {
        guard let file = Bundle.main.url(forResource: "scores", withExtension: "txt", subdirectory: "KWS"),
              let text = try? String(contentsOf: file, encoding: .utf8) else { return [:] }
        var result: [String: Double] = [:]
        for line in text.split(separator: "\n") {
            let pair = line.split(separator: " ")
            if pair.count == 2 { result[String(pair[0])] = Double(pair[1]) }
        }
        return result
    }()
    static func parse(_ name: String) -> Self? { custom(name, scores: vocabulary) }
}

// This object and both native handles are confined to one decoder task.
final class KeywordSpotter {
    private(set) var onset: Int?
    private let model: OpaquePointer
    private var stream: OpaquePointer

    init?(_ keywords: String, sensitivity: Sensitivity = .balanced) {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("KWS") else { return nil }
        let paths = ["encoder.onnx","decoder.onnx","joiner.onnx","tokens.txt"].map { dir.appendingPathComponent($0).path }
        guard paths.allSatisfy(FileManager.default.isReadableFile(atPath:)) else { return nil }
        let strings = (paths + [keywords, "cpu"]).map { strdup($0) }
        defer { strings.forEach { free($0) } }
        guard strings.allSatisfy({ $0 != nil }) else { return nil }
        let p = strings.map { UnsafePointer($0!) }
        var c = SherpaOnnxKeywordSpotterConfig()
        c.feat_config.sample_rate = 16000
        c.feat_config.feature_dim = 80
        c.model_config.transducer.encoder = p[0]
        c.model_config.transducer.decoder = p[1]
        c.model_config.transducer.joiner = p[2]
        c.model_config.tokens = p[3]
        c.model_config.provider = p[5]
        c.model_config.num_threads = 1
        c.keywords_buf = p[4]
        c.keywords_buf_size = Int32(keywords.utf8.count)
        c.max_active_paths = 4
        c.num_trailing_blanks = 2
        c.keywords_score = 2
        c.keywords_threshold = sensitivity.threshold
        guard let m = SherpaOnnxCreateKeywordSpotter(&c) else { return nil }
        guard let s = SherpaOnnxCreateKeywordStream(m) else {
            SherpaOnnxDestroyKeywordSpotter(m)
            return nil
        }
        model = m
        stream = s
    }

    deinit {
        SherpaOnnxDestroyOnlineStream(stream)
        SherpaOnnxDestroyKeywordSpotter(model)
    }

    func restart() -> Bool {
        guard let next = SherpaOnnxCreateKeywordStream(model) else { return false }
        SherpaOnnxDestroyOnlineStream(stream)
        stream = next
        return true
    }

    func accept(_ samples: [Float], rate: Int32) -> Bool {
        samples.withUnsafeBufferPointer { accept($0, rate: rate) }
    }

    func accept(_ samples: UnsafeBufferPointer<Float>, rate: Int32) -> Bool {
        SherpaOnnxOnlineStreamAcceptWaveform(stream, rate, samples.baseAddress, Int32(samples.count))
        while SherpaOnnxIsKeywordStreamReady(model, stream) != 0 {
            SherpaOnnxDecodeKeywordStream(model, stream)
            if let result = SherpaOnnxGetKeywordResult(model, stream) {
                defer { SherpaOnnxDestroyKeywordResult(result) }
                if let word = result.pointee.keyword, word.pointee != 0 {
                    let match = result.pointee
                    onset = nil
                    if match.count > 0, let stamp = match.timestamps?.pointee {
                        let time = match.start_time + stamp
                        if time.isFinite, (0...86400).contains(time) { onset = Int(time * 16000) }
                    }
                    return true
                }
            }
        }
        return false
    }

    // Offline regression check. No microphone, key posting or playback.
    static func check(sample: String) throws -> Bool {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: sample))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 511),
              let custom = WakePhrase.parse("light up"), let positive = KeywordSpotter(custom.tokens),
              let primary = KeywordSpotter(WakePhrase.chat.tokens),
              let chat = KeywordSpotter("▁HE LL O ▁WORLD") else { return false }
        let listener = StreamingDetector(primary, quick: true)
        let customListener = StreamingDetector(positive, quick: false)
        var matched = false
        while file.framePosition < file.length {
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let channel = buffer.floatChannelData?[0] else { return false }
            let chunk = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
            let rate = Int32(buffer.format.sampleRate)
            if !matched { matched = chunk.withUnsafeBufferPointer { customListener.accept($0, rate: rate) } }
            if chunk.withUnsafeBufferPointer({ listener.accept($0, rate: rate) }) || chat.accept(chunk, rate: rate) { return false }
        }
        return matched
    }
}
