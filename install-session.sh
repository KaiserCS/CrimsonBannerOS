#!/usr/bin/env bash
# Adds Crimson Banner OS to your login screen's session list (SDDM on KDE, GDM, LightDM…) from what you built here:
# "Crimson Banner OS", the desktop (shell/, Vala and GTK 4) inside redstar-comp, our own Wayland compositor.
# On Arch and CachyOS ./install-arch.sh installs the packages instead.
#
#   sudo ./install-session.sh               installs what's built: redstar-comp and the desktop (both needed), and
#                                           the utilities, Software, the GTK theme and Crimson Online when built
#   sudo ./install-session.sh --uninstall   takes it off the login screen again (same as ./uninstall-session.sh)
#
# Build first, as yourself: compositor/build.sh, shell/build.sh, and for the apps utilities/build.sh,
# software/build.sh, crimson-gtk/build.sh and browser/build.sh. The meson builds install where they were set up
# (/usr/local unless you chose otherwise).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
[ "$(id -u)" = 0 ] || { echo "Run it with sudo: sudo $0 $*"; exit 1; }

BIN=/usr/local/bin
WS=/usr/share/wayland-sessions/redstaros-wayland.desktop

if [ "${1:-}" = "--uninstall" ]; then
  exec "$HERE/uninstall-session.sh"
fi

COMP="$HERE/compositor/build/redstar-comp"
[ -x "$COMP" ] || { echo "redstar-comp isn't built: run compositor/build.sh first (Arch/CachyOS: pacman -S wlroots0.20 meson)."; exit 1; }
[ -x "$HERE/shell/build/crimson-shell" ] || { echo "The desktop isn't built: run shell/build.sh first (Arch/CachyOS: pacman -S vala gtk4 json-glib meson)."; exit 1; }

install -Dm755 "$COMP" "$BIN/redstar-comp"
echo "  installed redstar-comp: $BIN/redstar-comp"
# the desktop, and its wallpapers (share/backgrounds/crimson-banner)
meson install -C "$HERE/shell/build" --no-rebuild >/dev/null
echo "  installed the desktop: crimson-shell"
for part in utilities software crimson-gtk browser; do
  if [ -f "$HERE/$part/build/build.ninja" ]; then
    meson install -C "$HERE/$part/build" --no-rebuild >/dev/null && echo "  installed $part/"
  else
    echo "  not installed: $part/ isn't built ($part/build.sh)"
  fi
done

install -Dm755 "$HERE/packaging/redstaros-session" "$BIN/redstaros-session"
install -Dm644 "$HERE/packaging/redstaros-wayland.desktop" "$WS"
# the lock screen checks the Linux password with the console sign-in rules (PAM service "crimson-banner")
install -Dm644 "$HERE/packaging/crimson-banner.pam" /etc/pam.d/crimson-banner
echo "  added the lock screen's sign-in rules (/etc/pam.d/crimson-banner)"
echo "  added \"Crimson Banner OS\" ($WS)"
# the sessions of earlier versions (the C# shell's X11 session, the new desktop's testing session)
for f in /usr/share/xsessions/redstaros.desktop /usr/share/wayland-sessions/redstaros-testing.desktop; do
  [ -e "$f" ] && rm -f "$f" && echo "  removed an earlier session: $f"
done

echo
echo "Log out. On the login screen pick \"Crimson Banner OS\" before signing in — on KDE's login screen (SDDM) it's"
echo "the session menu at the bottom left. If it returns straight to the login screen, see"
echo "~/.config/redstaros/session.log and ~/.local/share/sddm/wayland-session.log."
