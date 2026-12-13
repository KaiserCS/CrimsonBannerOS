#!/usr/bin/env bash
# Exercise only the offline repository setup block, never the rest of live cleanup.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export CRIMSON_PACMAN_CONF="$tmp/pacman.conf"
cat > "$CRIMSON_PACMAN_CONF" <<'CONF'
[options]
# Crimson Banner OS updates (crimson-repo)
[crimson-banner]
SigLevel = Required DatabaseRequired
Server = https://example.invalid/os-$arch
# Crimson Banner OS apps (crimson-apps-repo)
[crimson-banner-apps]
Server = https://example.invalid/apps-$arch
CONF
packaging/crimson-repo disable os
grep -Fxq '# Crimson Banner OS apps (crimson-apps-repo)' "$CRIMSON_PACMAN_CONF"
grep -Fxq '[crimson-banner-apps]' "$CRIMSON_PACMAN_CONF"
test "$(packaging/crimson-repo status os)" = disabled

sed -n '/^# updates:/,/^# Crimson Banner OS.s login screen/p' \
  iso/profile/airootfs/usr/local/bin/crimson-live-cleanup |
  sed "s|/usr/share/crimson-banner/software|$tmp|g" > "$tmp/setup"
grep -q 'crimson-repo enable os' "$tmp/setup"
export CRIMSON_KEYRING="$tmp/crimson-banner.gpg" GNUPGHOME="$tmp/gpg"
mkdir -m 700 "$GNUPGHOME"
export CRIMSON_PACMAN_KEY="$tmp/pacman-key"
cat > "$CRIMSON_PACMAN_KEY" <<'KEY'
#!/bin/sh
case "$1" in
  --list-keys) exit "${UNKNOWN:-0}" ;;
  --add) test -s "$2" && echo added >> "$CRIMSON_PACMAN_CONF.log" ;;
  --lsign-key) exit "${RESULT:-0}" ;;
  *) exit 2 ;;
esac
KEY
chmod +x "$CRIMSON_PACMAN_KEY"
export PATH="$PWD/packaging:$PATH"
sh -eu "$tmp/setup"
test "$(crimson-repo status os)" = disabled
touch "$tmp/os-repo"
if sh -eu "$tmp/setup" 2>"$tmp/error"; then echo "Accepted missing key" >&2; exit 1; fi
grep -q 'no project key' "$tmp/error"
cp software/crimson-banner.gpg "$CRIMSON_KEYRING"
if RESULT=1 sh -eu "$tmp/setup" 2>"$tmp/error"; then echo "Ignored setup failure" >&2; exit 1; fi
test "$(crimson-repo status os)" = disabled
sh -eu "$tmp/setup"
test "$(crimson-repo status os)" = enabled
grep -Fxq 'SigLevel = Required DatabaseRequired' "$CRIMSON_PACMAN_CONF"
echo 'Offline update setup passed'

: > "$tmp/pacman.conf.log"
if UNKNOWN=1 crimson-repo refresh-key 2>/dev/null; then exit 1; fi
test ! -s "$tmp/pacman.conf.log"
# Local signing would fail, but refreshing an existing primary needs no signing.
RESULT=1 crimson-repo refresh-key
test "$(cat "$tmp/pacman.conf.log")" = added
crimson-repo disable os
crimson-repo disable apps
UNKNOWN=1 crimson-repo refresh-key
echo 'Public key refresh checks passed'
