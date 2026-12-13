#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Only in Check's disposable Arch container, after the uninstall test.
set -euo pipefail

previous_tag() {
  # On a release tag, exclude the candidate itself. Between releases use the latest tag.
  git describe --first-parent --tags --abbrev=0 --match 'v[0-9]*.[0-9]*.[0-9]*' "${1}^"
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
