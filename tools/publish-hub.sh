#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Publishes the intranet's hub from the tree in intranet/ (intranet/README.md), without an OS release: makes its pages, signs them
# into one file (hub.gpg) and uploads that and the listed sites' files to the GitHub release "intranet". Crimson Online looks for a
# newer hub.gpg there. The signing key never leaves this computer.
#
#   tools/publish-hub.sh             sign and upload
#   tools/publish-hub.sh --local     only write hub.gpg into the folder of sites' files: nothing is uploaded
#
# Needs: gpg, python3, openssl, and for uploading gh (GitHub's CLI, signed in: gh auth login). $REDSTAR_HUB_DIR changes the folder,
# $REDSTAR_REPO_KEY the key, $REDSTAR_GITHUB_REPO the repository.
set -euo pipefail
cd "$(dirname "$0")/.."
SLUG="${REDSTAR_GITHUB_REPO:-KaiserCS/CrimsonBannerOS}"
OUT="${REDSTAR_HUB_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/redstaros/hub}"
TAG=intranet
LOCAL=0
for a in "$@"; do
  case "$a" in
    --local) LOCAL=1 ;;
    -h|--help) sed -n '3,/^set -e/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $a" >&2; exit 2 ;;
  esac
done
# shellcheck source=tools/lib/gh-release.sh
. tools/lib/gh-release.sh
die() { echo "$*" >&2; exit 1; }
for p in python3 gpg gpgv openssl; do command -v "$p" >/dev/null 2>&1 || die "$p is missing."; done

# the same key as the apps' catalogue
KEY="${REDSTAR_REPO_KEY:-}"
for f in /srv/crimson-banner/signing-key "${XDG_DATA_HOME:-$HOME/.local/share}/redstaros/repo/signing-key"; do
  [ -n "$KEY" ] || { [ -f "$f" ] && KEY="$(cat "$f")"; } || true
done
[ -n "$KEY" ] || die "No signing key: run tools/repo.sh key (or ./install-arch.sh) first."
gpg --list-secret-keys "$KEY" >/dev/null 2>&1 || die "The signing key $KEY isn't in this computer's GnuPG keyring."

mkdir -p "$OUT"
python3 tools/intranet-hub.py --files "$OUT" write
python3 tools/intranet-hub.py --files "$OUT" check

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
python3 - browser/hub "$work/hub.zip" <<'PY'
import sys, zipfile
from pathlib import Path
folder = Path(sys.argv[1])
with zipfile.ZipFile(sys.argv[2], "w", zipfile.ZIP_DEFLATED) as z:
    for p in sorted(folder.rglob("*")):
        name = p.relative_to(folder)
        if p.is_file() and not any(part.startswith(".") for part in name.parts): z.write(p, name.as_posix())
PY
gpg --batch --yes -u "$KEY" --sign -o "$work/hub.gpg" "$work/hub.zip"
# as Crimson Online will check it, with the key that's in the tree
mkdir -m 700 "$work/home"
gpgv --homedir "$work/home" --keyring "$PWD/software/crimson-banner.gpg" -o "$work/again.zip" "$work/hub.gpg" 2>/dev/null && cmp -s "$work/hub.zip" "$work/again.zip" ||
  die "That key isn't the one in software/crimson-banner.gpg, so Crimson Online would refuse the hub."
cp "$work/hub.gpg" "$OUT/hub.gpg"

if [ "$LOCAL" = 1 ]; then echo "Signed: $OUT/hub.gpg (nothing uploaded)."; exit 0; fi

command -v gh >/dev/null 2>&1 || die "gh is missing: pacman -S github-cli, then gh auth login"
gh auth status >/dev/null 2>&1 || die "Sign in to GitHub first: gh auth login"
ensure_release "$TAG" "The intranet's hub" "The signed listing that Crimson Online looks for, and the sites in it. Kept up to date by tools/publish-hub.sh; not an OS release."
declare -A there=() listed=()
while IFS=$'\t' read -r n d; do [ -n "$n" ] && there["$n"]="$d"; done \
  < <(gh api --paginate "repos/$SLUG/releases/tags/$TAG" --jq '.assets[] | "\(.name)\t\(.digest // "")"')
up=()
for f in intranet/*/*.json; do
  [ "$(basename "$f")" = section.json ] && continue
  n="$(basename "$f" .json).crimsonsite"; listed["$n"]=1
  if [ -f "$OUT/$n" ]; then
    [ "${there[$n]:-}" = "sha256:$(sha256sum "$OUT/$n" | cut -d' ' -f1)" ] || up+=("$OUT/$n")
  elif [ -z "${there[$n]+x}" ]; then die "$n is listed, but it's neither in $OUT nor on GitHub. Nothing was uploaded."; fi
done
# the sites first, so that a listing never names one that isn't there, and those taken off last
[ "${#up[@]}" -eq 0 ] || gh release upload "$TAG" -R "$SLUG" --clobber "${up[@]}"
gh release upload "$TAG" -R "$SLUG" --clobber "$OUT/hub.gpg"
for n in "${!there[@]}"; do
  case "$n" in *.crimsonsite) [ -n "${listed[$n]:-}" ] || gh release delete-asset "$TAG" "$n" -R "$SLUG" -y ;; esac
done
echo "Published: ${#listed[@]} site(s) listed, ${#up[@]} uploaded. Crimson Online shows it the next time it looks, within a day."
git diff --quiet -- browser/hub intranet && [ -z "$(git ls-files --others --exclude-standard intranet)" ] || echo "intranet/ or browser/hub/ changed: commit both."
