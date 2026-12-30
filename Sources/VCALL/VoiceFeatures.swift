import Accelerate
import Foundation

// Scratch space exists only during a missed endpoint or an opted-in hit.
// 512 samples, 16 kHz mono. A sine window squared overlaps to unity.
private final class Spectrum {
    static let window = (0..<512).map { sinf((Float($0) + 0.5) * .pi / 512) }
    private let setup: FFTSetup
    var re = [Float](repeating: 0, count: 512)
    var im = [Float](repeating: 0, count: 512)
    init?() {
        guard let fft = vDSP_create_fftsetup(9, FFTRadix(kFFTRadix2)) else { return nil }
        setup = fft
    }
    deinit { vDSP_destroy_fftsetup(setup) }
    func transform(_ direction: FFTDirection) {
        re.withUnsafeMutableBufferPointer { r in
            im.withUnsafeMutableBufferPointer { i in
                var pair = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                vDSP_fft_zip(setup, &pair, 1, 9, direction)
            }
        }
    }
    func read(_ pcm: [Float], _ start: Int) {
        for i in 0..<512 {
            re[i] = pcm.indices.contains(start+i) ? pcm[start+i] * Self.window[i] : 0
            im[i] = 0
        }
        transform(FFTDirection(FFT_FORWARD))
    }
    func power(_ i: Int) -> Float { re[i]*re[i] + im[i]*im[i] }
}

enum NoiseReview {
    // Estimate stationary noise before onset. Never filter the live or forwarded samples.
    static func clean(_ pcm: [Float], lead: Int) -> [Float]? {
        guard lead >= 4096, (lead...38400).contains(pcm.count) else { return nil }
        var low = Float.infinity, high: Float = 0
        for offset in stride(from: 0, to: 4096, by: 512) {
            var level: Float = 0
            pcm.withUnsafeBufferPointer { vDSP_rmsqv($0.baseAddress! + offset, 1, &level, 512) }
            guard level.isFinite else { return nil }
            low = min(low, level)
            high = max(high, level)
        }
        guard low > 0.001, high < low * 1.5, high < 0.02, let fft = Spectrum() else { return nil }
        var noise = [Float](repeating: 0, count: 257)
        for offset in stride(from: 0, to: 4096, by: 512) {
            fft.read(pcm, offset)
            for k in 0...256 { noise[k] += fft.power(k) / 8 }
        }
        var output = [Float](repeating: 0, count: pcm.count)
        for offset in stride(from: -256, to: pcm.count, by: 256) {
            fft.read(pcm, offset)
            for k in 0...256 {
                let gain = sqrtf(max(0.016, 1 - 1.6 * noise[k] / max(1e-12,fft.power(k))))
                fft.re[k] *= gain
                fft.im[k] *= gain
                if k > 0 && k < 256 {
                    fft.re[512-k] = fft.re[k]
                    fft.im[512-k] = -fft.im[k]
                }
            }
            fft.transform(FFTDirection(FFT_INVERSE))
            for i in max(0,-offset)..<min(512,pcm.count-offset) {
                output[offset+i] += fft.re[i] * Spectrum.window[i] / 512
            }
        }
        return output
    }
}

// Text-dependent acoustic similarity, not authentication. No Codable or disk storage.
struct VoicePrint: Sendable {
    private let frames: [[Float]]
    private static let edges = Array(3...32) + Array(stride(from: 34, through: 64, by: 2))
        + Array(stride(from: 68, through: 128, by: 4)) + Array(stride(from: 136, through: 208, by: 8))

    init?(_ pcm: [Float]) {
        guard (3200...16000).contains(pcm.count), pcm.allSatisfy({ $0.isFinite && abs($0) <= 1.5 }),
              let fft = Spectrum() else { return nil }
        var levels = [Float]()
        for i in stride(from: 0, through: pcm.count-512, by: 256) {
            var rms: Float = 0
            pcm.withUnsafeBufferPointer { vDSP_rmsqv($0.baseAddress! + i, 1, &rms, 512) }
            levels.append(rms)
        }
        guard let peak = levels.max(), peak > 0.001, levels.min()! < peak * 0.8 else { return nil }
        let edges = Self.edges
        var spectra = [[Float]]()
        for (index, level) in levels.enumerated() where level >= peak * 0.28 {
            fft.read(pcm, index*256)
            var energy: Float = 0
            for k in 3..<208 { energy += fft.power(k) }
            guard energy > 1e-6 else { continue }
            var sum = [Float](repeating: 0, count: edges.count-1)
            for j in sum.indices {
                var power: Float = 0
                for k in edges[j]..<edges[j+1] { power += fft.power(k) }
                sum[j] = logf(0.0001 + power/energy)
            }
            let mean = sum.reduce(0,+) / Float(sum.count)
            spectra.append(sum.map { $0 - mean })
        }
        guard spectra.count >= 6 else { return nil }
        frames = spectra
    }

    // Align similar voiced frames across speaking rates. Discard the worst
    // quarter in each direction to tolerate a trailing question or a pause.
    private func nearest(_ other: Self) -> Float {
        var costs = [Float]()
        for a in frames {
            var best = Float.infinity
            for b in other.frames {
                var total: Float = 0
                vDSP_distancesq(a, 1, b, 1, &total, vDSP_Length(a.count))
                best = min(best, total)
            }
            costs.append(sqrtf(best / Float(a.count)))
        }
        let keep = costs.count - costs.count/4
        return costs.sorted().prefix(keep).reduce(0,+) / Float(keep)
    }
    func distance(_ other: Self) -> Float {
        (nearest(other) + other.nearest(self)) / 2
    }
}

struct SpeakerFilter: Sendable {
    private(set) var samples = [VoicePrint]()
    var ready: Bool { samples.count == 3 }
    mutating func enroll(_ value: VoicePrint) -> Bool {
        guard !ready, samples.allSatisfy({ value.distance($0) <= 1.15 }) else { return false }
        samples.append(value)
        return true
    }
    func accepts(_ value: VoicePrint) -> Bool {
        ready && samples.filter { value.distance($0) <= 0.84 }.count >= 2
    }
}

// A narrow condition for a two-pole 150 Hz high-pass. Only enter on a
// steady, low-frequency pre-roll. Reset at each new acoustic opening.
struct RumbleFilter {
    private var a: Float = 0
    private var b: Float = 0
    init?(_ lead: [Float]) {
        guard lead.count >= 4096 else { return nil }
        for offset in stride(from: 0, to: 4096, by: 512) {
            var energy: Float = 0, diff: Float = 0
            for i in offset+1..<offset+512 {
                energy += lead[i]*lead[i]
                let d = lead[i]-lead[i-1]
                diff += d*d
            }
            guard energy > 0.00012, diff < energy * 0.10 else { return nil }
        }
    }
    mutating func apply(_ value: Float) -> Float {
        let y = 0.95920315 * value + a
        a = -1.9184063 * value + 1.9167412 * y + b
        b = 0.95920315 * value - 0.9200714 * y
        return y
    }
}
