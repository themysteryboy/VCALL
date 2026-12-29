![VCALL — Hey Chat](Assets/banner.svg)

Say **Hey Chat** to start Voice in the official ChatGPT app on your Mac. VCALL detects the wake word locally. No API key needed.

**[Download for Apple Silicon (DMG)](https://github.com/themysteryboy/VCALL/releases/download/v0.13.0-beta/VCALL-0.13.0-beta-arm64.dmg)** · [0.13.0 beta & SHA-256](https://github.com/themysteryboy/VCALL/releases/tag/v0.13.0-beta) · [简体中文](README.zh-CN.md)

## Install

Drag VCALL to **Applications** and open it. This beta targets macOS 27.3 and hasn’t been notarized by Apple. If macOS blocks it, keep protections on and use the source build below.

1. **Test ChatGPT.** Keep its main window open and unminimized. Press **Control–Shift–V** to start Voice, then end the call.
2. **Try the wake word.** Open VCALL in the menu bar. Choose **Built-in mic** and **Practice**, allow microphone access and say **Hey Chat** three times. Practice won’t start a call.
3. **Start talking.** In **Status**, allow control of **ChatGPT only**. Select **Voice** and say **Hey Chat**. End the call in ChatGPT. VCALL resumes listening automatically.

Listening keeps the mic active. VCALL never saves or uploads standby audio. Turn listening off during private conversations to avoid accidental calls.

**Continuous Voice (experimental)** lets you ask “Hey Chat, what does shawty mean?” in one breath. With listening off, enable Continuous Voice in Settings, select **VCALL Voice** in ChatGPT, then choose Voice in VCALL. Use the built-in Mac mic and headphones. If the first word gets clipped, turn listening off and enable compatibility timing.

This mode requires system audio access. The wake phrase and live speech pass through a local input other apps can access. Avoid sensitive calls. Restore the original mic in ChatGPT before disabling. [Privacy details](PRIVACY.md)

<details>
<summary>Setup demo</summary>

<img src="Assets/tour.gif" width="352" alt="VCALL setup and microphone selection">

</details>

<details>
<summary>Voice won’t start?</summary>

- Restore the ChatGPT window and check **Control–Shift–V** again.
- No permission prompt? Check **System Settings → Privacy & Security → System & App Protection Override**. If only full control is available, stay in Practice.
- If the call state is unclear, check ChatGPT before resetting VCALL. Quitting VCALL won’t end a call.

</details>

<details>
<summary>Build from source</summary>

Use Swift 6, Python 3 and the macOS 27.3 SDK. From the repository root, run

```sh
./Tools/verify.sh
open Delivery/0.13.0/VCALL.app
```

With an older SDK, try `VCALL_PRACTICE_ONLY=1 ./Tools/verify.sh` for local practice without automatic calls.

</details>

[Privacy](PRIVACY.md) · [Benchmarks](PERFORMANCE.md) · [Contribute](CONTRIBUTING.md) · [Dependencies](THIRD_PARTY.md) · [MIT © Rui](LICENSE)
