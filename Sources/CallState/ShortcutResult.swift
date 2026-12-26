/// Only the current explicit test. No recording, persistence or automatic retry.
public enum ShortcutResult: Equatable, Sendable {
    case cancelled(String), attempted, partial, detected, idleAfterDetection, timeout, targetChanged

    public mutating func observe(_ phase: CallGate.Phase) {
        switch self {
        case .attempted, .partial:
            switch phase {
            case .possible: self = .partial
            case .active: self = .detected
            case .unconfirmed: self = .timeout
            case .offline: self = .targetChanged
            default: break
            }
        case .detected:
            if phase == .ready { self = .idleAfterDetection }
            if phase == .offline { self = .targetChanged }
        default: break
        }
    }
}
