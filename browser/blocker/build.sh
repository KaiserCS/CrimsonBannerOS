#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds Cordon, the blocker that comes with Crimson Online, from uBlock Origin (README.md).
#
#   browser/blocker/build.sh OUT [SOURCES]
#
# OUT is the extension's folder, made new. SOURCES has the files packaging/arch/PKGBUILD names with their checksums.
# Without it they're fetched, once, into ~/.cache/redstaros/blocker. Needs bash, Python and rsvg-convert (librsvg).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '3,8s/^# \{0,1\}//p' "$0" >&2; exit 2; }
OUT="$(realpath -m "$1")"
[ ! -e "$OUT" ] || { echo "$OUT is already there" >&2; exit 1; }
command -v rsvg-convert >/dev/null || { echo "rsvg-convert is missing: install librsvg" >&2; exit 1; }

# which files, in one place: the package's own list
readarray -t FILES < <(bash -c 'source "$1"; for i in "${!source[@]}"; do case "${source[i]}" in *::https://*) echo "${sha256sums[i]} ${source[i]/::/ }";; esac; done' - "$HERE/../../packaging/arch/PKGBUILD")
[ "${#FILES[@]}" -gt 0 ] || { echo "packaging/arch/PKGBUILD names no files for the blocker" >&2; exit 1; }
if [ -n "${2:-}" ]; then FROM="$(realpath "$2")"
else
  FROM="${XDG_CACHE_HOME:-$HOME/.cache}/redstaros/blocker"
  mkdir -p "$FROM"
  for f in "${FILES[@]}"; do
    read -r sum name url <<<"$f"
    echo "$sum  $FROM/$name" | sha256sum --check --status 2>/dev/null && continue
    # (GitHub turns people away for a minute or two at times)
    curl -fsSL --retry 7 --max-time 120 -o "$FROM/$name.part" "$url" || { echo "$url can't be fetched" >&2; exit 1; }
    mv "$FROM/$name.part" "$FROM/$name"
  done
fi
for f in "${FILES[@]}"; do
  read -r sum name url <<<"$f"
  echo "$sum  $FROM/$name" | sha256sum --check --status || { echo "$name isn't the file we expect" >&2; exit 1; }
done

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/ublock"
tar xzf "$FROM/blocker-ublock.tar.gz" -C "$WORK/ublock" --strip-components=1
# the lists, laid out as its own tools want them (tools/make-assets.sh there)
A="$WORK/ublock/dist/build/uAssets"
put() { install -Dm644 "$FROM/blocker-$1" "$A/$2"; }
# (Peter Lowe's isn't packed, as its terms don't let everyone pass it on: it's fetched. Its tools still want the folder)
mkdir -p "$A/main/thirdparties/pgl.yoyo.org"
put suffixes.dat main/thirdparties/publicsuffix.org/list/effective_tld_names.dat
put urlhaus.txt main/thirdparties/urlhaus-filter/urlhaus-filter-online.txt
put easylist.txt prod/thirdparties/easylist.txt
put easyprivacy.txt prod/thirdparties/easyprivacy.txt
put badlists.txt prod/filters/badlists.txt
for l in badware filters privacy quick-fixes unbreak; do put "$l.min.txt" "prod/filters/$l.min.txt"; done
(cd "$WORK/ublock" && bash tools/make-firefox.sh >/dev/null)
python3 "$HERE/make.py" "$WORK/ublock" "$WORK/ublock/dist/build/uBlock0.firefox"
mkdir -p "$(dirname "$OUT")"
cp -R "$WORK/ublock/dist/build/uBlock0.firefox" "$OUT"
chmod -R u=rwX,go=rX "$OUT"
echo "built $OUT"
