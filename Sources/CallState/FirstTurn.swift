/// 16 kHz mono, confined to the input queue. Only the selected phrase and
/// question leave the bounded ring once, for practice or Voice.
public struct FirstTurn: Sendable {
    public enum Stage: Sendable { case standby, waiting, stopped }
    public private(set) var stage: Stage = .standby
    public private(set) var count = 0
    public private(set) var ended = false
    private static let history = 38_400
    private static let limit = 16_000 * 14
    private var pcm = [Float](repeating: 0, count: history)
    private var head = 0
    private var quiet = 0
    private var peak: Float = 0
    private var frame = 0
    public init() {}

    public mutating func append(_ data: UnsafeBufferPointer<Float>) {
        guard stage != .stopped, !data.isEmpty else { return }
        if stage == .standby {
            // Two contiguous copies at most, including a wrap. An oversized
            // callback replaces the entire history with its newest suffix.
            let capacity = Self.history
            let n = min(data.count, capacity)
            let write = (head + count) % capacity
            let split = min(n, capacity - write)
            let input = data.baseAddress! + (data.count - n)
            pcm.withUnsafeMutableBufferPointer { buffer in
                let base = buffer.baseAddress!
                (base + write).update(from: input, count: split)
                if split < n { base.update(from: input + split, count: n - split) }
            }
            let total = count + n
            if total > capacity { head = (write + n) % capacity }
            count = min(capacity, total)
            return
        }
        // Only local transcription keeps appending here after a hit.
        guard data.count <= Self.limit - count else { stop(); return }
        if pcm.count == Self.history {
            var expanded = [Float](repeating: 0, count: Self.limit)
            let split = min(count, pcm.count - head)
            expanded.replaceSubrange(0..<split, with: pcm[head..<(head+split)])
            expanded.replaceSubrange(split..<count, with: pcm.prefix(count-split))
            pcm = expanded
            head = 0
        }
        for value in data {
            pcm[count] = value
            count += 1
            peak = max(peak, abs(value))
            frame += 1
            if frame == 160 {
                quiet = peak < 0.002 ? min(quiet + 160, pcm.count) : 0
                peak = 0
                frame = 0
                if quiet >= 12800 { ended = true }
            }
        }
    }

    private mutating func discard(_ length: Int) {
        head = (head + length) % pcm.count
        count -= length
    }

    // The decoder reports the first token, not the end of the wake word.
    public func protectedLength(_ length: Int) -> Int {
        SpeechBoundary.protectedLength(length, count: count) { pcm[(head + $0) % pcm.count] }
    }

    public mutating func trigger(lookback: Int) -> Bool {
        guard stage == .standby, lookback > 0, lookback <= count else { return false }
        discard(count - lookback)
        stage = .waiting
        return true
    }

    public mutating func take() -> [Float]? {
        guard stage == .waiting else { return nil }
        defer { stop() }
        let split = min(count, pcm.count - head)
        var audio = Array(pcm[head..<(head+split)])
        audio.append(contentsOf: pcm.prefix(count - split))
        return audio
    }

    public mutating func stop() {
        stage = .stopped
        pcm.removeAll()
        count = 0
    }
}

extension WakeMode {
    /// Practice can operate without a ChatGPT audio process. Never used for key delivery.
    public func permitsLocalTurn(continuous: Bool, phase: CallGate.Phase, panel: Bool?,
                                 input: Bool?, others: Bool?, hasInput: Bool) -> Bool {
        guard self == .detect, continuous, hasInput, others == false, input != true else { return false }
        return phase == .offline || (panel == false && (phase == .ready || phase == .unknown))
    }
}
