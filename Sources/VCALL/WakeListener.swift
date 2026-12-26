import AVFoundation
import CallState
import Observation

@MainActor @Observable
final class WakeListener {
    private(set) var mode = WakeMode.off
    private(set) var phrase = WakePhrase.parse(UserDefaults.standard.string(forKey: "publicPhrase") ?? "") ?? .chat
    private(set) var sensitivity = Sensitivity(rawValue: UserDefaults.standard.string(forKey: "sensitivity") ?? "") ?? .balanced
    private(set) var hits = 0
    private(set) var formats = [String: String]()
    private(set) var lastError: String?
    @ObservationIgnored private var retries = 0
    @ObservationIgnored private var retryAfter = 0.0
    private(set) var status = "未开启"
    private(set) var lastHit: String?
    private(set) var listening = false
    private(set) var devices = StandbyInput.connected()
    private(set) var preferred = UserDefaults.standard.string(forKey: "standbyInput") ?? ""
    private(set) var includeMac = UserDefaults.standard.bool(forKey: "includeMac")
    @ObservationIgnored private var gate = WakeGate()
    @ObservationIgnored private var captures: [StandbyCapture] = []
    @ObservationIgnored private var lastScan = 0.0
    @ObservationIgnored private var started = 0.0
    @ObservationIgnored private var heartbeat: [String: Double] = [:]
    @ObservationIgnored private var unavailable = Set<String>()
    @ObservationIgnored private var releaseTimer: Task<Void, Never>?
    @ObservationIgnored private var pending: Task<Void, Never>?
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    var plan: [StandbyInput] {
        StandbyInput.plan(preferred, includeMac: includeMac,
                          available: devices.filter { !unavailable.contains($0.id) })
    }

    var activeNames: [String] {
        captures.filter { heartbeat[$0.input.id] != nil }.map { $0.input.name }
    }

    func choose(_ id: String, together: Bool = false, persist: Bool = true) {
        stop()
        resetRecovery()
        preferred = id
        includeMac = together
        if persist {
            UserDefaults.standard.set(id, forKey: "standbyInput")
            UserDefaults.standard.set(together, forKey: "includeMac")
        }
        status = mode == .off ? "未开启" : "正在切换设备"
    }

    private func resetRecovery() {
        unavailable.removeAll()
        retryAfter = 0
        retries = 0
        lastError = nil
    }

    func tune(_ level: Sensitivity) {
        stop()
        sensitivity = level
        UserDefaults.standard.set(level.rawValue, forKey: "sensitivity")
        hits = 0
        lastHit = nil
    }

    func select(_ phrase: WakePhrase) {
        stop()
        self.phrase = phrase
        UserDefaults.standard.set(phrase.rawValue, forKey: "publicPhrase")
        hits = 0
        lastHit = nil
    }

