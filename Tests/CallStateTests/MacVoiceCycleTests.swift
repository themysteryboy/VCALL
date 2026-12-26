import CallState
import Testing

// Simulate the 750 ms Mac polling cadence. No audio, keystrokes or network use.
private struct MacCycle {
    var call = CallGate()
    var wake = WakeGate()
    var result: ShortcutResult?
    var time = 0.0
    var starts = 0

    mutating func sample(_ panel: Bool? = false, _ input: Bool? = false, after interval: Double = 0.75) {
        time += interval
        call.observe(running: true, panel: panel, input: input, at: time)
        result?.observe(call.phase)
        if WakeMode.voice.allows(call.phase, mode: .targeted, input: true, output: true) {
            _ = wake.begin(at: time)
        } else {
            wake.stop()
        }
    }

    mutating func hit(_ id: UInt64) {
        guard wake.consume(id, at: time), call.begin(at: time) else { return }
        result = .attempted
        starts += 1
    }
}

@Test func macVoiceRepeatsWithoutDuplicateLaunches() throws {
    var c = MacCycle()
    for _ in 0..<4 { c.sample() }
    for round in 1...100 {
        let id = try #require(c.wake.session)
        c.hit(id)
        c.hit(id)
        #expect(c.call.phase == .starting)
        c.sample(true, false)
        c.sample(true, true)
        #expect(c.result == .detected)
        c.sample(false, true)  // ChatGPT hidden
        c.sample(true, false)  // microphone released before panel
        c.sample()
        c.sample()
        #expect(c.wake.session == nil)
        c.sample(true, true)   // call resumed during the quiet interval
        #expect(c.wake.session == nil)
        for _ in 0..<4 { c.sample() }
        #expect(c.result == .idleAfterDetection)
        let next = try #require(c.wake.session)
        c.hit(id)              // delayed callback from the previous decoder
        #expect(c.wake.session == next)
        #expect(c.starts == round)
    }
}

@Test func macFailedLaunchStaysDisarmedUntilExplicitReset() throws {
    var c = MacCycle()
    for _ in 0..<4 { c.sample() }
    let id = try #require(c.wake.session)
    c.hit(id)
    c.sample(true, false)
    for _ in 0..<80 {
        c.sample()
        c.hit(id)
        #expect(c.wake.session == nil)
    }
    #expect(c.result == .timeout)
    #expect(c.call.phase == .unconfirmed)
    #expect(c.starts == 1)
    c.call.confirmIdle()
    for _ in 0..<3 { c.sample() }
    #expect(c.wake.session == nil)
    c.sample()
    #expect(c.wake.session != nil)
}

@Test func macObservationGapAndUnknownInputInvalidateOldHits() throws {
    var c = MacCycle()
    for _ in 0..<4 { c.sample() }
    let original = try #require(c.wake.session)
    c.sample(after: 120)
    c.hit(original)
    #expect(c.wake.session == nil)
    c.sample(false, nil)
    #expect(c.call.phase == .unknown)
    for _ in 0..<4 { c.sample() }
    c.hit(original)
    #expect(c.starts == 0)
    #expect(c.wake.session != nil)
}
