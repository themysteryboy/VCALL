"""Synthetic, held-out speaker trials through the app. No playback or microphone."""
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory
from room import render
import statistics, subprocess, sys

def test(folder, exe, challenge=False, validation=False):
    voices = ['Samantha'] + [name+' (English (US))' for name in ['Flo','Eddy','Reed','Grandma','Rocko','Sandy','Grandpa']]
    tests = [(158,'Hey Chat'),(207,'Hey Chat'),(188,'Hey Chat what does shawty mean?')] if challenge else [
        (165,'Hey Chat'),(195,'Hey Chat'),(175,'Hey Chat, what time is it?')]
    if validation:
        tests = [(172,'Hey Chat'),(201,'Hey Chat'),(182,'Hey Chat, say purple train seven.')]
    jobs = [(folder/f'{i}-{speed}.wav', voice, text, speed)
            for i,voice in enumerate(voices)
            for speed,text in [(150,'Hey Chat'),(180,'Hey Chat'),(210,'Hey Chat')] + tests]
    with ThreadPoolExecutor(2) as pool:
        list(pool.map(render,jobs))
    trials = [(i,speed,noise,folder/f'{i}-{speed}.{noise}.wav') for i in range(len(voices))
              for speed,_ in tests for noise in ['quiet','fan','hiss']]
    totals = Counter()
    times = []
    for owner,voice in enumerate(voices):
        files = [folder/f'{owner}-{s}.quiet.wav' for s in [150,180,210]]
        p = subprocess.run([exe,'--check-speaker',*files,*(t[-1] for t in trials)],
                           capture_output=True, text=True, timeout=90)
        if p.returncode == 1 and 'Enrollment failed' in p.stdout:
            print(voice, p.stdout.splitlines()[-1],flush=True)
            continue
        p.check_returncode()
        lines = [line.split() for line in p.stdout.splitlines() if line.startswith('Trial ')]
        assert len(lines)==len(trials)
        row = Counter()
        for _,index,result,ns in lines:
            i,speed,noise,_ = trials[int(index)]
            key = 'owner' if i==owner else 'other'
            row[key,result]+=1
            totals[key,noise,result]+=1
            if int(ns): times.append(int(ns))
        print(voice,dict(row),flush=True)
    print(sorted(totals.items()))
    print('verification median / p95 ms',statistics.median(times)/1e6,sorted(times)[int(len(times)*.95)]/1e6)
if __name__=='__main__':
    with TemporaryDirectory() as folder: test(Path(folder),sys.argv[1], "--challenge" in sys.argv, "--validation" in sys.argv)
