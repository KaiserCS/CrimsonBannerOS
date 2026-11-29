#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Crimson Banner OS's system sounds, synthesised: no recordings, no samples, nothing to license but this script.
# Chimes, all in C with a little hall around them: rising for start-up and sign-in, two quick notes for messages, two
# low falling ones for errors, and a mechanical shutter for the camera.
#   tools/make-sounds.py            write RedStarOS/Assets/Sounds/*.wav (the shell plays these; the Arch package
#                                   installs them as the "crimson-banner" sound theme, under freedesktop names)
#   tools/make-sounds.py --check    check the files in the tree are what this script makes (check.sh)
# Python's standard library only.
import math, os, random, struct, sys, wave

RATE = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "RedStarOS", "Assets", "Sounds")

NOTE = {"A3": 220.00, "C4": 261.63, "D4": 293.66, "E4": 329.63, "G4": 392.00, "A4": 440.00, "C5": 523.25,
        "E5": 659.25, "G5": 783.99, "C6": 1046.50, "E6": 1318.51, "G6": 1567.98}


def blank(seconds):
    return [0.0] * int(seconds * RATE)


def add(buf, start, samples):
    i0 = int(start * RATE)
    for i, s in enumerate(samples):
        if i0 + i < len(buf):
            buf[i0 + i] += s


def chime(f, dur, amp):
    """A chime: a soft strike, near-harmonic partials (so it's sweet rather than clangy) that fade from the top
    down, and a gentle shimmer from a pair of slightly detuned fundamentals."""
    partials = [(1.0, 1.0, 1.0), (2.0, 0.28, 0.55), (3.0, 0.10, 0.35), (4.16, 0.04, 0.22)]
    out = []
    for i in range(int(dur * RATE)):
        x = i / RATE
        attack = math.sin(min(1.0, x / 0.006) * math.pi / 2)
        s = 0.0
        for ratio, a, keep in partials:
            s += a * math.exp(-x / (dur * keep * 0.38)) * math.sin(2 * math.pi * f * ratio * x)
        s += 0.25 * math.exp(-x / (dur * 0.38)) * math.sin(2 * math.pi * (f * 1.0012) * x)
        tail = min(1.0, (dur - x) / (dur * 0.3))   # faded out, never cut off while it rings (a cut clicks)
        out.append(amp * attack * tail * s)
    return out


def shutter(rng):
    """A mechanical shutter: two short clicks of filtered noise and a low thump."""
    buf = blank(0.22)
    for start, amp in ((0.0, 1.0), (0.085, 0.75)):
        n, lp = [], 0.0
        for i in range(int(0.035 * RATE)):
            x = i / RATE
            lp += 0.35 * (rng.uniform(-1, 1) - lp)
            n.append(amp * math.exp(-x / 0.006) * lp + amp * 0.5 * math.exp(-x / 0.012) * math.sin(2 * math.pi * 140 * x))
        add(buf, start, n)
    return buf


def hall(buf, wet=0.16):
    """A small hall (Schroeder: four combs, two all-passes), so the sounds don't stop dead."""
    tail = buf + [0.0] * int(0.6 * RATE)
    combs = []
    for ms, fb in ((29.7, 0.80), (37.1, 0.79), (41.1, 0.78), (43.7, 0.77)):
        d = int(ms / 1000 * RATE)
        line = [0.0] * len(tail)
        for i, s in enumerate(tail):
            line[i] = s + (fb * line[i - d] if i >= d else 0.0)
        combs.append(line)
    rev = [sum(c[i] for c in combs) / 4 for i in range(len(tail))]
    for ms, g in ((5.0, 0.7), (1.7, 0.7)):
        d = int(ms / 1000 * RATE)
        y = [0.0] * len(rev)
        for i, s in enumerate(rev):
            xd = rev[i - d] if i >= d else 0.0
            yd = y[i - d] if i >= d else 0.0
            y[i] = -g * s + xd + g * yd
        rev = y
    return [tail[i] + wet * rev[i] for i in range(len(tail))]


def finish(buf, peak=0.70):
    """Peak at -3 dB, the very end faded, the silence trimmed."""
    top = max(abs(s) for s in buf) or 1.0
    buf = [s * peak / top for s in buf]
    last = max(i for i, s in enumerate(buf) if abs(s) > 0.0005)
    buf = buf[: last + 1]
    fade = min(len(buf), int(0.05 * RATE))
    for i in range(fade):
        buf[len(buf) - fade + i] *= 1 - i / fade
    return buf


def startup():
    """The banner raised: a chime rising through C major to the octave, the last note left to ring."""
    b = blank(2.4)
    for start, note, dur, amp in ((0.00, "C5", 1.6, 0.42), (0.16, "E5", 1.6, 0.40), (0.32, "G5", 1.6, 0.40),
                                  (0.48, "C6", 1.9, 0.46)):
        add(b, start, chime(NOTE[note], dur, amp))
    return finish(hall(b, wet=0.22))


def login():
    """Signed in: two chimes rising a fourth."""
    b = blank(1.6)
    add(b, 0.00, chime(NOTE["G5"], 1.2, 0.45))
    add(b, 0.17, chime(NOTE["C6"], 1.4, 0.45))
    return finish(hall(b, wet=0.20))


def notify():
    """A message: two quick chimes, a major third apart."""
    b = blank(1.2)
    add(b, 0.00, chime(NOTE["E6"], 0.9, 0.45))
    add(b, 0.10, chime(NOTE["C6"], 1.0, 0.50))
    return finish(hall(b, wet=0.18), peak=0.6)


def error():
    """Refused: two low chimes falling, short and soft."""
    b = blank(0.9)
    add(b, 0.00, chime(NOTE["E4"], 0.55, 0.55))
    add(b, 0.14, chime(NOTE["C4"], 0.70, 0.55))
    return finish(hall(b, wet=0.12), peak=0.6)


def camera():
    return finish(hall(shutter(random.Random(7)), wet=0.06), peak=0.6)


SOUNDS = {"startup": startup, "login": login, "notify": notify, "error": error, "camera": camera}


def write(path, samples):
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(round(max(-1.0, min(1.0, s)) * 32767))) for s in samples))


def read(path):
    with wave.open(path, "rb") as w:
        data = w.readframes(w.getnframes())
    return struct.unpack("<%dh" % (len(data) // 2), data)


def main():
    check = "--check" in sys.argv
    os.makedirs(OUT, exist_ok=True)
    bad = 0
    for name, make in SOUNDS.items():
        samples = make()
        path = os.path.join(OUT, name + ".wav")
        if check:
            want = [int(round(max(-1.0, min(1.0, s)) * 32767)) for s in samples]
            try:
                got = read(path)
            except (OSError, wave.Error, EOFError) as e:
                print(f"{name}.wav: {e}"); bad += 1; continue
            # a little room for another machine's maths library
            if len(got) != len(want) or max(abs(a - b) for a, b in zip(got, want)) > 4:
                print(f"{name}.wav isn't what tools/make-sounds.py makes: run it and commit the result"); bad += 1
        else:
            write(path, samples)
            print(f"{path}: {len(samples) / RATE:.2f} s")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
