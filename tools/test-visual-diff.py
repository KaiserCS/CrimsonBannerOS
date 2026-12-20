#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""tools/visual-diff.py on made-up pictures: the same picture matches, small changes stay within tolerance, a focus
ring's worth of changed pixels fails with a diff picture, masks are left out, a missing baseline is reported without
failing, a picture that wasn't drawn fails, a size change fails, --update copies, and PNGs as GTK and grim write them
(RGB and RGBA, every filter) are read back exactly."""
import os
import subprocess
import sys
import tempfile
import zlib
import struct

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
vd = __import__("visual-diff")
TOOL = os.path.join(HERE, "visual-diff.py")
W, H = 120, 80


def picture(ring=None, clock=0, size=(W, H)):
    """A dark window with a pale panel; ring (x, y, w, h) adds a 2px red outline; clock shifts a 'clock' area."""
    w, h = size
    rows = []
    for y in range(h):
        row = bytearray()
        for x in range(w):
            c = (30, 30, 34, 255)
            if 20 <= x < 100 and 20 <= y < 60:
                c = (200, 200, 205, 255)
            if 100 <= x < 118 and 70 <= y < 78:
                c = ((clock * 40) % 256, 90, 90, 255)
            if ring:
                rx, ry, rw, rh = ring
                inside = rx <= x < rx + rw and ry <= y < ry + rh
                core = rx + 2 <= x < rx + rw - 2 and ry + 2 <= y < ry + rh - 2
                if inside and not core:
                    c = (200, 20, 40, 255)
            row += bytes(c)
        rows.append(bytes(row))
    return w, h, rows


def write_filtered(path, w, h, rows, rgb):
    """A PNG using every filter in turn (as zlib-compressing encoders do), RGB or RGBA."""
    ch = 3 if rgb else 4
    lines = [bytes(b for i, b in enumerate(r) if not rgb or i % 4 != 3) for r in rows]
    raw, prev = bytearray(), bytes(w * ch)
    for y, line in enumerate(lines):
        kind = y % 5
        out = bytearray()
        for i, v in enumerate(line):
            a = line[i - ch] if i >= ch else 0
            b, c = prev[i], prev[i - ch] if i >= ch else 0
            p = a + b - c
            pred = [0, a, b, (a + b) >> 1,
                    a if abs(p - a) <= abs(p - b) and abs(p - a) <= abs(p - c) else b if abs(p - b) <= abs(p - c) else c][kind]
            out.append((v - pred) & 255)
        raw += bytes((kind,)) + out
        prev = line

    def chunk(k, body):
        return struct.pack(">I", len(body)) + k + body + struct.pack(">I", zlib.crc32(k + body) & 0xffffffff)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2 if rgb else 6, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(bytes(raw))) + chunk(b"IEND", b""))


failures = 0


def check(what, ok):
    global failures
    print(("ok   " if ok else "FAIL ") + what)
    failures += 0 if ok else 1


with tempfile.TemporaryDirectory() as tmp:
    # reading back what was written, both colour types, every filter
    for rgb in (True, False):
        p = os.path.join(tmp, "f.png")
        pic = picture(ring=(30, 30, 40, 20))
        write_filtered(p, *pic, rgb=rgb)
        check(f"{'RGB' if rgb else 'RGBA'} PNG with every filter reads back exactly", vd.read_png(p) == pic)
        vd.write_png(p, *pic)
        check(f"its own PNG reads back ({'RGB' if rgb else 'RGBA'} source)", vd.read_png(p) == pic)

    visual = os.path.join(tmp, "visual")
    os.makedirs(os.path.join(visual, "baselines", "demo"))
    with open(os.path.join(visual, "watched.txt"), "w") as f:
        f.write("demo/same\ndemo/ring\ndemo/clock  mask 100,70,18,8  # the clock\ndemo/nobase\ndemo/missing\n"
                "demo/resized\nother/elsewhere\n")
    screens = os.path.join(tmp, "screens")
    os.makedirs(screens)
    base = picture()
    for name in ("same", "ring", "clock", "missing", "resized"):
        vd.write_png(os.path.join(visual, "baselines", "demo", name + ".png"), *base)
    vd.write_png(os.path.join(screens, "same.png"), *base)
    vd.write_png(os.path.join(screens, "ring.png"), *picture(ring=(30, 30, 40, 20)))
    vd.write_png(os.path.join(screens, "clock.png"), *picture(clock=3))
    vd.write_png(os.path.join(screens, "nobase.png"), *base)
    vd.write_png(os.path.join(screens, "resized.png"), *picture(size=(W + 2, H)))

    out = os.path.join(tmp, "out")
    env = dict(os.environ, CRIMSON_VISUAL_DIR=visual)
    env.pop("GITHUB_STEP_SUMMARY", None)
    r = subprocess.run([sys.executable, TOOL, "demo", screens, "--out", out], env=env, capture_output=True, text=True)
    log = r.stdout
    print(log)
    check("a difference fails (exit 1)", r.returncode == 1)
    check("the same picture matches", "ok        demo/same\n" in log)
    check("a 2px ring round a 40x20 box (224 pixels) fails", "FAIL      demo/ring: 224 pixels changed" in log)
    check("the ring's place is given", "x 30–69, y 30–49" in log)
    check("the log maps where the ring is", "      0   141.\n     32   243.\n     64   ...." in log)
    check("the ring's diff picture is written", os.path.exists(os.path.join(out, "ring-diff.png")))
    diff = vd.read_png(os.path.join(out, "ring-diff.png"))
    check("the diff marks the ring in magenta", diff[2][30][30 * 4:30 * 4 + 4] == b"\xff\x00\xff\xff")
    check("a masked clock is left out", "ok        demo/clock\n" in log)
    check("no baseline is reported, not failed", "NEW       demo/nobase" in log
          and os.path.exists(os.path.join(out, "nobase.png")))
    check("a picture that wasn't drawn fails", "FAIL      demo/missing: it wasn't drawn" in log)
    check("a size change fails", "FAIL      demo/resized: 122x80, the baseline is 120x80" in log)
    check("other parts' pictures aren't looked at", "elsewhere" not in log)

    # within tolerance: a ring round a small box, a 4x4 square (16 pixels), with tolerance 150
    vd.write_png(os.path.join(screens, "ring.png"), *picture(ring=(30, 30, 4, 4)))
    with open(os.path.join(visual, "watched.txt"), "w") as f:
        f.write("demo/ring\ndemo/same  tolerance 0\n")
    r = subprocess.run([sys.executable, TOOL, "demo", screens, "--out", out], env=env, capture_output=True, text=True)
    check("a few changed pixels pass within tolerance", r.returncode == 0 and "16 within tolerance" in r.stdout)

    # anti-aliasing drift (every pixel a little different) is not a change
    drift = [bytes(min(255, v + 10) if i % 4 != 3 else v for i, v in enumerate(row)) for row in base[2]]
    vd.write_png(os.path.join(screens, "same.png"), W, H, drift)
    r = subprocess.run([sys.executable, TOOL, "demo", screens, "--out", out], env=env, capture_output=True, text=True)
    check("small colour drift everywhere is not a change", r.returncode == 0 and "ok        demo/same\n" in r.stdout)

    # --update copies the watched pictures over their baselines
    r = subprocess.run([sys.executable, TOOL, "--update", "demo", screens], env=env, capture_output=True, text=True)
    check("--update copies", r.returncode == 0
          and vd.read_png(os.path.join(visual, "baselines", "demo", "ring.png")) == vd.read_png(os.path.join(screens, "ring.png")))

    # a bad watched.txt line is refused
    with open(os.path.join(visual, "watched.txt"), "w") as f:
        f.write("demo/same mask 1,2,3\n")
    r = subprocess.run([sys.executable, TOOL, "demo", screens], env=env, capture_output=True, text=True)
    check("a bad mask is refused", r.returncode != 0 and "watched.txt:1" in r.stderr)

print("test-visual-diff: " + ("passed" if not failures else f"{failures} failed"))
sys.exit(1 if failures else 0)
