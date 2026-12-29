import Testing
import Foundation
import AVFoundation
@testable import VCALL

@MainActor @Test func localCuesAndLegacyPreferences() throws {
    let key = "VCALL.tests." + UUID().uuidString
    let prefs = try #require(UserDefaults(suiteName: key))
    let dir = URL.temporaryDirectory.appending(path: key)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer {
        prefs.removePersistentDomain(forName: key)
        try? FileManager.default.removeItem(at: dir)
    }
    func fresh() -> CuePlayer { CuePlayer(defaults: prefs, directory: dir) }
    #expect(fresh().timing == .off)
    prefs.set(true, forKey: "cue")
    let sound = fresh()
    #expect(sound.timing == .connected)
    #expect(sound.tone == .pop)
    for tone in [CuePlayer.Tone.pop, .tink, .morse] {
        sound.tone = tone
        #expect(try sound.load().duration > 0)
    }
    sound.timing = .trigger
    let source = dir.appending(path: "test.wav")
    func write(seconds: Double) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
        let out = try AVAudioFile(forWriting: source, settings: format.settings)
        let count = AVAudioFrameCount(16000 * seconds)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count))
        buffer.frameLength = count
        try out.write(from: buffer)
    }
    try write(seconds: 0.25)
    try sound.install(source)
    let other = fresh()
    #expect(other.hasCustom && other.tone == .custom && other.timing == .trigger)
    var plays = 0
    for event in [CuePlayer.Timing.connected, .trigger] {
        other.play(at: event) { _ in plays += 1; return true }
    }
    #expect(plays == 1)
    other.timing = .connected
    other.play(at: .trigger) { _ in plays += 1; return true }
    other.play(at: .connected) { _ in plays += 1; return true }
    #expect(plays == 2)
    other.timing = .off
    other.play(at: .off) { _ in plays += 1; return true }
    #expect(plays == 2)
    try write(seconds: 1.2)
    #expect(throws: (any Error).self) { try other.install(source) }
    try Data(count: 524289).write(to: source)
    #expect(throws: (any Error).self) { try other.install(source) }
    try Data("bad".utf8).write(to: source)
    #expect(throws: (any Error).self) { try other.install(source) }
    #expect(try other.load().duration == 0.25)
    other.remove()
    #expect(!fresh().hasCustom && fresh().tone == .pop)
    #expect(FileManager.default.fileExists(atPath: source.path))
    other.timing = .off
    #expect(fresh().timing == .off)
}
