"""Local repeated A/B test with deterministic hum and broadband noise."""
import math, random, sys, subprocess, wave, array
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from perf import synthesize
from collections import Counter
from tempfile import TemporaryDirectory

def render(job):
    path,voice,text,rate=job
    synthesize(job)
    with wave.open(str(path)) as w:
        params=w.getparams()
        data=array.array('h',w.readframes(w.getnframes()))
    assert len(data)>1000
    for condition in ('quiet','fan','hiss'):
        rng=random.Random(60)
        buf=array.array('h',[0]*32000)+data+array.array('h',[0]*16000)
        if condition!='quiet':
            for i,x in enumerate(buf):
                n=rng.randint(-140,140) if condition=='hiss' else int(160*math.sin(i*2*math.pi*90/16000))+rng.randint(-32,32)
                buf[i]=max(-32768,min(32767,x+n))
        with wave.open(str(path.with_suffix('.'+condition+'.wav')),'wb') as w:
            w.setparams(params)
            w.writeframes(buf.tobytes())

def check(pair):
    app,path=pair
    r=subprocess.run([app,'--check-turn',path,'Hey Chat'],capture_output=True,text=True,timeout=20)
    if r.returncode not in (0,1) or (not r.returncode and 'Verified once' not in r.stdout):
        raise RuntimeError((path,r.stderr,r.stdout))
    return path.name.split('.')[1],path.name.split('-')[0],int(not r.returncode)

def run(folder,apps):
    jobs=[(folder/f'{kind}-{i}-{speed}.wav',v,text,speed)
          for i,v in enumerate(['Samantha','Flo (English (US))','Eddy (English (US))'])
          for speed in [165,200]
          for kind,text in [('wake','Hey Chat'),('question','Hey Chat, what time is it?'),('near','Hey Chad'),('other','Can we have lunch today?')]]
    with ThreadPoolExecutor(2) as pool:
        list(pool.map(render,jobs))
        for app in apps:
            results=Counter()
            for cond,kind,hit in pool.map(check,[(app,p) for p in sorted(folder.glob('*.*.wav'))]):
                results[cond,kind]+=hit
            print(app,'hits per 6',sorted(results.items()),flush=True)
if __name__=='__main__':
    if len(sys.argv)<2: raise SystemExit('Pass one or more built VCALL executables.')
    with TemporaryDirectory() as tmp:run(Path(tmp),sys.argv[1:])
