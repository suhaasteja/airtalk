#!/usr/bin/env python3
"""Generates docs/media/airtalk-demo.svg: an animated illustration of AirTalk conversations
(not a screen recording). CSS keyframes, so it plays inline on GitHub. Three short two-person
scenes, each in a different language, then a title card.

  python3 tools/readme_animation.py            # writes the SVG
  python3 tools/readme_animation.py --mp4      # also renders docs/media/airtalk-demo.mp4 (Chrome + ffmpeg)
"""
import shutil, subprocess, sys, tempfile, unicodedata
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "docs" / "media"
W, H = 1280, 720
FONT = "-apple-system, BlinkMacSystemFont, 'Segoe UI', 'Hiragino Sans', 'Noto Sans CJK JP', Helvetica, Arial, sans-serif"

HOST, GUEST = "#2F6FEB", "#F08C2B"
INK, MUTED, BG = "#1B2333", "#6B7385", "#F5F6FA"
L, R = 210, 1070          # the two people's x positions

# (setting, their language name, their locale, you say, they hear, they say, you hear)
SCENES = [
    ("With your landlord", "Português", "pt-BR",
     "I'd love to stay another year.", "Eu adoraria ficar mais um ano.",
     "Que ótimo! Podemos manter o mesmo aluguel.", "Great! We can keep the same rent."),
    ("Cooking together, flour on both hands", "Italiano", "it-IT",
     "How long should I knead the dough?", "Per quanto tempo devo impastare?",
     "Finché è liscio, una decina di minuti.", "Until it's smooth, about ten minutes."),
    ("Between sessions at an international meeting", "日本語", "ja-JP",
     "Great proposal. Can we discuss next steps?", "素晴らしい提案でした。次のステップを話せますか？",
     "ぜひ。来月、東京でお会いしましょう。", "Absolutely. Let's meet in Tokyo next month."),
]
SCENE_S, TITLE_S = 10.5, 4.5
CYCLE = SCENE_S * len(SCENES) + TITLE_S

keyframes: list[str] = []


def pct(seconds):
    return round(100 * seconds / CYCLE, 3)


def show(name, on, off, fade=0.35, move=0):
    """A class visible from `on` to `off` seconds into the cycle, rising `move` px as it appears."""
    a, b, on, off = pct(max(on - fade, 0)), pct(min(off + fade, CYCLE)), pct(on), pct(off)
    t0, t1 = f"translateY({move}px)", "translateY(0)"
    keyframes.append(
        f"@keyframes {name}{{0%,{a}%{{opacity:0;transform:{t0}}}{on}%,{off}%{{opacity:1;transform:{t1}}}"
        f"{b}%,100%{{opacity:0;transform:{t1}}}}}"
        f".{name}{{opacity:0;animation:{name} {CYCLE}s linear infinite}}")
    return name


def flow(name, on, off):
    """A dashed path that draws itself from `on` to `off` seconds, then fades."""
    a, b, c, d = pct(on), pct(on + 0.1), pct(off), pct(off + 0.6)
    keyframes.append(
        f"@keyframes {name}{{0%,{a}%{{stroke-dashoffset:400;opacity:0}}{b}%{{opacity:1}}"
        f"{c}%{{stroke-dashoffset:0;opacity:1}}{d}%,100%{{stroke-dashoffset:0;opacity:0}}}}"
        f".{name}{{stroke-dasharray:400;animation:{name} {CYCLE}s ease-in-out infinite}}")
    return name


def esc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def text(x, y, s, size=20, fill=INK, weight=400, anchor="middle", extra=""):
    return (f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" fill="{fill}" '
            f'text-anchor="{anchor}" {extra}>{esc(s)}</text>')


def wide(ch):
    return unicodedata.east_asian_width(ch) in "WF"


def width(s, size):
    return sum(size * (1.0 if wide(ch) else 0.52) for ch in s)


