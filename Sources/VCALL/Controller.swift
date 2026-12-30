import AppKit
import Carbon.HIToolbox
import CallState
import Observation
import ServiceManagement
import AVFoundation

@MainActor @Observable
final class Controller {
    @ObservationIgnored var refreshRequested: (() -> Void)?
    var page = 0 {
        didSet { if page == 2 { refreshRequested?() } }
    }
    var draft = ""
    let wake = WakeListener()
    private(set) var rest = RestState()
    let sounds = CuePlayer()
    private(set) var micGuard = MicGuard()
    var avoidBusyMic = UserDefaults.standard.bool(forKey: "avoidBusyMic") {
        didSet {
            UserDefaults.standard.set(avoidBusyMic, forKey: "avoidBusyMic")
            epoch += 1
            if avoidBusyMic {
                wake.stop()
                micGuard.observe(nil, at: now)
            } else {
                micGuard = MicGuard()
            }
        }
    }
    var suspended: Bool { rest.blocked || (avoidBusyMic && micGuard.blocked) }
    private(set) var login = SMAppService.mainApp.status
    private(set) var loginFailed = false
    var remember = UserDefaults.standard.bool(forKey: "restore") {
        didSet { UserDefaults.standard.set(remember, forKey: "restore"); saveMode() }
    }

    func refreshLogin() { login = SMAppService.mainApp.status }

    var needsObservation: Bool {
        if permissionFlow.stage == .waiting || wake.mode != .off || probing { return true }
        switch lastTest {
        case .attempted, .partial, .detected: return true
        default: return false
        }
    }

    func loginChange(_ enabled: Bool) {
        loginFailed = false
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { loginFailed = true }
        login = SMAppService.mainApp.status
    }

    func saveMode() {
        UserDefaults.standard.set(remember && wake.speaker == nil && !wake.continuous && !wake.relayEnabled ? wake.mode.rawValue : WakeMode.off.rawValue, forKey: "lastMode")
    }

    func change(_ mode: WakeMode) {
        if rest.until != nil { pause(nil) }
        sounds.stop()
        wake.setMode(mode)
        saveMode()
        refreshRequested?()
    }

    func restore() {
        if let date = UserDefaults.standard.object(forKey: "pauseUntil") as? Date, date > Date() {
            rest.pause(until: date)
        }
        guard remember, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              let mode = WakeMode(rawValue: UserDefaults.standard.string(forKey: "lastMode") ?? "") else { return }
        wake.setMode(mode)
    }

    func pause(_ minutes: Int?) {
        rest.pause(until: minutes.map { Date().addingTimeInterval(Double($0) * 60) })
        UserDefaults.standard.set(rest.until, forKey: "pauseUntil")
        invalidate()
    }

    func system(_ reason: RestState.Reason, paused: Bool) {
        rest.set(reason, active: paused)
        invalidate()
    }

    private func invalidate() {
        epoch += 1
        sounds.stop()
        wake.stop()
        gate.invalidate()
        phase = gate.phase
        lastRefresh = 0
    }
    private(set) var snapshot = Snapshot()
    var localTurn: Bool {
        wake.mode.permitsLocalTurn(continuous: wake.continuous, phase: phase, panel: snapshot.panel,
                                   input: snapshot.input, others: snapshot.otherInput, hasInput: snapshot.hasInput)
    }
    private(set) var phase: CallGate.Phase = .unknown
    private(set) var access = PostingAccess.read()
    private(set) var probeResult: String?
    private(set) var probing = false
    private(set) var lastTest: ShortcutResult?
    private(set) var testLabel = ""
    private func cancel(_ reason: String) { lastTest = .cancelled(reason) }
    @ObservationIgnored private var gate = CallGate()
    @ObservationIgnored private var target: Target?
    @ObservationIgnored private var sampling = false
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var lastRefresh = 0.0
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func poll(details: Bool = true) async {
        if let until = rest.until, until <= Date() {
            rest.tick(until)
            invalidate()
        }
        guard !rest.asleep, !sampling else { return }
        sampling = true
        defer { sampling = false }
        let generation = epoch
        let app = Target.current()
        let check = avoidBusyMic || wake.continuous || wake.relayEnabled
        let data = await Task.detached(priority: wake.relaying ? .userInitiated : .utility) {
            Snapshot.read(app, checkOthers: check, details: details)
        }.value
        guard epoch == generation, app == Target.current() else { return }
        update(app, data)
        let before = wake.mode
        wake.reconcile(self)
        if before != wake.mode { saveMode() }
    }