    func setMode(_ newMode: WakeMode) {
        stop()
        resetRecovery()
        mode = newMode
        hits = 0
        lastHit = nil
        status = newMode == .off ? "未开启" : "等待空闲"
        if newMode != .off && AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            status = "等待麦克风授权"
            Task { _ = await AVCaptureDevice.requestAccess(for: .audio) }
        }
    }

    func stop() {
        gate.stop()
        listening = false
        releaseTimer?.cancel()
        releaseTimer = nil
        pending?.cancel()
        pending = nil
        for source in captures { source.stop() }
        captures.removeAll()
        heartbeat.removeAll()
        if !formats.isEmpty { formats.removeAll() }
    }

    private func fail(_ text: String) {
        stop()
        mode = .off
        lastError = text
        status = text
    }

    func reconcile(_ owner: Controller) {
        if now - lastScan >= (listening ? 5 : 2) {
            lastScan = now
            let found = StandbyInput.connected()
            if devices != found { devices = found }
            unavailable.formIntersection(found.map(\.id))
        }
        guard mode != .off else { return }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .notDetermined: return
        case .authorized: break
        default: return fail("麦克风未授权")
        }
        if retryAfter > 0 {
            guard now >= retryAfter else { return }
            retryAfter = 0
            unavailable.removeAll()
        }
        let s = owner.snapshot
        guard mode.allows(owner.phase, mode: owner.access.mode, input: s.hasInput, output: s.hasOutput),
              !owner.probing, !owner.suspended else {
            stop()
            status = owner.phase == .ready ? "暂停 · 检查权限和设备" : "暂停 · " + owner.phase.title
            return
        }
        let requested = plan
        guard !requested.isEmpty else {
            stop()
            status = "暂停 · 无可用的指定麦克风或内置麦"
            return
        }
        guard pending == nil else { return }
        if captures.map(\.input) != requested && !captures.isEmpty { stop() }
        for source in captures {
            let last = heartbeat[source.input.id]
            if now - (last ?? started) > (last == nil ? 12 : 4) {
                return lost(source.input, "未收到音频")
            }
        }
        guard let id = gate.begin(at: now) else { return }
        status = "正在连接待机麦克风"
        started = now
        for input in requested {
            let source = StandbyCapture(input) { [weak self, weak owner] event in
                Task { @MainActor in
                    guard let self, self.gate.session == id else { return }
                    switch event {
                    case .samples(let rate, let frames):
                        if self.formats[input.id] == nil {
                            self.formats[input.id] = "\(rate) Hz · \(Int((Double(frames) * 1000 / Double(rate)).rounded())) ms"
                        }
                        self.heartbeat[input.id] = self.now
                        if !self.listening { self.listening = true }
                        if self.heartbeat.count == requested.count, self.now - self.started > 10 {
                            self.retries = 0
                            if self.lastError != nil { self.lastError = nil }
                        }
                        let fallback = !self.preferred.isEmpty && !requested.contains { $0.id == self.preferred }
                        let state = fallback ? "已回退" : self.heartbeat.count < requested.count ? "部分连接" : "监听中"
                        let next = state + " · " + self.activeNames.joined(separator: " + ")
                        if self.status != next { self.status = next }
                    case .failure(let reason): self.lost(input, reason)
                    case .hit(let time): self.hit(id, input: input, owner: owner, detected: time)
                    }
                }
            }
            captures.append(source)
            source.start(phrase.tokens, sensitivity)
        }
    }

    private func lost(_ input: StandbyInput, _ reason: String) {
        stop()
        unavailable.insert(input.id)
        lastError = reason
        if plan.isEmpty {
            guard retries < 3 else { return fail(reason) }
            retries += 1
            retryAfter = now + Double(1 << retries)
            status = "重新连接中"
            return
        }
        status = reason + " · 重新选择输入"
    }

    private func hit(_ id: UInt64, input: StandbyInput, owner: Controller?, detected: Double) {
        guard gate.consume(id, at: now) else { return }
        let sources = captures
        stop()
        status = "冷却中"
        guard let owner, !owner.probing, !owner.suspended, owner.phase == .ready else { return }
        hits += 1
        lastHit = phrase.rawValue + " · " + input.name + " · " + Date().formatted(date: .omitted, time: .standard)
        guard mode == .voice else { return }
        // Wait for the other input to release. Cancelling the mode invalidates this launch.
        let deadline = detected + 2
        guard let target = Target.current(), owner.access.mode == .targeted else { return }
        owner.beginTiming(at: detected)
        releaseTimer = Task { @MainActor [weak self, weak owner] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard let self, self.pending != nil else { return }
            self.fail("释放麦克风超时")
            owner?.saveMode()
        }
        pending = Task { @MainActor [weak self, weak owner] in
            async let minimized = target.minimizedOnly
            for source in sources { await source.drained() }
            let released = ProcessInfo.processInfo.systemUptime
            let blocked = await minimized
            guard !Task.isCancelled, let self else { return }
            self.releaseTimer?.cancel()
            self.releaseTimer = nil
            self.pending = nil
            guard self.now <= deadline, Target.current() == target, let owner else {
                self.status = "已取消 · 释放超时或目标变化"
                return
            }
            owner.start(.wake, checked: (target, blocked), released: released)
        }
    }
}
