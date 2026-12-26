public enum WakeMode: String, Sendable {
    case off = "关闭", detect = "仅识别", voice = "唤醒 Voice"

    public func allows(_ phase: CallGate.Phase, mode: PostingMode, input: Bool, output: Bool) -> Bool {
        guard phase == .ready, input else { return false }
        switch self {
        case .off: return false
        case .detect: return true
        case .voice: return mode == .targeted && output
        }
    }
}

/// Ignore callbacks queued before a stop, device change or manual trigger.
public struct WakeGate {
    public private(set) var session: UInt64?
    private var generation: UInt64 = 0
    private var resumeAt = 0.0
    public init() {}

    public mutating func begin(at time: Double) -> UInt64? {
        guard session == nil, time >= resumeAt else { return nil }
        generation &+= 1
        session = generation
        return generation
    }

    public mutating func stop() { session = nil }

    public mutating func consume(_ id: UInt64, at time: Double) -> Bool {
        guard session == id else { return false }
        stop()
        resumeAt = time + 2
        return true
    }
}
