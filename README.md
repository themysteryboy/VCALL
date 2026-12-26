![VCALL — Hey Chat](Assets/banner.svg)

[简体中文](README.zh-CN.md) · [Privacy](PRIVACY.md) · [Benchmarks](PERFORMANCE.md) · [Release notes](CHANGELOG.md)

**[Download for Apple Silicon · 0.10.0 beta (DMG)](https://github.com/themysteryboy/VCALL/releases/download/v0.10.0-beta/VCALL-0.10.0-beta-arm64.dmg)** · [Release notes & SHA-256](https://github.com/themysteryboy/VCALL/releases/tag/v0.10.0-beta)

Open the DMG, drag VCALL to Applications, then launch it from there. This beta uses an ad hoc signature and has no Apple notarization. If macOS blocks it, keep protections enabled and [build from source](#install).

Say **Hey Chat** to start a voice conversation in the official ChatGPT desktop app. VCALL listens locally on a microphone you choose, stops its own capture during a call and resumes after ChatGPT appears idle. No API key, browser or separate voice service. ChatGPT account access and usage limits still apply.

<img src="Assets/tour.gif" width="352" alt="Setup and microphone settings in VCALL">

## Before you start

- Full Voice triggering targets Apple Silicon, macOS 27.3. Only source builds require the matching SDK, Swift 6 and Python 3. Other configurations are unverified.
- Open the official ChatGPT app. Check that **Control–Shift–V** starts Voice and end the test call. Keep the main window restored. VCALL cannot validate your shortcut mapping.
- This is an independent project. ChatGPT UI changes may affect detection. There is no official call-state integration.

## Install

From the repository root, run the following commands. The first build downloads pinned dependencies and verifies SHA-256 checksums. The resulting app has a local ad hoc signature.

```sh
./Tools/verify.sh
open Delivery/0.10.0/VCALL.app
```

With an older SDK, try `VCALL_PRACTICE_ONLY=1 ./Tools/verify.sh` for a build without automatic shortcuts. The deployment floor is macOS 14.2. Local practice still requires ChatGPT to be running and observably idle. Do not disable system protections.

## First conversation

1. Open VCALL in the menu bar. Click **Continue**. Listening is off by default.
2. In Settings, select **Built-in mic** to keep Bluetooth headphones free during standby. In Wake, choose **Practice** and allow microphone access. Wait for listening and try **Hey Chat** three times. Practice never sends a shortcut.
3. In Status, grant control of **ChatGPT only**. If no prompt appears, check System Settings → Privacy & Security → System & App Protection Override. If only broad access is available, stay in Practice.
4. Select **Voice**. Say **Hey Chat** once and wait for the official voice panel. End in ChatGPT. VCALL requires both signals to stay idle for at least two seconds before rearming.

## Everyday use

- Choose a distinct phrase of 2–4 English words, 6 or more letters, up to 40 characters including spaces. Reset returns to Hey Chat. Try Strict for false triggers. Similar sounds such as “Hey Chad” can still trigger calls.
- Pause for 15, 30 or 60 minutes. Launch at login, restoring the previous mode and the optional cue are separate opt-ins. Use a stable app location before enabling login.
- A missing selected input falls back to the built-in mic when available. ChatGPT controls the live route. Bluetooth quality during calls may change.
- Unknown state blocks activation. Try a manual Voice call and end it. If a launch is unconfirmed, verify that no call is running before resetting. VCALL will not retry automatically.
- To uninstall, disable login launch, quit and remove the app. Revoke permissions in System Settings. Quitting VCALL does not end a ChatGPT call.

[Contributing and roadmap](CONTRIBUTING.md) · [Dependency inventory](THIRD_PARTY.md)

[MIT License](LICENSE) · Copyright © 2026 Rui. Third-party components retain their own licenses.
