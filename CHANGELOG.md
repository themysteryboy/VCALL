# 0.13.0 · Performance beta

- Continuous Voice now follows aggregate activity notifications. A second fresh check still gates audio. Compatibility timing restores the previous confirmation and padding if Voice misses the beginning.
- Use a smaller standby ring and allocate the live queue on detection. Preview an isolated phrase in a quiet room while retaining the regular verification path.
- Move device discovery and the continuous-mode window check off the UI thread. Coalesce refreshes and request device labels only for diagnostics. The timing shown in Status ends at local output startup.
- See [measurements](PERFORMANCE.md). End-to-end testing with ChatGPT Voice on this version is pending.

# 0.12.0 · Local beta

Continuous Voice is opt-in per run. Enable it with listening off, select VCALL Voice in ChatGPT, then choose Voice in VCALL. The built-in microphone captures both the first phrase and follow-ups. A bounded queue preserves the opening question during launch. The relay shortens long quiet gaps to reduce delay. Only wake-triggered calls receive audio. Restore your original ChatGPT input before disabling. See [privacy limitations](PRIVACY.md). Official Voice end-to-end testing is pending.

# 0.11.2 · Local preview

Optional full-sentence practice uses the installed Apple English speech model on macOS 26 or later. It shows the first utterance locally for 15 seconds. Turn this option off for the regular Voice shortcut. Voice cannot receive buffered speech in this build. No additional driver or audio routing changes are needed.

# v0.11.0-beta · Local candidate

- Settings can pause listening when another app uses any microphone. When enabled, an unknown reading blocks activation. Two seconds of observed inactivity allow listening to resume if other checks pass.
- Choose a cue when the shortcut is sent or when a call is detected. Shortcut feedback does not confirm connection. The previous Pop preference stays on call detection.
- Choose Pop, Tink, Morse or import a mono/stereo WAV or AIFF (10 ms to 1 s, up to 512 KiB). Turn listening off to preview.
- Hey Chat checks for the end of a phrase earlier based on the background noise level. See [benchmarks](PERFORMANCE.md).

Automatic pause and cues default to off for new users. The beta is ad hoc signed. Recheck microphone and ChatGPT-only permissions after switching builds.

# v0.10.0-beta

First public candidate. Hey Chat is the only built-in wake phrase. Custom English phrases remain available. Includes bilingual setup, microphone selection, practice mode, timed pause and call diagnostics. This build uses a separate preference domain. Quit earlier builds first and verify permissions again. Known limitations include similar-sounding words, minimized windows and heuristic call detection. Source builds are the initial distribution target.
