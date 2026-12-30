import CallState
import Testing

@Test func weakSpeechRecoveryPreservesOriginalAudio() throws {
    let weak = [Float](repeating: 0.02, count: 9000)
    let retry = try #require(PhraseRecovery.samples(weak))
    #expect(retry.pcm[8000] > 0.4)
    #expect(weak[8000] == 0.02)
    #expect(retry.originalOffset(4000) == 4000)
    #expect(retry.originalOffset(9000) == nil)
}

@Test func recoveredOffsetsFollowOriginalTimeline() throws {
    let voice = [Float](repeating: 0.4, count: 4000)
    let pcm = voice + [Float](repeating: 0, count: 3200) + voice
    let retry = try #require(PhraseRecovery.samples(pcm))
    #expect(retry.pcm.count == 8000)
    #expect(retry.originalOffset(3999) == 3999)
    #expect(retry.originalOffset(4000) == 7200)
    #expect(retry.originalOffset(7999) == pcm.count - 1)
    #expect(retry.originalOffset(-1) == nil)
    #expect(PhraseRecovery.samples(voice + [Float](repeating: 0, count: 6000) + voice) == nil)
}

@Test func recoveryNeverBoostsSilenceOrCorruptBuffers() {
    for level: Float in [0,0.0007,.nan,.infinity,0.3] {
        #expect(PhraseRecovery.samples([Float](repeating: level, count: 8000)) == nil)
    }
    #expect(PhraseRecovery.samples([Float](repeating: 0.02, count: 38401)) == nil)
}

@Test func recoveryNeedsAnActualEndpoint() {
    var gate = AcousticGate()
    for _ in 0..<80 { _ = gate.step(rms: 0.03); #expect(!gate.recoveryPoint) }
    for i in 1...85 {
        _ = gate.step(rms: 0)
        #expect(gate.recoveryPoint == (i == 12))
    }
}

@Test func sustainedSpeechGetsOneReviewAndQuietGetsNone() {
    var gate = AcousticGate()
    var reviews = 0
    for _ in 0..<6000 {
        _ = gate.step(rms: 0.03)
        if gate.runningPhrase { reviews += 1 }
    }
    #expect(reviews == 1)
    for _ in 0..<300 {
        _ = gate.step(rms: 0)
        #expect(!gate.runningPhrase)
    }
}

@Test func noiseProcessingKeepsSampleOffsets() throws {
    let pre = [Float](repeating: 0.0005, count: 1600)
    let speech = [Float](repeating: -0.35, count: 6000)
    let result = try #require(PhraseRecovery.samples(pre + speech))
    #expect(result.pcm[0] == 0)
    #expect(result.pcm[1600] < -0.34)
    #expect(result.originalOffset(1600) == 1600)
}
