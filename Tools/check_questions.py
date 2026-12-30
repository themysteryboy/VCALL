"""Compare continuous questions through the bundled local detector. No microphone or network."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess, sys, re, wave
from perf import synthesize

versions = sys.argv[1:] or ['0.14.0-alpha.1', '0.14.0-alpha.3']
with TemporaryDirectory() as tmp:
    wav = Path(tmp)/'test.wav'
    for voice in ['Samantha', 'Eddy (English (US))', 'Flo (English (US))']:
        for question in ['Hey Chat, say purple train seven.', 'Hey Chat what does shawty mean?']:
            synthesize((wav, voice, question, 185))
            with wave.open(str(wav)) as src:
                params = src.getparams()
                data = bytes(32000)+src.readframes(src.getnframes())+bytes(32000)
            with wave.open(str(wav),'wb') as out:
                out.setparams(params)
                out.writeframes(data)
            for version in versions:
                app = Path('Delivery')/version/'VCALL.app/Contents/MacOS/VCALL'
                proc = subprocess.run([app,'--check-turn',wav,'Hey Chat'],capture_output=True,text=True,timeout=15)
                if proc.returncode not in (0,1): raise RuntimeError(proc.stderr)
                m = re.search(r'Hit at (\d+) first token (\d+)', proc.stdout)
                print(voice, question, version, m.groups() if m and proc.returncode==0 else 'miss',flush=True)
