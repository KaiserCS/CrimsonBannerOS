#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests for the login screen's system side (packaging/greeter): crimson-greeter-setup switching from another login
# screen and back, crimson-greeter's fallback to the text login, and Switch user (crimson-switch-user choosing a
# console, crimson-greeter-switch's greetd settings). Everything happens in a scratch folder with stand-ins for
# systemctl, loginctl, greetd, redstar-comp and agreety. Run by ./check.sh.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
eq() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', expected '$3'"; fail=1; fi; }

# ── crimson-greeter-setup ──
ROOT="$T/root"
mkdir -p "$ROOT/etc/greetd" "$ROOT/etc/systemd/system" "$ROOT/etc/pam.d" "$T/bin"
printf '#%%PAM-1.0\nauth required pam_securetty.so\nauth include system-local-login\nsession include system-local-login\n' > "$ROOT/etc/pam.d/greetd"
chmod 640 "$ROOT/etc/pam.d/greetd"; cp -p "$ROOT/etc/pam.d/greetd" "$T/pam.before"
printf '[terminal]\nvt = 1\n[default_session]\ncommand = "agreety --cmd /bin/sh"\nuser = "greeter"\n' > "$ROOT/etc/greetd/config.toml"
ln -s /usr/lib/systemd/system/sddm.service "$ROOT/etc/systemd/system/display-manager.service"
# systemctl's part in this: enable makes the display-manager alias, disable removes it
cat > "$T/bin/systemctl" <<SH
#!/bin/sh
echo "\$@" >> "$T/systemctl.log"
a="$ROOT/etc/systemd/system/display-manager.service"
case "\$1" in
  enable) [ -e "\$a" ] && [ "\$(basename "\$(readlink "\$a")")" != "\$2" ] && { echo "File exists" >&2; exit 1; }; ln -sf "/usr/lib/systemd/system/\$2" "\$a" ;;
  disable) [ "\$(basename "\$(readlink "\$a" 2>/dev/null)")" = "\$2" ] && rm -f "\$a"; true ;;
esac
SH
chmod +x "$T/bin/systemctl"
setup() { CRIMSON_ROOT="$ROOT" CRIMSON_SYSTEMCTL="$T/bin/systemctl" CRIMSON_GREETER_TEMPLATE="$SRC/packaging/greeter/greetd-config.toml" \
          "$SRC/packaging/greeter/crimson-greeter-setup" "$@"; }

eq "status before" "$(setup status)" "sddm"
setup enable >/dev/null
eq "greetd is the login screen" "$(basename "$(readlink "$ROOT/etc/systemd/system/display-manager.service")")" "greetd.service"
eq "status after" "$(setup status)" "Crimson Banner OS's login screen (greetd)"
eq "the config starts crimson-greeter" "$(grep -c '/usr/bin/crimson-greeter' "$ROOT/etc/greetd/config.toml")" "1"
eq "the old config is kept" "$(grep -c 'agreety' "$ROOT/etc/greetd/config.toml.crimson-banner.bak")" "1"
eq "the old login screen is remembered" "$(cat "$ROOT/etc/greetd/crimson-banner.previous-dm")" "sddm.service"
eq "signing in opens the keyring" "$(grep -c '^-\(auth\|session\)  *optional  *pam_gnome_keyring.so' "$ROOT/etc/pam.d/greetd")" "2"
eq "after every rule that was there" "$(head -n 4 "$ROOT/etc/pam.d/greetd")" "$(cat "$T/pam.before")"
eq "the rules' permissions are kept" "$(stat -c %a "$ROOT/etc/pam.d/greetd")" "640"
setup enable >/dev/null
eq "enabling twice adds the keyring once" "$(grep -c pam_gnome_keyring "$ROOT/etc/pam.d/greetd")" "2"
eq "enabling twice keeps the first backup" "$(grep -c 'agreety' "$ROOT/etc/greetd/config.toml.crimson-banner.bak")" "1"
setup disable >/dev/null
eq "back to SDDM" "$(basename "$(readlink "$ROOT/etc/systemd/system/display-manager.service")")" "sddm.service"
eq "greetd's own config is back" "$(grep -c 'agreety' "$ROOT/etc/greetd/config.toml")" "1"
eq "greetd's own sign-in rules are back" "$(cat "$ROOT/etc/pam.d/greetd"; stat -c %a "$ROOT/etc/pam.d/greetd")" "$(cat "$T/pam.before"; echo 640)"
printf -- '-auth optional pam_gnome_keyring.so\n' >> "$ROOT/etc/pam.d/greetd"; cp "$ROOT/etc/pam.d/greetd" "$T/pam.before"
setup enable >/dev/null; setup disable >/dev/null
eq "somebody's own keyring rules are left alone" "$(cat "$ROOT/etc/pam.d/greetd")" "$(cat "$T/pam.before")"
eq "nothing left behind" "$(ls "$ROOT/etc/greetd")" "config.toml"
# a computer with no login screen at all
rm "$ROOT/etc/systemd/system/display-manager.service" "$ROOT/etc/greetd/config.toml"
setup enable >/dev/null
eq "enabled with nothing before" "$(setup status)" "Crimson Banner OS's login screen (greetd)"
setup disable >/dev/null
eq "disabled again: no config of ours left" "$([ -e "$ROOT/etc/greetd/config.toml" ] && echo left || echo gone)" "gone"

