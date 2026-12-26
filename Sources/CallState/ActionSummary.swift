/// Show standard operation names only. Unknown app-defined strings may contain user data.
public enum ActionSummary {
    public static func describe(_ names: [String]?) -> String {
        guard let names else { return "操作列表无法解析" }
        guard !names.isEmpty else { return "未列出操作" }
        let standard = ["AXPress", "AXConfirm", "AXPick", "AXShowMenu", "AXShowAlternateUI",
                        "AXShowDefaultUI", "AXRaise", "AXIncrement", "AXDecrement",
                        "AXCancel", "AXScrollToVisible"]
        let known = standard.filter { names.contains($0) }
        var result = known.map { $0 == "AXPress" ? "AXPress ✓" : $0 }
        let other = names.filter { !standard.contains($0) }.count
        if other > 0 { result.append("其他操作 × \(other)") }
        return result.joined(separator: "、")
    }
}
