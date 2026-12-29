import CallState
import Testing
import VoiceTap

@Test func relayNeedsStableVoiceAndStopsOnRelease() {
    var gate = RelayGate(at: 0)
    func tick(_ t: Double, _ phase: CallGate.Phase, _ input: Bool, _ running: Bool) -> RelayGate.Decision {
        gate.step(at: t, phase: phase, input: input, deviceRunning: running, safe: true)
    }
    #expect(tick(0.2, .possible, true, true) == .wait)
    #expect(tick(0.4, .active, true, false) == .wait)
    #expect(tick(0.5, .active, true, true) == .wait)
    #expect(tick(0.7, .active, true, false) == .wait)
    #expect(tick(0.9, .active, true, true) == .wait)
    #expect(tick(1.4, .active, true, true) == .start)
    #expect(tick(1.6, .possible, true, true) == .live)
    #expect(tick(1.8, .active, true, true) == .live)
    #expect(tick(2, .settling, false, false) == .end)
    #expect(tick(2.1, .active, true, true) == .cancel)
}

@Test func relayNeverRetriesAfterTimeoutOrConflict() {
    var gate = RelayGate(at: 0)
    for t in 1...9 {
        #expect(gate.step(at: Double(t), phase: .starting, input: false, deviceRunning: false, safe: true) == .wait)
    }
    #expect(gate.step(at: 10, phase: .active, input: true, deviceRunning: true, safe: true) == .cancel)
    for (time,safe,running) in [(0.8,false,true),(0.8,true,false),(1.6,true,true)] {
        var g = RelayGate(at: 0)
        _ = g.step(at: 0.1, phase: .active, input: true, deviceRunning: true, safe: true)
        #expect(g.step(at: 0.6, phase: .active, input: true, deviceRunning: true, safe: true) == .start)
        #expect(g.step(at: time, phase: .active, input: true, deviceRunning: running, safe: safe) == .cancel)
        #expect(g.step(at: time+0.1, phase: .active, input: true, deviceRunning: true, safe: true) == .cancel)
    }
}

@Test func relayWrapAndPartialCallbacks() throws {
    let stream = try #require(vcStreamNew())
    defer { vcStreamFree(stream) }
    var recovered = [Float]()
    var expected = [Float]()
    var phase = 0
    for i in 0..<550 {
        let data = (0..<511).map { Float(($0+i)%50+1)/64 }
        expected += data
        #expect(vcAppend(stream, data, 511))
        if i < 55 { continue }
        var out = [Float](repeating: 0, count: 1511)
        vcRender(stream, &out, 1511)
        for x in out {
            phase += 1
            if phase==3 { recovered.append(x); phase=0 }
        }
    }
    let remain = 3*(expected.count-recovered.count)-phase
    var out = [Float](repeating: 0, count: remain+500)
    vcRender(stream, &out, UInt32(out.count))
    for x in out.prefix(remain) {
        phase += 1
        if phase==3 { recovered.append(x); phase=0 }
    }
    #expect(recovered == expected)
    #expect(out.suffix(500).allSatisfy { $0 == 0 })
    #expect(vcPending(stream) == 0)
}

@Test(arguments: [64, 160, 320]) func relayShortensLongSilenceWithoutCuttingFollowingSpeech(block: Int) throws {
    let s = try #require(vcStreamNew())
    defer { vcStreamFree(s) }
    let data = [Float](repeating: 0.5, count: 3000) + [Float](repeating: 0, count: 64000) + [Float](repeating: -0.5, count: 4000)
    #expect(vcAppend(s,data,UInt32(data.count)))
    var result = [Float]()
    for _ in 0..<(24000/block) {
        var x = [Float](repeating: 0, count: block*3)
        vcRender(s,&x,UInt32(block*3))
        result += stride(from: 2, to: block*3, by: 3).map { x[$0] }
    }
    #expect(result.prefix(3000).allSatisfy { $0 == 0.5 })
    // 650 ms minimum pause + at most seven bounded scans for 53,600 quiet samples.
    let onset = try #require(result.firstIndex(of: -0.5))
    #expect((13400...13400+7*block).contains(onset))
    #expect(result.filter { $0 == -0.5 }.count == 4000)
}

@Test func relayBoundsAndCorruptInput() throws {
    let s = try #require(vcStreamNew())
    defer { vcStreamFree(s) }
    #expect(!vcAppend(s,[Float.nan],1))
    #expect(vcPending(s)==0)
    #expect(vcAppend(s,[Float](repeating: 0.2,count: 224000),224000))
    #expect(!vcAppend(s,[0.5],1))
    #expect(vcPending(s)==224000)
}

@Test(arguments: [RelayTiming.responsive, .compatible])
func relayRequiresConsecutiveConfirmation(_ timing: RelayTiming) {
    var g = RelayGate(at: 0, timing: timing)
    func sample(_ at: Double, _ input: Bool = true) -> RelayGate.Decision {
        g.step(at: at, phase: .active, input: input, deviceRunning: true, safe: true)
    }
    #expect(sample(0.1) == .wait)
    #expect(g.nextCheck == timing.resampleAfter)
    #expect(sample(0.11, false) == .wait)
    #expect(g.nextCheck == nil)
    #expect(sample(0.12) == .wait)
    #expect(sample(0.14) == .wait)
    #expect(sample(0.121 + timing.confirmation) == .start)
    #expect(g.nextCheck == nil)
    #expect(sample(0.15 + timing.confirmation) == .live)
}

@Test func sampleBoundaryIsIndependentOfRenderBlockSize() throws {
    let s = try #require(vcStreamNew())
    defer { vcStreamFree(s) }
    let data = (0..<1000).map { Float($0%113-51)/73 }
    #expect(vcAppend(s,data,UInt32(data.count)))
    var actual = [Float]()
    for n in [1, 2, 127, 512, 63, 1000, 1295] {
        var out = [Float](repeating: 0, count: n)
        vcRender(s,&out,UInt32(n))
        actual += out
    }
    var previous: Float = 0
    var expected = [Float]()
    for sample in data {
        expected += [(2*previous+sample)/3, (previous+2*sample)/3, sample]
        previous = sample
    }
    #expect(zip(actual,expected).allSatisfy { abs($0-$1)<0.000001 })
    #expect(vcPending(s)==0)
}
