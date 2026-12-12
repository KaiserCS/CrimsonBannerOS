#!/usr/bin/env bash
# Takes Crimson Banner OS off the login screen again: undoes install-session.sh's session.
#   sudo ./uninstall-session.sh            removes the session, its launcher, the desktop and redstar-comp
#   sudo ./uninstall-session.sh --dry-run  only lists what it would remove
#
# Your settings and files (~/.config/redstaros, ~/Documents…) are not touched, nor is your build. The apps installed
# with meson stay (ninja -C utilities/build uninstall and so on removes them). Safe to run more than once.
set -euo pipefail

DRY=0
[ "${1:-}" = "--dry-run" ] && DRY=1
if [ "$DRY" = 0 ] && [ "$(id -u)" != 0 ]; then
  echo "Run it with sudo: sudo $0 $*"
  exit 1
fi

FILES=(
  /usr/share/wayland-sessions/redstaros-wayland.desktop  # "Crimson Banner OS"
  /usr/share/xsessions/redstaros.desktop                 # earlier versions' X11 session
  /usr/share/wayland-sessions/redstaros-testing.desktop  # earlier versions' "new desktop, testing"
  /usr/local/bin/crimson-shell                           # the desktop
  /usr/local/bin/redstaros-session                       # what the session starts
  /usr/local/bin/redstar-comp                            # the compositor copy install-session.sh put there
  /etc/pam.d/crimson-banner                              # the lock screen's sign-in rules
)

# signed in to a Crimson Banner session right now? removing it is fine, but say so
if [ "${XDG_CURRENT_DESKTOP:-}" = "RedStar" ] || [ "${REDSTAR_SESSION:-}" = "1" ]; then
  echo "Note: you're in a Crimson Banner OS session now. It keeps running; it just won't be offered at the next login."
fi

removed=0
for f in "${FILES[@]}"; do
  [ -e "$f" ] || continue
  # installed by the Arch packages (./install-arch.sh): pacman looks after those
  if command -v pacman >/dev/null 2>&1 && pacman -Qqo "$f" >/dev/null 2>&1; then continue; fi
  if [ "$DRY" = 1 ]; then echo "would remove $f"
  else rm -f "$f" && echo "removed $f"
  fi
  removed=$((removed + 1))
done

if [ "$removed" = 0 ]; then
  echo "Nothing to remove: Crimson Banner OS isn't on the login screen."
elif [ "$DRY" = 1 ]; then
  echo "(dry run: nothing was removed)"
else
  echo "Crimson Banner OS is off the login screen. Your settings in ~/.config/redstaros are kept."
fi
