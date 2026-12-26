import Testing
import CallState

private func tick(_ g: inout CallGate, _ t: Double, _ panel: Bool? = false, _ input: Bool? = false) {
    g.observe(running: true, panel: panel, input: input, at: t)
}

@Test func onePressUntilConfirmedEnd() {
    var g = CallGate()
    tick(&g, 0)
    #expect(!tryStart(&g, 0))
    tick(&g, 2)
    #expect(tryStart(&g, 2))
    #expect(!tryStart(&g, 2))
    tick(&g, 3, true, true)
    #expect(g.phase == .active)
    tick(&g, 4, true, false)
    #expect(!tryStart(&g, 4))
    tick(&g, 5, false, true)
    #expect(!tryStart(&g, 5))
    tick(&g, 6)
    tick(&g, 7)
    #expect(!tryStart(&g, 7))
    tick(&g, 8)
    #expect(tryStart(&g, 8))
}

@Test func externalCallAndInterruption() {
    var g = CallGate()
    tick(&g, 0, true, true)
    #expect(g.phase == .active)
    tick(&g, 1)
    tick(&g, 2, true, true)
    tick(&g, 3)
    tick(&g, 4, nil)
    #expect(g.phase == .unknown)
    tick(&g, 5)
    tick(&g, 15)
    #expect(!tryStart(&g, 15))
    tick(&g, 17)
    #expect(!tryStart(&g, 19))
    g.observe(running: false, panel: false, input: false, at: 20)
    #expect(g.phase == .offline)
}

@Test func noRetryOnMissingConfirmation() {
    var g = CallGate()
    tick(&g, 0)
    tick(&g, 2)
    #expect(tryStart(&g, 2))
    for i in 3...14 { tick(&g, Double(i)) }
    #expect(g.phase == .unconfirmed)
    #expect(!tryStart(&g, 14))
    tick(&g, 15, false, true)
    g.confirmIdle()
    #expect(!tryStart(&g, 15))
    tick(&g, 16)
    tick(&g, 18)
    g.confirmIdle()
    tick(&g, 19)
    tick(&g, 21)
    #expect(tryStart(&g, 21))
}

@Test func levels() {
    #expect(!CallGate.hasPanel([0, 20, 101]))
    #expect(CallGate.hasPanel([3]))
    #expect(CallGate.hasPanel([0, 3]))
}

private func tryStart(_ gate: inout CallGate, _ now: Double) -> Bool {
    gate.begin(at: now)
}

@Test func manualCallAlreadyActiveWhenAppStarts() {
    var g = CallGate()
    tick(&g, 0, false, true)
    #expect(g.phase == .possible)
    tick(&g, 1, true, true)
    #expect(g.phase == .active)
    for i in 2...18 { tick(&g, Double(i), true, false) }
    #expect(!tryStart(&g, 18))
    tick(&g, 19, false, nil)
    #expect(g.phase == .unknown)
    tick(&g, 20)
    #expect(!tryStart(&g, 20))
    tick(&g, 22)
    #expect(tryStart(&g, 22))
}

@Test func partialConfirmationStaysLocked() {
    var g = CallGate()
    tick(&g, 0)
    tick(&g, 2)
    #expect(tryStart(&g, 2))
    tick(&g, 3, true, false)
    for i in 4...15 { tick(&g, Double(i)) }
    #expect(g.phase == .unconfirmed)
    #expect(!tryStart(&g, 15))
    tick(&g, 16, true, true)
    #expect(g.phase == .active)
    tick(&g, 17)
    tick(&g, 19)
    #expect(g.phase == .ready)
}

@Test func scopedTestNeverFallsBackToGlobalPosting() {
    for post in [true, false] {
        #expect(PostingMode.choose(scoped: true, target: false, allApps: false, post: post) == .needsTarget)
        #expect(PostingMode.choose(scoped: true, target: true, allApps: false, post: post) == .targeted)
        #expect(PostingMode.choose(scoped: true, target: true, allApps: true, post: post) == .broadAccess)
        #expect(PostingMode.choose(scoped: false, target: false, allApps: false, post: post).canSendHotkey == post)
    }
    #expect(!PostingMode.targeted.canSendHotkey)
    #expect(!PostingMode.broadAccess.canSendHotkey)
    #expect(!PostingMode.needsTarget.canSendHotkey)
}

