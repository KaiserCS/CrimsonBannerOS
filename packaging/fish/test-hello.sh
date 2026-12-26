#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# crimson-hello, tried in a folder that stands for / with pretend pacman, nmcli and the rest, which write down how
# they were called: a lock in use stays, a keyring that can't be made anew comes back, mirrors and DNS are checked.
set -euo pipefail
hello="$(cd "$(dirname "$0")/.." && pwd)/crimson-hello"
t="$(mktemp -d)"; held=""
trap '[ -z "$held" ] || kill "$held"; rm -rf "$t"' EXIT
r="$t/root"; mkdir -p "$t/bin" "$r"/{var/lib/pacman,etc/pacman.d/gnupg,run/systemd/resolve,proc}
export CRIMSON_HELLO_ROOT="$r" LOG="$t/log" PATH="$t/bin:$PATH"
fail() { echo "crimson-hello: $*" >&2; cat "$LOG" >&2; exit 1; }
called() { grep -qxF -- "$1" "$LOG" || fail "expected: $1"; }
fake() { { echo '#!/bin/bash'; echo 'echo "${0##*/} $*" >> "$LOG"'; cat; } > "$t/bin/$1"; chmod +x "$t/bin/$1"; }
fake pacman <<< 'case "$1" in -Qtdq) [ -n "${ORPHANS:-}" ] || exit 1; printf "%s\n" $ORPHANS;; -Qnq) printf "a\nb\n";; -Qq) exit 1;; esac'
fake pacman-key <<< 'mkdir -p "$CRIMSON_HELLO_ROOT/etc/pacman.d/gnupg"; [ "$1" != "${KEY_FAILS:-}" ]'
fake crimson-repo <<< 'if [ "$1" = status ]; then [ "$2" = os ] && echo "${OS_REPO:-enabled}" || echo disabled; fi'
fake systemctl <<< 'case "$*" in "is-active -q systemd-resolved") [ -n "${RESOLVED:-}" ];; *is-enabled*) [[ "$*" = *bluetooth* ]];; esac'
fake curl <<< 'while [ $# -gt 0 ]; do [ "$1" != -o ] || out="$2"; shift; done; cat "$MIRRORLIST" > "$out"'
fake rankmirrors <<< '[ -z "${NONE_ANSWER:-}" ] || exit 0; echo "# ranked"; for f; do :; done; tac "$f"'
fake nmcli <<< 'case "$*" in *"show none") exit 10;; *GENERAL.DEVICES*) echo wlan0;; *ipv6.method*) echo "${V6:-auto}";; *ipv4.method*) echo auto;; esac'
: > "$LOG"

"$hello" >/dev/null && fail "no command is a mistake"
help="$("$hello" --help)"
[[ "$help" = *'fix remove-lock'* ]] || fail "help"
[[ "$help" = *'set -euo'* ]] && fail "help shows the script"

# the lock
"$hello" fix remove-lock | grep -q "no lock" || fail "no lock"
lock="$r/var/lib/pacman/db.lck"; touch "$lock"
sleep 60 9>"$lock" & held=$!
until [ -e "/proc/$held/fd/9" ] && [ "$(cat "/proc/$held/comm")" = sleep ]; do sleep 0.05; done
"$hello" fix remove-lock 2>"$t/err" && fail "removed a lock in use"
[ -e "$lock" ] && grep -q "sleep (process $held)" "$t/err" || fail "who holds the lock"
kill "$held"; wait "$held" 2>/dev/null || true; held=""
"$hello" fix remove-lock >/dev/null; [ ! -e "$lock" ] || fail "a lock left behind stays"

# packages
"$hello" fix remove-orphans | grep -q "nothing to remove" || fail "no orphans"
ORPHANS="x y" "$hello" fix remove-orphans; called "pacman -Rns x y"
"$hello" fix reinstall-packages; called "pacman -S a b"