# ── crimson-greeter's fallback ──
export CRIMSON_GREETER_RUN="$T/run" CRIMSON_GREETER_CACHE="$T/cache"
mkdir -p "$T/run" "$T/cache"
printf '#!/bin/sh\necho wayland >> "%s/tried"\necho "$*" > "%s/args"\nexit "${STUB_CODE:-0}"\n' "$T" "$T" > "$T/bin/redstar-comp"
printf '#!/bin/sh\necho agreety "$@"\n' > "$T/bin/agreety"
chmod +x "$T/bin/redstar-comp" "$T/bin/agreety"
mkdir -p "$T/dri" && touch "$T/dri/card0"
export CRIMSON_GREETER_DRI="$T/dri"
greeter() { PATH="$T/bin:$PATH" sh "$SRC/packaging/greeter/crimson-greeter"; }
STUB_CODE=1 greeter >/dev/null || true
STUB_CODE=1 greeter >/dev/null || true
eq "two quick failures are counted" "$(cat "$T/run/failures")" "2"
eq "both on Wayland" "$(tr '\n' ' ' < "$T/tried")" "wayland wayland "
eq "then the text login" "$(greeter | tail -n 1)" "agreety --cmd /bin/sh -l"
eq "with nothing more tried" "$(tr '\n' ' ' < "$T/tried")" "wayland wayland "
echo 0 > "$T/run/failures"
STUB_CODE=1 greeter >/dev/null || true
STUB_CODE=0 greeter >/dev/null
eq "someone signing in resets the count" "$(cat "$T/run/failures")" "0"
eq "and it's the graphical one again" "$(STUB_CODE=0 greeter; echo done)" "done"
# the login screen it starts: crimson-login
export CRIMSON_GREETER_LOGIN="$T/bin/crimson-login"
printf '#!/bin/sh\n' > "$T/bin/crimson-login"; chmod +x "$T/bin/crimson-login"
echo 0 > "$T/run/failures"
greeter >/dev/null
eq "it starts crimson-login" "$(cat "$T/args")" "-- $T/bin/crimson-login"
eq "it passes on a switch's arguments" "$(PATH="$T/bin:$PATH" sh "$SRC/packaging/greeter/crimson-greeter" --switch-from c3 --unit u >/dev/null; cat "$T/args")" \
   "-- $T/bin/crimson-login --switch-from c3 --unit u"
# no KMS display device at all (an old frame buffer only): the text login at once, saying why
rm -f "$T/tried" "$T/dri/card0"; echo 0 > "$T/run/failures"
out="$(greeter)"
eq "no display device: nothing graphical tried" "$(cat "$T/tried" 2>/dev/null)" ""
eq "and the text login" "$(echo "$out" | tail -n 1)" "agreety --cmd /bin/sh -l"
eq "saying why" "$(echo "$out" | grep -c 'no graphics device')" "1"


