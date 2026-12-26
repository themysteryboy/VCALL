import AppKit
import Carbon.HIToolbox
import CallState
import Observation
import ServiceManagement
import AVFoundation

@MainActor @Observable
final class Controller {
    var page = 0
    var draft = ""
    let wake = WakeListener()
    private(set) var rest = RestState()
    var suspended: Bool { rest.blocked }
    private(set) var login = SMAppService.mainApp.status
    private(set) var loginFailed = false
    var remember = UserDefaults.standard.bool(forKey: "restore") {
        didSet { UserDefaults.standard.set(remember, forKey: "restore"); saveMode() }
    }

    func refreshLogin() { login = SMAppService.mainApp.status }

    var needsObservation: Bool {
        if wake.mode != .off || probing { return true }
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
        UserDefaults.standard.set(remember ? wake.mode.rawValue : WakeMode.off.rawValue, forKey: "lastMode")
    }

    func change(_ mode: WakeMode) {
        if rest.until != nil { pause(nil) }
        wake.setMode(mode)
        saveMode()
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
        wake.stop()
        gate.invalidate()
        phase = gate.phase
        lastRefresh = 0
    }
    private(set) var snapshot = Snapshot()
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

    func poll() async {
        if let until = rest.until, until <= Date() {
            rest.tick(until)
            invalidate()
        }
        guard !rest.asleep, !sampling else { return }
        sampling = true
        defer { sampling = false }
        let generation = epoch
        let app = Target.current()
        let data = await Task.detached(priority: .utility) { Snapshot.read(app) }.value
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
        if snapshot != data { snapshot = data }
        let allowed = PostingAccess.read()
        if access != allowed {
            probeResult = nil
            access = allowed
        }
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
        if previous != .detected, lastTest == .detected, UserDefaults.standard.bool(forKey: "cue") {
            NSSound(named: "Pop")?.play()
        }
        lastRefresh = now
    }

    private var inspectionAvailable: Bool {
        target != nil && phase.permitsInspection(panel: snapshot.panel, input: snapshot.input)
    }

    var canProbe: Bool { inspectionAvailable && access.mode == .targeted && !probing }

    var canRequest: Bool { access.mode == .needsTarget && inspectionAvailable }

    func requestPermission() {
        guard canRequest else { return }
        PostingAccess.request()
        // The system prompt can complete asynchronously. poll() rechecks access.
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
    @ObservationIgnored private var detectedAt: Double?
    @ObservationIgnored private var postedAt: Double?

    func beginTiming(at instant: Double) {
        detectedAt = instant
        postedAt = nil
        releaseMS = nil
        keyMS = nil
        observedMS = nil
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
        let fresh = Snapshot.read(app)
        let timely = now - lastRefresh < 2
        update(app, fresh)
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
        wake.stop()
        lastTest = .attempted
        for event in [down, up] {
            event.flags = [.maskControl, .maskShift]
            event.postToPid(app.pid)
        }
        if route == .wake, let detectedAt, let released {
            let stamp = now
            releaseMS = Int((released - detectedAt) * 1000)
            keyMS = Int((stamp - detectedAt) * 1000)
            postedAt = stamp
            didPost?()
        }
    }
}
