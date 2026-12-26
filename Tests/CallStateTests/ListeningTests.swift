import CallState
import Foundation
import Testing

@Test func unigramTakesBestCompletePath() {
    let scores = ["▁LI": -1.0, "GHT": -12, "▁": -1, "L": -1, "IGHT": -1, "▁UP": -1]
    #expect(WakePhrase.custom("  LiGHt   up", scores: scores)?.tokens == "▁ L IGHT ▁UP")
    #expect(WakePhrase.custom("LIGHT UPS", scores: scores) == nil)
}

@Test func malformedPhrasesNeverReachDecoder() {
    for word in ["", "Hello", "HE YO", "Hey @Chat", "Hey Chat\nGO", "Hello :9", "A B C D EEEE",
                 "Hey 你好", "Hey 123", "hey " + String(repeating: "a", count: 38)] {
        #expect(WakePhrase.custom(word, scores: ["▁": -1, "A": -1]) == nil)
    }
}

@Test func sensitivityIsOrdered() {
    #expect(Sensitivity.sensitive.threshold < Sensitivity.balanced.threshold)
    #expect(Sensitivity.balanced.threshold == 0.25)
    #expect(Sensitivity.strict.threshold > Sensitivity.balanced.threshold)
}

@Test func overlappingSleepAndTimerStayPaused() {
    var rest = RestState()
    let date = Date(timeIntervalSince1970: 100)
    rest.set(.display, active: true)
    rest.set(.machine, active: true)
    rest.pause(until: date)
    rest.set(.machine, active: false)
    rest.tick(date)
    #expect(rest.blocked)
    rest.set(.session, active: true)
    rest.set(.display, active: false)
    #expect(rest.blocked)
    rest.set(.session, active: false)
    #expect(!rest.blocked)
    rest.pause(until: date)
    rest.tick(date.addingTimeInterval(-1))
    #expect(rest.blocked)
    rest.tick(date)
    #expect(!rest.blocked)
}

@Test func sleepInvalidatesQuietAndPreservesPendingLaunch() {
    var g = CallGate()
    for i in 0...2 { g.observe(running: true, panel: false, input: false, at: Double(i)) }
    g.invalidate()
    g.observe(running: true, panel: false, input: false, at: 2.1)
    #expect(g.phase == .settling)
    g.observe(running: true, panel: false, input: false, at: 4.1)
    g.observe(running: true, panel: false, input: false, at: 4.2)
    let launched = g.begin(at: 4.2)
    #expect(launched)
    g.invalidate()
    for i in 5...30 { g.observe(running: true, panel: false, input: false, at: Double(i)) }
    #expect(g.phase == .unconfirmed)
}

@Test func publicPresetMatchesEnglishModel() {
    #expect(WakePhrase.chat.rawValue == "Hey Chat")
    #expect(WakePhrase.chat.tokens == "▁HE Y ▁CHA T")
}
