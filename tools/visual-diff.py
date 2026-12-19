#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Compares the pictures a CI part draws (tools/ci-part.sh) with the approved ones in tools/visual/baselines, so a
change to how the desktop looks (a stray focus ring, GTK's blue outline) fails the check before anyone runs it.

  tools/visual-diff.py PART [SCREENS] [--out DIR] [--update]

SCREENS is the part's pictures (default screens/PART). Only the pictures tools/visual/watched.txt names are compared.
A picture differs when more than its tolerance of pixels (default 150) changed by more than 24 in a colour channel,
outside its masks. For each one that differs, or has no baseline yet, DIR (default visual-diff/PART) gets the new
picture, the baseline and a -diff.png with the changes in magenta over a faded baseline; with GITHUB_STEP_SUMMARY set a
table goes there too.

--update copies the watched pictures over their baselines (after a change meant to alter the look: check the -diff.png
first). Exit codes: 0 all match (missing baselines are reported, not failed), 1 a picture differs or wasn't drawn,
2 bad usage or an unreadable picture. Standard library only: no new dependency for CI or a workstation.
"""
import os
import shutil
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
VISUAL = os.environ.get("CRIMSON_VISUAL_DIR") or os.path.join(HERE, "visual")
CHANNEL_DELTA = 24
DEFAULT_TOLERANCE = 150
TILE = 32


class PngError(Exception):
    pass


def read_png(path):
    """(width, height, rows): rows a list of RGBA bytes, from an 8-bit non-interlaced PNG (what GTK and grim write)."""
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise PngError(f"{path}: not a PNG")
    pos, idat, palette, trns = 8, [], None, None
    width = height = depth = ctype = interlace = None
    while pos < len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if kind == b"IHDR":
            width, height, depth, ctype, _, _, interlace = struct.unpack(">IIBBBBB", body)
        elif kind == b"PLTE":
            palette = body
        elif kind == b"tRNS":
            trns = body
        elif kind == b"IDAT":
            idat.append(body)
        elif kind == b"IEND":
            break
    if depth != 8 or interlace != 0 or ctype not in (0, 2, 3, 4, 6):
        raise PngError(f"{path}: only 8-bit, non-interlaced PNGs are read (depth {depth}, type {ctype})")
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[ctype]
    raw = zlib.decompress(b"".join(idat))
    stride = width * channels
    rows, prev = [], bytearray(stride)
    for y in range(height):
        start = y * (stride + 1)
        kind, line = raw[start], bytearray(raw[start + 1:start + 1 + stride])
        if kind == 1:
            for i in range(channels, stride):
                line[i] = (line[i] + line[i - channels]) & 255
        elif kind == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 255
        elif kind == 3:
            for i in range(stride):
                left = line[i - channels] if i >= channels else 0
                line[i] = (line[i] + ((left + prev[i]) >> 1)) & 255
        elif kind == 4:
            for i in range(stride):
                a = line[i - channels] if i >= channels else 0
                b, c = prev[i], prev[i - channels] if i >= channels else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        elif kind != 0:
            raise PngError(f"{path}: unknown filter {kind}")
        prev = line
        rows.append(bytes(to_rgba(line, ctype, palette, trns)))
    return width, height, rows


def to_rgba(line, ctype, palette, trns):
    if ctype == 6:
        return line
    out = bytearray()
    if ctype == 2:
        for i in range(0, len(line), 3):
            out += line[i:i + 3] + b"\xff"
    elif ctype == 0:
        for v in line:
            out += bytes((v, v, v, 255))
    elif ctype == 4:
        for i in range(0, len(line), 2):
            out += bytes((line[i], line[i], line[i], line[i + 1]))
    else:
        for v in line:
            alpha = trns[v] if trns and v < len(trns) else 255
            out += palette[v * 3:v * 3 + 3] + bytes((alpha,))
    return out


def write_png(path, width, height, rows):
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xffffffff)
    raw = b"".join(b"\x00" + bytes(r) for r in rows)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def read_watched(part):
    """{name: (tolerance, [(x, y, w, h)...])} for PART, from tools/visual/watched.txt."""
    watched = {}
    with open(os.path.join(VISUAL, "watched.txt")) as f:
        for number, line in enumerate(f, 1):
            line = line.split("#", 1)[0].split()
            if not line:
                continue
            where = f"watched.txt:{number}"
            if "/" not in line[0]:
                sys.exit(f"{where}: PART/NAME, not {line[0]}")
            p, name = line[0].split("/", 1)
            tolerance, masks, words = DEFAULT_TOLERANCE, [], line[1:]
            while words:
                word = words.pop(0)
                try:
                    if word == "tolerance":
                        tolerance = int(words.pop(0))
                    elif word == "mask":
                        x, y, w, h = (int(v) for v in words.pop(0).split(","))
                        masks.append((x, y, w, h))
                    else:
                        raise ValueError(word)
                except (ValueError, IndexError):
                    sys.exit(f"{where}: expected 'tolerance N' or 'mask X,Y,W,H', not {word}")
            if p == part:
                watched[name] = (tolerance, masks)
    return watched


def compare(base, new, masks):
    """(changed pixel count, bounding box or None, diff rows) for two same-sized pictures."""
    width, height, brows = base
    _, _, nrows = new
    masked = [[] for _ in range(height)]
    for x, y, w, h in masks:
        for row in range(max(0, y), min(height, y + h)):
            masked[row].append((x * 4, (x + w) * 4))
    changed, box, diff, tiles = 0, None, [], {}
    for y in range(height):
        b, n = brows[y], nrows[y]
        faded = bytearray(4 * width)
        for i in range(0, 4 * width, 4):
            grey = (b[i] * 3 + b[i + 1] * 6 + b[i + 2]) // 10
            faded[i:i + 4] = bytes((grey // 3 + 150, grey // 3 + 150, grey // 3 + 150, 255))
        if b != n:
            for i in range(0, 4 * width, 4):
                if b[i:i + 4] == n[i:i + 4] or any(lo <= i < hi for lo, hi in masked[y]):
                    continue
                if max(abs(b[i + k] - n[i + k]) for k in range(4)) > CHANNEL_DELTA:
                    changed += 1
                    tile = (y // TILE, i // 4 // TILE)
                    tiles[tile] = tiles.get(tile, 0) + 1
                    faded[i:i + 4] = b"\xff\x00\xff\xff"
                    x = i // 4
                    box = (x, y, x, y) if box is None else (min(box[0], x), min(box[1], y), max(box[2], x), y)
        for lo, hi in masked[y]:
            for i in range(max(0, lo), min(4 * width, hi), 4):
                faded[i:i + 4] = b"\x60\x90\xd0\xff"
        diff.append(faded)
    return changed, box, diff, tiles


def tile_map(width, height, tiles):
    """Where the changes are, as text for the log: one character a TILE-pixel square, '.' unchanged, then 1-9 and #
    for more changed pixels, so a log reader without the artifact sees which parts moved."""
    lines = [f"          {TILE}px squares, x across, y down:"]
    for row in range((height + TILE - 1) // TILE):
        cells = ""
        for col in range((width + TILE - 1) // TILE):
            n = tiles.get((row, col), 0)
            cells += "." if n == 0 else str(min(9, 1 + n // 20)) if n < 180 else "#"
        lines.append(f"  {row * TILE:5d}   {cells}")
    return "\n".join(lines)


def main(argv):
    args, out, update = [], None, False
    it = iter(argv)
    for a in it:
        if a == "--update":
            update = True
        elif a == "--out":
            out = next(it, None)
        elif a in ("-h", "--help"):
            print(__doc__.strip())
            return 0
        else:
            args.append(a)
    if not args or len(args) > 2 or (out is None and "--out" in argv):
        print(__doc__.strip(), file=sys.stderr)
        return 2
    part = args[0]
    screens = args[1] if len(args) > 1 else os.path.join("screens", part)
    out = out or os.path.join("visual-diff", part)
    baselines = os.path.join(VISUAL, "baselines", part)
    watched = read_watched(part)
    if not watched:
        print(f"visual-diff: nothing of {part} is watched")
        return 0

    if update:
        os.makedirs(baselines, exist_ok=True)
        for name in sorted(watched):
            src = os.path.join(screens, name + ".png")
            if not os.path.exists(src):
                print(f"visual-diff: {src} wasn't drawn", file=sys.stderr)
                return 1
            shutil.copyfile(src, os.path.join(baselines, name + ".png"))
            print(f"updated   {part}/{name}")
        return 0

    failed, rows_md = False, []
    for name in sorted(watched):
        tolerance, masks = watched[name]
        new_path = os.path.join(screens, name + ".png")
        base_path = os.path.join(baselines, name + ".png")
        if not os.path.exists(new_path):
            print(f"FAIL      {part}/{name}: it wasn't drawn ({new_path})")
            rows_md.append(f"| {part}/{name} | ❌ wasn't drawn | |")
            failed = True
            continue
        if not os.path.exists(base_path):
            os.makedirs(out, exist_ok=True)
            shutil.copyfile(new_path, os.path.join(out, name + ".png"))
            print(f"NEW       {part}/{name}: no baseline yet; the picture is in {out} (tools/visual-diff.py --update)")
            rows_md.append(f"| {part}/{name} | 🆕 no baseline yet | |")
            continue
        try:
            base, new = read_png(base_path), read_png(new_path)
        except (PngError, zlib.error, struct.error) as e:
            print(f"visual-diff: {e}", file=sys.stderr)
            return 2
        if base[:2] != new[:2]:
            os.makedirs(out, exist_ok=True)
            shutil.copyfile(new_path, os.path.join(out, name + ".png"))
            shutil.copyfile(base_path, os.path.join(out, name + "-baseline.png"))
            print(f"FAIL      {part}/{name}: {new[0]}x{new[1]}, the baseline is {base[0]}x{base[1]}")
            rows_md.append(f"| {part}/{name} | ❌ size {new[0]}×{new[1]}, was {base[0]}×{base[1]} | |")
            failed = True
            continue
        changed, box, diff, tiles = compare(base, new, masks)
        where = f"x {box[0]}–{box[2]}, y {box[1]}–{box[3]}" if box else ""
        if changed > tolerance:
            os.makedirs(out, exist_ok=True)
            shutil.copyfile(new_path, os.path.join(out, name + ".png"))
            shutil.copyfile(base_path, os.path.join(out, name + "-baseline.png"))
            write_png(os.path.join(out, name + "-diff.png"), base[0], base[1], diff)
            print(f"FAIL      {part}/{name}: {changed} pixels changed ({where}; tolerance {tolerance})")
            print(tile_map(base[0], base[1], tiles))
            rows_md.append(f"| {part}/{name} | ❌ {changed} pixels changed | {where} |")
            failed = True
        else:
            note = f" ({changed} within tolerance, {where})" if changed else ""
            print(f"ok        {part}/{name}{note}")
            rows_md.append(f"| {part}/{name} | ✅ {'matches' if not changed else f'{changed} pixels, within tolerance'} | {where} |")

    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a") as f:
            f.write(f"### Visual check: {part}\n\n| Picture | Result | Where |\n| --- | --- | --- |\n")
            f.write("\n".join(rows_md) + "\n\n")
            if failed:
                f.write(f"The new pictures, baselines and diffs are in the `visual-diff-{part}` artifact. If the change "
                        f"is meant, run `tools/visual-diff.py --update {part}` on that part's pictures and commit "
                        f"the baselines.\n\n")
    if failed:
        print(f"visual-diff: {part} looks different from its baselines; the pictures and diffs are in {out}")
        print(f"  meant? copy the new pictures to tools/visual/baselines/{part}/ (tools/visual-diff.py --update {part})")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
