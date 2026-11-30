"""Stage 3 check: launch AirTalk (-autoStart), play stress clips from the Mac
speakers into the iPhone mic, and summarise what the app translated and how fast.

Usage: python3 tools/app_local_test.py [--ptt] [scenario ...]
"""
import os, re, subprocess, sys, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RUNS = ROOT / "tools" / "stress_out" / "run1"
ARGS = sys.argv[1:]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from devconfig import bundle_prefix, device
DEVICE, BUNDLE = device(), bundle_prefix() + ".live"
PTT = "--ptt" in ARGS   # hold the talk buttons along truth.json (first clip only)
CLIPS = [a for a in ARGS if not a.startswith("--")] or ["s01_baseline", "s05_code_switch"]
log_path = ROOT / "tools" / "stress_out" / "app_console.txt"
log = open(log_path, "w")
extra = []
if PTT:
    import json
    lines = json.load(open(RUNS / CLIPS[0] / "truth.json"))["lines"]
    extra = ["-pttScript", ",".join(f"{'host' if l['lang'] == 'en' else 'guest'}@{max(0, l['on'] - 0.5):.1f}-{l['off'] + 0.5:.1f}" for l in lines)]
app = subprocess.Popen(["xcrun", "devicectl", "device", "process", "launch", "--console", "--terminate-existing",
                        "--device", DEVICE, BUNDLE, "--", "-autoStart", "-noEchoGuard"] + extra,
                       stdout=log, stderr=subprocess.STDOUT, text=True)
read = lambda: log_path.read_text(errors="replace")
deadline = time.time() + 90
while ("ptt-script start" if PTT else "Local engine started") not in read():
    if time.time() > deadline or app.poll() is not None:
        print(read()[-1500:]); sys.exit("Local engine did not start")
    time.sleep(0.1)
time.sleep(0 if PTT else 2)
for name in (CLIPS[:1] if PTT else CLIPS):
    print(f"▶︎ {name}")
    subprocess.run(["afplay", str(RUNS / name / "input.wav")], check=True)
    time.sleep(2.5)
time.sleep(3)
app.terminate(); log.close()

spoken = re.findall(r"(PT→EN|EN→PT) spoken ([\d.]+) s after speech ended: (.*)", read())
for d, t, text in spoken:
    print(f"  {d}  {float(t):.2f}s  {text[:100]}")
if spoken:
    ts = sorted(float(t) for _, t, _ in spoken)
    print(f"{len(spoken)} translations spoken · median {ts[len(ts)//2]:.2f}s, max {ts[-1]:.2f}s after speech ended")
errors = [l for l in read().splitlines() if "❌" in l or "ignored" in l]
print("\n".join(errors[:5]) or "No errors")
