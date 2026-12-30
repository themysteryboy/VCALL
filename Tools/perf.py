"""Generate a small local speech regression set. Never play or record sound."""
from pathlib import Path
import subprocess, tempfile, sys, random, wave, array
from concurrent.futures import ThreadPoolExecutor

def synthesize(job):
    path, voice, text, speed = job
    for attempt in range(3):
        try:
            subprocess.run(['say', '-v', voice, '-r', str(speed), '-o', path, '--file-format=WAVE',
                    '--data-format=LEI16@16000', text], check=True, timeout=12)
            return
        except subprocess.TimeoutExpired:
            if attempt == 2:
                raise

def generate(folder):
    jobs = []
    for i, voice in enumerate(['Samantha', 'Eddy (English (US))', 'Flo (English (US))']):
        for j, speed in enumerate([155, 185, 215]):
            jobs.append((folder/f'yes-{i}-{j}.wav',voice,'Hey Chat',speed))
        for j, text in enumerate(['Hey', 'Hey darling', 'Hey Chad', 'Chat', 'Hello world',
                                  'Hey doctor', 'Have a great day', 'Hey Cat', 'Hey Jack']):
            jobs.append((folder/f'no-{i}-{j}.wav',voice,text,185))
    with ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(synthesize, jobs))

def variant(source, kind):
    target = source/kind
    target.mkdir()
    rng = random.Random(512)
    for path in sorted(source.glob('yes*.wav')):
        with wave.open(str(path)) as wav:
            data = array.array('h', wav.readframes(wav.getnframes()))
            if kind == 'pause':
                k = int(len(data) * 0.34)
                data[k:k] = array.array('h', [0]*3200)
            elif kind == 'room':
                data = array.array('h', [0]*48000) + data
                data = array.array('h', [min(32767, max(-32768, x + rng.randint(-32,32))) for x in data])
            elif kind == 'soft':
                data = array.array('h', [int(x * 0.03) for x in data])
            with wave.open(str(target/path.name), 'wb') as output:
                output.setparams(wav.getparams())
                output.writeframes(data.tobytes())
    return target

if __name__ == '__main__':
    app = sys.argv[1] if len(sys.argv) > 1 else 'Delivery/0.14.0-alpha.3/VCALL.app/Contents/MacOS/VCALL'
    with tempfile.TemporaryDirectory() as temp:
        folder = Path(temp)
        generate(folder)
        for kind in ['clean','room','pause','soft']:
            print(kind, flush=True)
            subprocess.run([app, '--perf', folder if kind == 'clean' else variant(folder, kind)], check=True)
        for mode in ['old', 'new', 'new', 'old', 'old', 'new']:
            subprocess.run(['/usr/bin/time', '-l', app, '--load', mode, '.build/kws/model/test_wavs/1.wav'], check=True)
