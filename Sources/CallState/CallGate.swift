/// A visible panel is a hint, not an official session identifier.
/// Use monotonic time. The only path to a shortcut is begin(at:).
public struct CallGate: Sendable {
    public enum Phase: Equatable, Sendable {
        case offline, unknown, settling, ready, starting, possible, active, unconfirmed

        /// A read-only AX query does not require an audio session. Never use for activation.
        public func permitsInspection(panel: Bool?, input: Bool?) -> Bool {
            (self == .ready || self == .unknown) && panel != true && input != true
        }
    }

    public private(set) var phase: Phase = .unknown
    private var quietSince: Double?
    private var sentAt: Double?
    private var lastSample: Double?
    public init() {}

    // Preserve an outstanding launch across sleep, even if the monotonic clock stops.
    public mutating func invalidate() {
        quietSince = nil
        lastSample = nil
        phase = .unknown
    }

    public mutating func observe(running: Bool, panel: Bool?, input: Bool?, at now: Double) {
        if let lastSample, now - lastSample > 2 { quietSince = nil }
        lastSample = now
        guard running, let panel, let input else {
            quietSince = nil
            phase = running ? .unknown : .offline
            return
        }
        if panel || input {
            quietSince = nil
            if panel && input { sentAt = nil }
            phase = panel && input ? .active : .possible
            return
        }
        if quietSince == nil { quietSince = now }
        let stable = now - (quietSince ?? now) >= 2
        if let sentAt {
            phase = now - sentAt >= 10 && stable ? .unconfirmed : .starting
        } else {
            phase = stable ? .ready : .settling
        }
    }

    public mutating func begin(at now: Double) -> Bool {
        guard phase == .ready, let lastSample, now - lastSample < 1 else { return false }
        phase = .starting
        quietSince = nil
        sentAt = now
        return true
    }

    public mutating func confirmIdle() {
        guard phase == .unconfirmed else { return }
        sentAt = nil
        quietSince = nil
        phase = .settling
    }

    public static func hasPanel(_ levels: [Int]) -> Bool { levels.contains(3) }
}
