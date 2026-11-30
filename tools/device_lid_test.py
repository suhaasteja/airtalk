"""Stage 1 device test: play stress-test clips from the Mac speakers into the iPhone mic while
AudioLab runs T11 (launched with -autoT11), then score the phone's language flags against truth.json.

Usage: python3 tools/device_lid_test.py [scenario ...]
"""
import json, os, re, subprocess, sys, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RUNS = ROOT / "tools" / "stress_out" / "run1"
DEVICE = os.environ.get("DEVICE") or sys.exit("Set DEVICE to your iPhone's identifier (xcrun devicectl list devices)")
BUNDLE = "com.suhaas.airpodstranslate.audiolab"
CLIPS = sys.argv[1:] or ["s01_baseline", "s08_numbers", "s07a_pink_snr15", "s05_code_switch", "s03_interruption"]
LINE = re.compile(r"T11 (🇧🇷|🇺🇸) ([\d.]+)–([\d.]+)s P\(pt\)=([\d.]+) \[(.*?)\] decided (\d+) ms.*?· EN: (.*) · PT: (.*)$")

log_path = ROOT / "tools" / "stress_out" / "device_console.txt"
log = open(log_path, "w")
app = subprocess.Popen(["xcrun", "devicectl", "device", "process", "launch", "--console", "--terminate-existing",
                        "--device", DEVICE, BUNDLE, "--", "-autoT11"], stdout=log, stderr=subprocess.STDOUT, text=True)

def console() -> str:
    return log_path.read_text(errors="replace")

print("Launching AudioLab with T11 auto-start…")
deadline = time.time() + 60
while "T11 started" not in console():
    if time.time() > deadline or app.poll() is not None:
        print(console()[-2000:]); sys.exit("T11 did not start")
    time.sleep(0.05)
t0 = time.time()          # ≈ T11 audio time zero
time.sleep(2)

played = []
for name in CLIPS:
    wav = RUNS / name / "input.wav"
    start = time.time() - t0
    print(f"▶︎ playing {name} at T11 t={start:.1f}s")
    subprocess.run(["afplay", str(wav)], check=True)
    played.append((name, start))
    time.sleep(2.5)
time.sleep(3)
app.terminate()
log.close()

# Parse the phone's decisions
decisions = []
for line in console().splitlines():
    if m := LINE.search(line):
        flag, a, b, p, votes, ms, en, pt = m.groups()
        decisions.append(dict(lang="pt" if flag == "🇧🇷" else "en", start=float(a), end=float(b), p=float(p),
                              votes=votes, ms=int(ms), en=en.strip(), pt=pt.strip()))

total = correct = 0
latencies = []
for name, offset in played:
    truth = json.loads((RUNS / name / "truth.json").read_text())["lines"]
    print(f"\n=== {name} ===")
    for d in decisions:
        a, b = d["start"] - offset, d["end"] - offset
        overl = [(l, max(0, min(b, l["off"]) - max(a, l["on"]))) for l in truth]
        best, ov = max(overl, key=lambda x: x[1]) if overl else (None, 0)
        if ov < 0.3:
            continue
        lang = best["lang"]
        scorable = lang in ("en", "pt")
        ok = d["lang"] == lang
        if scorable:
            total += 1; correct += ok; latencies.append(d["ms"])
        mark = ("✅" if ok else "❌") if scorable else "·"
        shown = d["pt"] if d["lang"] == "pt" else d["en"]
        print(f"{mark} {a:5.1f}–{b:5.1f}s truth={lang} → {d['lang']} P(pt)={d['p']:.2f} [{d['votes']}] {d['ms']} ms")
        print(f"     heard: {shown[:110]}")
        print(f"     truth: {best['text'][:110]}")

print(f"\nTOTAL language correct: {correct}/{total} ({100 * correct / max(total, 1):.0f}%)")
if latencies:
    latencies.sort()
    print(f"Decision time after the 0.6 s pause: median {latencies[len(latencies)//2]} ms, max {latencies[-1]} ms")
# Stage 2: translations spoken into one ear
SPOKE = re.compile(r"🔊 (EN→PT|PT→EN) → (\w+) ear · ([\d.]+)s after speech ended · decide (\d+) \+ translate (\d+) ms.*?\"(.*)\"$")
spoken = [m.groups() for l in console().splitlines() if (m := SPOKE.search(l))]
if spoken:
    print("\n=== Stage 2: translated & spoken ===")
    for direction, ear, after, dec, tr, text in spoken:
        print(f"  {direction} → {ear:5} ear  {float(after):4.2f}s after speech ended (decide {dec} ms, translate {tr} ms): {text[:90]}")
    afters = sorted(float(x[2]) for x in spoken)
    trs = sorted(int(x[4]) for x in spoken)
    print(f"End-to-end (speech ended → translated audio starts): median {afters[len(afters)//2]:.2f}s, "
          f"min {afters[0]:.2f}s, max {afters[-1]:.2f}s · translate median {trs[len(trs)//2]} ms")
    wrong_ear = [x for x in spoken if (x[0] == "EN→PT") != (x[1].lower() == "right")]
    print(f"Wrong-ear playbacks: {len(wrong_ear)}")
ignored = sum("ignored utterance" in l for l in console().splitlines())
failed = [l for l in console().splitlines() if "Translation failed" in l]
if ignored: print(f"Echo guard ignored {ignored} utterance(s)")
if failed: print("\n".join(failed[:3]))
health = [l for l in console().splitlines() if "Health:" in l or "late from" in l]
print("\n".join(health[-6:]))
print(f"Console saved to {log_path}")
