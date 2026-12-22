#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Checks the Crimson Banner icon theme (icons/CrimsonBanner, made by branding/icon-theme.py) is whole: every folder
# index.theme lists is there, every program name in names.txt and the names folders and files are asked for by have their
# SVG and every PNG size, and no link is broken.
set -euo pipefail
cd "$(dirname "$0")/.."
T=icons/CrimsonBanner
fail() { echo "icon theme: $*" >&2; exit 1; }
[ -f "$T/index.theme" ] || fail "no index.theme"
grep -q '^Name=Crimson Banner$' "$T/index.theme" || fail "index.theme has no Name"
dirs="$(sed -n 's/^Directories=//p' "$T/index.theme" | tr ',' ' ')"
[ -n "$dirs" ] || fail "index.theme lists no directories"
for d in $dirs; do
  [ -d "$T/$d" ] || fail "$d is listed but missing"
  grep -q "^\[$d\]$" "$T/index.theme" || fail "$d has no section in index.theme"
done
broken="$(find "$T" -xtype l)"
[ -z "$broken" ] || fail "broken links: $broken"
has() { # has CONTEXT NAME: the name's SVG and every PNG size
  local d ext
  for d in $dirs; do
    [ "${d#*/}" = "$1" ] || continue
    ext=png; [ "${d%%/*}" = scalable ] && ext=svg
    [ -e "$T/$d/$2.$ext" ] || fail "$2 has no $d/$2.$ext"
  done
}
n=0
while read -r name; do
  [ -n "$name" ] || continue
  has apps "$name"
  n=$((n + 1))
done < "$T/names.txt"
# what the desktop and other programs ask for: a gap would show another theme's flat icon among ours
for name in folder user-home user-trash user-trash-full folder-documents folder-download folder-pictures folder-music \
            folder-videos; do has places "$name"; done
for name in text-x-generic text-x-script text-html application-pdf x-office-document x-office-spreadsheet \
            x-office-presentation image-x-generic audio-x-generic video-x-generic package-x-generic font-x-generic \
            application-x-executable application-x-generic; do has mimetypes "$name"; done
# a name in two contexts would show either picture, by size
twice="$(find "$T/scalable" -name '*.svg' -printf '%f\n' | sort | uniq -d)"
[ -z "$twice" ] || fail "in two contexts: $twice"
[ "$n" -ge 100 ] || fail "only $n program names"
# the pictures are the house's: the graphite tile and one crimson detail, under the project's licence
for f in "$T"/scalable/apps/crimson-*.svg; do
  grep -q 'SPDX-License-Identifier: GPL-3.0-or-later' "$f" || fail "$f has no licence line"
  grep -q '#2A2A2F' "$f" || fail "$f isn't on the graphite tile"
  grep -qi '#C8102E' "$f" || fail "$f has no crimson detail"
done
# folders and files are glass objects with no tile, under the same licence and with the same signal
for f in "$T"/scalable/places/crimson-*.svg "$T"/scalable/mimetypes/crimson-*.svg; do
  grep -q 'SPDX-License-Identifier: GPL-3.0-or-later' "$f" || fail "$f has no licence line"
  grep -qi '#C8102E' "$f" || fail "$f has no crimson detail"
done
echo "icon theme: $n program names, $(ls "$T"/scalable/*/crimson-*.svg | wc -l) pictures"
