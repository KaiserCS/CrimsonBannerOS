#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Video's thumbnails from real videos: `crimson-video --thumbnail` on short clips made with GStreamer's test source,
# into a throwaway cache, each PNG then checked against the freedesktop.org thumbnail specification (its place, its
# size, Thumb::URI and Thumb::MTime, readable by its owner only, nothing half-written left). A clip that opens on
# black gets a picture from further in; a file that isn't a video gets none. Skipped (77) without gst-launch-1.0 and
# gst-plugins-base.
#   utilities/test/video-thumbnail.sh utilities/build/crimson-video
set -euo pipefail
program=$(realpath "${1:?the crimson-video program}")
command -v gst-launch-1.0 >/dev/null && command -v gst-inspect-1.0 >/dev/null || { echo "no gst-launch-1.0 (gstreamer)"; exit 77; }
for e in videotestsrc theoraenc oggmux concat playbin videoconvert videoscale appsink; do
  gst-inspect-1.0 --exists "$e" || { echo "no GStreamer $e (gst-plugins-base)"; exit 77; }
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export XDG_CACHE_HOME="$tmp/cache"
caps='video/x-raw,width=320,height=180,framerate=25/1'

# colour bars throughout, with a space and an accent in the name for the URI
bars="$tmp/Harbour at dusk é.ogv"
gst-launch-1.0 -q videotestsrc pattern=smpte num-buffers=50 ! "$caps" ! theoraenc ! oggmux ! filesink location="$bars"
# a second of black, then the bars: a tenth of the way in is still black
late="$tmp/Fade in.ogv"
gst-launch-1.0 -q concat name=c ! theoraenc ! oggmux ! filesink location="$late" \
  videotestsrc pattern=black num-buffers=25 ! "$caps" ! c. \
  videotestsrc pattern=smpte num-buffers=75 ! "$caps" ! c.
printf 'not a video\n' > "$tmp/notes.mp4"

"$program" --thumbnail "$bars"
"$program" --thumbnail "$late"
if "$program" --thumbnail "$tmp/notes.mp4"; then echo "FAIL: a thumbnail of a file that isn't a video"; exit 1; fi

python3 - "$bars" "$late" "$tmp/notes.mp4" "$XDG_CACHE_HOME/thumbnails/large" <<'EOF'
import hashlib, os, pathlib, stat, struct, sys, zlib

bars, late, notes, folder = sys.argv[1:]

def place(path):
    uri = pathlib.Path(path).as_uri()
    return uri, os.path.join(folder, hashlib.md5(uri.encode()).hexdigest() + ".png")

def read_png(path):
    data = open(path, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", "a PNG"
    at, idat, text = 8, b"", {}
    while at < len(data):
        n, kind = struct.unpack(">I4s", data[at:at + 8])
        body = data[at + 8:at + 8 + n]
        at += 12 + n
        if kind == b"IHDR":
            w, h, depth, colour = struct.unpack(">IIBB", body[:10])
        elif kind == b"IDAT":
            idat += body
        elif kind == b"tEXt":
            k, v = body.split(b"\0", 1)
            text[k.decode("latin-1")] = v.decode("latin-1")
    assert depth == 8 and colour in (2, 6), (depth, colour)
    bpp = 3 if colour == 2 else 4
    raw, line, values = zlib.decompress(idat), w * bpp, []
    prev = bytearray(line)
    for y in range(h):
        f, row = raw[y * (line + 1)], bytearray(raw[y * (line + 1) + 1:(y + 1) * (line + 1)])
        for x in range(line):
            a = row[x - bpp] if x >= bpp else 0
            b, c = prev[x], prev[x - bpp] if x >= bpp else 0
            if f == 1: row[x] = (row[x] + a) & 255
            elif f == 2: row[x] = (row[x] + b) & 255
            elif f == 3: row[x] = (row[x] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                row[x] = (row[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        values += [row[x] for x in range(line) if x % bpp < 3]
        prev = row
    mean = sum(values) / len(values)
    return w, h, text, sum((v - mean) ** 2 for v in values) / len(values)

for clip in (bars, late):
    uri, png = place(clip)
    assert os.path.isfile(png), "no thumbnail for %s at %s" % (clip, png)
    w, h, text, variety = read_png(png)
    assert (w, h) == (256, 144), "256 by 144, the shape kept: %dx%d" % (w, h)
    assert text.get("Thumb::URI") == uri, (text.get("Thumb::URI"), uri)
    assert text.get("Thumb::MTime") == str(int(os.stat(clip).st_mtime)), (text.get("Thumb::MTime"), os.stat(clip).st_mtime)
    assert stat.S_IMODE(os.stat(png).st_mode) == 0o600, oct(os.stat(png).st_mode)
    assert variety > 256, "a picture, not a flat frame (%s: %.0f)" % (os.path.basename(clip), variety)
assert not os.path.exists(place(notes)[1]), "no thumbnail for a file that isn't a video"
assert stat.S_IMODE(os.stat(folder).st_mode) == 0o700, oct(os.stat(folder).st_mode)
assert sorted(os.listdir(folder)) == sorted(os.path.basename(place(c)[1]) for c in (bars, late)), os.listdir(folder)
print("ok: thumbnails of both clips, the one opening on black from further in; none of a file that isn't a video")
EOF
