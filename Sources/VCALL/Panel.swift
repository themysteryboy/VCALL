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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("english") private var english = Locale.preferredLanguages.first?.hasPrefix("zh") != true
    @AppStorage("welcomeComplete") private var done = false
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
        if wake.mode != .off && model.phase == .ready && model.micGuard.blocked { return t("智能避让","Auto-paused") }
        if wake.collecting { return t("整句练习","Practice") }
        if wake.listening { return wake.mode == .voice ? t("等待唤醒","Listening") : t("仅识别","Practice") }
        if model.phase == .active || model.phase == .starting || model.phase == .unconfirmed { return phase }
        if wake.mode == .off { return t("监听关闭","Off") }
        return model.phase == .ready ? t("等待监听","Waiting") : phase
    }

    private var hint: String {
        if let until = model.rest.until { return t("暂停至 ","Paused until ") + until.formatted(date: .omitted, time: .shortened) }
        if wake.speaker != nil && !wake.speakerAvailable {
            return t("请恢复内置麦和 Hey Chat，关闭整句练习，或关闭声纹筛选。","Use built-in mic, Hey Chat and disable full-sentence practice, or turn off the speaker filter.")
        }
        if wake.relayEnabled && wake.mode == .off {
            return t("先在 ChatGPT 选择 VCALL Voice，然后选择「唤醒 Voice」。","Select VCALL Voice in ChatGPT, then choose Voice here.")
        }
        if wake.collecting { return t("请继续说，停顿后在本机转写。","Keep speaking. Transcription starts after a pause.") }
        if wake.continuous && wake.mode == .off {
            if let error = wake.lastError { return t(error, "Check mic access and device availability.") }
            return t("选「仅识别」练习整句。要通话，请在设置里关闭整句练习。","Choose Practice. Disable full-sentence practice in Settings to use Voice.")
        }
        if wake.continuous && wake.mode == .detect {
            if wake.plan.count != 1 || wake.plan.first?.kind != .builtIn {
                return t("请只选 Mac 内置麦。","Select only the built-in mic.")
            }
            if !model.localTurn || model.suspended {
                return t("等待麦克风空闲，或检查当前通话。","Waiting for an idle mic. Check for active calls.")
            }
            return wake.listening ? t("请连说唤醒词和问题。音频只在本机处理。","Say the phrase and question together. Local only.") :
                t(wake.status,"Preparing the microphone…")
        }
        switch model.phase {
        case .unconfirmed: return t("未观察到接通。请还原 ChatGPT 主窗口，确认没有通话后再重置。","Restore the ChatGPT window. Reset only if no call is running.")
        case .active, .possible: return t("已暂停触发。在 ChatGPT 点结束，或说「请结束通话」。","Triggers paused. End in ChatGPT or ask it to end the call.")
        case .starting: return t("已发送一次快捷键，正在确认接通。","Shortcut sent once. Checking for a call.")
        case .offline: return t("请先打开 ChatGPT 桌面应用。","Open the native ChatGPT app first.")
        case .unknown: return t("无法确认空闲。可在 ChatGPT 手动开关一次 Voice，再查看诊断。","Cannot verify idle. Try starting and ending Voice manually, then check Status.")
        case .settling: return t("确认空闲 2 秒后再允许触发。","Checking for two seconds of inactivity.")
        case .ready: break
        }
        if wake.mode != .off {
            switch model.micGuard.state {
            case .busy: return t("其他应用正在使用麦克风，释放后自动恢复。","Another app is using a mic. Listening will resume automatically.")
            case .unknown: return t("无法确认麦克风占用，已暂停监听。","Paused until mic activity can be verified.")
            case .settling: return t("麦克风空闲两秒后恢复。","Resuming after two seconds of inactivity.")
            case .clear: break
            }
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
        if wake.mode == .detect && wake.speaker?.ready == true { return t("练习已完成。再说一次测试筛选，或切换至唤醒 Voice。","Ready. Test in Practice or select Voice.") }
        if !wake.listening { return t(wake.status,"Preparing the microphone…") }
        if wake.mode == .detect {
            return wake.hits >= 3 ? t("已命中三次。若有误触发，可调至「严格」。","Three hits. Try Strict if you get false triggers.") :
                t("仅本地识别，不会发键。每次等恢复监听再说。","Local only. Wait for listening to resume between attempts.")
        }
        if wake.relayEnabled {
            return t("请连说唤醒词和问题。通话期间继续使用 Mac 内置麦。","Say the phrase and question together. The built-in mic stays on for the call.")
        }
        return t("直接说唤醒词。通话中暂停监听，结束后自动恢复。","Say the phrase. Listening pauses during calls and resumes after.")
    }

    private var signal: String {
        if model.rest.blocked || model.micGuard.blocked { return "pause.circle.fill" }
        switch model.phase {
        case .starting, .possible: return "ellipsis.bubble.fill"
        case .active: return "phone.fill"
        case .unconfirmed: return "exclamationmark.triangle.fill"
        default: return wake.listening ? "waveform.circle.fill" : "waveform"
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Image(systemName: signal).font(.title2.bold()).foregroundStyle(.teal)
                    .frame(width: 26)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? 0 : wake.hits)
                    .transaction { if reduceMotion { $0.disablesAnimations = true } }
                    .accessibilityHidden(true)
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
            case 1:
                ViewThatFits(in: .vertical) {
                    settings.fixedSize(horizontal: false, vertical: true)
                    ScrollView { settings.padding(.trailing, 5) }
                }.frame(maxHeight: 540)
            default: diagnostics
            }
            }
            Divider()
            HStack {
                Text(Bundle.main.object(forInfoDictionaryKey: "VCALLRelease") as? String ?? "Development").foregroundStyle(.secondary)
                Spacer()
                Button(t("退出 VCALL","Quit VCALL")) { NSApp.terminate(nil) }.buttonStyle(.plain)
            }.font(.caption)
        }.padding(18).frame(width: 352).fixedSize(horizontal: false, vertical: true)
        .onChange(of: model.permissionFlow.stage) { old, new in
            // Keep help inline if the user has moved to a system dialog or another app.
            model.accessHelp = old == .waiting && new == .help && NSApp.isActive &&
                NSApp.keyWindow?.isVisible == true &&
                (model.page == 2 || (model.page == 0 && wake.mode == .voice))
        }
        .alert(t("VCALL · 尚未确认授权","VCALL · Access not confirmed"), isPresented: Binding(get: { model.accessHelp }, set: { model.accessHelp = $0 })) {
            Button(t("打开系统设置","Open Settings")) { model.openAccessSettings() }
            Button(t("稍后","Later"), role: .cancel) {}
        } message: {
            Text(t("如果没看到系统弹窗，请点 ＋ 添加当前 VCALL，仅选择 ChatGPT。无需允许控制整台 Mac。",
                   "If macOS didn’t prompt, use + to add this VCALL and select only ChatGPT. Leave full Mac control off."))
        }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 9) {
                Text(wake.phrase.rawValue).font(.system(size: 26, weight: .semibold, design: .rounded))
                    .lineLimit(2).minimumScaleFactor(0.7).textSelection(.enabled)
                Label(currentInputs, systemImage: "mic")
                    .font(.callout).foregroundStyle(.secondary)
                if !wake.relayEnabled && !wake.preferred.isEmpty && !wake.plan.contains(where: { $0.id == wake.preferred }) {
                    Text(t("指定设备不可用","Selected device unavailable")).foregroundStyle(.orange)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
                .background(.teal.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
            Picker("", selection: Binding(get: { wake.mode }, set: { model.change($0) })) {
                Text(t("关闭","Off")).tag(WakeMode.off)
                Text(t("仅识别","Practice")).tag(WakeMode.detect)
                Text(t("唤醒 Voice","Voice")).tag(WakeMode.voice)
                    .disabled(wake.continuous || (wake.speaker != nil && wake.speaker?.ready != true))
            }.pickerStyle(.segmented).labelsHidden().disabled(wake.checkingRelay)
            Text(hint).fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
            if let text = wake.transcript {
                ScrollView { Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(height: 64)
            }
            if let note = wake.turnNote, !(wake.relayEnabled && wake.mode == .off) { Text(note).font(.caption).foregroundStyle(.secondary) }
            if model.phase == .unconfirmed {
                Button(t("确认无通话，恢复待机","No call active · Reset")) { model.confirmIdle() }
            } else if wake.mode == .voice && model.access.mode == .needsTarget {
                permission
            }
            if case .cancelled(let reason) = model.lastTest, wake.mode == .voice {
                Text(t(reason,ShortcutResult.cancelled(reason).english)).foregroundStyle(.orange)
            }
            if let filter = wake.speaker {
                Label(filter.ready ? t("声纹筛选中","Speaker filter active") :
                      t("仅识别 · 单说 Hey Chat","Practice · Say Hey Chat alone") + "  \(filter.samples.count)/3",
                      systemImage: "person.wave.2").foregroundStyle(.teal)
                if wake.speakerRejected {
                    Text(t("声音不清或不匹配，请再试。","Unclear or different voice. Try again.")).font(.caption)
                }
            } else if wake.mode == .detect && !wake.continuous && wake.phrase == .chat && wake.plan.contains(where: { $0.kind == .builtIn }) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Label(t("个人校准","Personal tuning"), systemImage: "slider.horizontal.3")
                        Spacer()
                        Text("\(wake.examples.count) / 3").monospacedDigit()
                    }
                    ProgressView(value: Double(wake.examples.count), total: 3).tint(.teal)
                    Text(t("用内置麦单说三次 Hey Chat。只保存发音节奏和音量。","Say Hey Chat alone three times on the built-in mic. Saves only timing and level."))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button(t("使用这三次练习","Use these three samples")) { wake.savePractice() }
                        .disabled(wake.examples.count != 3)
                }.padding(12).background(.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }
            if wake.mode == .detect && wake.personal != nil {
                Text(t("已保存 · 仅用于内置麦 Hey Chat","Saved for Hey Chat on built-in mic")).font(.caption).foregroundStyle(.teal)
            }
            if let hit = wake.lastHit {
                Text(t("最近命中  ","Last hit  ") + hit).font(.caption).foregroundStyle(.secondary)
            }
            if wake.mode != .off {
                HStack {
                    if wake.mode == .detect && wake.phrase != .chat { Text(t("练习","Practice") + "  \(min(3,wake.hits)) / 3").monospacedDigit() }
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

    private var cueControls: some View {
        @Bindable var sound = model.sounds
        return VStack(alignment: .leading, spacing: 7) {
            Picker(t("提示音","Cue"), selection: $sound.timing) {
                Text(t("关闭","Off")).tag(CuePlayer.Timing.off)
                Text(t("发送快捷键时","Shortcut sent")).tag(CuePlayer.Timing.trigger)
                Text(t("检测到接通时","Call detected")).tag(CuePlayer.Timing.connected)
            }
            if sound.timing != .off {
                HStack {
                    Picker(t("音效","Sound"), selection: $sound.tone) {
                        ForEach([CuePlayer.Tone.pop, .tink, .morse], id: \.self) { tone in
                            Text(tone.rawValue).tag(tone)
                        }
                        if sound.hasCustom || sound.tone == .custom {
                            Text(t("自定义","Custom")).tag(CuePlayer.Tone.custom)
                        }
                    }.labelsHidden()
                    Button(t("试听","Play")) { sound.play(at: sound.timing) }
                        .disabled(wake.mode != .off || model.suspended || model.phase != .ready && model.phase != .offline)
                    Button(t("导入","Import")) { sound.chooseFile() }
                    if sound.hasCustom {
                        Button { sound.remove() } label: { Image(systemName: "trash") }
                            .help(t("移除导入的副本","Remove imported copy"))
                    }
                }
                Text(sound.failed ? t("音效不可用，请检查格式或重新导入。","Sound unavailable. Check format or import again.") :
                    t("关闭监听后试听。WAV / AIFF，≤ 1 秒，≤ 512 KB。","Turn listening off to preview. WAV / AIFF ≤ 1 s, ≤ 512 KB."))
                    .font(.caption).foregroundStyle(sound.failed ? Color.orange : Color.secondary)
            }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            if wake.relayEnabled {
                Label(t("待机与通话 · Mac 内置麦","Standby and calls · Built-in mic"), systemImage: "mic.fill")
            } else {
                Picker(t("待机输入","Standby"), selection: Binding(get: { wake.preferred }, set: { wake.choose($0) })) {
                    Text(t("Mac 内置麦","Built-in mic")).tag("")
                    if !wake.preferred.isEmpty && !wake.devices.contains(where: { $0.id == wake.preferred }) {
                        Text(t("设备离线","Disconnected")).tag(wake.preferred)
                    }
                    ForEach(wake.devices) { device in Text(device.name).tag(device.id) }
                }
                .disabled(wake.speaker != nil)
                if wake.devices.contains(where: { $0.id == wake.preferred && $0.kind == .continuity }) {
                    Toggle(t("同时监听 Mac 内置麦","Include the built-in mic"), isOn: Binding(get: { wake.includeMac }, set: { wake.choose(wake.preferred, together: $0) }))
                }
                Text(t("只影响待机。选蓝牙麦可能降低播放音质。","Standby only. Bluetooth input can reduce playback quality.")).font(.caption).foregroundStyle(.secondary)
            }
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
                    .disabled(wake.speaker != nil || WakePhrase.parse(model.draft) == nil)
            }
            Picker(t("灵敏度","Sensitivity"), selection: Binding(get: { wake.sensitivity }, set: { wake.tune($0) })) {
                Text(t("严格","Strict")).tag(Sensitivity.strict)
                Text(t("均衡","Balanced")).tag(Sensitivity.balanced)
                Text(t("灵敏","Sensitive")).tag(Sensitivity.sensitive)
            }.pickerStyle(.segmented)
            Divider()
            if !wake.continuous {
                Toggle(t("连续唤醒 · 实验性","Continuous Voice · Beta"), isOn: Binding(
                    get: { wake.relayEnabled },
                    set: { enabled in
                        model.sounds.stop()
                        wake.configureRelay(enabled)
                        model.saveMode()
                    }))
                    .disabled(wake.checkingRelay || wake.mode != .off || model.phase == .active || model.phase == .starting)
                if wake.checkingRelay {
                    Text(t("正在验证音频通路…","Checking the audio path…")).font(.caption)
                } else if wake.setupError {
                    Text(t("自检失败。检查系统音频权限和内置扬声器 48 kHz 格式，再重试。","Check system audio access and built-in 48 kHz output, then retry.")).font(.caption).foregroundStyle(.orange)
                }
                Text(wake.relayEnabled ?
                    t("在 ChatGPT 选 VCALL Voice，再回首页选「唤醒 Voice」。关闭前请先选回原麦。","Choose VCALL Voice in ChatGPT, then Voice on Home. Restore the original mic before disabling.") :
                    t("可直接连说问题。仅本次运行，需系统音频权限。","Ask in one breath. Requires system audio access for this run."))
                    .font(.caption).fixedSize(horizontal: false, vertical: true)
                Text(t("接通后共享唤醒词及后续原声。此输入对其他应用可见。请用耳机，勿用于私密通话。","Shares the wake phrase and live speech via an input accessible to other apps. Use headphones. Avoid private calls."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !wake.relayEnabled {
                Toggle(t("其他应用使用麦克风时暂停监听","Pause when other apps use a mic"), isOn: $model.avoidBusyMic)
                Toggle(t("整句练习（本机英文转写）","Full-sentence practice (English)"), isOn: Binding(get: { wake.continuous }, set: { wake.continuous = $0 }))
                    .disabled(wake.speaker != nil || wake.mode != .off || wake.checkingRelay)
                if wake.continuous {
                    Text(t("仅识别模式。使用 Mac 内置麦和系统已有的英文模型，文字显示 15 秒，不发送。","Practice only. Uses the built-in mic and installed US English model. Text disappears after 15 seconds. Nothing is sent."))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if !wake.continuous { cueControls }
            } else {
                Toggle(t("兼容时序（首字缺失时开启）","Compatibility timing for clipped starts"),
                       isOn: Binding(get: { wake.compatibleTiming }, set: { wake.compatibleTiming = $0 }))
                    .disabled(wake.mode != .off)
                Text(t("自动避让其他录音应用 · 提示音关闭","Other recording apps pause streaming · Cues off")).font(.caption)
            }
            Divider()
            Toggle(t("声纹筛选 · 实验","Speaker filter · Beta"), isOn: Binding(
                get: { wake.speaker != nil }, set: { wake.filterSpeaker($0); model.saveMode() }))
                .disabled(wake.mode != .off || (wake.speaker == nil && !wake.speakerAvailable))
            Text(t("内置麦 · Hey Chat · 仅识别练习三次。关闭筛选或退出即清除。不能用于身份认证。",
                   "Built-in mic · Practice Hey Chat 3 times. Off switch or quit clears templates. Not authentication."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle(t("唤醒时展开最小化的 ChatGPT","Restore minimized ChatGPT on wake"),
                   isOn: Binding(get: { wake.restoreWindow }, set: { wake.restoreWindow = $0 }))
                .disabled(wake.mode != .off || (!wake.restoreWindow && model.access.mode != .targeted))
            Text(t("实验功能 · 仅限单窗口，可能改变前台焦点。","Experimental · Single window only. May change focus."))
                .font(.caption).foregroundStyle(.secondary)
            if wake.personal != nil {
                HStack {
                    Label(t("已保存个人校准","Personal tuning saved"), systemImage: "checkmark.circle")
                    Spacer()
                    Button(t("删除","Forget")) { wake.forgetPractice() }.disabled(wake.mode == .voice)
                }
            }
            Toggle(t("下次启动恢复监听模式","Restore mode on launch"), isOn: Binding(get: { model.remember }, set: { model.remember = $0 })).disabled(wake.continuous || wake.relayEnabled || wake.speaker != nil)
            Toggle(t("登录时启动","Launch at login"), isOn: Binding(get: { model.login == .enabled }, set: { model.loginChange($0) }))
            if model.loginFailed || model.login == .requiresApproval {
                Text(t("请将应用移至应用程序目录并检查登录项。","Check Applications and Login Items.")).foregroundStyle(.orange).font(.caption)
            }
            Toggle("English", isOn: $english)
        }
    }

    private var permission: some View {
        VStack(alignment: .leading, spacing: 7) {
            if model.permissionFlow.stage == .waiting {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(t("已请求，等待 macOS 授权…","Requested. Waiting for macOS…"))
                }
            } else {
                if model.permissionFlow.stage == .help {
                    Label(t("当前版本尚未获准","This build still needs access"),
                          systemImage: "exclamationmark.circle").foregroundStyle(.orange)
                    Text(t("没弹窗？在系统设置点 ＋，添加当前 VCALL，仅选择 ChatGPT。旧版的 Always 可能不适用。",
                           "No prompt? Use + in System Settings to add this VCALL and choose only ChatGPT. An older copy may already say Always."))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(t("打开系统设置","Open Settings")) { model.openAccessSettings() }
                            .buttonStyle(.borderedProminent)
                        Button(t("定位当前版本","Show in Finder")) {
                            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                        }
                    }
                    Text("Privacy & Security → System & App Protection Override")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if model.settingsFailed {
                        Text(t("请手动打开系统设置。","Please open System Settings manually."))
                    }
                }
                Button(model.permissionFlow.stage == .help ? t("再次请求","Request again") :
                       t("请求仅控制 ChatGPT","Request ChatGPT access")) {
                    model.requestPermission()
                }.disabled(!model.canRequest)
                if !model.canRequest {
                    Text(model.phase == .offline ? t("请先打开 ChatGPT。","Open ChatGPT first.") :
                        t("请等待 ChatGPT 空闲。","Wait until ChatGPT is idle.")).font(.caption)
                }
            }
        }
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
            } else {
                Text(t("未获得限定授权，自动发键停用。请勿扩大权限。","Scoped access unavailable. Automatic keys disabled. Do not broaden access."))
            }
            if let result = model.lastTest {
                Text(t(model.testLabel + " · " + result.label, result.english)).font(.caption)
            }
            if let key = model.keyMS {
                VStack(alignment: .leading, spacing: 3) {
                    if let release = model.releaseMS { Text(t("命中 → 释放麦克风","Hit → mic release") + "  \(release) ms") }
                    Text(t("命中 → 发送快捷键","Hit → shortcut") + "  \(key) ms")
                    if let relay = model.relayMS {
                        Text(t("命中 → 本机开始转送","Hit → local relay started") + "  \(relay) ms")
                    }
                    if let observed = model.observedMS {
                        Text(t("发键 → 观察到双信号","Shortcut → both signals") + "  \(observed) ms")
                    }
                }.font(.caption).monospacedDigit()
            }
            if let issue = wake.relayProblem {
                Text(issue).font(.caption).foregroundStyle(.orange)
            }
            if let error = wake.lastError { Text(t(error,"Check microphone access, device and model.")).foregroundStyle(.orange) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
