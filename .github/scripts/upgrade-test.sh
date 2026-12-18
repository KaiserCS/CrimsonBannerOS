#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Only in Check's disposable Arch container, after the uninstall test.
set -euo pipefail

previous_tag() {
  # A release may have reached main through either parent of a merge.
  # Use the newest reachable release version, excluding the build under test.
  local candidate tag
  candidate=$(git rev-parse --verify "${1}^{commit}")
  while read -r tag; do
    [[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
    [[ $(git rev-parse --verify "refs/tags/$tag^{commit}") != "$candidate" ]] || continue
    echo "$tag"
    return 0
  done < <(git tag --list 'v[0-9]*' --merged "$candidate" --sort=-version:refname)
  echo "No earlier release found for $candidate" >&2
  return 1
}

if [[ ${1:-} == --previous-tag ]]; then previous_tag "${2:-HEAD}"; exit; fi
[[ ${GITHUB_ACTIONS:-} == true && $EUID == 0 && -f /.dockerenv ]] || {
  echo "This test changes the container's installed packages and pacman.conf." >&2
  exit 1
}
builder() { sudo -u builder -H "$@"; }
tag=$(builder bash "$0" --previous-tag)
old=/srv/previous-os
tree=/srv/previous-source
candidate=/srv/crimson-banner-os
key=$(cat "$REDSTAR_REPO/signing-key")
packages=(crimson-banner crimson-banner-shell crimson-banner-greeter redstar-comp crimson-online)
install -d -o builder "$old" "$tree"
builder git worktree add --detach "$tree" "$tag"
# Both builds use the job's throwaway key. No production signing key is needed.
builder env REDSTAR_REPO="$old" REDSTAR_REPO_KEY="$key" "$tree/tools/repo.sh" build

export CRIMSON_OS_SERVER="file://$old/\$arch"
export CRIMSON_OS_TESTING_SERVER="file://$candidate/\$arch"
export CRIMSON_KEYRING="$REDSTAR_REPO/crimson-banner.asc"
packaging/crimson-repo enable os
pacman -Syyu --noconfirm "${packages[@]}"
for package in "${packages[@]}"; do
  version=$(pacman -Q "$package")
  [[ ${version#* } == "${tag#v}"-* ]] || { echo "Wrong baseline: $version"; exit 1; }
done

# Use the installed release's channel switch. Force a refresh because the local
# candidate database was built before the baseline and has an older timestamp.
crimson-repo channel testing
# Keep the signed database and repository intact. A cached file of the right
# size must still be authenticated before pacman commits any part of the upgrade.
bad=/srv/rejection-cache
mkdir -m 755 "$bad"
files=("$candidate"/x86_64/redstar-comp-*.pkg.tar.zst)
[[ ${#files[@]} == 1 && -s ${files[0]} ]]
name=${files[0]##*/}
cp "${files[0]}" "$bad/$name"
python3 - "$bad/$name" <<'PYTHON'
import os, sys
with open(sys.argv[1], 'r+b') as package:
    offset = os.fstat(package.fileno()).st_size // 2
    package.seek(offset)
    byte = package.read(1)[0]
    package.seek(offset)
    package.write(bytes([byte ^ 1]))
PYTHON

pacman -Q "${packages[@]}" > "$bad/before"
pacman -Qlq "${packages[@]}" | while IFS= read -r path; do
  if [[ -f $path ]]; then printf '%s\0' "$path"; fi
done | xargs -0 sha256sum > "$bad/files.sha256"
expect_rejection() {
  if LC_ALL=C pacman -Syyu --noconfirm --cachedir "$bad" > "$bad/log" 2>&1; then
    echo "Unexpected upgrade success for $name ($1)" >&2
    exit 1
  fi
  cat "$bad/log"
  grep -F "$name" "$bad/log" | grep -Fi "invalid or corrupted package ($1)"
  pacman -Q "${packages[@]}" > "$bad/after"
  [[ $(cat "$bad/before") == "$(cat "$bad/after")" ]]
  sha256sum --quiet --check "$bad/files.sha256"
  echo "Rejected $name ($1) with all five packages unchanged"
}

expect_rejection checksum
# Restore the exact package bytes, then pair them with a different package's
# detached signature from the same trusted CI key.
cp "${files[0]}" "$bad/$name"
cp "$candidate"/x86_64/crimson-online-*.pkg.tar.zst.sig "$bad/$name.sig"
expect_rejection 'PGP signature'

# Retry from a fresh cache using the same repository and trust settings.
mkdir -m 755 /srv/upgrade-cache
pacman -Syyu --noconfirm --cachedir /srv/upgrade-cache
want=$(builder tools/version.sh --pkgver)
for package in "${packages[@]}"; do
  version=$(pacman -Q "$package")
  echo "$version"
  [[ ${version#* } == "$want"-* ]] || { echo "Expected $want for $package"; exit 1; }
done
[[ $(vercmp "$want" "${tag#v}") -gt 0 ]]
[[ $(crimson-repo channel) == testing ]]
pacman -Qk "${packages[@]}"
redstar-comp --version | grep -Fx "redstar-comp $(builder tools/version.sh)"
redstar-online --version | grep -Fx "redstar-online $(builder tools/version.sh)"
