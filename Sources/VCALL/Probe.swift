import AppKit
import CoreAudio
import CallState

struct Target: Equatable, Sendable {
    static let bundleID = "com.openai.codex"
    let pid: pid_t
    let directory: String

    @MainActor static func current() -> Target? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first(where: { !$0.isTerminated && $0.isFinishedLaunching }),
            let url = app.bundleURL else { return nil }
        return Target(pid: app.processIdentifier, directory: url.path + "/Contents/")
    }

    func contains(_ other: UInt32) -> Bool {
        if other == UInt32(pid) { return true }
        var path = [UInt8](repeating: 0, count: 4096)
        let size = proc_pidpath(Int32(bitPattern: other), &path, UInt32(path.count))
        return size > 0 && String(decoding: path.prefix(Int(size)), as: UTF8.self).hasPrefix(directory)
    }
}

struct Snapshot: Sendable, Equatable {
    var otherInput: Bool?
    var audioProcesses: Int?
    var panel: Bool?
    var input: Bool?
    var output: Bool?
    var conflictingRoute = false
    var inputName = "—"
    var outputName = "—"
    var hasInput = false
    var hasOutput = false

    static func ownInput() -> (active: Bool?, name: String) {
        let ids = HAL.ids(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList) ?? []
        return HAL.route(ids.filter { HAL.ids($0, kAudioProcessPropertyPID)?.first == UInt32(getpid()) }, input: true)
    }

    // Only read window metadata and Core Audio properties. Never open an audio stream.
    static func read(_ target: Target?, checkOthers: Bool = false, details: Bool = true) -> Snapshot {
        var result = Snapshot()
        let system = AudioObjectID(kAudioObjectSystemObject)
        let mic = HAL.ids(system, kAudioHardwarePropertyDefaultInputDevice)?.first ?? 0
        let speaker = HAL.ids(system, kAudioHardwarePropertyDefaultOutputDevice)?.first ?? 0
        result.hasInput = mic != 0
        result.hasOutput = speaker != 0
        if details {
            result.inputName = HAL.name(mic)
            result.outputName = HAL.name(speaker)
        }
        if let target, let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String: Any]] {
            let levels = windows.filter { $0[kCGWindowOwnerPID as String] as? Int32 == target.pid }
                .compactMap { $0[kCGWindowLayer as String] as? Int }
            result.panel = CallGate.hasPanel(levels)
        }

        guard target != nil || checkOthers else { return result }
        guard let processes = HAL.ids(system, kAudioHardwarePropertyProcessObjectList) else { return result }
        var owned: [UInt32] = []
        var scan = MicGuard.Scan()
        let mine = UInt32(getpid())
        for id in processes {
            let pid = HAL.ids(id, kAudioProcessPropertyPID)?.first
            let chat = pid.flatMap { target?.contains($0) } ?? false
            if chat { owned.append(id) }
            if checkOthers {
                scan.add(isSelf: pid == mine, isChatGPT: chat,
                         runningInput: HAL.ids(id, kAudioProcessPropertyIsRunningInput)?.first)
            }
        }
        if checkOthers && !processes.isEmpty { result.otherInput = scan.activity }
        result.audioProcesses = owned.count
        guard !owned.isEmpty else { return result }
        let input = HAL.activity(owned, input: true)
        result.input = input.active
        if checkOthers {
            result.conflictingRoute = input.devices.contains { HAL.uid($0) != "local.vcall.voice.stream.v1" }
        }
        if details {
            let output = HAL.route(owned, input: false)
            result.output = output.active
            if input.active == true { result.inputName = HAL.describe(input.devices) }
            if output.active == true { result.outputName = output.name }
        }
        return result
    }
}

private enum HAL {
    static func ids(_ object: UInt32, _ key: UInt32,
                    _ scope: UInt32 = kAudioObjectPropertyScopeGlobal) -> [UInt32]? {
        var address = AudioObjectPropertyAddress(mSelector: key, mScope: scope, mElement: 0)
        var bytes: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &bytes) == noErr,
              bytes.isMultiple(of: 4) else { return nil }
        guard bytes > 0 else { return [] }
        var data = [UInt32](repeating: 0, count: Int(bytes / 4))
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &bytes, &data) == noErr else { return nil }
        return Array(data.prefix(Int(bytes / 4)))
    }

    static func uid(_ id: UInt32) -> String { string(id, kAudioDevicePropertyDeviceUID) }
    static func name(_ id: UInt32) -> String { string(id, kAudioObjectPropertyName) }
    private static func string(_ id: UInt32, _ key: UInt32) -> String {
        guard id != 0 else { return "未连接" }
        var address = AudioObjectPropertyAddress(mSelector: key,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var ref: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: ref))
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &ref) == noErr,
              let ref else { return "设备名称未知" }
        return ref.takeRetainedValue() as String
    }

    static func route(_ processes: [UInt32], input: Bool) -> (active: Bool?, name: String) {
        let status = activity(processes, input: input)
        return (status.active, describe(status.devices))
    }

    static func describe(_ devices: Set<UInt32>) -> String {
        let names = devices.sorted().map(name).joined(separator: "、")
        return names.isEmpty ? "正在确认设备" : names
    }

    static func activity(_ processes: [UInt32], input: Bool) -> (active: Bool?, devices: Set<UInt32>) {
        let property = input ? kAudioProcessPropertyIsRunningInput : kAudioProcessPropertyIsRunningOutput
        let scope = input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput
        var active = false
        var incomplete = false
        var devices = Set<UInt32>()
        for p in processes {
            guard let flag = ids(p, property)?.first else { incomplete = true; continue }
            if flag == 0 { continue }
            active = true
            devices.formUnion(ids(p, kAudioProcessPropertyDevices, scope) ?? [])
        }
        return (active ? true : (incomplete ? nil : false), devices)
    }
}

extension Target {
    // Only inspect standard windows and their minimized flag, never their contents.
    var minimizedOnly: Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        func attribute(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success else { return nil }
            return value
        }
        guard let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] else { return false }
        let main = windows.prefix(8).filter { attribute($0, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole }
        return !main.isEmpty && main.allSatisfy { attribute($0, kAXMinimizedAttribute) as? Bool == true }
    }
}

extension Target {
    // Only the caller on the main actor can authorize a write. Resolve the
    // window again immediately beforehand and never activate another app.
    @MainActor func expandForWake(optedIn: Bool) -> Bool {
        let scoped = PostingAccess.read().mode == .targeted
        guard optedIn, scoped, Target.current() == self,
              let running = NSRunningApplication(processIdentifier: pid), !running.isHidden else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        func attribute(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(node, key as CFString, &value) == .success else { return nil }
            return value
        }
        guard let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement],
              windows.count == 1, let window = windows.first,
              attribute(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole else { return false }
        let key = kAXMinimizedAttribute as CFString
        var writable: DarwinBoolean = false
        guard StandbyPolicy.mayRestore(optedIn: optedIn, targeted: scoped,
                  minimized: [attribute(window, kAXMinimizedAttribute) as? Bool]),
              AXUIElementIsAttributeSettable(window, key, &writable) == .success, writable.boolValue,
              Target.current() == self,
              AXUIElementSetAttributeValue(window, key, kCFBooleanFalse) == .success else { return false }
        return true
    }

    func restored() -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        var list: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app,kAXWindowsAttribute as CFString,&list) == .success,
              let windows = list as? [AXUIElement], windows.count == 1, let window = windows.first else { return false }
        var flag: CFTypeRef?
        return AXUIElementCopyAttributeValue(window,kAXMinimizedAttribute as CFString,&flag) == .success &&
            flag as? Bool == false
    }
}
