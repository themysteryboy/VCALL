import Testing
import CallState

@Test func noPromptOffersHelpAndExplicitRetry() {
    var flow = AccessRequest()
    let first = flow.begin(at: 0, mode: .needsTarget, eligible: true)
    let duplicate = flow.begin(at: 1, mode: .needsTarget, eligible: true)
    #expect(first && !duplicate)
    flow.observe(.needsTarget, at: 1.9)
    #expect(flow.stage == .waiting)
    flow.observe(.needsTarget, at: 2)
    #expect(flow.stage == .help)
    flow.observe(.needsTarget, at: 600)
    #expect(flow.stage == .help)
    let retry = flow.begin(at: 601, mode: .needsTarget, eligible: true)
    #expect(retry)
    flow.observe(.targeted, at: 602)
    #expect(flow.stage == .idle)
}

@Test func accessGuardsAndLateGrant() {
    for mode in [PostingMode.targeted, .global, .needsGlobal, .broadAccess, .needsTarget] {
        var flow = AccessRequest()
        let started = flow.begin(at: 0, mode: mode, eligible: mode != .needsTarget)
        #expect(!started)
        _ = flow.begin(at: 2, mode: .needsTarget, eligible: true)
        flow.observe(.needsTarget, at: 5)
        flow.observe(.targeted, at: 10)
        flow.observe(.needsTarget, at: 11)
        #expect(flow.stage == .idle)
    }
}
