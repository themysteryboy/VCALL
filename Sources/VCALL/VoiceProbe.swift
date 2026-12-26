import ApplicationServices
import CallState
import Foundation

// Confined to one worker task and one ChatGPT PID. No system-wide AX element.
final class VoiceProbe {
    private let pid: pid_t
    private let app: AXUIElement
    private var controls = 0
    private var errors = Set<Int32>()
    private var hits = Set<String>()
    private let deadline = ProcessInfo.processInfo.systemUptime + 5
    private var limited = false
    private let roles = ["AXButton", "AXMenuItem", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton"]

    init(pid: pid_t) {
        self.pid = pid
        app = AXUIElementCreateApplication(pid)
    }

    private func owned(_ e: AXUIElement) -> Bool {
        var owner: pid_t = 0
        return AXUIElementGetPid(e, &owner) == .success && owner == pid
    }

    private func attribute(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(e, key as CFString, &value)
        if status != .success && status != .attributeUnsupported && status != .noValue {
            errors.insert(status.rawValue)
        }
        return value
    }

    private func element(_ e: AXUIElement, _ key: String) -> AXUIElement? {
        guard let value = attribute(e, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func operations(_ element: AXUIElement) -> String {
        var actions: CFArray?
        let status = AXUIElementCopyActionNames(element, &actions)
        guard status == .success else { return "操作查询错误（\(status.rawValue)）" }
        return ActionSummary.describe(actions as? [String])
    }

    // A parent action belongs to the container. Never attribute it to the button.
    private func surroundings(of button: AXUIElement) -> [String] {
        var current = button
        var seen: Set<AXUIElement> = [button]
        var rows = [String]()
        let boundaries = ["AXApplication", "AXWindow", "AXWebArea", "AXMenuBar", "AXMenu"]
        for depth in 1...3 {
            guard let parent = element(current, "AXParent"), owned(parent),
                  seen.insert(parent).inserted,
                  let role = attribute(parent, "AXRole") as? String,
                  !boundaries.contains(role) else { break }
            let kind = (roles + ["AXGroup", "AXToolbar", "AXSplitGroup", "AXScrollArea"]).contains(role)
                ? String(role.dropFirst(2)) : "容器"
            rows.append("上层 \(depth) · \(kind) · \(operations(parent))")
            current = parent
        }
        return rows
    }

    private func inspect(_ e: AXUIElement, role: String, pointed: Bool) {
        controls += 1
        let labels = ["AXTitle", "AXDescription", "AXHelp", "AXIdentifier"]
            .compactMap { attribute(e, $0) as? String }
        let category = VoiceLabel.classify(labels)
        // Shift + Control + no implicit Command, per AXMenuItemModifiers.
        let shortcut = role == "AXMenuItem"
            && (attribute(e, "AXMenuItemCmdChar") as? String)?.lowercased() == "v"
            && (attribute(e, "AXMenuItemCmdModifiers") as? Int) == 13
        guard pointed || shortcut || category != nil else { return }
        let enabled = (attribute(e, "AXEnabled") as? Bool).map { $0 ? "可用" : "禁用" } ?? "可用性未知"
        let kind = role == "AXMenuItem" ? "菜单" : String(role.dropFirst(2))
        let title = (shortcut ? "⌃⇧V · " : "") + "\(category?.rawValue ?? "未识别") · \(kind) · \(enabled)"
        let actions = operations(e)
        if pointed || category == .start {
            let rows = [title, "本身 · " + actions] + surroundings(of: e)
            hits.insert(rows.joined(separator: "\n"))
        } else {
            hits.insert(title + " · " + actions)
        }
    }

    private func report() -> String {
        let suffix = (limited ? " · 部分扫描" : "") + (errors.isEmpty ? "" : " · AX 错误 " + errors.sorted().map(String.init).joined(separator: ","))
        let rows = hits.sorted { a, b in
            let start = VoiceLabel.start.rawValue
            if a.hasPrefix(start) != b.hasPrefix(start) { return a.hasPrefix(start) }
            return a < b
        }.prefix(5).joined(separator: "\n")
        return "检查了 \(controls) 个控件" + suffix + "\n" + (rows.isEmpty ? "未识别到语音控件" : rows)
    }

    func scan() -> String {
        var queue = ["AXMenuBar", "AXMainWindow", "AXFocusedWindow"].compactMap { element(app, $0) }
        var seen = Set<AXUIElement>()
        var index = 0
        let leaves = ["AXStaticText", "AXTextArea", "AXTextField", "AXImage", "AXLink", "AXHeading", "AXSecureTextField"]
        while index < queue.count {
            if index >= 1800 || ProcessInfo.processInfo.systemUptime > deadline {
                limited = true
                break
            }
            let e = queue[index]
            index += 1
            guard seen.insert(e).inserted, owned(e), let role = attribute(e, "AXRole") as? String,
                  !leaves.contains(role) else { continue }
            if roles.contains(role) { inspect(e, role: role, pointed: false) }
            if let children = attribute(e, "AXChildren") as? [AXUIElement] {
                let count = min(children.count, 1800 - queue.count)
                if count < children.count { limited = true }
                queue.append(contentsOf: children.prefix(count))
            }
        }
        return report()
    }

    func underPointer(_ point: CGPoint) -> String {
        var hit: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit)
        guard status == .success, var e = hit else {
            return "未命中 ChatGPT 控件（\(status.rawValue)）"
        }
        for _ in 0..<9 {
            guard owned(e), let role = attribute(e, "AXRole") as? String else { break }
            if roles.contains(role) {
                inspect(e, role: role, pointed: true)
                return report()
            }
            guard let parent = element(e, "AXParent") else { break }
            e = parent
        }
        return "指针处未找到 ChatGPT 按钮或菜单项"
    }
}
