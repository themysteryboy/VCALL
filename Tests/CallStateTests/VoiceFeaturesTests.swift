import Testing
import Foundation
@testable import VCALL

private func tone(_ hz: Float, _ level: Float, count: Int = 8000) -> [Float] {
    (0..<count).map { level * sinf(2 * .pi * hz * Float($0) / 16000) }
}

private func fixture(_ hz: Float) -> [Float] {
    let fundamental = tone(hz, 0.1)
    let overtone = tone(hz*3, 0.065)
    return fundamental.indices.map { i in
        let envelope = sinf(.pi * Float(i) / 8000)
        return (fundamental[i] + overtone[i]) * envelope
    }
}

@Test func suppressesStableBackgroundWithoutMovingSpeech() throws {
    let noise = tone(90, 0.005, count: 16384)
    var pcm = noise
    for (i, v) in tone(1000, 0.08).enumerated() { pcm[i+6240] += v }
    let clean = try #require(NoiseReview.clean(pcm, lead: 6240))
    #expect(clean.count == pcm.count)
    #expect(clean.allSatisfy { $0.isFinite })
    #expect(clean[512..<4096].map(abs).max()! < 0.0012)
    #expect(abs(clean[8004] - 0.08) < 0.003)
    #expect(pcm.prefix(6240).elementsEqual(noise.prefix(6240)))
    #expect(NoiseReview.clean(pcm, lead: 512) == nil)
    #expect(NoiseReview.clean(fixture(200), lead: 6240) == nil)
    #expect(NoiseReview.clean(Array(repeating: 0, count: 8000), lead: 6240) == nil)
}

@Test func rumbleOnlyOnPersistentLowFrequencies() throws {
    let hum = tone(90, 0.005)
    var filter = try #require(RumbleFilter(hum))
    let output = hum.map { filter.apply($0) }
    #expect(output.suffix(6000).map(abs).max()! < 0.002)
    #expect(RumbleFilter(tone(1800, 0.01)) == nil)
    #expect(RumbleFilter(Array(hum.prefix(1024))) == nil)
    #expect(RumbleFilter(Array(repeating: 0, count: 6240)) == nil)
}

@Test func speakerTemplateRejectsMissingAndInvalidAudio() {
    #expect(VoicePrint([]) == nil)
    #expect(VoicePrint(Array(repeating: 0, count: 8000)) == nil)
    #expect(VoicePrint(Array(repeating: Float.nan, count: 8000)) == nil)
    #expect(VoicePrint(tone(400, 0.1)) == nil)
    #expect(VoicePrint(fixture(400).map { $0*0.0001 }) == nil)
}

@Test func enrollmentIsBoundedAndGainInvariant() throws {
    let a = try #require(VoicePrint(fixture(215)))
    let quiet = try #require(VoicePrint(fixture(215).map { $0*0.1 }))
    let b = try #require(VoicePrint(fixture(940)))
    var filter = SpeakerFilter()
    #expect(!filter.accepts(a))
    #expect((filter.enroll(a)) == true)
    #expect((!filter.enroll(b)) == true)
    #expect((filter.enroll(quiet)) == true)
    #expect(!filter.accepts(a))
    #expect((filter.enroll(a)) == true)
    #expect(filter.accepts(quiet))
    #expect(!filter.accepts(b))
    #expect((!filter.enroll(a)) == true)
    #expect(filter.samples.count == 3)
}

@Test func rejectedSpeechIsNotAvailableToNextTurn() {
    let relay = VoiceStream()
    let rejected = fixture(215)
    let staged = rejected.withUnsafeBufferPointer { relay.feed($0, hit: false, lookback: nil) }
    #expect(staged)
    #expect(relay.raw == nil)
    relay.discardRejectedInput()
    let fresh = [Float](repeating: 0.1, count: 160)
    let invalid = fresh.withUnsafeBufferPointer { relay.feed($0, hit: true, lookback: 320) }
    #expect(!invalid)
    #expect(relay.raw == nil)
}
