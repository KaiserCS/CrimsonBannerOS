# SPDX-License-Identifier: GPL-3.0-or-later
# Shared by tools/repo.sh, tools/publish-os.sh and tools/publish-app.sh (sourced, not run): packages for everyone run
# on any x86-64 processor, not only one like the computer that built them.
#
# Some Arch-based systems (CachyOS) build for newer processors: x86-64-v3, which needs AVX2. Changing the compiler's
# flags isn't enough there, as every program is linked with pieces of the system's own C library, which are v3 too.
# Such a computer builds in a clean copy of plain Arch instead (devtools, as Arch builds its own packages). It's kept
# in $REDSTAR_BUILD_ROOT, else /var/lib/crimson-build (about 2 GB; safe to delete, it's made again).

# whether this computer's own compiler, C library and makepkg settings make packages for any x86-64
plain_toolchain() {
  [ "$(uname -m)" = x86_64 ] || return 0
  LC_ALL=C pacman -Qi glibc gcc | awk '/^Architecture/ && $3 != "x86_64" { bad = 1 } END { exit bad }' || return 1
  local flags f
  # shellcheck disable=SC1091,SC2153
  flags="$(set +eu; . /usr/share/makepkg/util/config.sh; load_makepkg_config; echo "$CFLAGS $CXXFLAGS")" || return 1
  for f in $flags; do
    case "$f" in -march=x86-64) ;; -march=*) return 1 ;; esac
  done
}

# a package's folder (with its PKGBUILD) → packages in OUT, unsigned. TREE is $CRIMSON_TREE for the apps' PKGBUILDs
build_portable() {   # folder out tree
  local dir="$1" out="$2" tree="$3" base root conf
  mkdir -p "$out"
  if plain_toolchain; then
    (cd "$dir" && CRIMSON_TREE="$tree" PKGDEST="$out" makepkg --syncdeps --noconfirm --needed --cleanbuild)
    return
  fi
  command -v makechrootpkg >/dev/null 2>&1 || {
    echo "This computer builds for newer processors only, so packages for everyone are built in a clean copy of Arch: install devtools (pacman -S devtools)." >&2
    return 1
  }
  base="${REDSTAR_BUILD_ROOT:-/var/lib/crimson-build}"; root="$base/root"
  conf="$(mktemp)"
  # Arch's own settings, without debug packages, and where the apps' PKGBUILDs find the tree
  { cat /usr/share/devtools/makepkg.conf.d/x86_64.conf; printf '\nOPTIONS+=(!debug)\nexport CRIMSON_TREE=/crimson-tree\n'; } > "$conf"
  chmod 644 "$conf"
  echo "==> Building in a clean copy of Arch ($base), for any x86-64 processor"
  if [ -f "$root/.arch-chroot" ]; then
    arch-nspawn -C /usr/share/devtools/pacman.conf.d/extra.conf -M "$conf" "$root" pacman -Syu --noconfirm \
      || { rm -f "$conf"; echo "Couldn't update $base. If it's damaged, delete it (sudo rm -rf $base) and run this again." >&2; return 1; }
  else
    # left half made by an interrupted run
    [ ! -e "$root" ] || sudo rm -rf --one-file-system "$root"
    sudo install -d "$base"
    mkarchroot -C /usr/share/devtools/pacman.conf.d/extra.conf -M "$conf" "$root" base-devel || { rm -f "$conf"; return 1; }
  fi
  rm -f "$conf"
  # -c: each package starts from the clean copy, without what the last one installed
  (cd "$dir" && PKGDEST="$out" makechrootpkg -c -r "$base" -D "$tree:/crimson-tree")
}

# fails, naming them, when packages hold programs that need a newer processor
check_portable() {   # package...
  local p f t info bad=0
  command -v bsdtar >/dev/null 2>&1 && command -v readelf >/dev/null 2>&1 \
    || { echo "bsdtar and readelf are needed to check the packages (libarchive, binutils)." >&2; return 1; }
  for p in "$@"; do
    # what built it: a v3 compiler or C library puts v3 code of its own into every program
    info="$(bsdtar -xOf "$p" .BUILDINFO 2>/dev/null || true)"
    if grep -qE '^installed = (gcc|glibc)-[0-9].*-x86_64_v[2-9]$' <<<"$info"; then
      echo "needs a newer processor: ${p##*/} (built with a compiler or C library for x86-64-v2 or later)" >&2
      bad=1; continue
    fi
    t="$(mktemp -d)"
    bsdtar -xf "$p" -C "$t" || { rm -rf "$t"; echo "can't read ${p##*/}" >&2; return 1; }
    f="$(find "$t" -type f -print0 | LC_ALL=C xargs -0r readelf -nW 2>/dev/null \
         | awk '/^File: / { f = substr($0, 7) } /ISA needed:.*x86-64-v[2-9]/ { print f }' | sort | sed -n 1p || true)"
    rm -rf "$t"
    if [ -n "$f" ]; then echo "needs a newer processor: ${p##*/} (${f#"$t"})" >&2; bad=1; fi
  done
  return "$bad"
}

# signs packages as makepkg --sign does
sign_packages() {    # key package...
  local key="$1" p; shift
  for p in "$@"; do gpg --yes --detach-sign --use-agent --no-armor -u "$key" -o "$p.sig" "$p"; done
}
