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
