import CallState
import Accelerate

/// Confined to one capture queue. Buffers are bounded and never leave this process.
final class StreamingDetector {
    private let model: KeywordSpotter
    private var gate = AcousticGate()
    private var frame = [Float](repeating: 0, count: 160)
    private var streamSamples = 0
    private(set) var lookback: Int?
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
            if filled == 0 && pcm.count-index >= 160 {
                let block = UnsafeBufferPointer(start: pcm.baseAddress! + index, count: 160)
                index += 160
                if process(block) { return matched(remainder: pcm.count - index) }
                continue
            }
            let count = min(pcm.count - index, 160 - filled)
            frame.withUnsafeMutableBufferPointer { buffer in
                (buffer.baseAddress! + filled).update(from: pcm.baseAddress! + index, count: count)
            }
            index += count
            filled += count
            if filled == 160 {
                filled = 0
                if frame.withUnsafeBufferPointer(process) { return matched(remainder: pcm.count - index) }
            }
        }
        return false
    }

    private func matched(remainder: Int) -> Bool {
        if let onset = model.onset, onset <= streamSamples {
            lookback = streamSamples - onset + remainder
        }
        return true
    }

    private func process(_ frame: UnsafeBufferPointer<Float>) -> Bool {
        var rms: Float = 0
        vDSP_rmsqv(frame.baseAddress!, 1, &rms, 160)
        let step = gate.step(rms: rms)
        switch step {
        case .keep:
            pre.withUnsafeMutableBufferPointer {
                ($0.baseAddress! + cursor).update(from: frame.baseAddress!, count: 160)
            }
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
            streamSamples = prefix.count
            if !prefix.isEmpty, model.accept(prefix, rate: 16000) { return true }
        case .close:
            prefix.removeAll(keepingCapacity: false)
            speculative = false
            _ = model.restart()
            return false
        default: break
        }
        streamSamples += 160
        if model.accept(frame, rate: 16000) { return true }
        guard speculative else { return false }
        if prefix.count >= 38240 {
            speculative = false
            prefix.removeAll(keepingCapacity: false)
            return false
        }
        prefix.append(contentsOf: frame)
        guard step == .checkEnd || step == .preview else { return false }
        // Let the same decoder evaluate an isolated phrase immediately. A pause
        // inside a word must not erase the real stream if this attempt misses.
        speculative = step == .preview
        if model.accept(Self.tail, rate: 16000) { return true }
        defer { if !speculative { prefix.removeAll(keepingCapacity: false) } }
        guard model.restart() else { return false }
        return model.accept(prefix, rate: 16000)
    }
}
