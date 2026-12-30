import Foundation

/// Local, coarse timing and level only. This is not speaker authentication.
public struct PracticeSample: Sendable, Equatable {
    public let tokenMS: Int
    public let level: Float
    public init?(span: Float, level: Float) {
        guard (0.08...1.8).contains(span), (0.001...1).contains(level) else { return nil }
        tokenMS = Int((span * 1000).rounded())
        self.level = level
    }
}

public struct PersonalTuning: Codable, Sendable, Equatable {
    public let tokenMS: Int
    public let level: Float
    public init?(_ samples: [PracticeSample]) {
        guard samples.count == 3 else { return nil }
        tokenMS = samples.map(\.tokenMS).sorted()[1]
        level = samples.map(\.level).sorted()[1]
    }
    public var valid: Bool { (80...1800).contains(tokenMS) && (0.001...1).contains(level) }
    public var reviewFrame: Int { min(178, max(110, tokenMS / 10 + 88)) }
    public var onsetFloor: Float { min(0.0004, max(0.00015, level * 0.006)) }
}

public enum StandbyPolicy {
    public static func interval(quiet: Bool, guarded: Bool, listening: Bool, visible: Bool) -> Double {
        if visible || !listening { return 0.75 }
        return quiet && !guarded ? 1.5 : 1.15
    }
    public static func mayRestore(optedIn: Bool, targeted: Bool, minimized: [Bool?]) -> Bool {
        optedIn && targeted && minimized.count == 1 && minimized[0] == true
    }
}

/// Extend the estimated wake onset only when speech reaches the boundary.
/// This never inserts samples or moves the end of the live buffer.
public enum SpeechBoundary {
    public static func protectedLength(_ length: Int, count: Int, sample: (Int) -> Float) -> Int {
        guard length > 0, length < count else { return length }
        let start = count - length
        var cursor = start
        let earliest = max(0, start - 960)
        while cursor > earliest {
            let next = max(earliest, cursor - 160)
            guard (next..<cursor).contains(where: { abs(sample($0)) >= 0.012 }) else { break }
            cursor = next
        }
        return count - cursor
    }
}
