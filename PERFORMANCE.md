# 0.14.0-alpha.2 · Local preview

The detector checks 256 ms of background at acoustic onset. It applies a 150 Hz high-pass to persistent low-frequency noise. An existing retry can use spectral subtraction when noise is steady. A lower threshold regressed the low-background fixture from 32/36 to 24/36 during development. Restricting subtraction restored 32/36. Voice gets original PCM. See [Boll on spectral subtraction](https://s3-us-west-1.amazonaws.com/ptab-filings/IPR2017-00626/1009#page=1).

The optional phrase-dependent filter compares log-band shapes from energetic frames in both directions. It discards the worst quarter of frame matches and requires agreement with two of three templates. It uses Accelerate only after a keyword candidate, with no extra model. See [text-dependent verification](https://www.sciencedirect.com/science/article/abs/pii/S0167639316302151) for background.

Tools/room.py on alpha.1 and alpha.2 gave 9 → 10 of 12 fan hits, 11/12 quiet and 11/12 hiss in both. False hits remained 2/36. Tools/perf.py gave 36/36 clean, 32/36 low background, 32/36 with a 200 ms gap and 24/36 very soft. Tools/continuous.py matched 18/18 Hey Chat questions and 9/9 Hello World, plus 2 false hits on 9 Hey Chad questions. These test local detection, endpoint and original sample continuity. No ChatGPT call was made.

Run python3 -B Tools/speakers.py PATH_TO_EXECUTABLE and repeat with --challenge and --validation individually. Each uses macOS synthetic voices, three enrollment rates and three other utterance/rate pairs in quiet, hum and hiss. Four of eight voices failed to trigger the keyword on the first enrollment prompt. The first two suites informed tuning. The third uses a new phrase continuation and speeds with the same voices after threshold selection.

| Set | Enrolled passed / after keyword / attempted | Other passed / after keyword | Filter median / p95 ms |
|---|---|---|---|
| Development | 30 / 30 / 36 | 0 / 170 | 1.17 / 2.09 |
| Challenge | 23 / 29 / 36 | 4 / 147 | 1.06 / 2.38 |
| Validation | 31 / 31 / 36 | 0 / 173 | 1.15 / 2.13 |

Comparisons reuse voices and trials. These results do not measure real-speaker identification, replay resistance or end-to-end latency.

Tools/compare_load.py 0.14.0-alpha.1 0.14.0-alpha.2 0.14.0-alpha.2+speaker alternates builds for five rounds. CPU ms per simulated minute and peak process footprint are medians. The last row exercises buffering with filtering enabled before enrollment, without keyword hits. It excludes template memory, user interface, microphone and OS energy costs.

| Build | Steady | Sparse | Continuous | Peak MB |
|---|---:|---:|---:|---:|
| Alpha 1 | 0.171 | 63.745 | 639.690 | 49.76 |
| Alpha 2 | 0.164 | 62.165 | 612.929 | 50.02 |
| Alpha 2 with filter | 0.160 | 61.757 | 613.216 | 50.17 |

# 0.14.0-alpha.1 · Local preview

A 90 Hz sine wave at amplitude 0.008 was processed as 360,000 consecutive mono 10 ms frames, without waiting an hour in real time. Replaying those RMS levels through the two gates produced 0 idle keep decisions on RC.1 and 359,816 on the preview. The full preview decoder returned to a settled state, had no hit on the tone and detected a subsequent synthetic wake. Run the app executable with `--soak` and a 16 kHz mono Hey Chat WAV. The test does not measure battery life, real microphones or OS sleep.

The separate detector-only CPU benchmark (median of five runs per build, ms per 60 seconds of input) was essentially unchanged. Steady noise measured 0.168 in both, sparse speech 61.403 to 61.576, and continuous speech 610.377 to 610.409. Peak process footprint was 49.78 to 49.89 MB. The polling timer now uses 1.50 s instead of 1.15 s only during unguarded quiet standby with a closed popover.

Run `python3 -B Tools/room.py PATH_TO_RC_EXECUTABLE PATH_TO_ALPHA_EXECUTABLE` to synthesize the same samples once for both builds. Each build detected 9/12 positives with simulated fan noise and 11/12 in both quiet and hiss. Similar-sounding negatives still triggered, with 2/36 false hits overall in each build. The fixture does not model real music or office conversations.

The local transport lab passed 15/15 comparisons for each timing, median 91.14 ms responsive and 689.36 ms compatible. It uses synthetic input and a separate AVFoundation reader. No ChatGPT connection or delivery time was measured.

# 0.13.0-rc.1

Local measurements on the same Apple Silicon Mac. Compare the **new** detector row in each executable. The **old** row in the tool is a raw decoder, not the previous release.

| Synthetic check | 0.13.0-beta | 0.13.0-rc.1 |
|---|---:|---:|
| Clean matches | 36/36 | 36/36 |
| Low background noise | 20/36 | 32/36 |
| 3% volume | 0/36 | 24/36 |
| Inserted 200 ms silence | 0/36 | 32/36 |
| Negative offsets triggered | 4/108 | 0/108 |
| Two continuous prompts | 17/18 | 18/18 |
| Hey Chad followed by a question, false hits | 4/9 | 2/9 |

The local clean median was 47 ms. Each group of 36 reuses nine utterances at four offsets. Synthetic tuning data cannot predict household error rates. A separate set used Daniel, Grandma (US) and Reed (US) at 165 and 200 wpm. The positive prompts about pronouncing schedule and practicing English improved from 11/12 to 12/12. Hey Chad still triggered 4/6 for both builds and Hey Jack triggered 0/6.

Five alternating detector runs per version in Tools/compare_load.py gave beta to RC median CPU times of 0.161 to 0.163 ms (steady), 28.575 to 59.104 ms (sparse) and 565.369 to 578.383 ms (continuous) per 60 seconds of input. The optional rechecks cost CPU during speech. Peak process footprint went from 49.12 to 49.78 MB. These exclude the app UI and physical audio path.

After building the app, run `sh Labs/Tap/build.sh` and `python3 Labs/Tap/timing.py --pairs 15`. Both timing modes passed 15/15 local waveform comparisons. Medians from input activity to first signal were 92.42 ms (responsive) and 712.62 ms (compatible). The lab now includes the product pilot. Prior intermittent zero frames were not reproduced in this run. It does not identify the original cause or confirm ChatGPT reception.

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