# ── Switch user: crimson-switch-user ──
# loginctl's sessions as a table: ID CLASS SEAT STATE VT
SESS="$T/sessions"
cat > "$T/bin/loginctl" <<SH
#!/bin/sh
echo "\$*" >> "$T/loginctl.log"
case "\$1" in
  list-sessions) awk '{print \$1, 1000, "user", \$3}' "$SESS" ;;
  show-session)
    row="\$(awk -v id="\$2" '\$1 == id' "$SESS")"; [ -n "\$row" ] || exit 1
    set -- \$row "\$4"
    case "\$6" in Class) echo "\$2" ;; Seat) echo "\$3" ;; State) echo "\$4" ;; VTNr) echo "\$5" ;; Id) echo "\$1" ;; esac ;;
  activate) ;;
esac
SH
cat > "$T/bin/sysctl-switch" <<SH
#!/bin/sh
echo "\$*" >> "$T/switch-systemctl.log"
[ "\$1" = list-units ] && cat "$T/units" 2>/dev/null
true
SH
chmod +x "$T/bin/loginctl" "$T/bin/sysctl-switch"
switch_user() { rm -f "$T/loginctl.log" "$T/switch-systemctl.log"
  CRIMSON_LOGINCTL="$T/bin/loginctl" CRIMSON_SYSTEMCTL="$T/bin/sysctl-switch" XDG_SESSION_ID=2 \
    sh "$SRC/packaging/greeter/crimson-switch-user" "$@"; }
started() { grep '^start' "$T/switch-systemctl.log" 2>/dev/null || true; }

printf '2 user seat0 active 1\n' > "$SESS"
switch_user
eq "a login screen on console 7" "$(started)" "start --no-block crimson-greeter-switch@7-2.service"
printf '2 user seat0 active 1\n3 user seat0 online 7\n4 user seat0 online 8\n9 user seat1 online 9\n' > "$SESS"
printf 'crimson-greeter-switch@9-3.service loaded activating start x\n' > "$T/units"
switch_user
eq "past consoles in use and one still starting" "$(started)" "start --no-block crimson-greeter-switch@10-2.service"
rm -f "$T/units"
printf '2 user seat0 active 7\n3 greeter seat0 online 1\n5 greeter seat1 online 2\n' > "$SESS"
switch_user
eq "a waiting login screen is reused" "$(grep '^activate' "$T/loginctl.log")" "activate 3"
eq "and none started" "$(started)" ""
printf '2 user seat0 active 7\n3 greeter seat0 closing 1\n' > "$SESS"
switch_user
eq "not one that's closing" "$(started)" "start --no-block crimson-greeter-switch@8-2.service"
printf '2 user seat0 active 1\n' > "$SESS"
for n in 7 8 9 10 11 12; do printf "$n user seat0 online $n\\n" >> "$SESS"; done
out="$(switch_user 2>&1 || echo refused)"
eq "every console taken" "$(echo "$out" | tail -n 1)" "refused"
eq "saying so" "$(echo "$out" | grep -c 'in use')" "1"
eq "a bad session id is refused" "$(switch_user 'c3;x' 2>/dev/null || echo refused)" "refused"

# ── Switch user: crimson-greeter-switch ──
printf '#!/bin/sh\necho "$*" > "%s/greetd-args"\n' "$T" > "$T/bin/greetd"; chmod +x "$T/bin/greetd"
gswitch() { CRIMSON_GREETER_RUN="$T/run" CRIMSON_GREETD="$T/bin/greetd" sh "$SRC/packaging/greeter/crimson-greeter-switch" "$@"; }
gswitch 8-c3
eq "greetd on console 8" "$(cat "$T/greetd-args")" "--config $T/run/switch-8.toml --vt 8"
eq "its settings name the console" "$(grep -c '^vt = 8$' "$T/run/switch-8.toml")" "1"
eq "and the login screen's way back" "$(grep '^command' "$T/run/switch-8.toml")" \
   'command = "/usr/bin/crimson-greeter --switch-from c3 --unit crimson-greeter-switch@8-c3.service"'
for bad in "" "8" "x-c3" "8-c3;rm" "3-c3" "64-c3" "8-"; do
  eq "refuses '$bad'" "$(gswitch "$bad" 2>/dev/null && echo ran || echo refused)" "refused"
done

exit "$fail"