def wrap(s, size, max_w):
    """Greedy wrap: by word for spaced scripts, by character for CJK (never starting a line with punctuation)."""
    tokens, buf = [], ""
    for ch in s:
        if wide(ch):
            if buf: tokens.append(buf); buf = ""
            tokens.append(ch)
        elif ch == " ":
            tokens.append(buf + ch); buf = ""
        else:
            buf += ch
    if buf: tokens.append(buf)
    lines, line = [], ""
    for t in tokens:
        if line and width(line + t, size) > max_w and unicodedata.category(t[0])[0] != "P":
            lines.append(line.rstrip()); line = t.lstrip()
        else:
            line += t
    return lines + [line.rstrip()] if line else lines


def bubble(label, body, color, cls, tail_x, side):
    """Bubble above a person; grows to two lines when needed. `side` = which half of the frame."""
    size, pad, max_w = 22, 24, 430
    lines = wrap(body, size, max_w)
    w = max(max(width(l, size) for l in lines), width(label, 14)) + 2 * pad
    h = 44 + 30 * len(lines)
    x = 50 if side == "left" else W - 50 - w
    y = 236 - h - 24
    tail = f"M{tail_x - 14},{y + h - 2} L{tail_x},{y + h + 22} L{tail_x + 14},{y + h - 2}"
    body_svg = "".join(text(x + pad, y + 64 + 30 * i, l, size, INK, 500, "start") for i, l in enumerate(lines))
    return (f'<g class="{cls}"><path d="{tail}Z" fill="#fff"/><path d="{tail}" fill="none" stroke="{color}" stroke-width="2.5" stroke-linejoin="round"/>'
            f'<rect x="{x}" y="{y}" width="{w:.0f}" height="{h}" rx="20" fill="#fff" stroke="{color}" stroke-width="2.5"/>'
            f'<rect x="{tail_x - 13}" y="{y + h - 3}" width="26" height="3" fill="#fff"/>'
            + text(x + pad, y + 32, label, 14, color, 650, "start", 'letter-spacing="0.6"') + body_svg + "</g>")


def person(cx, color, label, ear_side):
    """Simple bust facing the phone, with one AirPod on the ear toward the phone."""
    head_y = 360
    ex = cx - 66 if ear_side == "left" else cx + 66
    flip = -1 if ear_side == "left" else 1
    pod = (f'<g transform="translate({ex},{head_y + 4}) scale({flip},1)">'
           f'<rect x="-6" y="-14" width="20" height="24" rx="10" fill="#fff" stroke="#C9CED8" stroke-width="2"/>'
           f'<rect x="6" y="2" width="8" height="34" rx="4" fill="#fff" stroke="#C9CED8" stroke-width="2"/></g>')
    return (f'<path d="M{cx - 120},600 C{cx - 120},500 {cx - 70},468 {cx},468 C{cx + 70},468 {cx + 120},500 {cx + 120},600 Z" fill="{color}" opacity="0.9"/>'
            f'<circle cx="{cx}" cy="{head_y}" r="66" fill="{color}"/>'
            f'<circle cx="{cx}" cy="{head_y}" r="66" fill="#fff" opacity="0.18"/>'
            + pod + text(cx, 640, label, 24, INK, 700))


def ear_glow(cx, side, cls, color):
    ex = cx - 80 if side == "left" else cx + 80
    d = -1 if side == "left" else 1
    arcs = "".join(f'<path d="M{ex + d * r * 0.2},{344 - r} q{d * r},{r} 0,{2 * r}" fill="none" stroke="{color}" '
                   f'stroke-width="4" stroke-linecap="round" opacity="{1 - i * 0.25}"/>' for i, r in enumerate((18, 30, 42)))
    return f'<g class="{cls}">{arcs}</g>'


