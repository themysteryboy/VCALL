# 0.13.0 performance beta

Mac17,2 with macOS 27.3, Apple Silicon release builds. The figures below describe different stages and must not be multiplied. No timing for ChatGPT, the network or a real conversation was measured.

| Test | 0.12.0 | 0.13.0 |
|---|---:|---:|
| Clean Hey Chat median / P95, ms | 74.7 / 85.6 | 47.1 / 70.0 |
| Clean matches | 32/36 | 36/36 |
| Negative triggers | 4/108 | 4/108 |
| Room noise matches, median / P95, ms | 20/36, 89.6 / 95.8 | 20/36, 89.7 / 95.7 |
| Continuous synthesized questions detected | 3/6 | 5/6 |
| Steady detector CPU, ms per 60 s | 10.213 | 0.164 |
| Sparse detector CPU, ms per 60 s | 36.492 | 28.068 |
| Continuous speech detector CPU, ms per 60 s | 554.835 | 553.824 |
| Peak memory footprint in detector test, bytes | 49,676,840 | 49,365,544 |
| Standby history write, ms per 15.36M samples | 26.509 | 0.853 |
| Audio queue push and render, ms per 600 s | 27.810 | 15.145 |

The first five rows use local synthesis. The clean and noisy cases reuse three voices, three speaking rates and four offsets as described below. All four false hits were from one Hey Chad clip. Three voices at 185 wpm spoke each of two questions. Flo missed the purple train phrase on both versions. The first-token estimate is model dependent. Correct detection cannot guarantee an intact sentence. These small correlated fixtures were used in tuning.

Run python3 Tools/compare_load.py for five alternating runs per build. The CPU medians exclude model construction, physical capture, UI and system polling. The steady test includes the first 60 s after a cold gate. Most of the gain comes from avoiding an unnecessary decoder startup on low steady noise. It cannot be extrapolated to hours of standby. The peak footprint includes the detector CLI process. Use Tools/perf.py with each app executable or Tools/check_questions.py for the speech cases. BufferBench.swift and StreamBench.c use seven runs and the median. Compile with swiftc -O -whole-module-optimization alongside FirstTurn.swift up to its WakeMode extension, and clang -O3 with Stream.c and the VoiceTap include path. Retained PCM capacity in continuous standby went from two 224,000-float buffers to one 38,400-float history, excluding other buffers, object overhead and lazy physical page allocation. The live queue is allocated after detection.

## Audio delivery

With the current queue and synthetic lab signal, the median time from observing the aggregate running to the first AVFoundation callback containing a signal was 724.20 ms using prior timing and 112.69 ms using responsive timing. Five alternating pairs passed the sample comparison. The lab models the previous minimum confirmation of 450 ms plus 200 ms padding, versus a 26 ms recheck plus 24 ms padding. It does not execute the full Voice launch, app polling or real ChatGPT checks. This is a comparison of timing settings using the same renderer. See Labs/Tap/timing.py.

# Hey Chat · 0.11.0 beta

Same Mac, balanced sensitivity. Each version ran the synthetic fixtures below using its streaming path. Latencies are milliseconds on hits. Only the default Hey Chat phrase uses the early endpoint check.

| Fixture | Hits in both builds | 0.10 median / P95 | 0.11 median / P95 |
|---|---:|---:|---:|
| Clean | 32/36 | 113 / 123 | 75 / 86 |
| Added room noise | 20/36 | 110 / 116 | 90 / 96 |
| 200 ms inserted gap | 0/36 | — | — |
| 3% amplitude | 0/36 | — | — |

Both builds triggered on 4/108 negative trials, all offsets of one Hey Chad clip. The 0.11 check waits for 60 ms of quiet on a low noise floor and 80 ms otherwise. A fixed 60 ms trial raised room P95 to 419 ms. These fixtures informed the tuning. They do not measure microphone capture, routing, ChatGPT startup, network latency or real-world accuracy. The separate Tools/bench.py smoke test uses native-rate AIFF files without the same lead-in and shows misses across voices.

# Hey Chat · 0.10.0 beta

Run `./Tools/verify.sh` then `python3 Tools/perf.py`. Local synthesis requires Samantha, Eddy and Flo US voices. Temporary files are deleted after the run. No microphone, playback or real call is involved.

The clean fixture uses three speaking rates for each of three synthesized voices. Each of the nine clips is fed with four leading offsets in 10 ms blocks at 16 kHz. The 108 negative trials similarly reuse 27 clips. These are correlated test cases, not independent speakers.

| Balanced, same model | Plain decoder | Streaming path |
|---|---:|---:|
| Target hits | 25/36 | 32/36 |
| False hits | 5/108 | 4/108 |
| Median latency on hits | 404 ms | 113 ms |
| P95 on hits | 516 ms | 123 ms |

All four streaming false hits were offsets of one “Hey Chad” clip. The prefix length and quiet interval were tuned on these fixtures. Independent human testing is essential. Timings start at the last sample above 0.003 absolute amplitude and include simulated frame arrival and measured inference backlog. They exclude actual capture, device release, shortcut delivery, ChatGPT startup and network time. The comparison uses two code paths in one build. No whole-app speed or energy guarantee is implied.
