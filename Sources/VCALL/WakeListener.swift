import VoiceTap
import AVFoundation
import CallState
import Observation

@MainActor @Observable
final class WakeListener {
    // Explicit opt-in per run. The ordinary shortcut path stays unchanged.
    var restoreWindow = UserDefaults.standard.bool(forKey: "expandOnWake") {
        didSet { UserDefaults.standard.set(restoreWindow, forKey: "expandOnWake") }
    }
    private(set) var personal: PersonalTuning? = {
        guard let data = UserDefaults.standard.data(forKey: "personalTuning"),
              let value = try? JSONDecoder().decode(PersonalTuning.self, from: data), value.valid else { return nil }
        return value
    }()
    private(set) var speaker: SpeakerFilter?
    private(set) var speakerRejected = false
    var speakerAvailable: Bool {
        phrase == .chat && !continuous && plan.count == 1 && plan.first?.kind == .builtIn
    }
    func filterSpeaker(_ enabled: Bool) {
        guard mode == .off, !enabled || speakerAvailable else { return }
        stop()
        speaker = enabled ? SpeakerFilter() : nil
        speakerRejected = false
    }
    private(set) var examples = [PracticeSample]()
    @ObservationIgnored private var quietInputs = Set<String>()
    var quietStandby: Bool { listening && !captures.isEmpty && captures.allSatisfy { quietInputs.contains($0.input.id) } }

    func savePractice() {
        guard mode == .detect, phrase == .chat, !continuous,
              let value = PersonalTuning(examples), let data = try? JSONEncoder().encode(value) else { return }
        stop()
        UserDefaults.standard.set(data, forKey: "personalTuning")
        personal = value
        examples.removeAll()
    }

    func forgetPractice() {
        guard mode != .voice else { return }
        stop()
        personal = nil
        examples.removeAll()
        UserDefaults.standard.removeObject(forKey: "personalTuning")
    }

    var continuous = false {
        didSet { stop(); turnNote = nil }
    }
    var compatibleTiming = false
    private var timing: RelayTiming { compatibleTiming ? .compatible : .responsive }
    var nextRelayCheck: Double? { relayGate?.nextCheck }
    @ObservationIgnored var routeChanged: (() -> Void)?
    private(set) var relayEnabled = false
    private(set) var relaying = false
    private(set) var checkingRelay = false
    private(set) var setupError = false
    private var setupGeneration = 0
    private(set) var relayProblem: String?
    @ObservationIgnored private var verified: VerifiedDevice?
    private var device: OpaquePointer? { verified?.raw }
    @ObservationIgnored private var stream: VoiceStream?
    @ObservationIgnored private var relayGate: RelayGate?
    @ObservationIgnored private var relayTarget: Target?
    private var useRelay: Bool { relayEnabled && mode == .voice }

    func configureRelay(_ enabled: Bool) {
        guard !enabled || (!checkingRelay && mode == .off) else { return }
        setupGeneration &+= 1
        let generation = setupGeneration
        stop()
        relayProblem = nil
        verified = nil
        setupError = false
        relayEnabled = false
        turnNote = nil
        guard enabled else { return }
        checkingRelay = true
        Task { [weak self] in
            let notify: @Sendable () -> Void = { [weak self] in
                Task { @MainActor in self?.routeChanged?() }
            }
            let created = await Task.detached(priority: .userInitiated) { VerifiedDevice(onChange: notify) }.value
            guard let self else { return }
            self.checkingRelay = false
            guard generation == self.setupGeneration, self.mode == .off else { return }
            guard let created else {
                self.setupError = true
                self.turnNote = "自检失败 · Check system audio access and 48 kHz output"
                return
            }
            self.verified = created
            self.relayEnabled = true
            self.turnNote = "请在 ChatGPT 选择 VCALL Voice · Select in ChatGPT"
        }
    }

    func relayReady() -> Bool {
        guard let device else { return false }
        return vcHealthy(device) && !vcRunning(device)
    }

