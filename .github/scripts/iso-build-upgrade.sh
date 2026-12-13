#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Build *after* mkarchiso. Only the disposable VM sees these repositories.
set -euo pipefail
[[ $PWD == /src && -f /.dockerenv && $EUID != 0 ]]
tag=$(bash .github/scripts/upgrade-test.sh --previous-tag)
[[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
dir=$(mktemp -d)
trap 'git worktree remove --force "$dir/tree" || true' EXIT
git worktree add --detach "$dir/tree" "$tag"
export REDSTAR_REPO="$dir/old"
"$dir/tree/tools/repo.sh" build --unsigned
out=/out/upgrade
mkdir "$out" "$out/previous" "$out/candidate"
cp "$dir/old/x86_64/"*.pkg.tar.zst "$out/previous/"
cp /work/own-repo/x86_64/*.pkg.tar.zst "$out/candidate/"
echo "${tag#v}" > "$out/previous.version"
tools/version.sh --pkgver > "$out/candidate.version"
[[ $(vercmp "$(cat "$out/candidate.version")" "${tag#v}") -gt 0 ]]
export GNUPGHOME="$dir/key"
mkdir -m700 "$GNUPGHOME"
gpg --batch --passphrase '' --quick-gen-key 'Disposable upgrade <ci@example.invalid>' ed25519 sign 1d
gpg --batch --export > "$out/ci.gpg"
gpg --with-colons --list-keys | awk -F: '$1=="fpr"{print $10; exit}' > "$out/fingerprint"
for channel in previous candidate; do
  (
    cd "$out/$channel"
    for file in *.pkg.tar.zst; do gpg --batch --detach-sign "$file"; done
    repo-add --sign crimson-banner.db.tar.zst ./*.pkg.tar.zst
  )
done
