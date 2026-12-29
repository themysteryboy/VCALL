import Testing
import Foundation
import CallState

private func feed(_ values: [Float], to turn: inout FirstTurn) {
    values.withUnsafeBufferPointer { turn.append($0) }
}

@Test func wakeInsideCallbackAndLateConnectionPreserveEverySampleOnce() {
    var turn = FirstTurn()
    feed(Array(repeating: -1, count: 75000), to: &turn)
    let sentence = (1...32000).map { Float($0) / 32000 }
    feed(Array(sentence.prefix(511)), to: &turn)
    let triggered = turn.trigger(lookback: 511)
    #expect(triggered)
    feed(Array(sentence.dropFirst(511)), to: &turn)
    let out = turn.take()
    let duplicate = turn.take()
    #expect(out == sentence)
    #expect(duplicate == nil)
    turn.stop()
    feed([1], to: &turn)
    #expect(turn.count == 0 && turn.stage == .stopped)
}

@Test func gapInsideQuestionDoesNotEndCapture() {
    var turn = FirstTurn()
    feed([0.2], to: &turn)
    _ = turn.trigger(lookback: 1)
    feed(Array(repeating: 0, count: 6400), to: &turn)
    #expect(!turn.ended)
    feed(Array(repeating: 0.3, count: 1600), to: &turn)
    feed(Array(repeating: 0, count: 12800), to: &turn)
    #expect(turn.ended)
    #expect(turn.count == 8001 + 12800)
}

@Test func missingTimestampAndOverflowCannotReplay() {
    var turn = FirstTurn()
    feed([1], to: &turn)
    let invalid = turn.trigger(lookback: 2)
    #expect(!invalid)
    _ = turn.trigger(lookback: 1)
    feed(Array(repeating: 1, count: 224000), to: &turn)
    let start = turn.take()
    #expect(start == nil && turn.stage == .stopped && turn.count == 0)
}

@Test func independentPracticeDoesNotEnableVoice() {
    for mode in [WakeMode.off, .detect, .voice] {
        for phase in [CallGate.Phase.offline, .unknown, .ready, .starting, .active, .possible, .unconfirmed] {
            let ok = mode.permitsLocalTurn(continuous: true, phase: phase, panel: false, input: nil,
                                           others: false, hasInput: true)
            #expect(ok == (mode == .detect && [.offline, .unknown, .ready].contains(phase)))
        }
    }
    for other in [true, nil] as [Bool?] {
        #expect(!WakeMode.detect.permitsLocalTurn(continuous: true, phase: .unknown, panel: false,
                                                input: nil, others: other, hasInput: true))
    }
}

@Test func oversizedHistoryAfterWrapPreservesSuffixAndFirstLiveBlock() {
    var t = FirstTurn()
    feed([0.1, 0.2, 0.3], to: &t)
    let input = (0..<90001).map { Float($0) / 100000 }
    feed(input, to: &t)
    #expect(t.count == 38400)
    let hit = t.trigger(lookback: 38400)
    #expect(hit)
    feed([0.42, 0.71], to: &t)
    let actual = t.take()
    #expect(actual == Array(input.suffix(38400)) + [0.42, 0.71])
}
