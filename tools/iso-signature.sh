#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Only "publish" contacts GitHub. See SIGNING.md for the offline handoff.
set -euo pipefail
die() { echo "ISO signature: $*" >&2; exit 1; }
case ${1:-} in
  verify) [[ $# == 2 ]] || die "usage: $0 verify ISO"; iso=$2 ;;
  sign|publish) [[ $# == 3 ]] || die "usage: $0 $1 vYY.MM.N ISO"; tag=$2; iso=$3 ;;
  *) die "expected sign, verify or publish" ;;
esac
root=$(cd "$(dirname "$0")/.." && pwd)
pin=$(sed -n 's/^PROJECT_KEY=\([0-9A-F]*\)$/\1/p' "$root/tools/publish-os.sh")
[[ $pin =~ ^[0-9A-F]{40}$ ]] || die "invalid project fingerprint"
[[ $iso == *.iso && -f $iso && -s $iso ]] || die "expected a nonempty ISO"
[[ $iso == /* ]] || iso="$PWD/$iso"
name=${iso##*/}
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

verify() {
  local status
  local -a gpg=(gpg --no-options --batch --homedir "$tmp" --no-autostart --no-auto-key-retrieve)
  "${gpg[@]}" --quiet --import "$root/software/crimson-banner.gpg"
  status=$("${gpg[@]}" --status-fd 1 --verify "$1" "$iso") || die "verification failed"
  # Require a single binary document signature. The last field is the primary
  # fingerprint even when a signing subkey produced the signature.
  awk -v pin="$pin" '
    $1=="[GNUPG:]" && $2=="VALIDSIG" { count++; valid=($NF==pin && $(NF-1)=="00") }
    $1=="[GNUPG:]" && $2 ~ /^(BADSIG|ERRSIG|REVKEYSIG|EXPKEYSIG|EXPSIG|KEYREVOKED|KEYEXPIRED)$/ { bad=1 }
    END { exit !(count==1 && valid && !bad) }
  ' <<< "$status" || die "expected one valid binary signature from $pin"
  echo "Verified $name with project key $pin"
}
if [[ $1 == verify ]]; then
  verify "$iso.sig"
  exit 0
fi

"$root/tools/verify-release.sh" "$tag" >/dev/null
case $name in
  crimson-banner-"${tag#v}"-x86_64.iso|crimson-banner-libre-"${tag#v}"-x86_64.iso|crimson-banner-mac-"${tag#v}"-x86_64.iso) ;;
  *) die "unexpected ISO name for $tag" ;;
esac
(cd "$(dirname "$iso")" && sha256sum "$name") > "$tmp/checksum"
if [[ $1 == sign ]]; then
  cmp -s "$tmp/checksum" "$iso.sha256" || die "missing or mismatched $name.sha256"
  [[ ! -e $iso.sig && ! -L $iso.sig ]] || die "signature already exists"
  gpg --no-options --local-user "${REDSTAR_REPO_KEY:-$pin}" --output "$tmp/image.sig" --detach-sign "$iso"
  verify "$tmp/image.sig"
  cp "$tmp/image.sig" "$iso.sig"
  echo "Created $iso.sig"
else
  verify "$iso.sig"
  repo=KaiserCS/CrimsonBannerOS
  remote=$(gh api "repos/$repo/git/ref/tags/$tag" --jq .object.sha)
  [[ $remote == "$(git -C "$root" rev-parse "refs/tags/$tag")" ]] || die "remote tag changed"
  gh release download "$tag" --repo "$repo" --pattern "$name.sha256" --output "$tmp/remote"
  cmp -s "$tmp/checksum" "$tmp/remote" || die "release checksum mismatch"
  gh release upload "$tag" "$iso.sig" --repo "$repo"
fi
