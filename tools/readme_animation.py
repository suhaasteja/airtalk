#!/usr/bin/env python3
"""Generates docs/media/airtalk-demo.svg: an animated illustration of a two-person AirTalk
conversation (not a screen recording). CSS keyframes, so it plays inline on GitHub.

  python3 tools/readme_animation.py            # writes the SVG
  python3 tools/readme_animation.py --mp4      # also renders docs/media/airtalk-demo.mp4 (Chrome + ffmpeg)
"""
import shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "docs" / "media"
W, H, CYCLE = 1280, 720, 14.0
FONT = "-apple-system, BlinkMacSystemFont, 'Segoe UI', Helvetica, Arial, sans-serif"

HOST, GUEST = "#2F6FEB", "#F08C2B"
INK, MUTED, BG = "#1B2333", "#6B7385", "#F5F6FA"

# Two turns of the conversation.
A_SAID, A_HEARD = "The kitchen sink is leaking.", "A pia da cozinha está vazando."
B_SAID, B_HEARD = "Posso passar aí amanhã de manhã.", "I can come by tomorrow morning."

keyframes: list[str] = []


def show(name, on, off, fade=1.5, move=0):
    """A class visible from `on`% to `off`% of the cycle, optionally rising `move` px as it appears."""
    a, b = max(on - fade, 0), min(off + fade, 100)
    t0, t1 = f"translateY({move}px)", "translateY(0)"
    keyframes.append(
        f"@keyframes {name}{{0%,{a}%{{opacity:0;transform:{t0}}}{on}%,{off}%{{opacity:1;transform:{t1}}}"
        f"{b}%,100%{{opacity:0;transform:{t1}}}}}"
        f".{name}{{opacity:0;animation:{name} {CYCLE}s linear infinite}}")
    return name


def flow(name, on, off):
    """A dashed path that draws itself from `on`% to `off`%, then fades."""
    keyframes.append(
        f"@keyframes {name}{{0%,{on}%{{stroke-dashoffset:400;opacity:0}}{on + 0.5}%{{opacity:1}}"
        f"{off}%{{stroke-dashoffset:0;opacity:1}}{off + 4}%,100%{{stroke-dashoffset:0;opacity:0}}}}"
        f".{name}{{stroke-dasharray:400;animation:{name} {CYCLE}s ease-in-out infinite}}")
    return name


def text(x, y, s, size=20, fill=INK, weight=400, anchor="middle", extra=""):
    return (f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" fill="{fill}" '
            f'text-anchor="{anchor}" {extra}>{s}</text>')


def bubble(x, y, w, label, body, color, cls, tail_x):
    """Speech/translation bubble with its top-left corner at (x, y) and a tail down at `tail_x`."""
    h = 92
    tail = f"M{tail_x - 14},{y + h - 2} L{tail_x},{y + h + 24} L{tail_x + 14},{y + h - 2}"
    return (f'<g class="{cls}"><path d="{tail}Z" fill="#fff"/><path d="{tail}" fill="none" stroke="{color}" stroke-width="2.5" stroke-linejoin="round"/>'
            f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="22" fill="#fff" stroke="{color}" stroke-width="2.5"/>'
            + text(x + 24, y + 34, label, 15, color, 600, "start", 'letter-spacing="0.5"')
            + text(x + 24, y + 68, body, 23, INK, 500, "start")
            + f'<rect x="{tail_x - 13}" y="{y + h - 3}" width="26" height="3" fill="#fff"/>' + "</g>")


def person(cx, color, label, sub, ear_side):
    """Simple bust facing the phone, with one AirPod on the outer ear."""
    head_y = 360
    ex = cx - 66 if ear_side == "left" else cx + 66
    flip = -1 if ear_side == "left" else 1
    pod = (f'<g transform="translate({ex},{head_y + 4}) scale({flip},1)">'
           f'<rect x="-6" y="-14" width="20" height="24" rx="10" fill="#fff" stroke="#C9CED8" stroke-width="2"/>'
           f'<rect x="6" y="2" width="8" height="34" rx="4" fill="#fff" stroke="#C9CED8" stroke-width="2"/></g>')
    return (f'<path d="M{cx - 120},600 C{cx - 120},500 {cx - 70},468 {cx},468 C{cx + 70},468 {cx + 120},500 {cx + 120},600 Z" fill="{color}" opacity="0.9"/>'
            f'<circle cx="{cx}" cy="{head_y}" r="66" fill="{color}"/>'
            f'<circle cx="{cx}" cy="{head_y}" r="66" fill="#fff" opacity="0.18"/>'
            + pod
            + text(cx, 640, label, 24, INK, 700) + text(cx, 668, sub, 17, MUTED))


def ear_glow(cx, side, cls, color):
    ex = cx - 80 if side == "left" else cx + 80
    d = -1 if side == "left" else 1
    arcs = "".join(f'<path d="M{ex + d * r * 0.2},{344 - r} q{d * r},{r} 0,{2 * r}" fill="none" stroke="{color}" '
                   f'stroke-width="4" stroke-linecap="round" opacity="{1 - i * 0.25}"/>' for i, r in enumerate((18, 30, 42)))
    return f'<g class="{cls}">{arcs}</g>'


def phone_lines(x, y, lines, cls, color, flipped=False):
    """Caption lines inside the phone screen. `flipped` lines are laid out like the bottom half,
    then turned 180° into the top half so they face the person across the table."""
    g = "".join(text(x, y + i * 22, s, 15, color if i == 0 else INK, 600 if i == 0 else 400, "start") for i, s in enumerate(lines))
    inner = f'<g class="{cls}">{g}</g>'
    return f'<g transform="rotate(180 640 390)">{inner}</g>' if flipped else inner


