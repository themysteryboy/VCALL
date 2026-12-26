public struct StandbyInput: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable { case builtIn, continuity, bluetooth, other }
    public let id: String
    public let name: String
    public let kind: Kind
    public init(id: String, name: String, kind: Kind) {
        self.id = id
        self.name = name
        self.kind = kind
    }

    // Never substitute the system default. It may be a Bluetooth headset.
    public static func choose(_ preferred: String, from inputs: [Self]) -> Self? {
        if !preferred.isEmpty, let selected = inputs.first(where: { $0.id == preferred }) {
            return selected
        }
        return inputs.first { $0.kind == .builtIn }
    }
}

extension StandbyInput {
    public static func plan(_ preferred: String, includeMac: Bool, available: [Self]) -> [Self] {
        guard let selected = choose(preferred, from: available) else { return [] }
        guard includeMac, selected.kind == .continuity,
              let mac = available.first(where: { $0.kind == .builtIn }) else { return [selected] }
        return [mac, selected]
    }
}
