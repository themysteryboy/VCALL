import CallState
import Testing

@Test func onlyUnrelatedInputsBlock() {
    var scan = MicGuard.Scan()
    scan.add(isSelf: true, isChatGPT: false, runningInput: 1)
    scan.add(isSelf: false, isChatGPT: true, runningInput: 1)
    scan.add(isSelf: false, isChatGPT: false, runningInput: 0)
    #expect(scan.activity == false)
    scan.add(isSelf: false, isChatGPT: false, runningInput: nil)
    #expect(scan.activity == nil)
    scan.add(isSelf: false, isChatGPT: false, runningInput: 1)
    scan.add(isSelf: false, isChatGPT: false, runningInput: nil)
    #expect(scan.activity == true)
}

@Test func settlingResetsOnAnotherAppOrMissingSample() {
    var guardState = MicGuard()
    guardState.observe(false, at: 0)
    #expect(!guardState.blocked)
    guardState.observe(true, at: 1)
    #expect(guardState.state == .busy)
    guardState.observe(false, at: 2)
    guardState.observe(true, at: 3)
    guardState.observe(false, at: 4)
    #expect(guardState.state == .settling)
    guardState.observe(nil, at: 5)
    #expect(guardState.state == .unknown)
    guardState.observe(false, at: 6)
    guardState.observe(false, at: 7.99)
    #expect(guardState.blocked)
    guardState.observe(false, at: 8)
    #expect(!guardState.blocked)
}

@Test func appInterruptsOneOfTwoInputsAndNoStaleHitCanLaunch() throws {
    var wake = WakeGate()
    var mic = MicGuard()
    let initial = wake.begin(at: 0)
    let session = try #require(initial)
    mic.observe(true, at: 1)
    if mic.blocked { wake.stop() }
    let late = wake.consume(session, at: 1.01)
    #expect(!late)
    mic.observe(false, at: 2)
    mic.observe(false, at: 4)
    #expect(!mic.blocked)
    let resumed = wake.begin(at: 4)
    let next = try #require(resumed)
    let stale = wake.consume(session, at: 4.1)
    #expect(!stale)
    let accepted = wake.consume(next, at: 4.1)
    #expect(accepted)
    let duplicate = wake.consume(next, at: 4.1)
    #expect(!duplicate)
}
