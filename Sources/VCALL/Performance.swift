import AVFoundation
import CallState

/// Offline comparison using the same weights and thresholds. No playback, device or key events.
enum Performance {
    private static func audio(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        guard file.processingFormat.sampleRate == 16000, file.length > 0, file.length <= 16000 * 60,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: UInt32(file.length))
              else { throw CocoaError(.fileReadCorruptFile) }
        try file.read(into: buffer)
        guard let channel = buffer.floatChannelData?[0] else { throw CocoaError(.fileReadCorruptFile) }
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }

    static func soak(_ path: String) throws {
        guard let decoder = KeywordSpotter(WakePhrase.chat.tokens) else { throw CocoaError(.fileReadUnknown) }
        let listener = StreamingDetector(decoder, quick: true)
        let cycle = (0..<1600).map { Float(0.008) * sin(2 * Float.pi * 90 * Float($0) / 16000) }
        let blocks = stride(from: 0, to: cycle.count, by: 160).map { Array(cycle[$0..<$0+160]) }
        var settled = 0
        let start = clock()
        for i in 0..<360000 {
            if blocks[i % blocks.count].withUnsafeBufferPointer({listener.accept($0, rate: 16000)}) {
                throw CocoaError(.fileReadCorruptFile)
            }
            if listener.settled { settled += 1 }
        }
        print("Simulated hour, fan frames settled", settled, "CPU ms", Double(clock()-start)*1000/Double(CLOCKS_PER_SEC))
        guard settled > 359000, try audio(URL(fileURLWithPath: path)).withUnsafeBufferPointer({
            listener.accept($0, rate: 16000)
        }) else { throw CocoaError(.fileReadCorruptFile) }
        print("Wake after noise passed")
    }

    static func load(_ path: String, fast: Bool, speaker: Bool = false) throws {
        let samples = try audio(URL(fileURLWithPath: path))
        guard samples.count >= 160, let decoder = KeywordSpotter(WakePhrase.chat.tokens) else {
            throw CocoaError(.fileReadUnknown)
        }
        // Prepare inputs outside the timed loop. Use reproducible low-level noise.
        var seed: UInt32 = 288
        let noise = (0..<100).map { _ in
            (0..<160).map { _ -> Float in
                seed = seed &* 1664525 &+ 1013904223
                return (Float(seed) / Float(UInt32.max) - 0.5) * 0.002
            }
        }
        let speech = stride(from: 0, through: samples.count - 160, by: 160).map { Array(samples[$0..<$0+160]) }
        for kind in ["steady", "sparse", "continuous"] {
            guard decoder.restart() else { throw CocoaError(.fileReadUnknown) }
            let detector = StreamingDetector(decoder, quick: true, speaker: speaker ? SpeakerFilter() : nil)
            let start = clock()
            var hits = 0
            for i in 0..<6000 {
                let talking = kind == "continuous" || (kind == "sparse" && (2000..<2200).contains(i))
                let chunk = talking ? speech[i % speech.count] : noise[i % noise.count]
                let hit = fast ? chunk.withUnsafeBufferPointer { detector.accept($0, rate: 16000) } : decoder.accept(chunk, rate: 16000)
                if hit { hits += 1 }
            }
            let cpu = Double(clock() - start) * 1000 / Double(CLOCKS_PER_SEC)
            print(fast ? "new" : "old", kind, "60s CPU ms", cpu, "hits", hits)
        }
    }

    static func run(_ path: String) throws {
        let urls = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("yes-") || $0.lastPathComponent.hasPrefix("no-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !urls.isEmpty else { throw CocoaError(.fileReadUnknown) }
        for fast in [false, true] {
            guard let decoder = KeywordSpotter(WakePhrase.chat.tokens) else { throw CocoaError(.fileReadUnknown) }
            var total = [Double](), missed = [String](), falseHits = [String]()
            var negatives = 0
            for url in urls {
                let pcm = try audio(url)
                guard let end = pcm.lastIndex(where: { abs($0) >= 0.003 }) else { throw CocoaError(.fileReadCorruptFile) }
                for offset in [0, 40, 80, 120] {
                    guard decoder.restart() else { throw CocoaError(.fileReadUnknown) }
                    let listener = StreamingDetector(decoder, quick: true)
                    let lead = 16000 + offset * 16
                    let input = [Float](repeating: 0, count: lead) + pcm + [Float](repeating: 0, count: 16000)
                    var latency: Double?
                    var backlog = 0.0
                    for i in stride(from: 0, through: input.count - 160, by: 160) {
                        let chunk = Array(input[i..<(i+160)])
                        let t = ProcessInfo.processInfo.systemUptime
                        let hit = fast ? chunk.withUnsafeBufferPointer { listener.accept($0, rate: 16000) } : decoder.accept(chunk, rate: 16000)
                        let cost = (ProcessInfo.processInfo.systemUptime - t) * 1000
                        backlog = max(0, backlog - 10) + cost
                        if hit {
                            latency = Double(i + 160 - lead - end - 1) / 16 + backlog
                            break
                        }
                    }
                    let name = url.deletingPathExtension().lastPathComponent + "/\(offset)"
                    if name.hasPrefix("yes") {
                        if let latency { total.append(latency) } else { missed.append(name) }
                    } else {
                        negatives += 1
                        if latency != nil { falseHits.append(name) }
                    }
                }
            }
            total.sort()
            let n = total.count
            print(fast ? "new" : "old", "hits", n, "misses", missed.count, "negatives", negatives, "false", falseHits)
            if n > 0 {
                print("ms median", (total[(n-1)/2] + total[n/2])/2, "p95", total[(95*n-1)/100], "max", total[n-1])
            }
        }
    }
}
