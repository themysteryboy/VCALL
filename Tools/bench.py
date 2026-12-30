"""Offline smoke test. Synthesize speech to temporary files only, never to an output device."""
import subprocess as sp
from tempfile import TemporaryDirectory
from pathlib import Path
app = 'Delivery/0.14.0-alpha.3/VCALL.app/Contents/MacOS/VCALL'
with TemporaryDirectory() as folder:
    path = str(Path(folder)/'test.aiff')
    for voice in ['Samantha', 'Eddy (English (US))', 'Flo (English (US))']:
        for phrase, spoken in [('Hey Chat','Hey Chat'), ('Hello World','Hello World'),
                               ('Hey Chat','Hey darling'),('Hey Chat','What a lovely day'), ('Hey Chat','Take a seat')]:
            sp.run(['say','-v',voice,'-o',path,spoken],check=True)
            def run(level):
                r = sp.run([app,'--recognize',path,phrase,level],capture_output=True,text=True)
                assert r.returncode in (0,1) and r.stdout.strip() in ('hit','miss'), r
                return r.stdout.strip()
            print(voice.split()[0],spoken,'/'.join(map(run,['strict','balanced','sensitive'])))
