@preconcurrency import ApplicationServices
import CallState
import Foundation

@MainActor struct PostingAccess: Equatable {
    let chatGPT: Bool?
    let allApps: Bool?
    let post: Bool

    var mode: PostingMode {
        .choose(scoped: chatGPT != nil, target: chatGPT == true, allApps: allApps == true, post: post)
    }

    var summary: String {
        func flag(_ value: Bool?) -> String { value.map { $0 ? "yes" : "no" } ?? "n/a" }
        return "ChatGPT=\(flag(chatGPT)) allApps=\(flag(allApps)) PostEvent=\(flag(post))"
    }

    #if !PRACTICE_ONLY
    @available(macOS 27.3, *)
    private static func trusted(_ id: CFString, prompt: Bool = false) -> Bool {
        let options = [
            kAXTrustedCheckOptionTargetBundleIdentifier as String: id as Any,
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt as Any
        ] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    #endif

    static func read() -> Self {
        let post = CGPreflightPostEventAccess()
        #if !PRACTICE_ONLY
        if #available(macOS 27.3, *) {
            let target = trusted(Target.bundleID as CFString)
            let allApps = trusted(kAXTrustedCheckTargetAllApplications)
            return Self(chatGPT: target, allApps: allApps, post: post)
        }
        #endif
        return Self(chatGPT: nil, allApps: nil, post: post)
    }

    static func request() {
        #if !PRACTICE_ONLY
        if #available(macOS 27.3, *) {
            _ = trusted(Target.bundleID as CFString, prompt: true)
        }
        #endif
    }
}
