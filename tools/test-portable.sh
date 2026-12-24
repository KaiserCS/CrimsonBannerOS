#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests for tools/lib/portable.sh: packages that need a newer processor are found, and so is a computer that builds
# for one. The clean copy of Arch itself needs an Arch-based system and root. Run by ./check.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
eq() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', expected '$3'"; fail=1; fi; }
for c in bsdtar readelf gcc; do command -v "$c" >/dev/null || { echo "($c is needed: skipped)"; exit 0; }; done
[ "$(uname -m)" = x86_64 ] || { echo "(only x86-64 has these levels: skipped)"; exit 0; }
# shellcheck source=tools/lib/portable.sh
. tools/lib/portable.sh

# a package holding one program, linked for a level, built with a C library of an architecture
pack() {   # name linker-option glibc-arch
  mkdir -p "$T/$1/usr/bin"
  echo 'int main(void) { return 0; }' | gcc -x c - ${2:+"$2"} -o "$T/$1/usr/bin/program"
  printf '#!/bin/sh\n' > "$T/$1/usr/bin/script"
  printf 'format = 2\ninstalled = glibc-2.44-2-%s\ninstalled = gcc-libs-16-1-x86_64\n' "$3" > "$T/$1/.BUILDINFO"
  bsdtar -cf "$T/$1.pkg.tar" -C "$T/$1" .BUILDINFO usr
}
try() { check_portable "$@" 2>"$T/err" && echo fine || echo refused; }
pack plain '' x86_64
pack v3 -Wl,-z,x86-64-v3 x86_64
pack v3libc '' x86_64_v3
eq "a package for any processor" "$(try "$T/plain.pkg.tar")" fine
eq "a program for x86-64-v3" "$(try "$T/v3.pkg.tar")" refused
eq "it's named" "$(grep -c 'v3.pkg.tar (/usr/bin/program)' "$T/err")" 1
eq "a package built with a v3 C library" "$(try "$T/v3libc.pkg.tar")" refused
eq "one bad package among good ones" "$(try "$T/plain.pkg.tar" "$T/v3.pkg.tar" "$T/plain.pkg.tar")" refused

# a computer like CachyOS: its C library is for x86-64-v3
mkdir "$T/bin"
printf '#!/bin/sh\nprintf "Name : glibc\\nArchitecture : x86_64_v3\\n"\n' > "$T/bin/pacman"; chmod +x "$T/bin/pacman"
eq "a computer that builds for x86-64-v3" "$(PATH="$T/bin:$PATH"; plain_toolchain && echo plain || echo newer)" newer
exit "$fail"
