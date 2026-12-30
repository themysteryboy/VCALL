import SwiftUI
import AVFoundation
import CallState

@main @MainActor
final class VCall: NSObject, NSApplicationDelegate {
    private let model = Controller()
    private let popover = NSPopover()
    private var item: NSStatusItem!
    private var timer: Timer?

    static func main() {
        let args = CommandLine.arguments
        if args.count == 3, args[1] == "--check-relay" {
            UserDefaults.standard.setVolatileDomain(["welcomeComplete": true, "english": false],
                                                    forName: UserDefaults.argumentDomain)
            NSApplication.shared.setActivationPolicy(.prohibited)
            Task { @MainActor in
                let controller = Controller()
                let before = Snapshot.read(nil)
                controller.wake.configureRelay(true)
                for _ in 0..<150 where controller.wake.checkingRelay {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                let ready = controller.wake.relayEnabled && controller.wake.relayReady()
                print("Muted pilot and route", ready)
                do { try Offline.render(args[2], using: controller) }
                catch { print(error); controller.wake.configureRelay(false); exit(2) }
                controller.wake.configureRelay(false)
                try? await Task.sleep(for: .milliseconds(300))
                let after = Snapshot.read(nil)
                let same = before.inputName == after.inputName && before.outputName == after.outputName
                print("Default devices unchanged", same)
                exit(ready && same ? 0 : 1)
            }
            RunLoop.main.run()
            return
        }
        if args.count == 3, args[1] == "--soak" {
            do { try Performance.soak(args[2]); return } catch { print(error); exit(1) }
        }
        if args.count >= 6, args[1] == "--check-speaker" {
            do {
                guard let shared = KeywordSpotter(WakePhrase.chat.tokens) else { exit(2) }
                var filter = SpeakerFilter()
                for (index, file) in args.dropFirst(2).enumerated() {
                    var value: VoicePrint?
                    var elapsed: UInt64 = 0
                    let hit = try Offline.checkTurn(file, phrase: "Hey Chat", speaker: filter, shared: shared, measured: {
                        value = $0.signature
                        elapsed = $0.verificationNS
                    }) != nil
                    if index < 3 {
                        guard hit, let value, filter.enroll(value) else {
                            print("Enrollment failed", index, elapsed == 0 ? "keyword" : value == nil ? "unclear" : "inconsistent")
                            exit(1)
                        }
                    } else {
                        print("Trial", index-3, hit ? "pass" : elapsed == 0 ? "miss" : value == nil ? "unclear" : "reject", elapsed)
                    }
                }
                return
            } catch { print(error); exit(2) }
        }
        if args.count == 6, args[1] == "--check-profile" {
            do {
                var examples = [PracticeSample]()
                for file in args[2...4] {
                    _ = try Offline.checkTurn(file, phrase: "Hey Chat", sample: { examples.append($0) })
                }
                guard let tuning = PersonalTuning(examples),
                      try Offline.checkTurn(args[5], phrase: "Hey Chat", tuning: tuning) != nil else { exit(1) }
                print("Personal tuning verified locally")
                return
            } catch { print(error); exit(2) }
        }
        if args.count == 4, args[1] == "--check-turn" {
            do { exit(try Offline.checkTurn(args[2], phrase: args[3]) != nil ? 0 : 1) }
            catch { print(error); exit(2) }
        }
        if args.count == 4, args[1] == "--check-transcript" {
            Task {
                do {
                    guard let pcm = try Offline.checkTurn(args[2], phrase: args[3]) else { exit(1) }
                    print(try await LocalTranscript.recognize(pcm))
                    exit(0)
                } catch { print(error); exit(2) }
            }
            RunLoop.main.run()
            return
        }
        if args.count == 4, args[1] == "--load", ["old", "new", "speaker"].contains(args[2]) {
            do { try Performance.load(args[3], fast: args[2] != "old", speaker: args[2] == "speaker"); return } catch { print(error); exit(1) }
        }
        if args.count == 3, args[1] == "--perf" {
            do { try Performance.run(args[2]); return } catch { print(error); exit(1) }
        }
        if args == [args[0], "--check-idle"] || args == [args[0], "--check-guard"] {
            let checkGuard = args[1] == "--check-guard"
            if checkGuard {
                UserDefaults.standard.setVolatileDomain(["avoidBusyMic": true], forName: UserDefaults.argumentDomain)
            }
            Task { @MainActor in
                let controller = Controller()
                let host = NSHostingController(rootView: Panel(model: controller, dismiss: {}))
                host.sizingOptions = [.preferredContentSize]
                for pass in 0..<2 {
                    for _ in 0..<5 {
                        await controller.poll()
                        guard controller.wake.mode == .off, !controller.wake.listening,
                              controller.lastTest == nil else { exit(1) }
                        try? await Task.sleep(for: .milliseconds(750))
                    }
                    if checkGuard {
                        print("Other mic active", controller.snapshot.otherInput as Any, controller.micGuard.state)
                        guard controller.avoidBusyMic, controller.snapshot.otherInput == false,
                              !controller.micGuard.blocked else { exit(6) }
                    }
                    print("Idle check", pass, controller.phase)
                    guard controller.phase == .ready else { exit(2) }
                    for page in 0...2 {
                        controller.page = page
                        try? await Task.sleep(for: .milliseconds(90))
                        let size = host.view.fittingSize
                        print(page, size)
                        guard size.width == 352, (200...720).contains(size.height) else { exit(3) }
                    }
                    controller.system(.machine, paused: true)
                    controller.system(.display, paused: true)
                    controller.system(.machine, paused: false)
                    guard controller.suspended, controller.phase == .unknown else { exit(4) }
                    controller.system(.display, paused: false)
                    guard !controller.suspended else { exit(5) }
                }
                exit(0)
            }
            NSApplication.shared.setActivationPolicy(.prohibited)
            RunLoop.main.run()
            return
        }
        if args.count == 3 && ["--render", "--render-settings", "--render-speaker"].contains(args[1]) {
            if args[1] != "--render" {
                UserDefaults.standard.setVolatileDomain(["english": false, "cueTiming": "trigger",
                    "avoidBusyMic": true, "welcomeComplete": true], forName: UserDefaults.argumentDomain)
            }
            do {
                if args[1] == "--render-speaker" {
                    let controller = Controller()
                    controller.wake.filterSpeaker(true)
                    guard controller.wake.speaker != nil else { exit(3) }
                    controller.wake.setMode(.voice)
                    guard controller.wake.mode == .off else { exit(4) }
                    try Offline.render(args[2], using: controller)
                    controller.wake.filterSpeaker(false)
                    guard controller.wake.speaker == nil else { exit(5) }
                } else { try Offline.render(args[2], continuous: args[1] == "--render-settings") }
                return
            } catch { print(error); exit(1) }
        }
        if args.count == 5 && args[1] == "--recognize" {
            do {
                let found = try Offline.recognize(args[2], phrase: args[3], level: args[4])
                print(found ? "hit" : "miss")
                exit(found ? 0 : 1)
            } catch { print(error); exit(2) }
        }
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--check-kws" {
            let ok = (try? KeywordSpotter.check(sample: CommandLine.arguments[2])) == true
            print(ok ? "KWS OK: LIGHT UP detected, no wake phrases" : "KWS check failed")
            exit(ok ? 0 : 1)
        }
        if CommandLine.arguments.contains("--check-standby") {
            Task { @MainActor in
                guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
                    print("Mic not authorized. No prompt requested.")
                    exit(2)
                }
                let controller = Controller()
                let wake = controller.wake
                print("Available:", wake.devices.map { $0.kind })
                let dual = CommandLine.arguments.contains("--dual")
                let usePhone = dual || CommandLine.arguments.contains("--phone")
                guard let device = wake.devices.first(where: { $0.kind == (usePhone ? .continuity : .builtIn) }) else {
                    print("Requested input unavailable")
                    exit(3)
                }
                wake.choose(device.id, together: dual, persist: false)
                let expected = wake.plan.map(\.name).sorted()
                guard expected.count == (dual ? 2 : 1) else { exit(3) }
                let before = Snapshot.read(nil)
                wake.setMode(.detect)
                var observed = false
                var stable = true
                for _ in 0..<24 {
                    await controller.poll()
                    let defaults = Snapshot.read(nil)
                    stable = stable && before.inputName == defaults.inputName && before.outputName == defaults.outputName
                    if wake.listening && wake.activeNames.sorted() == expected {
                        let route = Snapshot.ownInput()
                        print(wake.status, "HAL:", route.active as Any, route.name)
                        observed = route.active == true && route.name.components(separatedBy: "、").sorted() == expected
                        if observed { break }
                    }
                    try? await Task.sleep(for: .milliseconds(500))
                }
                print("State:", wake.status, "defaults unchanged:", stable)
                wake.setMode(.off)
                try? await Task.sleep(for: .seconds(1))
                let released = Snapshot.ownInput().active == false
                print("Released:", released)
                exit(observed && stable && released ? 0 : 1)
            }
            RunLoop.main.run()
            return
        }
        if CommandLine.arguments.contains("--check-access") {
            print(PostingAccess.read().summary)
            return
        }
        if CommandLine.arguments.contains("--check") {
            let app = Target.current()
            let s = Snapshot.read(app, checkOthers: true)
            print("Other mic active:", s.otherInput as Any)
            print("ChatGPT:", app != nil, "panel:", s.panel as Any, "audioProcesses:", s.audioProcesses as Any,
                  "input:", s.input as Any, s.inputName, "output:", s.output as Any, s.outputName)
            return
        }
        if CommandLine.arguments.contains("--probe-voice") {
            // Same read-only operation and scoped authorization as the menu-bar button.
            let controller = Controller()
            Task { @MainActor in
                await controller.poll()
                for _ in 0..<4 {
                    guard controller.phase == .settling else { break }
                    try? await Task.sleep(for: .milliseconds(600))
                    await controller.poll()
                }
                await controller.probe(pointed: false)
                print(controller.probeResult ?? "探测未执行，控制权限或状态不符")
                exit(controller.probeResult == nil ? 1 : 0)
            }
            RunLoop.main.run()
            return
        }
        guard !args.dropFirst().contains(where: { $0.hasPrefix("--") }) else { exit(64) }
        let application = NSApplication.shared
        if let id = Bundle.main.bundleIdentifier,
           let other = [id, "local.vcall.desktop", "local.vcall.publicbeta"].flatMap({ NSRunningApplication.runningApplications(withBundleIdentifier: $0) })
            .first(where: { !$0.isTerminated && $0.processIdentifier != getpid() }) {
            let alert = NSAlert()
            alert.messageText = "VCALL 已在运行 · Already running"
            alert.informativeText = other.bundleURL?.path ?? "VCALL"
            alert.runModal()
            return
        }
        let delegate = VCall()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(power(_:)), name: name, object: nil)
        }
        model.refreshRequested = { [weak self] in self?.requestRefresh() }
        model.wake.routeChanged = { [weak self] in
            guard let self, self.model.wake.relaying, !self.model.rest.asleep else { return }
            self.requestRefresh()
        }
        model.restore()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = " VCALL"
        item.button?.imagePosition = .imageLeading
        item.button?.target = self
        item.button?.action = #selector(toggle)
        popover.behavior = .transient
        model.didPost = { [weak self] in self?.schedule(after: 0.1) }
        Task { await refresh() }
    }

    private func schedule(after interval: Double) {
        timer?.invalidate()
        let next = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        next.tolerance = min(0.08, interval * 0.1)
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    @objc private func power(_ event: Notification) {
        switch event.name {
        case NSWorkspace.willSleepNotification: model.system(.machine, paused: true)
        case NSWorkspace.didWakeNotification: model.system(.machine, paused: false)
        case NSWorkspace.screensDidSleepNotification: model.system(.display, paused: true)
        case NSWorkspace.screensDidWakeNotification: model.system(.display, paused: false)
        case NSWorkspace.sessionDidResignActiveNotification: model.system(.session, paused: true)
        case NSWorkspace.sessionDidBecomeActiveNotification: model.system(.session, paused: false)
        default: return
        }
        Task { await refresh() }
    }
    func applicationWillTerminate(_ notification: Notification) { model.wake.configureRelay(false) }

    private var lastIcon = ""
    private var last: CallGate.Phase?
    private var refreshing = false
    private var needsRefresh = false
    private func requestRefresh() {
        if refreshing { needsRefresh = true }
        else { schedule(after: 0.001) }
    }

    func refresh() async {
        guard !refreshing else { needsRefresh = true; return }
        refreshing = true
        defer {
            refreshing = false
            if needsRefresh {
                needsRefresh = false
                if !model.rest.asleep { requestRefresh() }
            }
        }
        timer?.invalidate()
        timer = nil
        if !popover.isShown && !model.needsObservation {
            if last != .unknown || item.button?.title != " VCALL" {
                item.button?.title = " VCALL"
                item.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "VCALL")
                item.button?.toolTip = "VCALL"
                lastIcon = ""
                last = .unknown
            }
            return
        }
        await model.poll(details: popover.isShown && model.page == 2)
        if !model.rest.asleep {
            if !popover.isShown, let date = model.rest.until {
                schedule(after: max(0.1, date.timeIntervalSinceNow))
            } else if let delay = model.wake.nextRelayCheck {
                schedule(after: delay)
            } else if model.awaitingSignals || model.wake.collecting || model.wake.relaying {
                schedule(after: 0.15)
            } else {
                schedule(after: StandbyPolicy.interval(quiet: model.wake.quietStandby,
                    guarded: model.avoidBusyMic || model.wake.relayEnabled,
                    listening: model.wake.listening, visible: popover.isShown))
            }
        }
        let title = " VCALL"
        if item.button?.title != title { item.button?.title = title }
        let icon: String
        switch model.phase {
        case .active: icon = "phone.fill"
        case .starting, .possible: icon = "ellipsis.bubble.fill"
        case .unconfirmed: icon = "exclamationmark.triangle"
        default: icon = model.wake.listening ? "waveform.circle.fill" : "waveform"
        }
        guard last != model.phase || lastIcon != icon else { return }
        last = model.phase
        lastIcon = icon
        item.button?.image = NSImage(systemSymbolName: icon, accessibilityDescription: model.phase.title)
        item.button?.imagePosition = .imageLeading
        item.button?.toolTip = "VCALL · " + model.phase.title
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if item != nil && !popover.isShown { toggle() }
        return false
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        if popover.contentViewController == nil {
            let host = NSHostingController(rootView: Panel(model: model) { [weak self] in self?.popover.performClose(nil) })
            host.sizingOptions = [.preferredContentSize]
            popover.contentViewController = host
        }
        model.refreshPermission()
        model.refreshLogin()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        Task { await refresh() }
    }
}
