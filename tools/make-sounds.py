#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Crimson Banner OS's system sounds, synthesised: no recordings, no samples, nothing to license but this script.
# The character is the banner's: brass-like signal calls for the big moments, a struck bell for messages, a muted low
# call for errors, a mechanical shutter for the camera. All in C, with a little hall around them.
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


def bell(f, dur, amp):
    """A struck bell: inharmonic partials, the high ones dying first, the fundamental beating slowly."""
    partials = [(1.0, 1.0, 1.0), (2.0, 0.42, 0.55), (2.76, 0.20, 0.38), (5.40, 0.09, 0.22), (8.93, 0.035, 0.12)]
    out = []
    for i in range(int(dur * RATE)):
        x = i / RATE
        attack = min(1.0, x / 0.002)
        s = 0.0
        for ratio, a, keep in partials:
            s += a * math.exp(-x / (dur * keep * 0.45)) * math.sin(2 * math.pi * f * ratio * x)
        s += 0.35 * math.exp(-x / (dur * 0.45)) * math.sin(2 * math.pi * (f + 0.9) * x)   # the slow beat
        tail = min(1.0, (dur - x) / (dur * 0.3))   # faded out, never cut off while it rings (a cut clicks)
        out.append(amp * attack * tail * s)
    return out


def brass(f, dur, amp, bright=1.0):
    """A brass-like call: harmonics that bloom in from the bottom (the higher, the later), a held note with a
    little vibrato once it's sounding, and a short release. bright < 1 mutes it."""
    n_harm = 10
    out = []
    release = min(0.12, dur * 0.4)
    for i in range(int(dur * RATE)):
        x = i / RATE
        env = min(1.0, x / 0.025) * (1.0 if x < dur - release else max(0.0, (dur - x) / release))
        vib = 1.0 + (0.0025 * math.sin(2 * math.pi * 5.2 * x) * min(1.0, max(0.0, (x - 0.18) / 0.2)))
        s = 0.0
        for n in range(1, n_harm + 1):
            bloom = min(1.0, x / (0.010 + 0.007 * n))
            s += bloom * (bright ** (n - 1)) / (n ** 1.15) * math.sin(2 * math.pi * f * n * vib * x)
        out.append(amp * env * s)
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
    """The banner raised: a rising call to a held fifth, the bell on top."""
    b = blank(2.0)
    for start, note, dur in ((0.00, "G4", 0.17), (0.19, "C5", 0.17), (0.38, "E5", 0.17), (0.57, "G5", 1.30)):
        add(b, start, brass(NOTE[note], dur, 0.55))
    add(b, 0.57, brass(NOTE["C4"], 1.30, 0.30, bright=0.8))
    add(b, 0.57, brass(NOTE["G4"], 1.30, 0.22, bright=0.8))
    add(b, 0.57, bell(NOTE["C6"], 1.4, 0.18))
    return finish(hall(b))


def login():
    """Signed in: a soft rising fourth and fifth."""
    b = blank(1.4)
    add(b, 0.00, brass(NOTE["C5"], 0.60, 0.45, bright=0.85))
    add(b, 0.15, brass(NOTE["G5"], 0.95, 0.45, bright=0.85))
    add(b, 0.15, bell(NOTE["G5"], 1.1, 0.25))
    return finish(hall(b))


def notify():
    """A message: two struck bells, a fifth apart."""
    b = blank(1.1)
    add(b, 0.00, bell(NOTE["C6"], 0.9, 0.55))
    add(b, 0.11, bell(NOTE["G6"], 0.9, 0.45))
    return finish(hall(b), peak=0.6)


def error():
    """Refused: a short, muted, falling call, low."""
    b = blank(0.6)
    add(b, 0.00, brass(NOTE["D4"], 0.14, 0.6, bright=0.6))
    add(b, 0.15, brass(NOTE["A3"], 0.30, 0.6, bright=0.6))
    return finish(hall(b, wet=0.10), peak=0.6)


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
