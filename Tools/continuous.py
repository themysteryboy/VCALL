"""Offline, synthetic whole-utterance regression. No microphone, playback or hotkeys."""
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import plistlib
import subprocess
import tempfile
import wave

ROOT = Path(__file__).resolve().parents[1]
VERSION = plistlib.loads((ROOT / "Info.plist").read_bytes())["CFBundleShortVersionString"]
APP = ROOT / "Delivery" / VERSION / "VCALL.app/Contents/MacOS/VCALL"


def generate(job):
    path, voice, phrase, rate = job
    subprocess.run(["say", "-v", voice, "-r", str(rate), "-o", str(path),
                    "--file-format=WAVE", "--data-format=LEI16@16000",
                    phrase + " what does shawty mean?"], check=True)
    with wave.open(str(path)) as src:
        params = src.getparams()
        data = src.readframes(src.getnframes())
    with wave.open(str(path), "wb") as dest:
        dest.setparams(params)
        dest.writeframes(bytes(32000) + data + bytes(32000))


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        voices = ["Samantha", "Eddy (English (US))", "Flo (English (US))"]
        jobs = [(Path(folder) / f"{i}-{phrase}-{rate}.wav", voice, phrase, rate)
                for i, voice in enumerate(voices)
                for phrase in ["Hey Chat", "Hello World", "Hey Chad"]
                for rate in (155, 185, 215)]
        with ThreadPoolExecutor(3) as pool:
            list(pool.map(generate, jobs))
        hits = Counter()
        for path, voice, phrase, rate in jobs:
            wake = "Hey Chat" if phrase == "Hey Chad" else phrase
            result = subprocess.run([APP, "--check-turn", path, wake], capture_output=True, text=True)
            if result.returncode == 0:
                if "endpoint true" not in result.stdout:
                    raise RuntimeError(f"Missing endpoint on {path.name}")
                hits[phrase] += 1
            elif result.returncode != 1:
                raise RuntimeError(result.stdout + result.stderr)
            print(path.stem, "hit" if result.returncode == 0 else "miss")
        print("Per 9 trials (Hey Chad is a negative)", hits)
        if not hits["Hey Chat"] or not hits["Hello World"]:
            raise RuntimeError("Missing positive controls")