@Test func voiceLabelsSeparateDictationAndStop() {
    #expect(VoiceLabel.classify(["Start new voice chat"]) == .start)
    #expect(VoiceLabel.classify(["开始语音聊天"]) == .start)
    #expect(VoiceLabel.classify(["Voice mode", "dictation"]) == .dictation)
    #expect(VoiceLabel.classify(["语音输入"]) == .dictation)
    #expect(VoiceLabel.classify(["Stop Voice Chat"]) == .stop)
    #expect(VoiceLabel.classify(["Voice settings"]) == .voice)
    #expect(VoiceLabel.classify(["Send message"]) == nil)
}

@Test func missingAudioAllowsOnlyReadOnlyInspection() {
    var g = CallGate()
    tick(&g, 0, false, nil)
    #expect(g.phase == .unknown)
    #expect(g.phase.permitsInspection(panel: false, input: nil))
    #expect(!tryStart(&g, 0))
    #expect(!g.phase.permitsInspection(panel: true, input: nil))
    #expect(!g.phase.permitsInspection(panel: nil, input: true))
    for phase in [CallGate.Phase.offline, .active, .possible, .starting, .unconfirmed, .settling] {
        #expect(!phase.permitsInspection(panel: false, input: false))
    }
    tick(&g, 1)
    tick(&g, 3)
    #expect(g.phase.permitsInspection(panel: false, input: false))
}

@Test func actionListDistinguishesUnreadableFromEmpty() {
    #expect(ActionSummary.describe(nil) == "操作列表无法解析")
    #expect(ActionSummary.describe([]) == "未列出操作")
    #expect(ActionSummary.describe(["AXShowMenu"]) == "AXShowMenu")
    #expect(ActionSummary.describe(["AXShowMenu", "AXPress"]) == "AXPress ✓、AXShowMenu")
    #expect(ActionSummary.describe(["custom label", "AXPressExtra"]) == "其他操作 × 2")
}

@Test func noAutomaticRouteWithGlobalPermission() {
    for route in [VoiceRoute.application, .finderTest, .wake] {
        for foreground in [true, false] {
            #expect(!route.permits(mode: .global, foreground: foreground, finderActive: !foreground))
        }
    }
}

@Test func shortcutRequiresScopedForegroundAndNeverFallsBack() {
    for mode in [PostingMode.needsTarget, .targeted, .broadAccess, .needsGlobal, .global] {
        #expect(VoiceRoute.application.permits(mode: mode, foreground: true) == (mode == .targeted))
        #expect(!VoiceRoute.application.permits(mode: mode, foreground: false))
    }
}

@Test func backgroundTestOnlyTargetsChatGPTWhileFinderIsActive() {
    for mode in [PostingMode.needsTarget, .targeted, .broadAccess, .needsGlobal, .global] {
        #expect(VoiceRoute.finderTest.permits(mode: mode, foreground: false, finderActive: true) == (mode == .targeted))
        #expect(!VoiceRoute.finderTest.permits(mode: mode, foreground: true, finderActive: true))
        #expect(!VoiceRoute.finderTest.permits(mode: mode, foreground: false))
    }
}

@Test func lastAttemptSurvivesRefresh() {
    var result = ShortcutResult.attempted
    result.observe(.possible)
    #expect(result == .partial)
    result.observe(.active)
    result.observe(.settling)
    #expect(result == .detected)
    result.observe(.ready)
    #expect(result == .idleAfterDetection)
    result = .attempted
    result.observe(.unconfirmed)
    #expect(result == .timeout)
    for end in [ShortcutResult.cancelled("test"), .timeout, .idleAfterDetection, .targetChanged] {
        var value = end
        value.observe(.active)
        value.observe(.ready)
        #expect(value == end)
    }
}

