import CallState
import Accelerate

/// Confined to one capture queue. Buffers are bounded and never leave this process.
final class StreamingDetector {
    private let model: KeywordSpotter
    private var gate = AcousticGate()
    private var frame = [Float](repeating: 0, count: 160)
    private var filled = 0
    private var pre = [Float](repeating: 0, count: 6240)
    private var cursor = 0
    private var stored = 0
    private var prefix: [Float] = []
    private var speculative = false
    private let quick: Bool
    private static let tail = [Float](repeating: 0, count: 12_800)

    init(_ model: KeywordSpotter, quick: Bool) {
        self.model = model
        self.quick = quick
    }

    func accept(_ pcm: UnsafeBufferPointer<Float>, rate: Int32) -> Bool {
        guard rate == 16000 else { return model.accept(pcm, rate: rate) }
        var index = 0
        while index < pcm.count {
            let count = min(pcm.count - index, 160 - filled)
            frame.withUnsafeMutableBufferPointer { buffer in
                (buffer.baseAddress! + filled).update(from: pcm.baseAddress! + index, count: count)
            }
            index += count
            filled += count
            if filled == 160 {
                filled = 0
                if process() { return true }
            }
        }
        return false
    }

    private func process() -> Bool {
        var rms: Float = 0
        vDSP_rmsqv(frame, 1, &rms, 160)
        let step = gate.step(rms: rms)
        switch step {
        case .keep:
            pre.replaceSubrange(cursor..<(cursor + 160), with: frame)
            cursor = (cursor + 160) % pre.count
            stored = min(pre.count, stored + 160)
            return false
        case .open:
            speculative = quick
            prefix.removeAll(keepingCapacity: true)
            if stored == pre.count { prefix.append(contentsOf: pre[cursor...]) }
            prefix.append(contentsOf: pre[..<cursor])
            stored = 0
            cursor = 0
            if !prefix.isEmpty, model.accept(prefix, rate: 16000) { return true }
        case .close:
            prefix.removeAll(keepingCapacity: false)
            speculative = false
            _ = model.restart()
            return false
        default: break
        }
        if model.accept(frame, rate: 16000) { return true }
        guard speculative else { return false }
        if prefix.count >= 38240 {
            speculative = false
            prefix.removeAll(keepingCapacity: false)
            return false
        }
        prefix.append(contentsOf: frame)
        guard step == .checkEnd else { return false }
        // Let the same decoder evaluate an isolated phrase immediately. A pause
        // inside a word must not erase the real stream if this attempt misses.
        speculative = false
        if model.accept(Self.tail, rate: 16000) { return true }
        defer { prefix.removeAll(keepingCapacity: false) }
        guard model.restart() else { return false }
        return model.accept(prefix, rate: 16000)
    }
}
