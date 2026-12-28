#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Build a trusted, uncompressed git archive twice on a prepared Linux machine.
# Keep the caller's toolchain paths, but no source checkout, user profile or network.
set -euo pipefail
[[ $# == 2 && $2 =~ ^[[:xdigit:]]{64}$ ]] || {
  echo "Usage: $0 SOURCE.tar EXPECTED_SHA256" >&2
  exit 2
}
archive=$(realpath -- "$1")
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cp -- "$archive" "$work/source.tar"
cd "$work"
printf '%s  source.tar\n' "$2" | sha256sum --check -
# Fail closed if the local policy forbids unprivileged network namespaces.
unshare --user --map-current-user --net bash -seu <<'DRILL'
set -o pipefail
unset DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS SSH_AUTH_SOCK
export LC_ALL=C.UTF-8 TZ=UTC CCACHE_DISABLE=1
revision=$(git get-tar-commit-id <source.tar)
printf 'Source revision %s\n' "$revision"
cc --version | head -n 1
valac --version
echo "Meson $(meson --version), Ninja $(ninja --version)"
for lib in glib-2.0 gtk4 json-glib-1.0 wayland-client xkbcommon; do
  echo "$lib $(pkg-config --modversion "$lib")"
done
for run in first second; do
  mkdir -p "$run/src"
  tar -xf source.tar -C "$run/src"
  (
    cd "$run"
    export HOME="$PWD/home" TMPDIR="$PWD/tmp" XDG_RUNTIME_DIR="$PWD/run"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share"
    export XDG_CACHE_HOME="$HOME/.cache" XDG_STATE_HOME="$HOME/.local/state"
    mkdir -m700 "$HOME" "$TMPDIR" "$XDG_RUNTIME_DIR"
    export SOURCE_DATE_EPOCH="$(stat -c %Y src/VERSION)"
    export CFLAGS="${CFLAGS:-} -ffile-prefix-map=$PWD=."
    meson setup build src/shell --wrap-mode=nodownload --buildtype=release -Doptimization=1
    TIMEFORMAT="Clean compilation ($run) %3R s"
    time meson compile -C build -j "${JOBS:-3}"
    meson test -C build --print-errorlogs
    (cd build && sha256sum crimson-shell keys shell-*-unit) > outputs
    # Exercise a real code change after recording the pristine binaries.
    # Only the disposable copy of the desktop test will be changed.
    if [[ $run == second ]]; then
      sed -i 's|"/desktop/layout"|"/desktop/layout-offline"|' src/shell/test/desktop-unit.vala
      grep -q '"/desktop/layout-offline"' src/shell/test/desktop-unit.vala
      TIMEFORMAT="Incremental compilation (one test case renamed) %3R s"
      time meson compile -C build -j "${JOBS:-3}"
      meson test -C build --suite desktop --print-errorlogs
      (cd build && sha256sum crimson-shell keys shell-*-unit) > incremental
      diff -u <(grep -v '  shell-desktop-unit$' outputs) <(grep -v '  shell-desktop-unit$' incremental)
      if cmp -s outputs incremental; then echo 'Test executable did not change' >&2; exit 1; fi
    fi
  )
done
cat first/outputs
diff -u first/outputs second/outputs
echo 'Both offline shell builds passed their suites and produced matching executables.'
DRILL