@Test func wakeNeedsIdleAndScopedAccessForVoice() {
    for phase in [CallGate.Phase.offline, .unknown, .settling, .starting, .possible, .active, .unconfirmed] {
        #expect(!WakeMode.voice.allows(phase, mode: .targeted, input: true, output: true))
        #expect(!WakeMode.detect.allows(phase, mode: .targeted, input: true, output: true))
    }
    for mode in [PostingMode.global, .needsGlobal, .broadAccess, .targeted, .needsTarget] {
        #expect(WakeMode.voice.allows(.ready, mode: mode, input: true, output: true) == (mode == .targeted))
        #expect(VoiceRoute.wake.permits(mode: mode, foreground: false) == (mode == .targeted))
        #expect(!WakeMode.off.allows(.ready, mode: mode, input: true, output: true))
    }
    #expect(!WakeMode.voice.allows(.ready, mode: .targeted, input: false, output: true))
    #expect(!WakeMode.voice.allows(.ready, mode: .targeted, input: true, output: false))
}

@Test func oldCallbacksAndDoubleHitsAreRejected() throws {
    var gate = WakeGate()
    let initial = gate.begin(at: 1)
    let first = try #require(initial)
    gate.stop()
    let next = gate.begin(at: 2)
    let second = try #require(next)
    let stale = gate.consume(first, at: 3)
    #expect(!stale)
    let accepted = gate.consume(second, at: 3)
    #expect(accepted)
    let duplicate = gate.consume(second, at: 3.1)
    #expect(!duplicate)
    let early = gate.begin(at: 4.9)
    #expect(early == nil)
    let resumed = gate.begin(at: 5)
    #expect(resumed != nil)
}

@Test func wakeWaitsForConfirmedEndAndQuiet() {
    var call = CallGate()
    func ready() -> Bool { WakeMode.voice.allows(call.phase, mode: .targeted, input: true, output: true) }
    tick(&call, 0)
    tick(&call, 2)
    #expect(ready())
    let started = call.begin(at: 2)
    #expect(started)
    #expect(!ready())
    tick(&call, 3, true, true)
    tick(&call, 4, false, true)
    #expect(!ready())
    tick(&call, 5)
    tick(&call, 6)
    #expect(!ready())
    tick(&call, 7)
    #expect(ready())
}

@Test func inputSelectionNeverFallsBackToHeadset() {
    let mac = StandbyInput(id: "mac", name: "本机", kind: .builtIn)
    let phone = StandbyInput(id: "phone", name: "手机", kind: .continuity)
    let pods = StandbyInput(id: "pods", name: "耳机", kind: .bluetooth)
    #expect(StandbyInput.choose("", from: [pods, phone, mac]) == mac)
    #expect(StandbyInput.choose("phone", from: [pods, phone, mac]) == phone)
    #expect(StandbyInput.choose("phone", from: [pods, mac]) == mac)
    #expect(StandbyInput.choose("phone", from: [pods]) == nil)
    #expect(StandbyInput.choose("", from: []) == nil)
    #expect(StandbyInput.choose("pods", from: [pods, mac]) == pods)
}

@Test func dualContinuityPlanRecoversWithoutUsingBluetooth() {
    let mac = StandbyInput(id: "a", name: "1", kind: .builtIn)
    let phone = StandbyInput(id: "b", name: "2", kind: .continuity)
    let pods = StandbyInput(id: "c", name: "3", kind: .bluetooth)
    let all = [pods, phone, mac]
    #expect(StandbyInput.plan("b", includeMac: true, available: all) == [mac, phone])
    #expect(StandbyInput.plan("b", includeMac: false, available: all) == [phone])
    #expect(StandbyInput.plan("b", includeMac: true, available: [pods, mac]) == [mac])
    #expect(StandbyInput.plan("b", includeMac: true, available: [pods]) == [])
    #expect(StandbyInput.plan("a", includeMac: true, available: all) == [mac])
}

@Test func simultaneousInputsOnlyAllowOneCall() throws {
    var wake = WakeGate()
    var call = CallGate()
    tick(&call, 0)
    tick(&call, 2)
    let session = wake.begin(at: 2)
    let id = try #require(session)
    var launches = 0
    for delay in [0.0, 0.001, 0.2, 1.9, 4] {
        if wake.consume(id, at: 2 + delay), call.begin(at: 2 + delay) { launches += 1 }
    }
    #expect(launches == 1)
    #expect(call.phase == .starting)
}
