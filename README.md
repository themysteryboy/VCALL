![VCALL — Hey Chat](Assets/banner.svg)

Say **Hey Chat** to start Voice in the official ChatGPT app on your Mac. VCALL detects the wake word locally. No API key needed.

**[Download v0.14.0-alpha.3 for Apple silicon](https://github.com/themysteryboy/VCALL/releases/download/v0.14.0-alpha.3/VCALL-0.14.0-alpha.3-arm64.dmg)** · Pre-release · [Published builds](https://github.com/themysteryboy/VCALL/releases) · [简体中文](README.zh-CN.md)

Quit other builds first. Preferences and permissions are separate. In Practice, use the built-in mic and say Hey Chat three times. Save the timing and level profile on the Wake page. Forget it in Settings. To try restoring a single minimized window, turn listening off and grant ChatGPT-only control. Restoration can change focus.

**Experimental speaker filter** — Turn listening off. Use the built-in mic, Hey Chat and disable full-sentence practice. Enable Speaker filter in Settings and practice alone until 3/3. Disabling the filter or quitting clears templates. Automatic mode restoration is suspended. Expect misses and false accepts, including replays. Noise reduction affects detection only. Voice receives the original sound.

## Install

Drag VCALL to **Applications** and open it. This preview targets macOS 27.3 and hasn’t been notarized by Apple. If macOS blocks it, keep protections on and use the source build below.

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
- No prompt? In Status, use **Show in Finder** to locate this copy and **Open Settings** to add it with **+**. Choose only ChatGPT under **System Settings → Privacy & Security → System & App Protection Override**. If only full control is available, stay in Practice.
- If the call state is unclear, check ChatGPT before resetting VCALL. Quitting VCALL won’t end a call.

</details>

<details>
<summary>Build from source</summary>

Use Swift 6, Python 3 and the macOS 27.3 SDK. From the repository root, run

```sh
./Tools/verify.sh
open Delivery/0.14.0-alpha.3/VCALL.app
```

With an older SDK, try `VCALL_PRACTICE_ONLY=1 ./Tools/verify.sh` for local practice without automatic calls.

</details>

[Privacy](PRIVACY.md) · [Benchmarks](PERFORMANCE.md) · [Contribute](CONTRIBUTING.md) · [Dependencies](THIRD_PARTY.md) · [MIT © Rui](LICENSE)
