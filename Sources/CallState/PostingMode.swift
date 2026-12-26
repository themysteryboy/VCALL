/// A target-specific test never falls back to a global key event.
public enum PostingMode: Equatable, Sendable {
    case needsTarget, broadAccess, targeted, needsGlobal, global

    public static func choose(scoped: Bool, target: Bool, allApps: Bool, post: Bool) -> Self {
        if scoped {
            if allApps { return .broadAccess }
            return target ? .targeted : .needsTarget
        }
        return post ? .global : .needsGlobal
    }

    public var canSendHotkey: Bool { self == .global }
}

public enum VoiceRoute: Sendable {
    case application, finderTest, wake

    public var mode: PostingMode {
        .targeted
    }

    public func permits(mode: PostingMode, foreground: Bool, finderActive: Bool = false) -> Bool {
        guard mode == self.mode else { return false }
        switch self {
        case .application: return foreground
        case .finderTest: return !foreground && finderActive
        case .wake: return true
        }
    }
}
