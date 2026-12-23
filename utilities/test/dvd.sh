#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# A small DVD made here (a menu with two buttons; a 20-second film with four chapters, two languages and two sets of
# subtitles; a 10-second one), then played by test/dvd.vala as a folder and as an image. Skipped (77) without what
# makes it (dvdauthor, ffmpeg, python3, genisoimage or mkisofs) or what plays it (gst-plugins-bad and -ugly, gst-libav).
#   utilities/test/dvd.sh utilities/build/dvd-test
set -euo pipefail
program=$(realpath "${1:?the dvd-test program}")
for c in dvdauthor spumux ffmpeg python3 gst-inspect-1.0; do command -v "$c" >/dev/null || { echo "no $c"; exit 77; }; done
for e in rsndvdbin a52dec dvdspu avdec_mpeg2video; do gst-inspect-1.0 --exists "$e" || { echo "no GStreamer $e"; exit 77; }; done
# (xorriso won't do: it leaves out the UDF directory every DVD-Video has, and libdvdread reads that one)
iso=$(command -v genisoimage || command -v mkisofs) || { echo "no genisoimage or mkisofs (cdrtools)"; exit 77; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export VIDEO_FORMAT=NTSC HOME="$tmp"
film() { ffmpeg -nostdin -v error -y -f lavfi -i "color=$2:s=720x480:r=30000/1001:d=$3" -f lavfi -i "sine=440:r=48000:d=$3" -f lavfi -i "sine=880:r=48000:d=$3" \
  -map 0:v -map 1:a -map 2:a -target ntsc-dvd -c:a ac3 -b:v 1500k "$1.mpg"; }
film one navy 20 & film two darkgreen 10 &
ffmpeg -nostdin -v error -y -f lavfi -i "color=maroon:s=720x480:r=30000/1001:d=2" -f lavfi -i "anullsrc=r=48000:d=2" -shortest -target ntsc-dvd -c:a ac3 menu.mpg &
wait

# the buttons' rings, and two sets of subtitles, as pictures
python3 - <<'P'
import struct, zlib
def png(name, boxes):
    w, h, px = 720, 480, bytearray(720 * 480)
    for x0, y0, x1, y1 in boxes:
        for y in range(y0, y1): px[y * w + x0:y * w + x1] = b"\1" * (x1 - x0)
    raw = b"".join(b"\0" + bytes(px[y * w:(y + 1) * w]) for y in range(h))
    part = lambda k, d: struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d))
    colour = bytes((255, 255, 0)) if name == "rings" else b"\xff\xff\xff"
    open(name + ".png", "wb").write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 3, 0, 0, 0))
        + part(b"PLTE", b"\0\0\0" + colour) + part(b"tRNS", b"\0\xff") + part(b"IDAT", zlib.compress(raw)) + part(b"IEND", b""))
def ring(x0, y0, x1, y1, t=8): return [(x0, y0, x1, y0 + t), (x0, y1 - t, x1, y1), (x0, y0, x0 + t, y1), (x1 - t, y0, x1, y1)]
png("rings", ring(80, 130, 400, 220) + ring(80, 280, 400, 370))
png("en", [(120, 400, 300, 440)])
png("fr", [(120, 400, 600, 440)])
P
cat > menu.xml <<'X'
<subpictures><stream><spu start="00:00:00.00" end="00:00:02.00" highlight="rings.png" select="rings.png" force="yes">
<button name="a" x0="80" y0="130" x1="402" y1="222" down="b"/><button name="b" x0="80" y0="280" x1="402" y1="372" up="a"/></spu></stream></subpictures>
X
for l in en fr; do
  { echo '<subpictures><stream>'; for s in 00 04 08 12 16; do printf '<spu start="00:00:%s.20" end="00:00:%02d.10" image="%s.png"/>' $s $((10#$s + 4)) $l; done; echo '</stream></subpictures>'; } > $l.xml
done
cat > disc.xml <<'X'
<dvdauthor dest="NIGHT_TRAINS"><vmgm><menus><video format="ntsc" aspect="4:3"/><pgc entry="title"><vob file="menu-lit.mpg"/>
<button name="a">jump title 1;</button><button name="b">jump title 2;</button><post>jump cell 1;</post></pgc></menus></vmgm>
<titleset><titles><video format="ntsc" aspect="4:3"/><audio lang="en"/><audio lang="fr"/><subpicture lang="en"/><subpicture lang="fr"/>
<pgc><vob file="words.mpg" chapters="0,0:05,0:10,0:15"/><post>call vmgm menu;</post></pgc>
<pgc><vob file="two.mpg"/><post>call vmgm menu;</post></pgc></titles></titleset></dvdauthor>
X
{ spumux menu.xml < menu.mpg > menu-lit.mpg && spumux -s 0 en.xml < one.mpg > half.mpg && spumux -s 1 fr.xml < half.mpg > words.mpg &&
  dvdauthor -x disc.xml; } 2> made.log || { cat made.log; exit 1; }
"$iso" -quiet -dvd-video -V NIGHT_TRAINS -o night.iso NIGHT_TRAINS

"$program" "$tmp/NIGHT_TRAINS" "Night Trains" > folder.log 2>&1 & folder=$!
"$program" "$tmp/night.iso" "night" > image.log 2>&1 & image=$!
bad=0
wait $folder || bad=$?
wait $image || bad=$?
grep -vE '^\*{40}|^\*\*  |libdvd|:\*{40}|:$' folder.log image.log || true
exit $bad