# the keyring
g="$r/etc/pacman.d/gnupg"; echo mine > "$g/kept"
KEY_FAILS=--populate "$hello" fix reset-keyrings >/dev/null 2>&1 && fail "a keyring that wasn't made is no success"
[ "$(cat "$g/kept")" = mine ] || fail "the old keyring isn't back"
"$hello" fix reset-keyrings >/dev/null
[ ! -e "$g/kept" ] && [ "$(cat "$g".old-*/kept)" = mine ] || fail "a new keyring, the old one beside it"
called "crimson-repo enable os"
grep -q 'enable apps' "$LOG" && fail "turned on a repository that was off"
mkdir "$t/repo"; echo ABCD > "$t/repo/signing-key"; echo key > "$t/repo/crimson-banner.asc"
printf '[core]\nServer = https://a\n[crimson-banner]\nServer = file://%s/$arch\n' "$t/repo" > "$r/etc/pacman.conf"
rm -rf "$g".old-*; OS_REPO=local "$hello" fix reset-keyrings >/dev/null
called "pacman-key --add $t/repo/crimson-banner.asc"; called "pacman-key --lsign-key ABCD"

# mirrors
m="$r/etc/pacman.d/mirrorlist"; echo old > "$m"; export MIRRORLIST="$t/mirrors"
echo '<html>an error page</html>' > "$MIRRORLIST"
"$hello" fix rank-mirrors >/dev/null 2>&1 && fail "took a page without mirrors"
printf '## X\n#Server = https://one.example/$repo/os/$arch\n#Server = https://two.example/$repo/os/$arch\n#Server = http://plain.example/$repo/os/$arch\n#Server = https://x.example/$(id)/$repo/os/$arch\n' > "$MIRRORLIST"
NONE_ANSWER=1 "$hello" fix rank-mirrors >/dev/null 2>&1 && fail "wrote an empty list"
[ "$(cat "$m")" = old ] || fail "the list changed though nothing was found"
"$hello" fix rank-mirrors us >/dev/null
[ "$(grep -v '^#' "$m")" = 'Server = https://two.example/$repo/os/$arch
Server = https://one.example/$repo/os/$arch' ] && [ "$(cat "$m.old")" = old ] || fail "the mirrors written"
grep -q 'country=all' "$LOG" && grep -q 'country=US' "$LOG" || fail "the country asked for"
"$hello" fix rank-mirrors 'US&x=1' 2>/dev/null && fail "a country that isn't one"

# tweaks
list="$("$hello" tweak list)"
[[ "$list" = *'bluetooth  on '* && "$list" = *'oomd       off '* ]] || fail "the list of tweaks"
"$hello" tweak enable ananicy >/dev/null
called "pacman -S --needed ananicy-cpp"; called "systemctl enable --now ananicy-cpp.service"
"$hello" tweak disable oomd >/dev/null; called "systemctl disable --now systemd-oomd.service"
"$hello" tweak enable '.*' 2>/dev/null && fail "a tweak that isn't one"

# DNS
auto="ipv4.ignore-auto-dns yes ipv6.ignore-auto-dns yes ipv4.dns-priority -1 ipv6.dns-priority -1 connection.dns-over-tls"
"$hello" dns set Home quad9 >/dev/null
called "nmcli connection modify Home ipv4.dns 9.9.9.9,149.112.112.112 ipv6.dns 2620:fe::fe,2620:fe::9 $auto no"
called "nmcli device reapply wlan0"
V6=disabled "$hello" dns set Home 192.0.2.1,2001:db8::1 >/dev/null
called "nmcli connection modify Home ipv4.dns 192.0.2.1 ipv6.dns  $auto no"
"$hello" dns set Home quad9 --dot 2>/dev/null && fail "said it's encrypted without systemd-resolved"
touch "$r/run/systemd/resolve/stub-resolv.conf"; ln -s ../run/systemd/resolve/stub-resolv.conf "$r/etc/resolv.conf"
export RESOLVED=1
"$hello" dns set Home 192.0.2.1 --dot 2>/dev/null && fail "encrypted, without the server's name to check"
"$hello" dns set Home 192.0.2.1#dns.example.org --dot >/dev/null
called "nmcli connection modify Home ipv4.dns 192.0.2.1#dns.example.org ipv6.dns  $auto yes"
"$hello" dns set Home 'evil;x' 2>/dev/null && fail "an address that isn't one"
"$hello" dns set none quad9 2>/dev/null && fail "a connection that isn't there"
"$hello" dns reset Home >/dev/null; grep -q 'modify Home ipv4.dns  .*dns-over-tls default$' "$LOG" || fail "back to the network's"
echo "crimson-hello: ok"
