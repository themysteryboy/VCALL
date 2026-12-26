import SwiftUI
import CallState

extension CallGate.Phase {
    var title: String {
        switch self {
        case .offline: "ChatGPT 未运行"
        case .unknown: "无法确认状态"
        case .settling: "正在确认空闲"
        case .ready: "待机"
        case .starting: "等待接通"
        case .possible: "检测到语音活动"
        case .active: "推测通话中"
        case .unconfirmed: "未确认接通"
        }
    }


}

private extension ShortcutResult {
    var english: String {
        switch self {
        case .cancelled(let reason): reason.contains("还原") ? "Restore the ChatGPT window." : "Cancelled before sending the shortcut."
        case .attempted: "Sent once. Waiting for Voice."
        case .partial: "Only one signal detected."
        case .detected: "Panel and microphone detected."
        case .idleAfterDetection: "Returned to idle after a call."
        case .timeout: "Call not confirmed. No retry."
        case .targetChanged: "ChatGPT changed or quit."
        }
    }
    var label: String {
        switch self {
        case .cancelled(let reason): "未发键 · " + reason
        case .attempted: "已尝试发键，等待信号"
        case .partial: "已尝试发键，仅观察到单项信号"
        case .detected: "已观察到面板和麦克风同时活动"
        case .idleAfterDetection: "面板和麦克风曾同时活动，已恢复空闲"
        case .timeout: "已尝试发键，超时未确认接通"
        case .targetChanged: "ChatGPT 进程变化，停止判断"
        }
    }
}

struct Panel: View {
    @Bindable var model: Controller
    @AppStorage("english") private var english = Locale.preferredLanguages.first?.hasPrefix("zh") != true
    @AppStorage("welcomeComplete") private var done = false
    @AppStorage("cue") private var cue = false
    let dismiss: () -> Void
    private var wake: WakeListener { model.wake }
    private func t(_ zh: String, _ en: String) -> String { english ? en : zh }
    private var phase: String {
        if !english { return model.phase.title }
        switch model.phase {
        case .active: return "Likely in a call"
        case .starting: return "Connecting"
        case .ready: return "Idle"
        case .offline: return "ChatGPT offline"
        case .unconfirmed: return "Unconfirmed"
        case .settling: return "Checking"
        case .unknown: return "Unknown"
        case .possible: return "Voice activity"
        }
    }

    private var currentInputs: String {
        let names = wake.listening ? wake.activeNames : wake.plan.map(\.name)
        return names.isEmpty ? t("未连接","Unavailable") : names.joined(separator: " + ")
    }
    private var headline: String {
        if model.rest.until != nil { return t("已暂停","Paused") }
        if wake.listening { return wake.mode == .voice ? t("等待唤醒","Listening") : t("仅识别","Practice") }
        if model.phase == .active || model.phase == .starting || model.phase == .unconfirmed { return phase }
        if wake.mode == .off { return t("监听关闭","Off") }
        return model.phase == .ready ? t("等待监听","Waiting") : phase
    }

