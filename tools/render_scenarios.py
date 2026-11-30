#!/usr/bin/env python3
"""Render the synthetic table-conversation scenarios used by the on-device tests (EN <-> pt-BR).

Reads tools/stress_scenarios.yaml, speaks each line with macOS `say` (cached in tools/stress_cache/), mixes
them (gain, reverb, noise, background talkers) and writes, per scenario:
  <run-dir>/<scenario>/input.wav   16 kHz mono PCM16 mix
  <run-dir>/<scenario>/truth.json  line timings, languages, expected keywords
Consumers: tools/app_local_test.py, tools/device_lid_test.py, tools/local_lid (they read tools/stress_out/run1).
Originally the harness for the removed Gemini Cloud mode (docs/history/stress-test-plan.md); it now only renders.

Usage:
  python3 tools/render_scenarios.py --run-dir tools/stress_out/run1   # render every scenario
  python3 tools/render_scenarios.py --only s01_baseline               # prefix match: --only s01,s02a
  python3 tools/render_scenarios.py --exclude s06                     # skip by prefix
Without --run-dir the output goes to tools/stress_out/<timestamp>/.
"""
import argparse, copy, hashlib, json, math, subprocess, tempfile, wave
from datetime import datetime
from pathlib import Path

import numpy as np
import yaml

ROOT = Path(__file__).resolve().parent.parent
TOOLS = ROOT / "tools"
OUT_ROOT = TOOLS / "stress_out"
CACHE = TOOLS / "stress_cache"
SCEN_FILE = TOOLS / "stress_scenarios.yaml"
SR = 16_000
CHUNK = SR // 10                     # mixes are padded to whole 100 ms chunks


def db(x): return 10 ** (x / 20)


# ============================================================ scenarios
def load_scenarios(path=SCEN_FILE):
    doc = yaml.safe_load(path.read_text())
    d = doc["defaults"]
    raw = {s["id"]: s for s in doc["scenarios"]}

    def resolve(sid):
        s = raw[sid]
        if "extends" not in s:
            return copy.deepcopy(s)
        base = resolve(s["extends"])
        patch = s.get("patch", {})
        for ln in base["lines"]:
            ln.update(copy.deepcopy(patch.get("lines", {}).get(ln["id"], {})))
        for k, v in patch.items():
            if k != "lines":
                base[k] = copy.deepcopy(v)
        for k, v in s.items():
            if k not in ("patch", "lines"):
                base[k] = copy.deepcopy(v)
        return base

    out = []
    for sid in raw:
        sc = resolve(sid)
        for k, v in d.items():
            sc.setdefault(k, v)
        sc.setdefault("checks", []); sc.setdefault("informational", []); sc.setdefault("thresholds", {})
        out.append(sc)
    return doc, out


# ============================================================ DSP / mixer
def tts(voice, text, rate=None):
    CACHE.mkdir(parents=True, exist_ok=True)
    h = hashlib.sha1(f"{voice}|{rate}|{text}".encode()).hexdigest()[:16]
    p = CACHE / f"{h}.npy"
    if p.exists():
        return np.load(p)
    with tempfile.TemporaryDirectory() as dd:
        aiff, wav = f"{dd}/a.aiff", f"{dd}/a.wav"
        cmd = ["say", "-v", voice] + (["-r", str(rate)] if rate else []) + ["-o", aiff, text]
        subprocess.run(cmd, check=True)
        subprocess.run(["afconvert", "-f", "WAVE", "-d", f"LEI16@{SR}", "-c", "1", aiff, wav], check=True)
        with wave.open(wav) as w:
            x = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(np.float32) / 32768
    np.save(p, x)
    return x


