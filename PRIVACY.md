# Privacy

Listening starts off. When enabled, the microphone stays active and macOS may display its indicator. Local decoding keeps a short prefix in memory, up to about 2.4 seconds for fast endpoint checks. VCALL does not save recordings, upload standby audio or send analytics. A mistaken wake can start a real ChatGPT call. Disable listening during private conversations.

VCALL reads audio hardware and process activity, window levels and minimized state. Its optional developer probe reads ChatGPT accessibility control metadata. Diagnostics may include personal device names. Do not share unredacted logs. Preferences include the selected input identifier, phrase, sensitivity, language and optional startup behavior. Live audio is handled by ChatGPT under its own settings and policies. Building from source downloads dependencies from GitHub.

With automatic pause enabled, VCALL checks Core Audio for other processes running audio input. It ignores its own input and tracks ChatGPT separately. This feature does not inspect what is being said or keep a list of other apps. Polling can miss short activity. Disable listening manually when privacy is critical.

Optional cues use system sounds or one local WAV/AIFF copy in `~/Library/Application Support/VCALL/cue.audio`. Import replaces that copy. Use the trash button in Settings to remove it. No original file is deleted. A sound played over speakers may be picked up by ChatGPT.

## Optional full-sentence practice

This mode runs locally and is off on launch. It uses the built-in Mac microphone and the installed Apple US English speech model on supported Macs. There is no cloud fallback or model download. The in-memory buffer retains up to 2.4 seconds before a wake detection. The estimated phrase start may include nearby sounds. Capture stops after a pause or times out after 10 seconds. The preview clears after 15 seconds or when listening stops. No transcript is saved or sent to ChatGPT. Ordinary Voice uses the original shortcut and never runs this transcription step.

## Continuous Voice (experimental, opt-in each run)

The VCALL Voice aggregate input is visible to other applications. Setup verifies a muted tap of VCALL's own output with a low-level synthetic tone. The tap does not target other applications. The built-in microphone stays open during calls. After a wake, the relay queues speech starting at the estimated first token, potentially including nearby sounds, in memory. The queue holds at most 14 seconds. No speech file or transcript is created by this mode.

VCALL starts routing when a wake-triggered call appears active, the aggregate is running and no other recording client is detected. If macOS omits device IDs, concurrent activity is an inference. This does not guarantee that ChatGPT is the sole reader. Monitoring is periodic. Other apps could receive audio, a mute or routing failure could expose sound, and closing the device can cause ChatGPT to fall back to another mic. Use headphones and avoid sensitive conversations. Restore the original ChatGPT input before turning the feature off or quitting. The app never changes the system default device. No API key or additional audio driver is used.
