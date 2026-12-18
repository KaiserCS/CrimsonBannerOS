#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests for tools/version.sh and the version scheme (README, "Versions"), in throwaway git repositories. Run by
# ./check.sh. Where pacman's vercmp is installed, also checks that pacman orders the versions the same way.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; trap 'gpgconf --homedir "$T/gnupg" --kill all >/dev/null 2>&1 || true; rm -rf "$T"' EXIT
fail=0
eq() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', expected '$3'"; fail=1; fi; }

repo="$T/repo"; mkdir -p "$repo/tools"
cp "$SRC/tools/version.sh" "$repo/tools/"
cd "$repo"
git init -q; git config user.email t@example.invalid; git config user.name test; git config commit.gpgsign false
git config tag.gpgsign false
echo 26.11.0 > VERSION; echo a > file; git add -A; git commit -qm "set 26.11.0"

eq "the commit that sets VERSION is the release" "$(tools/version.sh)" "26.11.0"
eq "--base" "$(tools/version.sh --base)" "26.11.0"
eq "--pkgver of a release" "$(tools/version.sh --pkgver)" "26.11.0"
eq "--next before it is tagged is VERSION itself" "$(tools/version.sh --next)" "26.11.0"

echo b >> file; git commit -qam two; echo c >> file; git commit -qam three
h="$(git rev-parse --short=7 HEAD)"
eq "two commits later" "$(tools/version.sh)" "26.11.0+2.g$h"
eq "pacman's form" "$(tools/version.sh --pkgver)" "26.11.0.r2.g$h"

echo d >> file
eq "changes not committed" "$(tools/version.sh)" "26.11.0+2.g$h.local"
git checkout -q file

echo e >> file; git add file; git commit -qm "third"
h="$(git rev-parse --short=7 HEAD)"
eq "three commits later" "$(tools/version.sh)" "26.11.0+3.g$h"

git tag -a -m r v26.11.0 HEAD~1
eq "counted from the tag once there is one" "$(tools/version.sh)" "26.11.0+1.g$h"
next="$(date +%y.%m | sed 's/\.0/./')"
case "26.11" in "$next") want="26.11.1" ;; *) want="$next.0" ;; esac
eq "--next after a release" "$(tools/version.sh --next)" "$want"

# a source tarball: no .git, the stamp tools/repo.sh writes
mkdir -p "$T/tarball/tools"; cp tools/version.sh "$T/tarball/tools/"; cp VERSION "$T/tarball/"
echo "26.11.0+7.gabcdef1" > "$T/tarball/.build-version"
eq "a tarball's stamp" "$("$T/tarball/tools/version.sh")" "26.11.0+7.gabcdef1"
eq "a tarball's stamp, pacman's form" "$("$T/tarball/tools/version.sh" --pkgver)" "26.11.0.r7.gabcdef1"
echo "26.11.0+gabcdef1" > "$T/tarball/.build-version"
eq "a shallow build's stamp, pacman's form" "$("$T/tarball/tools/version.sh" --pkgver)" "26.11.0.r0.gabcdef1"
# ...also when the tarball was unpacked inside another checkout (makepkg in a folder under git)
mkdir -p "$repo/inner/tools"; cp tools/version.sh "$repo/inner/tools/"; cp VERSION "$repo/inner/"
echo "26.11.0+7.gabcdef1" > "$repo/inner/.build-version"
eq "a tarball inside a checkout uses its stamp" "$("$repo/inner/tools/version.sh")" "26.11.0+7.gabcdef1"
rm -rf "$repo/inner"

# a shallow clone that can't see the release: a development build, distance unknown
git clone -q --depth 1 "file://$repo" "$T/shallow" 2>/dev/null
h="$(git -C "$T/shallow" rev-parse --short=7 HEAD)"
eq "a shallow clone" "$("$T/shallow/tools/version.sh")" "26.11.0+g$h"