    private var hint: String {
        if let until = model.rest.until { return t("暂停至 ","Paused until ") + until.formatted(date: .omitted, time: .shortened) }
        switch model.phase {
        case .unconfirmed: return t("未观察到接通。请还原 ChatGPT 主窗口，确认没有通话后再重置。","Restore the ChatGPT window. Reset only if no call is running.")
        case .active, .possible: return t("已暂停触发。在 ChatGPT 点结束，或说「请结束通话」。","Triggers paused. End in ChatGPT or ask it to end the call.")
        case .starting: return t("已发送一次快捷键，正在确认接通。","Shortcut sent once. Checking for a call.")
        case .offline: return t("请先打开 ChatGPT 桌面应用。","Open the native ChatGPT app first.")
        case .unknown: return t("无法确认空闲。可在 ChatGPT 手动开关一次 Voice，再查看诊断。","Cannot verify idle. Try starting and ending Voice manually, then check Status.")
        case .settling: return t("确认空闲 2 秒后再允许触发。","Checking for two seconds of inactivity.")
        case .ready: break
        }
        if wake.mode == .off {
            if let error = wake.lastError { return t(error + "。请检查麦克风权限和设备。","Check microphone access and device availability.") }
            return t("先选「仅识别」试说三次。准备通话时，确认 ChatGPT 的 Voice 热键为 ⌃⇧V。","Try Practice three times. Set the ChatGPT Voice hotkey to ⌃⇧V before enabling Voice.")
        }
        if wake.mode == .voice && model.access.mode != .targeted {
            return t("需要仅控制 ChatGPT 的权限。请查看「诊断」。","Check Status for ChatGPT-only control access.")
        }
        if wake.plan.isEmpty { return t("请在设置中选择可用的待机麦克风。","Choose an available input in Settings.") }
        if !model.snapshot.hasInput || (wake.mode == .voice && !model.snapshot.hasOutput) {
            return t("请检查系统音频设备。","Check system audio devices.")
        }
        if !wake.listening { return t(wake.status,"Preparing the microphone…") }
        if wake.mode == .detect {
            return wake.hits >= 3 ? t("已命中三次。若有误触发，可调至「严格」。","Three hits. Try Strict if you get false triggers.") :
                t("仅本地识别，不会发键。每次等恢复监听再说。","Local only. Wait for listening to resume between attempts.")
        }
        return t("直接说唤醒词。通话中暂停监听，结束后自动恢复。","Say the phrase. Listening pauses during calls and resumes after.")
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Image(systemName: "waveform").font(.title2.bold()).foregroundStyle(.teal)
                Text("VCALL").font(.system(.title3, design: .rounded, weight: .bold))
                Spacer()
                Circle().fill(wake.listening ? Color.mint : model.phase == .unconfirmed ? .orange : .secondary).frame(width: 8, height: 8)
                Text(headline).font(.callout.weight(.medium))
            }
            Picker("", selection: $model.page) {
                Text(t("唤醒","Wake")).tag(0)
                Text(t("设置","Settings")).tag(1)
                Text(t("诊断","Status")).tag(2)
            }.labelsHidden().pickerStyle(.segmented)
            if !done && model.page == 0 {
                VStack(alignment: .leading, spacing: 9) {
                    Text(t("首次设置","Get started")).font(.headline)
                    Text(t("1. 打开 ChatGPT 并保持主窗口展开，确认 ⌃⇧V 能启动 Voice。","1. Open ChatGPT. Keep its window restored and check that ⌃⇧V starts Voice."))
                    Text(t("2. 选「仅识别」并允许麦克风。试说 Hey Chat。","2. Choose Practice, allow microphone access and say Hey Chat."))
                    Text(t("3. 在诊断中仅授权 ChatGPT。选「唤醒 Voice」后会发起真实通话。","3. In Status, allow control of ChatGPT only. Voice mode can start real calls."))
                    Button(t("开始设置","Continue")) { done = true }.buttonStyle(.borderedProminent)
                }.fixedSize(horizontal: false, vertical: true)
            } else {
            switch model.page {
            case 0: home
            case 1: settings
            default: diagnostics
            }
            }
            Divider()
            HStack {
                Text("0.10.0 beta").foregroundStyle(.secondary)
                Spacer()
                Button(t("退出 VCALL","Quit VCALL")) { NSApp.terminate(nil) }.buttonStyle(.plain)
            }.font(.caption)
        }.padding(18).frame(width: 352).fixedSize(horizontal: false, vertical: true)
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 9) {
                Text(wake.phrase.rawValue).font(.system(size: 26, weight: .semibold, design: .rounded))
                    .lineLimit(2).minimumScaleFactor(0.7).textSelection(.enabled)
                Label(currentInputs, systemImage: "mic")
                    .font(.callout).foregroundStyle(.secondary)
                if !wake.preferred.isEmpty && !wake.plan.contains(where: { $0.id == wake.preferred }) {
                    Text(t("指定设备不可用","Selected device unavailable")).foregroundStyle(.orange)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
                .background(.teal.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
            Picker("", selection: Binding(get: { wake.mode }, set: { model.change($0) })) {
                Text(t("关闭","Off")).tag(WakeMode.off)
                Text(t("仅识别","Practice")).tag(WakeMode.detect)
                Text(t("唤醒 Voice","Voice")).tag(WakeMode.voice)
            }.pickerStyle(.segmented).labelsHidden()
            Text(hint).fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
            if model.phase == .unconfirmed {
                Button(t("确认无通话，恢复待机","No call active · Reset")) { model.confirmIdle() }
            } else if wake.mode == .voice && model.access.mode == .needsTarget {
                permission
            }
            if case .cancelled(let reason) = model.lastTest, wake.mode == .voice {
                Text(t(reason,ShortcutResult.cancelled(reason).english)).foregroundStyle(.orange)
            }
            if let hit = wake.lastHit {
                Text(t("最近命中  ","Last hit  ") + hit).font(.caption).foregroundStyle(.secondary)
            }
            if wake.mode != .off {
                HStack {
                    if wake.mode == .detect { Text(t("练习","Practice") + "  \(min(3,wake.hits)) / 3").monospacedDigit() }
                    Spacer()
                    if model.rest.until != nil {
                        Button(t("恢复监听","Resume")) { model.pause(nil) }
                    } else {
                        Menu(t("暂停监听","Pause")) {
                            ForEach([15,30,60], id: \.self) { n in
                                Button("\(n)" + t(" 分钟"," min")) { model.pause(n) }
                            }
                        }.fixedSize()
                    }
                }
            }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(t("待机输入","Standby"), selection: Binding(get: { wake.preferred }, set: { wake.choose($0) })) {
                Text(t("Mac 内置麦","Built-in mic")).tag("")
                if !wake.preferred.isEmpty && !wake.devices.contains(where: { $0.id == wake.preferred }) {
                    Text(t("设备离线","Disconnected")).tag(wake.preferred)
                }
                ForEach(wake.devices) { device in Text(device.name).tag(device.id) }
            }
            if wake.devices.contains(where: { $0.id == wake.preferred && $0.kind == .continuity }) {
                Toggle(t("同时监听 Mac 内置麦","Include the built-in mic"), isOn: Binding(get: { wake.includeMac }, set: { wake.choose(wake.preferred, together: $0) }))
            }
            Text(t("只影响待机。选蓝牙麦可能降低播放音质。","Standby only. Bluetooth input can reduce playback quality.")).font(.caption).foregroundStyle(.secondary)
            Divider()
            HStack {
                Text(t("唤醒词","Phrase"))
                Spacer()
                Text(wake.phrase.rawValue).lineLimit(1)
                Button(t("重置","Reset")) { wake.select(.chat); model.draft = "" }
                    .disabled(wake.phrase == .chat)
            }
            HStack {
                TextField(t("2–4 个英文单词，至少 6 个字母","2–4 words, 6+ English letters"), text: $model.draft)
                Button(t("应用","Apply")) { if let phrase = WakePhrase.parse(model.draft) { wake.select(phrase); model.draft = "" } }
                    .disabled(WakePhrase.parse(model.draft) == nil)
            }
            Picker(t("灵敏度","Sensitivity"), selection: Binding(get: { wake.sensitivity }, set: { wake.tune($0) })) {
                Text(t("严格","Strict")).tag(Sensitivity.strict)
                Text(t("均衡","Balanced")).tag(Sensitivity.balanced)
                Text(t("灵敏","Sensitive")).tag(Sensitivity.sensitive)
            }.pickerStyle(.segmented)
            Divider()
            Toggle(t("检测到接通时提示音","Play a cue on call detection"), isOn: $cue)
            Toggle(t("下次启动恢复监听模式","Restore mode on launch"), isOn: Binding(get: { model.remember }, set: { model.remember = $0 }))
            Toggle(t("登录时启动","Launch at login"), isOn: Binding(get: { model.login == .enabled }, set: { model.loginChange($0) }))
            if model.loginFailed || model.login == .requiresApproval {
                Text(t("请将应用移至应用程序目录并检查登录项。","Check Applications and Login Items.")).foregroundStyle(.orange).font(.caption)
            }
            Toggle("English", isOn: $english)
        }
    }

    private var permission: some View {
        Button(t("请求仅控制 ChatGPT","Request ChatGPT access")) { model.requestPermission() }.disabled(!model.canRequest)
    }

    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent("ChatGPT", value: phase)
            LabeledContent(t("面板 / 麦克风","Panel / Mic"), value: [model.snapshot.panel, model.snapshot.input].map { $0.map { $0 ? "●" : "○" } ?? "?" }.joined(separator: "   /   "))
            if !wake.formats.isEmpty {
                LabeledContent(t("待机采样 / 每块", "Standby / block"), value: wake.formats.values.sorted().joined(separator: " + ")).font(.caption)
            }
            Label(model.snapshot.inputName, systemImage: "mic")
            Label(model.snapshot.outputName, systemImage: "speaker.wave.2")
            Text(t("显示 ChatGPT 活动设备，空闲时显示系统默认。","ChatGPT devices when active, system defaults otherwise.")).font(.caption).foregroundStyle(.secondary)
            Divider()
            if model.access.mode == .targeted {
                Label(t("仅 ChatGPT · ⌃⇧V","ChatGPT only · ⌃⇧V"), systemImage: "checkmark.shield")
                HStack {
                    Button(t("前台测试","Foreground")) { Task { await model.testShortcut(dismiss: dismiss) } }
                    Button(t("Finder 后台测试","From Finder")) { Task { await model.testShortcut(.finderTest, dismiss: dismiss) } }
                }.disabled(model.phase != .ready || model.probing || model.suspended || wake.mode != .off)
                Text(t("测试会真实呼叫。请先关闭监听并切至对应应用。","Tests start real calls. Turn listening off and focus the indicated app.")).font(.caption)
            } else if model.access.mode == .needsTarget {
                permission
                Text(t("若未弹窗，请在系统的保护覆盖设置中仅允许 ChatGPT。","If no prompt appears, allow only ChatGPT in System & App Protection Override.")).font(.caption)
            } else {
                Text(t("未获得限定授权，自动发键停用。请勿扩大权限。","Scoped access unavailable. Automatic keys disabled. Do not broaden access."))
            }
            if let result = model.lastTest {
                Text(t(model.testLabel + " · " + result.label, result.english)).font(.caption)
            }
            if let release = model.releaseMS, let key = model.keyMS {
                VStack(alignment: .leading, spacing: 3) {
                    Text(t("命中 → 释放麦克风","Hit → mic release") + "  \(release) ms")
                    Text(t("命中 → 发送快捷键","Hit → shortcut") + "  \(key) ms")
                    if let observed = model.observedMS {
                        Text(t("发键 → 观察到双信号","Shortcut → both signals") + "  \(observed) ms")
                    }
                }.font(.caption).monospacedDigit()
            }
            if let error = wake.lastError { Text(t(error,"Check microphone access, device and model.")).foregroundStyle(.orange) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
