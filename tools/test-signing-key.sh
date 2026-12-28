#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# No access to the maintainer's signing key. The helper copy pins a disposable primary.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
t=$(mktemp -d)
export GNUPGHOME="$t/home"
mkdir "$GNUPGHOME" "$t/bin" "$t/tree" "$t/tree/tools" "$t/client" "$t/signer"
trap 'for home in "$t"/{home,client,signer}; do gpgconf --homedir "$home" --kill all >/dev/null 2>&1 || true; done; rm -rf -- "$t"' EXIT
# Check the public pin before generating any test secrets.
pin=$(sed -n 's/^PROJECT_KEY=\([0-9A-F]*\)$/\1/p' tools/publish-os.sh)
[[ $pin =~ ^[A-F0-9]{40}$ ]]
gpg --batch --with-colons --show-keys software/crimson-banner.gpg | awk -F: -v pin="$pin" '
  $1=="pub" { count++; primary=1 }
  $1=="fpr" && primary { actual=$10; primary=0 }
  END { exit !(count==1 && actual==pin) }'
REAL_GPG=$(command -v gpg)
export REAL_GPG
cat > "$t/bin/gpg" <<'WRAP'
#!/bin/sh
exec "$REAL_GPG" --batch --pinentry-mode loopback --passphrase fixture "$@"
WRAP
chmod +x "$t/bin/gpg"
export PATH="$t/bin:$PATH"
gpg --quick-gen-key 'Drill <drill@example.invalid>' ed25519 sign 1d
key=$(gpg --with-colons --list-keys | awk -F: '$1=="fpr"{print $10; exit}')
tool="$t/tree/tools/signing-key.sh"
cp tools/signing-key.sh "$tool"
echo "PROJECT_KEY=$key" > "$t/tree/tools/publish-os.sh"
gpg --export "$key" | gpg --homedir "$t/client" --import
gpg --quick-add-key "$key" ed25519 sign 1d
sub=$(gpg --with-colons --list-keys | awk -F: '$1=="fpr"{f=$10} END{print f}')
[[ $sub != "$key" ]]
# Transfer just the signing subkey. The unrefreshed client must reject it.
gpg --export-secret-subkeys "$sub!" | gpg --homedir "$t/signer" --import
# Deliver a signed test update through a directory standing in for removable
# media. The client's trusted certificate comes through a separate channel.
mkdir "$t/media" "$t/installed"
echo before > "$t/installed/VERSION"
tar -cf "$t/media/update.tar" VERSION tools/version.sh
gpg --homedir "$t/signer" -u "$sub!" --detach-sign "$t/media/update.tar"
install_test_update() {
  gpg --homedir "$t/client" --no-auto-key-retrieve --verify \
    "$t/media/update.tar.sig" "$t/media/update.tar" || return 1
  tar -xf "$t/media/update.tar" -C "$t/installed"
}
if install_test_update 2>/dev/null; then exit 1; fi
grep -qx before "$t/installed/VERSION"
gpg --export "$key" | gpg --homedir "$t/client" --import
install_test_update
cmp VERSION "$t/installed/VERSION"
cmp tools/version.sh "$t/installed/tools/version.sh"
printf 'changed in transit' >> "$t/media/update.tar"
echo retained > "$t/installed/VERSION"
if install_test_update 2>/dev/null; then exit 1; fi
grep -qx retained "$t/installed/VERSION"
echo 'Offline delivery accepted the signed fixture and rejected a changed copy.'
if CI= GNUPGHOME="$t/signer" "$tool" backup "$t/stub" 2>/dev/null; then exit 1; fi
if CI= "$tool" backup "$t/tree/unsafe" 2>/dev/null; then exit 1; fi
CI= "$tool" backup "$t/backup"
if CI= "$tool" backup "$t/backup" 2>/dev/null; then exit 1; fi
"$tool" verify "$t/backup"
# The drill cannot revoke the original.
gpg -u "$key!" --detach-sign -o "$t/still-active" VERSION
truncate -s 10 "$t/backup/revoke.asc.gpg"
if "$tool" verify "$t/backup" 2>/dev/null; then exit 1; fi
echo 'Offline signing-key drill passed.'
