import CallState
import Testing

private func frames(_ count: Int, _ rms: Float, _ gate: inout AcousticGate) -> [AcousticGate.Step] {
    (0..<count).map { _ in gate.step(rms: rms) }
}

@Test func quietStandbyRequiresNoInference() {
    var gate = AcousticGate()
    let silence = frames(6000, 0.0001, &gate)
    #expect(silence.allSatisfy { $0 == .keep })
    let voice = frames(55, 0.03, &gate)
    #expect(voice.first == .open)
    let tail = frames(86, 0.0001, &gate)
    #expect(tail[0] == .feed)
    #expect(tail[5] == .checkEnd)
    #expect(tail[84] == .close)
    #expect(tail[85] == .keep)
}

@Test func steadyRoomNoiseSettlesAndReopens() {
    var gate = AcousticGate()
    let room = frames(500, 0.00065, &gate)
    #expect(room.last == .keep)
    let speech = frames(50, 0.012, &gate)
    #expect(speech.first == .open)
    let tail = frames(14, 0.00065, &gate)
    #expect(tail.indices.filter { tail[$0] == .checkEnd } == [7])
}

@Test func pauseIsNotASecondSpeculativeTrigger() {
    var gate = AcousticGate()
    _ = frames(50, 0.05, &gate)
    let first = frames(18, 0, &gate)
    #expect(first.filter { $0 == .checkEnd }.count == 1)
    let continuation = frames(40, 0.05, &gate)
    #expect(continuation.allSatisfy { $0 == .feed })
    let next = frames(85, 0, &gate)
    #expect(!next.contains(.checkEnd))
    #expect(next.last == .close)
}

@Test func briefNoiseAndContinuousAudioStayConservative() {
    for count in [12, 300] {
        var gate = AcousticGate()
        _ = frames(count, 0.03, &gate)
        let tail = frames(90, 0.0001, &gate)
        #expect(!tail.contains(.checkEnd))
        #expect(tail.contains(.close))
    }
}

@Test func endpointDoesNotMoveWhenNoiseDropsWithinWord() {
    var gate = AcousticGate()
    _ = frames(100, 0.0006, &gate)
    _ = frames(51, 0.03, &gate)
    let tail = frames(16, 0, &gate)
    #expect(tail.indices.filter { tail[$0] == .checkEnd } == [7])
}

@Test func lowSteadyNoiseAtStartupDoesNotLaunchDecoder() {
    var gate = AcousticGate()
    #expect(frames(600, 0.00058, &gate).allSatisfy { $0 == .keep })
    #expect(gate.step(rms: 0.01) == .open)
    var fresh = AcousticGate()
    #expect(fresh.step(rms: 0.02) == .open)
}

@Test func earlyPreviewDoesNotSuppressNormalCheck() {
    var gate = AcousticGate()
    _ = frames(60, 0, &gate)
    _ = frames(55, 0.02, &gate)
    let quiet = frames(8, 0, &gate)
    #expect(quiet.indices.filter { quiet[$0] == .preview } == [2])
    #expect(quiet.indices.filter { quiet[$0] == .checkEnd } == [5])
}