def phone_lines(y, header, body, cls, color, flipped=False):
    """One caption inside the phone screen. `flipped` captions are laid out like the bottom half,
    then turned 180° into the top half so they face the person across the table."""
    lines = wrap(body, 14, 160)[:3]
    g = text(558, y, header, 13, color, 650, "start") + "".join(
        text(558, y + 20 + 19 * i, l, 14, INK, 400, "start") for i, l in enumerate(lines))
    inner = f'<g class="{cls}">{g}</g>'
    return f'<g transform="rotate(180 640 390)">{inner}</g>' if flipped else inner


def scene_svg(i, scene):
    setting, lang_name, locale, you_say, they_hear, they_say, you_hear = scene
    t = i * SCENE_S
    s = lambda name: f"{name}{i}"
    chip_w = width(setting, 21) + 52
    return "\n".join([
        # Where we are, and the other person's language.
        f'<g class="{show(s("set"), t + 0.2, t + SCENE_S - 0.5)}">'
        f'<rect x="{640 - chip_w / 2:.0f}" y="30" width="{chip_w:.0f}" height="44" rx="22" fill="#fff" stroke="#D5D9E2" stroke-width="2"/>'
        + text(640, 59, setting, 21, INK, 600) + "</g>",
        f'<g class="{show(s("lang"), t + 0.2, t + SCENE_S - 0.5)}">' + text(R, 668, f"{lang_name} · right AirPod", 17, MUTED) + "</g>",
        # Turn A: you speak English; they hear their language.
        bubble("YOU SAY", you_say, HOST, show(s("aSay"), t + 0.5, t + 3.8, move=8), L, "left"),
        f'<path class="{flow(s("aIn"), t + 0.9, t + 2.1)}" d="M{L + 80},410 C400,440 450,520 524,520" fill="none" stroke="{HOST}" stroke-width="4" stroke-linecap="round"/>',
        phone_lines(415, "You · en-US", you_say, show(s("aCap"), t + 1.6, t + SCENE_S - 0.6), HOST),
        phone_lines(415, f"Them · {locale}", they_hear, show(s("aTr"), t + 2.6, t + SCENE_S - 0.6), HOST, flipped=True),
        f'<path class="{flow(s("aOut"), t + 2.7, t + 3.6)}" d="M756,260 C850,250 900,300 {R - 100},340" fill="none" stroke="{HOST}" stroke-width="4" stroke-linecap="round"/>',
        ear_glow(R, "left", show(s("aEar"), t + 3.3, t + 5.2, fade=0.2), HOST),
        bubble("THEY HEAR · IN THEIR EAR", they_hear, HOST, show(s("aHeard"), t + 3.4, t + 5.6, move=8), R, "right"),
        # Turn B: they answer in their language; you hear English.
        bubble("THEY SAY", they_say, GUEST, show(s("bSay"), t + 6.0, t + 8.0, move=8), R, "right"),
        f'<path class="{flow(s("bIn"), t + 6.3, t + 7.4)}" d="M{R - 80},410 C880,440 830,520 756,520" fill="none" stroke="{GUEST}" stroke-width="4" stroke-linecap="round"/>',
        phone_lines(500, f"Them · {locale}", they_say, show(s("bCap"), t + 6.8, t + SCENE_S - 0.6), GUEST, flipped=True),
        phone_lines(500, "You · en-US", you_hear, show(s("bTr"), t + 7.7, t + SCENE_S - 0.6), GUEST),
        f'<path class="{flow(s("bOut"), t + 7.8, t + 8.7)}" d="M524,260 C430,250 380,300 {L + 100},340" fill="none" stroke="{GUEST}" stroke-width="4" stroke-linecap="round"/>',
        ear_glow(L, "right", show(s("bEar"), t + 8.3, t + SCENE_S - 0.3, fade=0.2), GUEST),
        bubble("YOU HEAR · IN YOUR EAR", you_hear, GUEST, show(s("bHeard"), t + 8.4, t + SCENE_S - 0.2, move=8), L, "left"),
    ])


