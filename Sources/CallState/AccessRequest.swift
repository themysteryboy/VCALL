/// A request is asynchronous. Only a fresh, scoped check can confirm access.
public struct AccessRequest: Equatable, Sendable {
    public enum Stage: Sendable { case idle, waiting, help }
    public private(set) var stage = Stage.idle
    private var started: Double?
    public init() {}
    public mutating func begin(at time: Double, mode: PostingMode, eligible: Bool) -> Bool {
        guard eligible, mode == .needsTarget, stage != .waiting else { return false }
        started = time
        stage = .waiting
        return true
    }
    public mutating func observe(_ mode: PostingMode, at time: Double) {
        guard mode == .needsTarget else { self = Self(); return }
        if let started, time - started >= 2 { stage = .help }
    }
}
