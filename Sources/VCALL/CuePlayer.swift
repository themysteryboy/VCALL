import AppKit
import AVFoundation
import Observation
import UniformTypeIdentifiers

@MainActor @Observable
final class CuePlayer {
    enum Timing: String { case off, trigger, connected }
    enum Tone: String { case pop = "Pop", tink = "Tink", morse = "Morse", custom }
    private let defaults: UserDefaults
    private let file: URL
    private var player: AVAudioPlayer?
    private(set) var failed = false
    private(set) var hasCustom: Bool
    var timing: Timing {
        didSet {
            defaults.set(timing.rawValue, forKey: "cueTiming")
            if timing == .off { stop() }
        }
    }
    var tone: Tone {
        didSet {
            defaults.set(tone.rawValue, forKey: "cueTone")
            failed = false
            stop()
        }
    }

    init(defaults: UserDefaults = .standard, directory: URL = URL.applicationSupportDirectory.appending(path: "VCALL")) {
        self.defaults = defaults
        let url = directory.appending(path: "cue.audio")
        file = url
        hasCustom = FileManager.default.fileExists(atPath: url.path)
        timing = Timing(rawValue: defaults.string(forKey: "cueTiming") ?? "")
            ?? (defaults.bool(forKey: "cue") ? .connected : .off)
        tone = Tone(rawValue: defaults.string(forKey: "cueTone") ?? "") ?? .pop
        if tone == .custom && !hasCustom { failed = true }
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.wav, .aiff]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try install(url) } catch { failed = true }
    }

    // Only copy the selected short clip. No bookmark or original path is retained.
    private static func clip(_ url: URL) throws -> (Data, AVAudioPlayer) {
        let limit = 512 * 1024
        let meta = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard meta.isRegularFile == true, (1...limit).contains(meta.fileSize ?? 0) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: limit + 1), data.count <= limit,
              data.starts(with: "RIFF".utf8) || data.starts(with: "FORM".utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let audio = try AVAudioPlayer(data: data)
        guard (0.01...1.0).contains(audio.duration), (1...2).contains(audio.numberOfChannels) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return (data, audio)
    }

    func install(_ url: URL) throws {
        let data = try Self.clip(url).0
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        hasCustom = true
        tone = .custom
    }

    func remove() {
        do {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            hasCustom = false
            if tone == .custom { tone = .pop }
            failed = false
        } catch { failed = true }
    }

    func load() throws -> AVAudioPlayer {
        if tone == .custom { return try Self.clip(file).1 }
        let url = URL(fileURLWithPath: "/System/Library/Sounds").appending(path: tone.rawValue + ".aiff")
        return try AVAudioPlayer(contentsOf: url)
    }

    func stop() {
        player?.stop()
        player = nil
    }

    func play(at event: Timing) {
        play(at: event) { $0.play() }
    }

    func play(at event: Timing, output: (AVAudioPlayer) -> Bool) {
        guard timing != .off, timing == event else { return }
        do {
            stop()
            let next = try load()
            next.volume = 0.4
            player = next
            failed = !output(next)
        } catch { failed = true }
    }
}
