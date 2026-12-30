/// One bounded, detector-only retry after a missed endpoint. Never transform
/// the original PCM sent to the voice queue. Preserve the pre-gap time base.
public struct PhraseRecovery: Sendable {
    public let pcm: [Float]
    private let gap: Range<Int>?
    public func originalOffset(_ index: Int) -> Int? {
        guard pcm.indices.contains(index) else { return nil }
        guard let gap, index >= gap.lowerBound else { return index }
        return index + gap.count
    }
    public static func samples(_ pcm: [Float]) -> Self? {
        guard (4800...38400).contains(pcm.count) else { return nil }
        guard pcm.allSatisfy({ $0.isFinite }) else { return nil }
        let peak = pcm.reduce(Float.zero) { max($0, abs($1)) }
        guard peak.isFinite, peak > 0.005 else { return nil }
        let gain: Float = peak < 0.12 ? min(32, 0.6 / peak) : 1
        var result = pcm
        // Estimate background only from the pre-roll. Require sustained noise
        // before suppressing small amplitudes.
        let lead = pcm.prefix(1600)
        let noise = lead.reduce(Float.zero) { $0 + abs($1) } / Float(lead.count)
        let cut: Float = (0.0002...0.008).contains(noise) ? noise * 2.1 : 0
        // Suppress low-frequency rumble only in a detector retry when the
        // pre-roll contains steady low-frequency energy.
        let variation = zip(lead, lead.dropFirst()).reduce(Float.zero) { $0 + abs($1.0 - $1.1) }
        let rumble = cut > 0 && variation > 0 && variation < noise * Float(lead.count) * 0.5
        var low: Float = 0
        var gap = 0
        var split: Range<Int>?
        var voiced = 0
        for i in pcm.indices {
            let value = pcm[i] - low
            if rumble { low += 0.065 * value }
            let x = abs(value)
            if x <= 0.00004 {
                gap += 1
            } else {
                // A short digital dropout within a phrase can break decoding.
                // Only remove a single bounded gap, never join distant sounds.
                if (1600...4000).contains(gap), voiced > 800, i + 2000 < pcm.count, split == nil {
                    split = (i-gap)..<i
                }
                gap = 0
                if x > 0.002 { voiced += 1 }
            }
            result[i] = (value < 0 ? -1 : 1) * max(0, x-cut) * gain
        }
        if let split { result.removeSubrange(split) }
        return gain != 1 || cut != 0 || split != nil ? Self(pcm: result, gap: split) : nil
    }
}
