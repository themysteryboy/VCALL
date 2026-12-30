import Foundation
import CallState
import Testing

@Test func calibrationResistsOneOutlier() throws {
    let short = try #require(PracticeSample(span: 0.2, level: 0.01))
    let middle = try #require(PracticeSample(span: 0.5, level: 0.04))
    let loud = try #require(PracticeSample(span: 1.7, level: 1))
    #expect(PersonalTuning([short, loud]) == nil)
    #expect(PracticeSample(span: .nan, level: 1) == nil)
    #expect(PracticeSample(span: 0.5, level: .infinity) == nil)
    let value = try #require(PersonalTuning([loud, middle, short]))
    #expect(value.tokenMS == 500)
    #expect(value.level == 0.04)
    #expect(value.valid)
    let archived = try JSONEncoder().encode(value)
    let fields = try #require(JSONSerialization.jsonObject(with: archived) as? [String: Any])
    #expect(Set(fields.keys) == ["tokenMS", "level"])
    var gate = AcousticGate(tuning: value)
    for i in 1...250 {
        _ = gate.step(rms: 0.02)
        #expect(gate.runningPhrase == (i == 138))
    }
}

@Test func monitoringIsOnlyRelaxedInQuietStandby() {
    for visible in [false,true] {
        for quiet in [false,true] {
            for guarded in [false,true] {
                let delay = StandbyPolicy.interval(quiet: quiet, guarded: guarded, listening: true, visible: visible)
                #expect((delay > 1.15) == (quiet && !guarded && !visible))
                #expect(delay < 2)
            }
        }
    }
    var gate = AcousticGate()
    for _ in 0..<500 { #expect(gate.step(rms: 0.003) == .keep) }
    #expect(gate.settled)
    #expect(gate.step(rms: 0.02) == .open)
    #expect(!gate.settled)
}

@Test func windowRestoreRequiresUnambiguousConsent() {
    for states: [Bool?] in [[], [nil], [false], [true, true], [nil, true], [true]] {
        for opt in [false, true] {
            for scoped in [false,true] {
                let allowed = StandbyPolicy.mayRestore(optedIn: opt, targeted: scoped, minimized: states)
                #expect(allowed == (opt && scoped && states == [true]))
            }
        }
    }
}

@Test func firstWordProtectionIsBoundedAndKeepsOriginalSamples() throws {
    for count in [5000, 45000] {
        var turn = FirstTurn()
        let original = [Float](repeating: 0.03, count: count)
        original.withUnsafeBufferPointer { turn.append($0) }
        let length = turn.protectedLength(1200)
        #expect(length == 2160)
        let started = turn.trigger(lookback: length)
        #expect(started)
        let first = turn.take()
        #expect(first == Array(original.suffix(length)))
        let again = turn.take()
        #expect(again == nil)
    }
    var turn = FirstTurn()
    let gap = [Float](repeating: 0.9, count: 900) + [Float](repeating: 0, count: 240) + [Float](repeating: 0.3, count: 1800)
    gap.withUnsafeBufferPointer { turn.append($0) }
    #expect(turn.protectedLength(1800) == 1800)
    #expect(turn.protectedLength(0) == 0)
    #expect(turn.protectedLength(4000) == 4000)
}

@Test func fanReductionTouchesOnlyTheDetectorCopy() throws {
    let fan: [Float] = (0..<8000).map { 0.005 * sin(2 * Float.pi * 90 * Float($0) / 16000) }
    let pcm = fan + [Float](repeating: 0.2, count: 4000)
    let review = try #require(PhraseRecovery.samples(pcm))
    #expect(review.pcm.count == pcm.count)
    #expect(review.pcm[4000..<7000].allSatisfy { abs($0) < 0.001 })
    #expect(pcm.prefix(fan.count).elementsEqual(fan))
    #expect(review.originalOffset(8500) == 8500)
}

@Test func steadyFanCanSettleAboveTheOldCeiling() {
    var gate = AcousticGate()
    for i in 0..<800 { _ = gate.step(rms: i % 2 == 0 ? 0.005 : 0.0055) }
    #expect(gate.settled)
    let speech = gate.step(rms: 0.012)
    #expect(speech == .open)
}