    private func update(_ app: Target?, _ data: Snapshot) {
        if app != target {
            probeResult = nil
            lastTest?.observe(.offline)
            target = app
            gate = CallGate()
        }
        if avoidBusyMic {
            micGuard.observe(data.otherInput, at: now)
            if micGuard.blocked {
                sounds.stop()
                wake.stop()
            }
        }
        if snapshot != data { snapshot = data }
        refreshPermission()
        gate.observe(running: app != nil, panel: data.panel, input: data.input, at: now)
        if phase != gate.phase { phase = gate.phase }
        if let instant = postedAt, phase == .active {
            observedMS = Int((now - instant) * 1000)
            postedAt = nil
        } else if phase == .offline || phase == .unconfirmed || phase == .ready {
            postedAt = nil
        }
        let previous = lastTest
        lastTest?.observe(phase)
        if previous != .detected, lastTest == .detected, !suspended {
            if !wake.relayEnabled { sounds.play(at: .connected) }
        }
        lastRefresh = now
    }

    private var inspectionAvailable: Bool {
        target != nil && phase.permitsInspection(panel: snapshot.panel, input: snapshot.input)
    }

    var canProbe: Bool { inspectionAvailable && access.mode == .targeted && !probing }

    var accessHelp = false
    private(set) var permissionFlow = AccessRequest()
    private(set) var settingsFailed = false
    var canRequest: Bool {
        permissionFlow.stage != .waiting && access.mode == .needsTarget && inspectionAvailable
    }

    func refreshPermission() {
        let current = PostingAccess.read()
        if current != access {
            probeResult = nil
            access = current
            settingsFailed = false
        }
        if permissionFlow.stage != .idle {
            var next = permissionFlow
            next.observe(current.mode, at: now)
            if next != permissionFlow { permissionFlow = next }
        }
    }

