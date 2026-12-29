/// Other apps are identified only by exclusion. Never retain process identifiers.
public struct MicGuard: Equatable, Sendable {
    public enum State: Sendable { case clear, busy, unknown, settling }
    public private(set) var state: State = .clear
    private var clearSince: Double?
    public var blocked: Bool { state != .clear }

    public init() {}

    public mutating func observe(_ activity: Bool?, at time: Double) {
        guard activity == false else {
            state = activity == true ? .busy : .unknown
            clearSince = nil
            return
        }
        guard blocked else { return }
        if clearSince == nil { clearSince = time }
        if let start = clearSince, time - start >= 2 {
            self = Self()
        } else {
            state = .settling
        }
    }

    public struct Scan {
        public private(set) var activity: Bool? = false
        public init() {}
        public mutating func add(isSelf: Bool, isChatGPT: Bool, runningInput: @autoclosure () -> UInt32?) {
            guard !isSelf, !isChatGPT, activity != true else { return }
            if let runningInput = runningInput() {
                if runningInput != 0 { activity = true }
            } else {
                activity = nil
            }
        }
    }
}
