# 0.14.0-alpha.3 · Pre-release

- Request ChatGPT-only access once per click. Show progress, check again after two seconds and on reopen, and offer direct Settings and Finder links if still unconfirmed. macOS decides whether to display its own prompt.
- No automatic permission retries, new entitlements or global control fallback. Updating an ad hoc build can require a new grant even if another VCALL already shows Always.

# 0.14.0-alpha.2 · Local preview

- Apply a high-pass filter on sustained low-frequency backgrounds and spectral subtraction on eligible recovery attempts. Forward original samples only.
- Add optional session-only Hey Chat speaker filtering on one built-in mic. Practice three times before using Voice. A rejected candidate cannot start the relay. It drops pre-roll and resets the decoder stream while keeping the mic and model open.
- Include local synthetic speaker tests and a separate challenge set. The filter cannot authenticate people or prevent replay.

# 0.14.0-alpha.1 · Local preview

- Train timing and input level with three local Hey Chat practice hits on the built-in mic. Saving is optional. Forget the profile in Settings. The feature cannot verify who spoke.
- Adapt the standby gate to steady fans. In detector-only recovery, estimate persistent low-frequency energy before reducing it. Lower idle polling frequency when the panel is closed and no active guard requires frequent checks.
- Continuous Voice can retain up to 60 ms of contiguous voiced audio before the estimated start, within the existing ring. No replay on a failed connection.
- Optional single-window restoration uses only targeted accessibility permission. It may change focus. Actual ChatGPT acceptance is pending.
- Added native menu-bar state icons, hit feedback with reduced-motion support, and a separate application identifier for preview settings.

# 0.13.0-rc.1 · Local candidate

- Hey Chat can recheck a weak phrase or brief dropout locally. The recognizer keeps original audio offsets for the voice queue. Sustained speech gets a bounded second look using the same weights.
- Balanced and Strict consider a competing Hey Chad pronunciation. Similar words still cause real calls. Start with Practice.
- Continuous Voice now waits for a local audio callback before displaying output activity. A stalled output cannot keep renewing the relay deadline. Check Status after a failure. No automatic replay.
- The synthetic transport lab now runs the same muted pilot as the app. See [measurements and limitations](PERFORMANCE.md).
- The candidate is ad hoc signed, unnotarized and built for Apple Silicon. Real ChatGPT Voice and physical sleep/wake acceptance remain pending.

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
