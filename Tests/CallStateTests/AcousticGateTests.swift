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
    #expect(tail[9] == .checkEnd)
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
    #expect(tail.indices.filter { tail[$0] == .checkEnd } == [9])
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