    private func advance(_ owner: Controller) {
        guard let device, let stream, let relayTarget, let input = captures.first?.input,
              var check = relayGate else { return stop() }
        let s = owner.snapshot
        let healthy = vcHealthy(device)
        let safe = !owner.suspended && owner.access.mode == .targeted &&
            Target.current() == relayTarget && s.otherInput == false &&
            now - (heartbeat[input.id] ?? turnStart) < 3 && healthy &&
            (s.input != true || !s.conflictingRoute)
        let action = check.step(at: now, phase: owner.phase, input: s.input,
                                deviceRunning: vcRunning(device), safe: safe)
        relayGate = check
        switch action {
        case .wait: return
        case .live:
            let sending = "本机正在转送 · Local output active"
            if turnNote != sending && vcRendered(device) {
                turnNote = sending
            }
        case .start:
            guard let queue = stream.raw, vcStart(device, queue) else {
                return fail("连续语音未启动，请检查系统音频权限")
            }
            owner.relayStarted()
            turnNote = "等待本机音频输出 · Waiting for local output"
        case .end:
            stop()
            turnNote = nil
        case .cancel:
            let active = check.streaming
            stop()
            if !healthy {
                relayProblem = "音频通路中断，已停送 · Audio path lost"
            } else if s.otherInput != false {
                relayProblem = "输入占用或未知，已停送 · Mic busy or unknown"
            } else if s.conflictingRoute {
                relayProblem = "检查 ChatGPT 输入 · Check VCALL Voice input"
            } else {
                relayProblem = active ? "已停送 · Stream stopped" : "未确认输入，首句已丢弃 · Buffer discarded"
            }
            turnNote = relayProblem
        }
    }

    private(set) var turnNote: String?
    private(set) var collecting = false
    @ObservationIgnored private var transcription: Task<Void, Never>?
    @ObservationIgnored private var erase: Task<Void, Never>?
    private(set) var transcript: String?
    @ObservationIgnored private var turnStart = 0.0
    @ObservationIgnored private var turnID: UInt64?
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
    @ObservationIgnored private var scanning = false
    @ObservationIgnored private var lastScan = 0.0
    @ObservationIgnored private var started = 0.0
    @ObservationIgnored private var heartbeat: [String: Double] = [:]
    @ObservationIgnored private var unavailable = Set<String>()
    @ObservationIgnored private var releaseTimer: Task<Void, Never>?
    @ObservationIgnored private var pending: Task<Void, Never>?
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    var plan: [StandbyInput] {
        if relayEnabled { return Array(devices.filter { $0.kind == .builtIn }.prefix(1)) }
        return StandbyInput.plan(preferred, includeMac: includeMac,
                          available: devices.filter { !unavailable.contains($0.id) })
    }

    var activeNames: [String] {
        captures.filter { heartbeat[$0.input.id] != nil }.map { $0.input.name }
    }

    func choose(_ id: String, together: Bool = false, persist: Bool = true) {
        stop()
        examples.removeAll()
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
        examples.removeAll()
        sensitivity = level
        UserDefaults.standard.set(level.rawValue, forKey: "sensitivity")
        hits = 0
        lastHit = nil
    }

    func select(_ phrase: WakePhrase) {
        stop()
        examples.removeAll()
        self.phrase = phrase
        UserDefaults.standard.set(phrase.rawValue, forKey: "publicPhrase")
        hits = 0
        lastHit = nil
    }

