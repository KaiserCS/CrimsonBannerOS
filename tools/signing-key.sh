#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Offline only. See SIGNING.md. Never import a revocation into the operator's keyring.
set -euo pipefail
umask 077
die() { echo "$*" >&2; exit 1; }
[[ $# == 2 ]] || die "Usage: $0 backup|verify DIRECTORY"
src=$(cd "$(dirname "$0")/.." && pwd -P)
key=$(sed -n 's/^PROJECT_KEY=\([0-9A-F]*\)$/\1/p' "$src/tools/publish-os.sh")
[[ $key =~ ^[A-F0-9]{40}$ ]] || die 'Invalid project fingerprint'
dir=$(realpath -m -- "$2")
case "$dir/" in "$src/"*) die 'Keep backups outside the source tree.' ;; esac

# The primary must be present locally, not an offline stub or just a signing subkey.
check_primary() {
  gpg --batch --with-colons --list-secret-keys "$key" | awk -F: -v key="$key" '
    $1=="sec" { primary=($15=="+" && $2 !~ /^[redi]$/); next }
    $1=="fpr" && primary { ok=($10==key); exit }
    END { exit !ok }' || die "Full active primary secret key $key required."
}

case $1 in
  backup)
    [[ -z ${CI:-} ]] || die "Do not back up signing keys in CI."
    check_primary
    rev="$(gpgconf --list-dirs homedir)/openpgp-revocs.d/$key.rev"
    [[ -s $rev ]] || die "Missing $rev. See SIGNING.md."
    mkdir -m 700 -- "$dir"
    # Keep the unencrypted exports out of the filesystem and off the terminal.
    gpg --armor --export-secret-keys "$key" |
      gpg --no-symkey-cache --cipher-algo AES256 --output "$dir/secret.asc.gpg" --symmetric
    gpg --no-symkey-cache --cipher-algo AES256 --output "$dir/revoke.asc.gpg" --symmetric "$rev"
    echo "Encrypted files written. Run $0 verify '$dir' before relying on them."
    ;;
  verify)
    # The only writable keyring for this drill is a new, private RAM directory.
    [[ $(stat -f -c %T /dev/shm) == tmpfs ]] || die 'Verification requires tmpfs at /dev/shm.'
    tmp=$(mktemp -d /dev/shm/crimson-key.XXXXXXXX)
    export GNUPGHOME="$tmp"
    trap 'gpgconf --kill all >/dev/null 2>&1 || true; rm -rf -- "$tmp"' EXIT
    # Decrypt completely before processing any data. Do not import partial output.
    gpg --no-symkey-cache --output "$tmp/secret" --decrypt "$dir/secret.asc.gpg"
    gpg --no-symkey-cache --output "$tmp/revoke" --decrypt "$dir/revoke.asc.gpg"
    gpg --batch --import "$tmp/secret"
    check_primary
    echo 'Crimson Banner OS offline backup verification' > "$tmp/probe"
    gpg --local-user "$key" --detach-sign "$tmp/probe"
    gpg --batch --verify "$tmp/probe.sig" "$tmp/probe"
    # GnuPG prefixes the automatic certificate's BEGIN line with a colon.
    sed -n '/^:*-----BEGIN PGP PUBLIC KEY BLOCK-----/,$ { s/^:-----BEGIN/-----BEGIN/; p; }' "$tmp/revoke" |
      gpg --batch --import
    gpg --batch --with-colons --list-keys "$key" |
      awk -F: '$1=="pub" && $2=="r" { revoked=1 } END { exit !revoked }' ||
      die "Certificate did not revoke $key."
    echo "Recovery, signing and isolated revocation verified for $key."
    ;;
  *) die "Expected backup or verify." ;;
esac
