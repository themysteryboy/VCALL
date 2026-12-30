import VoiceTap
import SwiftUI
import AVFoundation
import CallState

enum Offline {
    @MainActor static func render(_ directory: String, continuous: Bool = false, using supplied: Controller? = nil) throws {
        _ = NSApplication.shared
        UserDefaults.standard.register(defaults: ["english": true])
        let model = supplied ?? Controller()
        if supplied == nil { model.wake.continuous = continuous }
        for page in 0...2 {
            model.page = page
            let view = NSHostingView(rootView: Panel(model: model, dismiss: {})
                .background(Color(red: 0.10, green: 0.13, blue: 0.17)).environment(\.colorScheme, .dark))
            view.appearance = NSAppearance(named: .darkAqua)
            view.setFrameSize(view.fittingSize)
            view.layoutSubtreeIfNeeded()
            guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CocoaError(.fileWriteUnknown) }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let file = URL(fileURLWithPath: directory).appendingPathComponent("panel-\(page).png")
            try bitmap.representation(using: .png, properties: [:])!.write(to: file)
            print(page, view.bounds)
        }
    }

    static func recognize(_ path: String, phrase: String, level: String) throws -> Bool {
        guard let phrase = WakePhrase.parse(phrase), let sensitivity = Sensitivity(rawValue: level),
              let decoder = KeywordSpotter(phrase.tokens, sensitivity: sensitivity) else { return false }
        let listener = StreamingDetector(decoder, quick: phrase == .chat)
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1600) else { return false }
        let rate = Int32(file.processingFormat.sampleRate)
        guard (8000...192000).contains(rate) else { return false }
        while file.framePosition < file.length {
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let channel = buffer.floatChannelData?[0] else { return false }
            if listener.accept(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)), rate: rate) { return true }
        }
        return [Float](repeating: 0, count: Int(rate)).withUnsafeBufferPointer { listener.accept($0, rate: rate) }
    }
}

extension Offline {
    // Replays a capture trace through the real recognizer. No device or keyboard access.
    static func checkTurn(_ path: String, phrase: String, tuning: PersonalTuning? = nil,
                          speaker: SpeakerFilter? = nil, shared: KeywordSpotter? = nil, measured: ((StreamingDetector) -> Void)? = nil,
                          sample: ((PracticeSample) -> Void)? = nil) throws -> [Float]? {
        guard let phrase = WakePhrase.parse(phrase), let model = shared ?? KeywordSpotter(phrase.tokens), shared == nil || model.restart() else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let detector = StreamingDetector(model, quick: phrase == .chat, tuning: tuning, speaker: speaker)
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        guard file.processingFormat.sampleRate == 16000, (1...192000).contains(file.length),
              let block = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 511) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let relay = VoiceStream()
        var turn = FirstTurn()
        var original: [Float] = []
        var start = 0
        while file.framePosition < file.length {
            try file.read(into: block)
            guard let pcm = block.floatChannelData?[0], block.frameLength > 0 else { throw CocoaError(.fileReadCorruptFile) }
            let samples = UnsafeBufferPointer(start: pcm, count: Int(block.frameLength))
            original.append(contentsOf: samples)
            turn.append(samples)
            let hit = turn.stage == .standby && detector.accept(samples, rate: 16000)
            if hit || detector.rejected { measured?(detector) }
            if detector.rejected {
                guard relay.raw == nil, let fresh = detector.rearmed(), !fresh.rejected,
                      fresh.signature == nil else { throw CocoaError(.fileReadCorruptFile) }
                return nil
            }
            guard relay.feed(samples, hit: hit, lookback: detector.lookback) else { throw CocoaError(.fileReadCorruptFile) }
            if hit {
                guard let estimate = detector.lookback else { throw CocoaError(.fileReadCorruptFile) }
                let length = turn.protectedLength(estimate)
                guard turn.trigger(lookback: length) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                if let value = detector.practiceSample { sample?(value) }
                start = original.count - length
                print("Hit at", original.count, "first token", start)
            }
        }
        guard turn.stage == .waiting else { return nil }
        let ended = turn.ended
        guard let clip = turn.take(), clip.elementsEqual(original.dropFirst(start)), turn.take() == nil
            else { throw CocoaError(.fileReadCorruptFile) }
        guard let queue = relay.raw, Int(vcPending(queue)) == RelayTiming.responsive.padding + clip.count else { throw CocoaError(.fileReadCorruptFile) }
        print("Relay queued exactly once", clip.count, "samples plus 24 ms pre-roll")
        print("Verified once", original.count - start, "samples, endpoint", ended)
        return clip
    }
}