    func requestPermission() {
        refreshPermission()
        guard permissionFlow.begin(at: now, mode: access.mode,
            eligible: inspectionAvailable && target == Target.current()) else {
            refreshRequested?()
            return
        }
        settingsFailed = false
        // Keep the system request on the user's click. Never prompt from polling.
        NSApp.activate()
        PostingAccess.request()
        refreshRequested?()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            self?.refreshPermission()
            self?.refreshRequested?()
        }
    }

    func openAccessSettings() {
        let workspace = NSWorkspace.shared
        settingsFailed = !["com.apple.preference.security?Privacy_Accessibility",
                           "com.apple.settings.PrivacySecurity.extension"].contains { pane in
            guard let url = URL(string: "x-apple.systempreferences:" + pane) else { return false }
            return workspace.open(url)
        }
    }

    func confirmIdle() {
        guard phase == .unconfirmed else { return }
        gate.confirmIdle()
        phase = gate.phase
    }

    func probe(pointed: Bool) async {
        guard canProbe, let app = target else { return }
        probing = true
        defer { probing = false }
        var point: CGPoint?
        if pointed {
            for seconds in (1...5).reversed() {
                probeResult = "请将鼠标停在 Voice 图标上，不要点击 · " + String(seconds)
                try? await Task.sleep(for: .seconds(1))
            }
            guard let screen = NSScreen.screens.first else { probeResult = "无法确定屏幕"; return }
            let mouse = NSEvent.mouseLocation
            point = CGPoint(x: mouse.x, y: screen.frame.maxY - mouse.y)
        }
        guard Target.current() == app, inspectionAvailable, PostingAccess.read().mode == .targeted else {
            probeResult = "授权或应用状态已改变，探测已取消"
            return
        }
        probeResult = "正在读取控件信息…"
        let result = await Task.detached(priority: .userInitiated) { [point] in
            let reader = VoiceProbe(pid: app.pid)
            if let point { return reader.underPointer(point) }
            return reader.scan()
        }.value
        probeResult = Target.current() == app && access.mode == .targeted ? result : nil
    }

    func testShortcut(_ route: VoiceRoute = .application, dismiss: () -> Void) async {
        guard !probing else { return }
        testLabel = (route == .finderTest ? "后台" : "前台") + " · " + Date().formatted(date: .omitted, time: .standard)
        guard route.mode == .targeted, phase == .ready, access.mode == .targeted, let app = target else {
            return cancel("状态或授权已变化")
        }
        probing = true
        defer { probing = false }
        dismiss()
        do { try await Task.sleep(for: .milliseconds(350)) } catch { return cancel("等待被中断") }
        guard target == app else { return cancel("ChatGPT 进程已变化") }
        start(route)
    }

    @ObservationIgnored var didPost: (() -> Void)?
    var awaitingSignals: Bool {
        if let postedAt { return now - postedAt < 3 && (phase == .starting || phase == .possible) }
        return false
    }
    private(set) var releaseMS: Int?
    private(set) var keyMS: Int?
    private(set) var observedMS: Int?
    private(set) var relayMS: Int?
    func relayStarted() {
        if let detectedAt { relayMS = Int((now - detectedAt) * 1000) }
    }
    @ObservationIgnored private var detectedAt: Double?
    @ObservationIgnored private var postedAt: Double?

    func beginTiming(at instant: Double) {
        detectedAt = instant
        postedAt = nil
        releaseMS = nil
        keyMS = nil
        observedMS = nil
        relayMS = nil
    }

    func start(_ route: VoiceRoute, checked: (Target, Bool)? = nil, released: Double? = nil) {
        guard !suspended else { return cancel("已暂停") }
        if route == .wake {
            guard wake.mode == .voice, !suspended, !probing else { return }
            testLabel = "唤醒 · " + wake.phrase.rawValue
        }
        guard phase == .ready, route.mode == access.mode else { return cancel("状态或授权已变化") }
        let expected = target
        guard let expected, expected == Target.current(), PostingAccess.read().mode == .targeted else {
            return cancel("状态或授权已变化")
        }
        if let checked, checked.0 != expected { return cancel("ChatGPT 进程已变化") }
        if checked?.1 ?? expected.minimizedOnly {
            return cancel("请先还原 ChatGPT 主窗口")
        }
        epoch += 1 // Discard any observation made before this click.
        let app = Target.current()
        let relay = route == .wake && wake.relaying
        let fresh = Snapshot.read(app, checkOthers: avoidBusyMic || relay)
        if relay && (fresh.otherInput != false || !wake.relayReady()) { return cancel("输入被占用") }
        let timely = now - lastRefresh < 2
        update(app, fresh)
        guard !suspended else { return cancel("麦克风避让中") }
        guard timely else { return cancel("上次采样已过期") }
        guard let app, app == expected, app == Target.current() else { return cancel("ChatGPT 进程已变化") }
        guard fresh.hasInput, fresh.hasOutput else { return cancel("音频设备不可用") }
        guard route.mode == access.mode else { return cancel("授权已变化") }
        guard phase == .ready else { return cancel("未确认空闲") }
        let front = NSWorkspace.shared.frontmostApplication
        guard route.permits(mode: access.mode, foreground: front?.processIdentifier == app.pid,
                            finderActive: front?.bundleIdentifier == "com.apple.finder") else {
            return cancel(route == .finderTest ? "Finder 未在前台" : "ChatGPT 未在前台")
        }
        guard NSEvent.modifierFlags.intersection([.shift, .control, .option, .command]).isEmpty else {
            return cancel("修饰键未松开")
        }
        let key = CGKeyCode(kVK_ANSI_V)
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false) else {
            return cancel("无法创建按键")
        }
        guard gate.begin(at: now) else { return cancel("空闲检查失效") }
        phase = gate.phase
        if !relay { wake.stop() }
        lastTest = .attempted
        for event in [down, up] {
            event.flags = [.maskControl, .maskShift]
            event.postToPid(app.pid)
        }
        if route == .wake, let detectedAt {
            let stamp = now
            releaseMS = released.map { Int(($0 - detectedAt) * 1000) }
            keyMS = Int((stamp - detectedAt) * 1000)
            postedAt = stamp
            didPost?()
            if !relay { sounds.play(at: .trigger) }
        }
    }
}
