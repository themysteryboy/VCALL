public enum RelayTiming: Sendable {
    case responsive, compatible
    public var padding: Int { self == .responsive ? 384 : 3200 }
    public var confirmation: Double { self == .responsive ? 0.025 : 0.45 }
    public var resampleAfter: Double { self == .responsive ? 0.026 : 0.15 }
}

/// One launch, one contiguous stream. A terminal decision can never reopen it.
public struct RelayGate: Sendable {
    public enum Decision: Equatable, Sendable { case wait, start, live, end, cancel }
    private let launch: Double
    private var stable: Double?
    private var last: Double
    public private(set) var streaming = false
    private var closed = false
    public let timing: RelayTiming
    public var nextCheck: Double? {
        guard !closed, !streaming, stable != nil else { return nil }
        return timing.resampleAfter
    }
    public init(at time: Double, timing: RelayTiming = .responsive) {
        launch = time
        last = time
        self.timing = timing
    }

    public mutating func step(at time: Double, phase: CallGate.Phase, input: Bool?,
                              deviceRunning: Bool, safe: Bool) -> Decision {
        guard !closed else { return .cancel }
        let gap = time - last
        last = time
        guard safe, gap >= 0, gap < (streaming ? 0.8 : 3) else {
            closed = true
            return .cancel
        }
        if streaming {
            // Hiding the window can leave Voice active. Never reconnect on a gap.
            guard deviceRunning, input == true, phase == .active || phase == .possible else {
                closed = true
                return !deviceRunning && input != true ? .end : .cancel
            }
            return .live
        }
        guard time - launch < 10, [.starting,.possible,.active].contains(phase) else {
            closed = true
            return .cancel
        }
        guard phase == .active, input == true, deviceRunning else {
            stable = nil
            return .wait
        }
        if stable == nil || gap > 0.6 { stable = time }
        guard time - (stable ?? time) >= timing.confirmation else { return .wait }
        streaming = true
        return .start
    }
}
