"""Synthetic end-to-end local transport check. No ChatGPT, mic or hotkeys."""
import argparse
from pathlib import Path
import re
import statistics
import subprocess
import sys

parser = argparse.ArgumentParser()
parser.add_argument('--pairs', type=int, default=5, choices=range(1, 101))
args = parser.parse_args()
lab = Path('.build/tap/TapLab.app/Contents/MacOS/TapLab')
fixture = Path('.build/tap/fixture.f32')
results = {'bridge-compatible': [], 'bridge': []}
failures = 0
if fixture.exists():
    sys.exit('fixture.f32 already present. Move the existing lab fixture first.')
try:
    subprocess.run([sys.executable, 'Labs/Tap/fixture.py', fixture, '--marker'], check=True)
    for i in range(args.pairs):
        for mode in list(results)[::1 if i % 2 == 0 else -1]:
            p = subprocess.run([lab, mode], capture_output=True, text=True, timeout=25)
            if 'removed=1 defaultsUnchanged=1' not in p.stdout:
                raise RuntimeError((p.returncode, p.stdout, p.stderr))
            metrics = dict(re.findall(r'(\w+)=([0-9.e+-]+)', p.stdout))
            ms = (float(metrics.get('firstSignal', '0')) - float(metrics.get('deviceReady', '0'))) * 1000
            if (p.returncode or not 0 < ms < 1500 or metrics.get('beforeStop') != '1'
                    or float(metrics.get('correlation', '0')) < .99999):
                failures += 1
                print(i+1, mode, 'FAIL', p.returncode, p.stdout, p.stderr, flush=True)
            else:
                results[mode].append(ms)
                print(i+1, mode, round(ms, 2), metrics['correlation'], flush=True)
finally:
    fixture.unlink(missing_ok=True)
for mode, samples in results.items():
    print(mode, len(samples), '/', args.pairs, 'median ms', round(statistics.median(samples), 2) if samples else '-')
sys.exit(int(failures > 0))
