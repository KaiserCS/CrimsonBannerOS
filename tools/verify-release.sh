#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Run from a trusted checkout. Print only the verified commit ID on success.
set -euo pipefail
cd "$(dirname "$0")/.."
die() { echo "Release verification: $*" >&2; exit 1; }
export GIT_NO_REPLACE_OBJECTS=1
pin=$(sed -n 's/^PROJECT_KEY=\([0-9A-F]*\)$/\1/p' tools/publish-os.sh)
[[ $pin =~ ^[0-9A-F]{40}$ ]] || die "invalid primary fingerprint"
commit=""
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
if [[ ${1:-} == --signer ]]; then
  # Exercise the actual key and pinentry before editing or committing anything.
  echo "Crimson Banner release signing check $(git rev-parse HEAD)" > "$tmp/probe"
  gpg --local-user "${2:?signer required}" --detach-sign "$tmp/probe"
fi
export GNUPGHOME="$tmp"
gpg --batch --no-autostart --import software/crimson-banner.gpg >/dev/null 2>&1 || die "cannot import project certificate"
if [[ ${1:-} == --signer ]]; then
  status=$(gpg --batch --status-fd 1 --verify "$tmp/probe.sig" "$tmp/probe" 2>/dev/null) || die "signer is not in the project certificate"
else
  tag=${1:-}
  [[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "expected vYY.MM.N"
  object=$(git rev-parse --verify "refs/tags/$tag^{tag}") || die "missing or lightweight tag $tag"
  # Match the signed name too. A valid object can be referenced under another name.
  commit=$(git rev-parse --verify "$object^{commit}")
  headers=$(git cat-file tag "$object" | sed -n '1,3p')
  [[ $headers == "$(printf 'object %s\ntype commit\ntag %s' "$commit" "$tag")" ]] || die "tag name or target mismatch"
  [[ $(git show "$commit:VERSION") == "${tag#v}" ]] || die "tag disagrees with VERSION"
  if [[ -n ${2:-} ]]; then
    [[ $commit == "$(git rev-parse --verify "$2^{commit}")" ]] || die "unexpected release commit"
  fi
  status=$(git -c gpg.format=openpgp -c gpg.openpgp.program=gpg verify-tag --raw "$object" 2>&1) ||
    die "invalid or unsigned tag $tag"
fi
# VALIDSIG's last field names the primary even when a signing subkey was used.
awk -v pin="$pin" '
  $1=="[GNUPG:]" && $2=="VALIDSIG" { count++; primary=$NF }
  $1=="[GNUPG:]" && $2 ~ /^(BADSIG|ERRSIG|REVKEYSIG|EXPKEYSIG|EXPSIG|KEYREVOKED|KEYEXPIRED)$/ { bad=1 }
  END { exit !(count==1 && primary==pin && !bad) }
' <<< "$status" || die "expected one valid signature from $pin or its signing subkey"
if [[ -n ${commit:-} ]]; then echo "$commit"; fi
