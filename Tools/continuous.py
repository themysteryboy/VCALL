"""Offline, synthetic whole-utterance regression. No microphone, playback or hotkeys."""
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from perf import synthesize
import plistlib
import subprocess
import tempfile
import wave

ROOT = Path(__file__).resolve().parents[1]
VERSION = plistlib.loads((ROOT / "Info.plist").read_bytes())["VCALLRelease"]
APP = ROOT / "Delivery" / VERSION / "VCALL.app/Contents/MacOS/VCALL"


def generate(job):
    path, voice, phrase, rate, question = job
    synthesize((path, voice, phrase + question, rate))
    with wave.open(str(path)) as src:
        params = src.getparams()
        data = src.readframes(src.getnframes())
    with wave.open(str(path), "wb") as dest:
        dest.setparams(params)
        dest.writeframes(bytes(32000) + data + bytes(32000))


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        voices = ["Samantha", "Eddy (English (US))", "Flo (English (US))"]
        jobs = [(Path(folder) / f"{i}-{phrase}-{rate}-{j}.wav", voice, phrase, rate, question)
                for i, voice in enumerate(voices)
                for phrase in ["Hey Chat", "Hello World", "Hey Chad"]
                for rate in (155, 185, 215)
                for j, question in enumerate([" what does shawty mean?", ", say purple train seven."])
                if j == 0 or phrase == "Hey Chat"]
        with ThreadPoolExecutor(3) as pool:
            list(pool.map(generate, jobs))
        hits = Counter()
        for path, voice, phrase, rate, question in jobs:
            wake = "Hey Chat" if phrase == "Hey Chad" else phrase
            result = subprocess.run([APP, "--check-turn", path, wake], capture_output=True, text=True, timeout=15)
            if result.returncode == 0:
                if "endpoint true" not in result.stdout or "Relay queued exactly once" not in result.stdout:
                    raise RuntimeError(f"Missing endpoint on {path.name}")
                hits[phrase] += 1
            elif result.returncode != 1:
                raise RuntimeError(result.stdout + result.stderr)
            print(path.stem, "hit" if result.returncode == 0 else "miss")
        print("Hey Chat /18, Hello World /9, false Hey Chad /9", hits)
        if not hits["Hey Chat"] or not hits["Hello World"]:
            raise RuntimeError("Missing positive controls")