def build() -> str:
    keyframes.clear()
    stage_end = SCENE_S * len(SCENES)
    stage = show("stage", 0.1, stage_end - 0.4, fade=0.6)
    tag = show("tag", stage_end + 0.3, CYCLE - 0.4, fade=0.6, move=10)

    phone = ('<rect x="530" y="150" width="220" height="480" rx="36" fill="#141A26"/>'
             '<rect x="542" y="162" width="196" height="456" rx="26" fill="#FFFFFF"/>'
             '<rect x="605" y="172" width="70" height="20" rx="10" fill="#141A26"/>'
             '<line x1="556" y1="390" x2="724" y2="390" stroke="#E3E6EC" stroke-width="2"/>'
             '<circle cx="640" cy="606" r="5" fill="#9AA3B2"/>')

    tagline = (f'<g class="{tag}">'
               + text(640, 290, "AirTalk", 84, INK, 800, extra='letter-spacing="-2"')
               + text(640, 350, "Two people, one pair of AirPods, any two languages.", 28, INK, 500)
               + "".join(
                   f'<rect x="{x - w / 2}" y="394" width="{w}" height="46" rx="23" fill="#fff" stroke="#D5D9E2" stroke-width="2"/>'
                   + text(x, 424, s, 19, INK, 600)
                   for x, w, s in ((400, 250, "100% on-device"), (640, 200, "~1 s delay"), (880, 250, "No reading needed")))
               + text(640, 490, "iPhone · iOS 26 · Apple Speech + Translation", 19, MUTED)
               + "</g>")

    scenes = "\n".join(scene_svg(i, sc) for i, sc in enumerate(SCENES))
    style = "".join(keyframes)
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" font-family="{FONT}" role="img" aria-label="Illustration: two people share one pair of AirPods. An English speaker talks with Portuguese, Italian and Japanese speakers, and each person hears the other in their own language, in their own ear.">
<title>AirTalk: one AirPod each, translated in your own ear</title>
<style>{style}</style>
<rect width="{W}" height="{H}" rx="28" fill="{BG}"/>
<g class="{stage}">
{person(L, HOST, "You", "right")}
{person(R, GUEST, "Them", "left")}
{text(L, 668, "English · left AirPod", 17, MUTED)}
{phone}
</g>
{scenes}
{tagline}
</svg>
'''


def render_mp4(svg: str, fps=30):
    chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
    tmp = Path(tempfile.mkdtemp())
    frames = int(CYCLE * fps)

    def frame(i):
        t = i / fps
        frozen = svg.replace("<style>", f"<style>*{{animation-play-state:paused!important;animation-delay:-{t:.4f}s!important}}", 1)
        html = tmp / f"f{i:04d}.html"
        html.write_text(f"<html><body style='margin:0;background:{BG}'>{frozen}</body></html>")
        # Each Chrome needs its own profile to run in parallel; retry the odd crash.
        for attempt in range(3):
            done = subprocess.run([chrome, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1",
                                   f"--user-data-dir={tmp / f'profile{i}'}", f"--window-size={W},{H}",
                                   f"--screenshot={tmp / f'f{i:04d}.png'}", html.as_uri()], capture_output=True)
            if done.returncode == 0 and (tmp / f"f{i:04d}.png").exists():
                shutil.rmtree(tmp / f"profile{i}", ignore_errors=True)
                return
        raise RuntimeError(f"frame {i} failed")

    with ThreadPoolExecutor(6) as pool:
        list(pool.map(frame, range(frames)))
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", str(fps), "-i", str(tmp / "f%04d.png"),
                    "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "18", "-movflags", "+faststart",
                    str(OUT / "airtalk-demo.mp4")], check=True)
    shutil.rmtree(tmp)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    svg = build()
    (OUT / "airtalk-demo.svg").write_text(svg)
    print("wrote", OUT / "airtalk-demo.svg", f"({CYCLE:.1f} s loop)")
    if "--mp4" in sys.argv:
        render_mp4(svg)
        print("wrote", OUT / "airtalk-demo.mp4")