    func setMode(_ newMode: WakeMode) {
        stop()
        examples.removeAll()
        resetRecovery()
        turnNote = nil
        speakerRejected = false
        let blocked = speaker != nil && (!speakerAvailable || (newMode == .voice && speaker?.ready != true))
        mode = blocked || (continuous && newMode == .voice) ? .off : newMode
        hits = 0
        lastHit = nil
        status = mode == .off ? "未开启" : "等待空闲"
        if mode != .off && AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            status = "等待麦克风授权"
            Task { _ = await AVCaptureDevice.requestAccess(for: .audio) }
        }
    }

    func stop() {
        if let device { vcStop(device) }
        if relaying { turnNote = nil }
        relaying = false
        relayGate = nil
        relayTarget = nil
        stream = nil
        turnID = nil
        collecting = false
        transcription?.cancel()
        transcription = nil
        erase?.cancel()
        erase = nil
        transcript = nil
        gate.stop()
        listening = false
        releaseTimer?.cancel()
        releaseTimer = nil
        pending?.cancel()
        pending = nil
        for source in captures { source.stop() }
        captures.removeAll()
        quietInputs.removeAll()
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
        // No hot-plug discovery on the active call path. The selected
        // capture reports failures and its heartbeat covers disconnects.
        if !relaying, !scanning, now - lastScan >= (listening ? (quietStandby && preferred.isEmpty ? 10 : 5) : 2) {
            lastScan = now
            scanning = true
            Task { [weak self] in
                let found = await Task.detached(priority: .utility) { StandbyInput.connected() }.value
                guard let self else { return }
                self.scanning = false
                if self.devices != found { self.devices = found }
                self.unavailable.formIntersection(found.map(\.id))
            }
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
        if relaying {
            if pending != nil {
                if owner.suspended || owner.phase != .ready || s.otherInput != false || now-turnStart > 1 {
                    stop()
                }
                return
            }
            return advance(owner)
        }
        if useRelay && (s.otherInput != false || !relayReady()) {
            stop()
            turnNote = "暂停 · 检查其他录音应用和 VCALL Voice 输入 / Check audio route"
            status = "等待独占输入"
            return
        }
        if collecting {
            if owner.suspended || owner.probing || !owner.localTurn || now - turnStart > 10 {
                turnNote = "Cancelled · 已取消"
                stop()
            }
            return
        }
        if transcription != nil {
            if owner.suspended || !owner.localTurn { stop() }
            return
        }
        let allowed = continuous && mode == .detect ? owner.localTurn :
            mode.allows(owner.phase, mode: owner.access.mode, input: s.hasInput, output: s.hasOutput)
        guard allowed,
              !owner.probing, !owner.suspended else {
            stop()
            status = owner.phase == .ready ? "暂停 · 检查权限和设备" : "暂停 · " + owner.phase.title
            return
        }
        if let speaker, !speakerAvailable || (mode == .voice && !speaker.ready) {
            return fail("声纹需要内置麦、Hey Chat 和三次练习")
        }
        let requested = plan
        guard !requested.isEmpty else {
            stop()
            status = "暂停 · 无可用的指定麦克风或内置麦"
            return
        }
        if continuous {
            guard requested.count == 1, requested[0].kind == .builtIn,
                  mode == .detect else {
                stop()
                return
            }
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
        if useRelay {
            stream = VoiceStream(timing: timing)
            turnNote = nil
        }
        for input in requested {
            let source = StandbyCapture(input, continuous: continuous, relay: stream,
                tuning: input.kind == .builtIn && phrase == .chat ? personal : nil, speaker: speaker) { [weak self, weak owner] event in
                Task { @MainActor in
                    guard let self else { return }
                    if self.turnID == id && self.relaying {
                        switch event {
                        case .samples: self.heartbeat[input.id] = self.now
                        case .failure(let error): self.fail(error)
                        default: break
                        }
                        return
                    }
                    if self.turnID == id {
                        if case .utterance(let pcm) = event {
                            self.transcribe(pcm)
                        } else if case .failure = event {
                            self.turnNote = "Input lost · 输入中断"
                            self.stop()
                        }
                        return
                    }
                    guard self.gate.session == id else { return }
                    switch event {
                    case .utterance: break
                    case .samples(let rate, let frames, let quiet):
                        if quiet { self.quietInputs.insert(input.id) } else { self.quietInputs.remove(input.id) }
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
                    case .rejected:
                        self.speakerRejected = true
                    case .hit(let time, let sample, let signature):
                        if let filter = self.speaker {
                            guard let signature, filter.ready || (self.mode == .detect && self.speaker?.enroll(signature) == true) else {
                                self.speakerRejected = true
                                return self.stop()
                            }
                            self.speakerRejected = false
                        }
                        self.hit(id, input: input, owner: owner, detected: time, sample: sample)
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

    private func transcribe(_ samples: [Float]) {
        stop()
        turnNote = "Transcribing locally · 本机转写中"
        transcription = Task { [weak self] in
            let text = try? await LocalTranscript.recognize(samples)
            guard let self, !Task.isCancelled else { return }
            self.releaseTimer?.cancel()
            self.releaseTimer = nil
            self.transcription = nil
            self.transcript = text
            self.turnNote = text == nil ? "Unavailable · 本机转写不可用" : "Local only · 未发送"
            self.erase = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                self?.transcript = nil
            }
        }
        releaseTimer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            self?.stop()
            self?.turnNote = "Timeout · 转写超时"
        }
    }

    private func checkWindow(_ target: Target, minimized: Bool, owner: Controller?) async -> Bool {
        guard minimized else { return false }
        guard !Task.isCancelled, restoreWindow, mode == .voice, let owner,
              !owner.suspended, owner.phase == .ready, owner.access.mode == .targeted,
              target.expandForWake(optedIn: restoreWindow) else { return true }
        do { try await Task.sleep(for: .milliseconds(180)) } catch { return true }
        return await Task.detached(priority: .userInitiated) { !target.restored() }.value
    }

    private func hit(_ id: UInt64, input: StandbyInput, owner: Controller?, detected: Double, sample: PracticeSample?) {
        guard gate.consume(id, at: now) else { return }
        let sources = captures
        if !continuous && !useRelay { stop() }
        status = "冷却中"
        guard let owner, !owner.probing, !owner.suspended,
              owner.phase == .ready || owner.localTurn else { return stop() }
        if speaker == nil, mode == .detect, !continuous, input.kind == .builtIn, phrase == .chat, let sample {
            if examples.count == 3 { examples.removeFirst() }
            examples.append(sample)
        }
        hits += 1
        lastHit = phrase.rawValue + " · " + input.name + " · " + Date().formatted(date: .omitted, time: .standard)
        if useRelay {
            guard let target = Target.current(), sources.count == 1, stream != nil,
                  relayReady(), now - detected < 1 else { return stop() }
            relayProblem = nil
            turnID = id
            turnStart = detected
            heartbeat[input.id] = now
            relayTarget = target
            relayGate = RelayGate(at: detected, timing: timing)
            relaying = true
            listening = false
            turnNote = "缓存中，请继续说 · Keep speaking"
            owner.beginTiming(at: detected)
            // AX can wait on the target application. Keep UI and audio responsive.
            pending = Task { [weak self, weak owner] in
                let minimized = await Task.detached(priority: .userInitiated) { target.minimizedOnly }.value
                guard let self, !Task.isCancelled, self.turnID == id else { return }
                let blocked = await self.checkWindow(target, minimized: minimized, owner: owner)
                guard !Task.isCancelled, self.turnID == id else { return }
                self.pending = nil
                guard let owner, self.now - detected < 1 else { return self.stop() }
                owner.start(.wake, checked: (target, blocked))
                if owner.phase != .starting { self.stop() }
            }
            return
        }
        if continuous {
            guard mode == .detect, owner.localTurn, sources.count == 1 else { return stop() }
            erase?.cancel()
            transcript = nil
            turnID = id
            turnStart = detected
            collecting = true
            listening = false
            turnNote = "Listening · 请继续说"
            return
        }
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
            guard let self else { return }
            let blocked = await self.checkWindow(target, minimized: minimized, owner: owner)
            guard !Task.isCancelled else { return }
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