def frames_rms(x, n=320):
    f = x[: len(x) // n * n].reshape(-1, n)
    return np.sqrt((f.astype(np.float64) ** 2).mean(1) + 1e-12)


def active_rms(x, floor_db=-50):
    r = frames_rms(x); a = r > db(floor_db)
    return float(np.sqrt((r[a] ** 2).mean())) if a.any() else 1e-6


def speech_bounds(x, thr_db=-40):
    r = frames_rms(x); idx = np.flatnonzero(r > db(thr_db))
    return (idx[0] * 0.02, (idx[-1] + 1) * 0.02) if len(idx) else (0.0, len(x) / SR)


def fft_conv(x, h):
    n = len(x) + len(h) - 1; N = 1 << (n - 1).bit_length()
    return np.fft.irfft(np.fft.rfft(x, N) * np.fft.rfft(h, N), N)[:n]


def reverb_ir(rt60, drr_db, rng):
    t = np.arange(int(SR * rt60)) / SR
    tail = rng.standard_normal(len(t)) * np.exp(-6.908 * t / rt60)
    tail[: int(0.005 * SR)] = 0
    tail /= np.sqrt((tail ** 2).sum())
    h = tail * db(-drr_db); h[0] = 1.0
    return h


def pink(n, rng):
    X = np.fft.rfft(rng.standard_normal(n)); f = np.arange(len(X), dtype=float); f[0] = 1
    y = np.fft.irfft(X / np.sqrt(f), n); return y / y.std()


def babble(n, rng, sources, k=8):
    out = np.zeros(n)
    for v, txt in sources[:k]:
        s = tts(v, txt)[::-1]
        s = np.tile(s, n // len(s) + 2)
        o = rng.integers(len(s) - n); out += s[o:o + n] / active_rms(s) * db(rng.uniform(-3, 3))
    return out / np.sqrt((out ** 2).mean())


def render(sc, doc):
    """Returns (int16 mix, truth dict). All times = seconds on the input timeline (t=0 = first sample)."""
    rng = np.random.default_rng(sc["seed"])
    voices, ref = doc["voices"], sc["ref_dbfs"]
    fx = sc.get("speaker_fx", {})
    placed, truth_lines, by_id = [], [], {}
    prev = None
    for ln in sc["lines"]:
        sp = voices[ln["speaker"]]
        x = tts(sp["voice"], ln.get("tts_text") or ln["text"], ln.get("rate") or sp.get("rate")).astype(np.float64)
        x = x / active_rms(x) * db(ref)
        on_c, off_c = speech_bounds(x)
        if ln.get("cut_at"):
            cut = int((on_c + ln["cut_at"]) * SR); fade = int(0.03 * SR)
            x = x[:cut].copy(); x[-fade:] *= np.linspace(1, 0, fade)
            off_c = min(off_c, cut / SR)
        sfx = fx.get(ln["speaker"], {})
        gain = ln.get("gain_db", sfx.get("gain_db", 0))
        rv = ln.get("reverb", sfx.get("reverb"))
        if "start" in ln:
            on = float(ln["start"])
        elif "at_on" in ln:
            on = by_id[ln["at_on"]]["on"] + ln.get("offset", 0)
        else:
            ref_id = ln.get("after", prev)
            on = by_id[ref_id]["off"] + ln.get("gap", sc["default_gap"])
        clip_start = on - on_c
        if clip_start < 0:
            x = x[int(-clip_start * SR):]; clip_start = 0.0
        if rv:
            x = fft_conv(x, reverb_ir(rv["rt60"], rv["drr_db"], rng))
        x = x * db(gain)
        off = clip_start + off_c
        rec = {"id": ln["id"], "speaker": ln["speaker"], "voice": sp["voice"], "lang": ln["lang"],
               "role": ln.get("role", "content"), "text": ln["text"], "start": round(clip_start, 3),
               "on": round(on, 3), "off": round(off, 3), "gain_db": gain, "reverb": rv,
               "level_dbfs": round(20 * math.log10(active_rms(x)), 1),
               "expect": ln.get("expect", {}), "entities": ln.get("entities", {}), "preserve": ln.get("preserve", {}),
               "numbers": ln.get("numbers", []), "leak_keywords": ln.get("leak_keywords"),
               "informational": ln.get("informational", []), "thresholds": ln.get("thresholds") or {},
               "short": ln.get("short", False), "cut_at": ln.get("cut_at")}
        by_id[ln["id"]] = rec; truth_lines.append(rec); placed.append((clip_start, x)); prev = ln["id"]
    last_off = max(r["off"] for r in truth_lines)
    end_clip = max(s + len(x) / SR for s, x in placed)
    total = max(last_off + sc["tail"], end_clip + 0.5)
    n = int(math.ceil(total * 10)) * CHUNK          # whole 100 ms chunks
    out = np.zeros(n)
    for s, x in placed:
        i = int(round(s * SR)); m = min(len(x), n - i); out[i:i + m] += x[:m]
    bg_truth = []
    if sc.get("background"):
        bg = sc["background"]; t = bg.get("start", 1.0); k = 0; ids = bg["lines"]
        while t < total:
            b = doc["background_lines"][ids[k % len(ids)]]
            x = tts(voices[b["speaker"]]["voice"], b["text"]).astype(np.float64)
            x = x / active_rms(x) * db(ref) * db(bg.get("gain_db", -15))
            bon, boff = speech_bounds(x)
            i = int((t - bon) * SR)
            if i < 0:
                x = x[-i:]; i = 0
            m = min(len(x), n - i)
            if m <= 0:
                break
            out[i:i + m] += x[:m]
            bg_truth.append({"id": ids[k % len(ids)], "on": round(t, 3), "off": round(min(t + boff - bon, total), 3)})
            t += (boff - bon) + bg.get("gap", 0.3); k += 1
            if not bg.get("loop", True) and k >= len(ids):
                break
    nz = sc.get("noise")
    if nz:
        if nz["type"] == "pink":
            out += pink(n, rng) * db(ref - nz["snr_db"])
        elif nz["type"] == "white":
            out += rng.standard_normal(n) * db(ref - nz["snr_db"])
        elif nz["type"] == "babble":
            out += babble(n, rng, doc["babble_sources"]) * db(ref - nz["snr_db"])
        elif nz["type"] == "roomtone":
            out += pink(n, rng) * db(nz.get("level_dbfs", -55))
            out += np.sqrt(2) * db(nz.get("hum_dbfs", -60)) * np.sin(2 * np.pi * 60 * np.arange(n) / SR)
    peak = np.abs(out).max() if n else 0
    scale_db = 0.0
    if peak > db(-1):
        scale_db = 20 * math.log10(db(-1) / peak); out *= db(-1) / peak
    pcm = np.clip(np.round(out * 32767), -32768, 32767).astype("<i2")
    bgk = {k: v.get("bg_keywords", {}) for k, v in doc.get("background_lines", {}).items()}
    truth = {"scenario": {k: v for k, v in sc.items() if k != "lines"}, "lines": truth_lines,
             "background": bg_truth, "background_keywords": bgk if sc.get("background") else {},
             "duration": n / SR, "mix_scale_db": round(scale_db, 2)}
    return pcm, truth


def write_wav(path, pcm, rate, channels=1):
    with wave.open(str(path), "wb") as w:
        w.setnchannels(channels); w.setsampwidth(2); w.setframerate(rate); w.writeframes(pcm.tobytes())


def save_run(sdir, pcm, truth):
    sdir.mkdir(parents=True, exist_ok=True)
    write_wav(sdir / "input.wav", pcm, SR)
    (sdir / "truth.json").write_text(json.dumps(truth, indent=1, ensure_ascii=False))


def main():
    ap = argparse.ArgumentParser(description="Render synthetic scenarios to input.wav + truth.json.")
    ap.add_argument("--only", default="", help="comma-separated scenario id prefixes to render")
    ap.add_argument("--exclude", default="", help="comma-separated scenario id prefixes to skip")
    ap.add_argument("--run-dir", type=Path, help="output dir (default tools/stress_out/<timestamp>)")
    a = ap.parse_args()
    doc, scs = load_scenarios()
    if a.only:
        pre = [p.strip() for p in a.only.split(",") if p.strip()]
        scs = [s for s in scs if any(s["id"].startswith(p) for p in pre)]
    if a.exclude:
        pre = [p.strip() for p in a.exclude.split(",") if p.strip()]
        scs = [s for s in scs if not any(s["id"].startswith(p) for p in pre)]
    run_dir = a.run_dir or OUT_ROOT / datetime.now().strftime("%Y%m%d-%H%M%S")
    run_dir.mkdir(parents=True, exist_ok=True)
    tot_d = 0.0
    print(f"{'scenario':32s} {'dur s':>6s} {'lines':>5s} {'peak dBFS':>9s} {'scale':>6s}")
    for sc in scs:
        pcm, truth = render(sc, doc)
        save_run(run_dir / sc["id"], pcm, truth)
        pk = 20 * math.log10(max(1, np.abs(pcm.astype(np.int32)).max()) / 32768)
        tot_d += truth["duration"]
        print(f"{sc['id']:32s} {truth['duration']:6.1f} {len(truth['lines']):5d} {pk:9.1f} {truth['mix_scale_db']:6.1f}")
        for L in truth["lines"]:
            print(f"    {L['id']:4s} {L['lang']:5s} {L['on']:6.2f}–{L['off']:6.2f}  {L['level_dbfs']:6.1f} dBFS  {L['text'][:60]}")
    print(f"TOTAL {len(scs)} scenarios, {tot_d:.0f} s audio ({tot_d / 60:.1f} min) in {run_dir}")


if __name__ == "__main__":
    main()
