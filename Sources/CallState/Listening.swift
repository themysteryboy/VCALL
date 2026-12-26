import Foundation

public enum Sensitivity: String, CaseIterable, Sendable {
    case strict, balanced, sensitive
    public var threshold: Float {
        switch self { case .strict: 0.4; case .balanced: 0.25; case .sensitive: 0.15 }
    }
}

public struct WakePhrase: Hashable, Sendable {
    public let rawValue: String
    public let tokens: String
    public static let chat = Self(rawValue: "Hey Chat", tokens: "▁HE Y ▁CHA T")

    // Unigram Viterbi search over the shipped English vocabulary.
    public static func custom(_ text: String, scores: [String: Double]) -> Self? {
        guard text.utf8.count <= 40, text.utf8.allSatisfy({
            $0 == 32 || (65...90).contains($0) || (97...122).contains($0)
        }) else { return nil }
        let words = text.uppercased().split(separator: " ")
        guard (2...4).contains(words.count), words.joined().count >= 6 else { return nil }
        var result = [String]()
        for word in words {
            let chars = Array("▁" + word)
            var paths: [Int: (Double, [String])] = [0: (0, [])]
            for end in 1...chars.count {
                for start in 0..<end {
                    let piece = String(chars[start..<end])
                    guard let score = scores[piece], let best = paths[start] else { continue }
                    let next = best.0 + score
                    if next > (paths[end]?.0 ?? -.infinity) {
                        paths[end] = (next, best.1 + [piece])
                    }
                }
            }
            guard let path = paths[chars.count] else { return nil }
            result += path.1
        }
        let name = words.map { $0.capitalized }.joined(separator: " ")
        if name == chat.rawValue { return .chat }
        return Self(rawValue: name, tokens: result.joined(separator: " "))
    }
}

public struct RestState {
    public enum Reason { case machine, display, session }
    private var reasons: Set<Reason> = []
    public private(set) var until: Date?
    public init() {}
    public var asleep: Bool { !reasons.isEmpty }
    public var blocked: Bool { asleep || until != nil }
    public mutating func set(_ reason: Reason, active: Bool) {
        if active { reasons.insert(reason) } else { reasons.remove(reason) }
    }
    public mutating func pause(until date: Date?) { until = date }
    public mutating func tick(_ date: Date) {
        if let until, until <= date { self.until = nil }
    }
}