# tools/release.sh: VERSION, the PKGBUILD's pkgver, CHANGELOG.md, one commit and its tag
rel="$T/rel"; mkdir -p "$rel/tools" "$rel/packaging/arch"
cp "$SRC/tools/version.sh" "$SRC/tools/release.sh" "$SRC/tools/verify-release.sh" "$rel/tools/"
export GNUPGHOME="$T/gnupg"
unset REDSTAR_REPO_KEY
mkdir -m 700 "$GNUPGHOME" "$rel/software"
gpg --batch --passphrase '' --quick-gen-key 'Test <test@example.invalid>' ed25519 cert 1d
key=$(gpg --with-colons --list-keys | awk -F: '/^fpr:/ {print $10;exit}')
gpg --batch --passphrase '' --quick-add-key "$key" ed25519 sign 1d
echo "PROJECT_KEY=$key" > "$rel/tools/publish-os.sh"
gpg --export "$key" > "$rel/software/crimson-banner.gpg"
gpg --batch --passphrase '' --quick-gen-key 'Other <other@example.invalid>' ed25519 sign 1d
cd "$rel"
git init -q; git config user.email t@example.invalid; git config user.name test; git config commit.gpgsign false
echo 26.11.0 > VERSION; printf 'pkgname=x\npkgver=26.11.0\n' > packaging/arch/PKGBUILD
printf '# Changes\n\n## 26.11.0 (not released yet)\n\n- written by hand\n' > CHANGELOG.md
git add -A; git commit -qm "first"; echo x > f; git add f; git commit -qm "Add f"
before=$(git rev-parse HEAD)
if REDSTAR_REPO_KEY=missing@example.invalid tools/release.sh --no-check 26.11.1 >/dev/null 2>&1; then
  echo "accepted a missing signing key" >&2; exit 1
fi
if REDSTAR_REPO_KEY=other@example.invalid tools/release.sh --no-check 26.11.1 >/dev/null 2>&1; then
  echo "accepted an unrelated release signer" >&2; exit 1
fi
eq "wrong signer leaves the release tree unchanged" "$(git status --porcelain)$(git rev-parse HEAD)" "$before"
EDITOR=true REDSTAR_REPO="$T/norepo" tools/release.sh --no-check >/dev/null
eq "the first release is VERSION as it was" "$(git describe --tags)" "v26.11.0"
eq "its section keeps the hand-written notes" "$(grep -c 'written by hand' CHANGELOG.md)" "1"
eq "...with the date" "$(grep -c "^## 26.11.0 ($(date +%Y-%m-%d))" CHANGELOG.md)" "1"
eq "a build of it" "$(tools/version.sh)" "26.11.0"
echo y >> f; git commit -qam "Change f"
EDITOR=true REDSTAR_REPO="$T/norepo" tools/release.sh --no-check 26.12.0 >/dev/null
eq "a chosen version" "$(git describe --tags)" "v26.12.0"
eq "VERSION" "$(cat VERSION)" "26.12.0"
eq "the PKGBUILD's pkgver" "$(sed -n 's/^pkgver=//p' packaging/arch/PKGBUILD)" "26.12.0"
eq "its notes are the commits since the last release" "$(sed -n '/^## 26.12.0/,/^## 26.11.0/p' CHANGELOG.md | grep -c '^- ')" "1"
eq "the newest release comes first" "$(grep -m1 '^## ' CHANGELOG.md | cut -d' ' -f2)" "26.12.0"
if EDITOR=true REDSTAR_REPO="$T/norepo" tools/release.sh --no-check 26.11.5 >/dev/null 2>&1; then
  eq "an older version is refused" "accepted" "refused"
else
  eq "an older version is refused" "refused" "refused"
