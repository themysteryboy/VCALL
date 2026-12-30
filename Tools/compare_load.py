"""Alternate two local app builds, no mic access. Report detector CPU and process footprint."""
import re
import subprocess
import statistics
import sys
from pathlib import Path

versions = sys.argv[1:] or ['0.14.0-alpha.1', '0.14.0-alpha.3']
readings = {version: [] for version in versions}
for n in range(5):
    for version in (versions if n%2 == 0 else versions[::-1]):
        exe = Path('Delivery') / version.removesuffix('+speaker') / 'VCALL.app/Contents/MacOS/VCALL'
        p = subprocess.run(['/usr/bin/time', '-l', exe, '--load', 'speaker' if version.endswith('+speaker') else 'new',
                            '.build/kws/model/test_wavs/1.wav'], text=True,
                           capture_output=True, timeout=60, check=True)
        row = {}
        for kind, cpu, hits in re.findall(r'new (\w+) 60s CPU ms ([0-9.]+) hits (\d+)', p.stdout):
            if int(hits):
                raise ValueError(p.stdout)
            row[kind] = float(cpu)
        assert set(row) == {'steady','sparse','continuous'}
        for key in ['maximum resident set size', 'peak memory footprint']:
            row[key] = int(re.search(r'(\d+)\s+'+key, p.stderr)[1])
        readings[version].append(row)
        print(version,row,flush=True)
for version, rows in readings.items():
    print(version, 'median', {key: statistics.median(row[key] for row in rows) for key in rows[0]})
