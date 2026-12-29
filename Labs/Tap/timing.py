"""Measure public aggregate active -> first detected AVFoundation signal, not ChatGPT."""
from pathlib import Path
import re, subprocess, statistics
lab=Path('.build/tap/TapLab.app/Contents/MacOS/TapLab')
results={'bridge-compatible': [], 'bridge': []}
for i in range(5):
    for mode in list(results)[::1 if i%2==0 else -1]:
        p=subprocess.run([lab,mode],capture_output=True,text=True,timeout=20)
        if p.returncode or 'removed=1 defaultsUnchanged=1' not in p.stdout:
            raise RuntimeError((p.returncode,p.stdout,p.stderr))
        def read(key):
            return float(re.search(key+r'=([0-9.]+)',p.stdout)[1])
        ms=(read('firstSignal')-read('deviceReady'))*1000
        assert 0 < ms < 1500
        results[mode].append(ms)
        print(mode,round(ms,2),read('correlation'),flush=True)
for mode, samples in results.items():
    print(mode,'median ms',round(statistics.median(samples),2))