def build() -> str:
    L, R = 210, 1070
    # Turn A: host speaks English → guest hears Portuguese.
    a_say = show("aSay", 4, 30, move=8)
    a_in = flow("aIn", 8, 18)
    a_cap = show("aCap", 13, 82)
    a_tr = show("aTr", 21, 82)
    a_out = flow("aOut", 22, 30)
    a_ear = show("aEar", 26, 40, fade=1)
    a_heard = show("aHeard", 27, 42, move=8)
    # Turn B: guest speaks Portuguese → host hears English.
    b_say = show("bSay", 44, 68, move=8)
    b_in = flow("bIn", 47, 57)
    b_cap = show("bCap", 52, 82)
    b_tr = show("bTr", 60, 82)
    b_out = flow("bOut", 61, 69)
    b_ear = show("bEar", 65, 79, fade=1)
    b_heard = show("bHeard", 66, 81, move=8)
    tag = show("tag", 85, 98, fade=2.5, move=10)
    scene = show("scene", 2, 84, fade=2.5)
    sub = show("sub", 4, 84, fade=2.5)

    flows = (
        f'<path class="{a_in}" d="M{L + 80},410 C400,440 450,520 524,520" fill="none" stroke="{HOST}" stroke-width="4" stroke-linecap="round"/>'
        f'<path class="{a_out}" d="M756,260 C850,250 900,300 {R - 100},340" fill="none" stroke="{HOST}" stroke-width="4" stroke-linecap="round"/>'
        f'<path class="{b_in}" d="M{R - 80},410 C880,440 830,520 756,520" fill="none" stroke="{GUEST}" stroke-width="4" stroke-linecap="round"/>'
        f'<path class="{b_out}" d="M524,260 C430,250 380,300 {L + 100},340" fill="none" stroke="{GUEST}" stroke-width="4" stroke-linecap="round"/>')

    phone = (
        '<rect x="530" y="150" width="220" height="480" rx="36" fill="#141A26"/>'
        '<rect x="542" y="162" width="196" height="456" rx="26" fill="#FFFFFF"/>'
        '<rect x="605" y="172" width="70" height="20" rx="10" fill="#141A26"/>'
        '<line x1="556" y1="390" x2="724" y2="390" stroke="#E3E6EC" stroke-width="2"/>'
        # Guest's half (top, upside down so it faces them); host's half (bottom).
        + phone_lines(558, 425, ["Them · pt-BR", "A pia da cozinha", "está vazando."], a_tr, GUEST, flipped=True)
        + phone_lines(558, 505, ["Them · pt-BR", "Posso passar aí", "amanhã de manhã."], b_cap, GUEST, flipped=True)
        + phone_lines(558, 425, ["You · en-US", "The kitchen sink", "is leaking."], a_cap, HOST)
        + phone_lines(558, 505, ["You · en-US", "I can come by", "tomorrow morning."], b_tr, HOST)
        + '<circle cx="640" cy="606" r="5" fill="#9AA3B2"/>')

    bubbles = (
        bubble(L - 150, 120, 420, "YOU SAY", A_SAID, HOST, a_say, L)
        + bubble(R - 300, 120, 450, "THEY HEAR · IN THEIR EAR", A_HEARD, HOST, a_heard, R)
        + bubble(R - 340, 120, 490, "THEY SAY", B_SAID, GUEST, b_say, R)
        + bubble(L - 150, 120, 430, "YOU HEAR · IN YOUR EAR", B_HEARD, GUEST, b_heard, L))

    tagline = (f'<g class="{tag}">'
               + text(640, 300, "AirTalk", 84, INK, 800, extra='letter-spacing="-2"')
               + text(640, 360, "One AirPod each. Each person hears the other in their own language.", 26, INK, 500)
               + "".join(
                   f'<rect x="{x - w / 2}" y="404" width="{w}" height="46" rx="23" fill="#fff" stroke="#D5D9E2" stroke-width="2"/>'
                   + text(x, 434, s, 19, INK, 600)
                   for x, w, s in ((400, 250, "100% on-device"), (640, 200, "~1 s delay"), (880, 250, "Any language pair")))
               + text(640, 500, "iPhone · iOS 26 · Apple Speech + Translation", 19, MUTED)
               + "</g>")

    style = "".join(keyframes)
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" font-family="{FONT}" role="img" aria-label="Illustration: two people share one pair of AirPods; each one speaks, and the other hears the translation in their own ear.">
<title>AirTalk: one AirPod each, translated in your own ear</title>
<style>{style}</style>
<rect width="{W}" height="{H}" rx="28" fill="{BG}"/>
<g class="{sub}">{text(640, 60, "Live translation between two people sharing one pair of AirPods", 22, MUTED, 500)}</g>
<g class="{scene}">
{person(L, HOST, "You", "English · left AirPod", "right")}
{person(R, GUEST, "Them", "Português · right AirPod", "left")}
{phone}
{flows}
{ear_glow(R, "left", a_ear, HOST)}
{ear_glow(L, "right", b_ear, GUEST)}
</g>
{bubbles}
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
    print("wrote", OUT / "airtalk-demo.svg")
    if "--mp4" in sys.argv:
        render_mp4(svg)
        print("wrote", OUT / "airtalk-demo.mp4")