fi
eq "a release signed by the project subkey" "$(tools/verify-release.sh v26.12.0 HEAD)" "$(git rev-parse HEAD)"
# Exercise the offline ISO handoff with the same disposable signing subkey.
cp "$SRC/tools/iso-signature.sh" tools/
iso=crimson-banner-26.12.0-x86_64.iso
printf 'fixture\0binary\n' > "$iso"
sha256sum "$iso" > "$iso.sha256"
reject_iso() {
  if tools/iso-signature.sh "$@" >/dev/null 2>&1; then echo "unexpected ISO success: $*" >&2; exit 1; fi
}
reject_iso verify "$iso"
reject_iso sign v26.11.0 "$iso"
REDSTAR_REPO_KEY=other@example.invalid reject_iso sign v26.12.0 "$iso"
test ! -e "$iso.sig"
tools/iso-signature.sh sign v26.12.0 "$iso"
reject_iso sign v26.12.0 "$iso"
tools/iso-signature.sh verify "$iso"
mkdir bin
cat > bin/gh <<'GH'
#!/bin/bash
set -eu
case "$1 $2" in
  api*) git rev-parse refs/tags/v26.12.0 ;;
  'release download') cp "$7" "$9" ;;
  'release upload') [[ $# == 6 && $3 == v26.12.0 && $4 == *.iso.sig ]] && touch uploaded ;;
  *) exit 1 ;;
esac
GH
chmod +x bin/gh
PATH="$PWD/bin:$PATH" tools/iso-signature.sh publish v26.12.0 "$iso"
test -f uploaded
rm uploaded
echo wrong > "$iso.sha256"
PATH="$PWD/bin:$PATH" reject_iso publish v26.12.0 "$iso"
test ! -e uploaded
printf x >> "$iso"
reject_iso verify "$iso"
rm "$iso.sig"
reject_iso sign v26.12.0 "$iso"
gpg --local-user other@example.invalid --detach-sign "$iso"
gpg --export other@example.invalid >> software/crimson-banner.gpg
reject_iso verify "$iso"
git restore software/crimson-banner.gpg
echo "ok   ISO signing, verification and publication"
refuse() {
  if tools/verify-release.sh "$@" >/dev/null 2>&1; then echo "accepted $*" >&2; exit 1; fi
  echo "ok   refused $*"
}
refuse v26.12.0 HEAD~1
git update-ref refs/tags/v26.12.1 "$(git rev-parse refs/tags/v26.12.0)"
refuse v26.12.1
git tag -s -u "$key" -m mismatch v26.12.9
refuse v26.12.9
for n in 2 3 4 5; do
  tag=v26.12.$n
  echo "${tag#v}" > VERSION; git commit -qam "fixture $n"
  case $n in
    2) git -c tag.gpgsign=false tag "$tag" ;;
    3) git tag --no-sign -a -m unsigned "$tag" ;;
    4) git tag -s -u other@example.invalid -m wrong "$tag" ;;
    5) git tag -s -u "$key" -m original "$tag"
       changed=$(git cat-file tag "$tag" | sed 's/^original$/modified/' | git hash-object -w -t tag --stdin)
       git update-ref "refs/tags/$tag" "$changed" ;;
  esac
  refuse "$tag"
done
cd "$repo"

# The signed release can enter main through the second parent of a merge, as v26.12.6 did.
upgrade="$SRC/.github/scripts/upgrade-test.sh"
git switch -q -c release-side HEAD~1
git commit -q --allow-empty -m "release on a side branch"
git tag -a -m release v26.11.1
git tag v26.11.2-rc1
git switch -q -
eq "exclude an unmerged release" "$(bash "$upgrade" --previous-tag)" v26.11.0
git merge -q --no-ff -m "bring the release into main" release-side
eq "upgrade from the release on the merged branch" "$(bash "$upgrade" --previous-tag)" v26.11.1
git commit -q --allow-empty -m "candidate"
git tag -a -m candidate v26.11.2
eq "exclude the candidate's own tag" "$(bash "$upgrade" --previous-tag v26.11.2)" v26.11.1

# the order: releases, and development builds between them, the same for pacman as for sort -V
order=(1.3.0 26.11.0 26.11.0.r2.gaaaaaaa 26.11.0.r10.gbbbbbbb 26.11.1 26.12.0 27.1.0)
sorted="$(printf '%s\n' "${order[@]}" | sort -V | tr '\n' ' ')"
eq "sort -V order" "$sorted" "$(printf '%s ' "${order[@]}")"
if command -v vercmp >/dev/null 2>&1; then
  for ((i = 0; i + 1 < ${#order[@]}; i++)); do
    eq "pacman: ${order[i]} < ${order[i+1]}" "$(vercmp "${order[i]}" "${order[i+1]}")" "-1"
  done
else
  echo "(pacman's vercmp isn't installed: its order is checked on Arch)"
fi

exit "$fail"
