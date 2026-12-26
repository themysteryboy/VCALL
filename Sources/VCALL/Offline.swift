import SwiftUI
import AVFoundation
import CallState

enum Offline {
    @MainActor static func render(_ directory: String) throws {
        _ = NSApplication.shared
        UserDefaults.standard.register(defaults: ["english": true])
        let model = Controller()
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
