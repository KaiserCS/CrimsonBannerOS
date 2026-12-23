#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The wake word from the desktop with Models closed (shell/src/wake.vala), for real inside redstar-comp with a stand-in
# microphone and Whisper: off until it's turned on, one request answered by the desktop, listening again afterwards,
# and the microphone closed for Models, for the lock screen and when it's turned off.
#   crimson-gtk/test/in-compositor.sh dbus-run-session -- shell/test/wake-word.sh CRIMSON-SHELL [PICTURE.png]
set -e
SHELL_BIN="${1:?crimson-shell}"
OUT="${2:-}"
export XDG_DATA_DIRS="$(cd "$(dirname "$0")" && pwd)/fixtures:/usr/share"
mkdir -p "$HOME/bin" "$XDG_CONFIG_HOME/crimson-models"
# the microphone: the process that holds it, then a second of loud sound and quiet, again and again
cat > "$HOME/bin/ffmpeg" <<'X'
#!/usr/bin/env python3
import math, os, struct, sys, time
from pathlib import Path
Path(os.environ["HOME"], "microphone").write_text(str(os.getpid()))
def sound(level, tenths):
    for _ in range(tenths):
        sys.stdout.buffer.write(b"".join(struct.pack("<h", int(level * math.sin(i / 5))) for i in range(1600)))
        sys.stdout.buffer.flush()
        time.sleep(.05)
sound(10, 8)
while True:
    sound(8000, 10)
    sound(10, 12)
X
# Whisper: what the test says was said
printf '#!/bin/sh\ncat > /dev/null\ncat "$HOME/said"\n' > "$HOME/bin/whisper-cli"
printf '#!/bin/sh\nexit 0\n' > "$HOME/bin/espeak-ng"
chmod +x "$HOME/bin/ffmpeg" "$HOME/bin/whisper-cli" "$HOME/bin/espeak-ng"
export PATH="$HOME/bin:$PATH"
printf '%s' "$HOME/said" > "$XDG_CONFIG_HOME/crimson-models/whisper-model"
printf 'Hey Crimson' > "$XDG_CONFIG_HOME/crimson-models/wake-word"
echo "Turn on Do Not Disturb, please." > "$HOME/said"

"$SHELL_BIN" > "$HOME/shell.log" 2>&1 &
pid=$!
fail() { echo "wake word: $1" >&2; cat "$HOME/shell.log" >&2; kill "$pid" 2>/dev/null || true; exit 1; }
call() { gdbus call --session --dest org.redstaros.Shell --object-path /org/redstaros/Shell --method "org.redstaros.Shell.$@"; }
# the microphone is open, or closed; soon: within ten seconds
open_now() { [ -s "$HOME/microphone" ] && kill -0 "$(cat "$HOME/microphone")" 2>/dev/null; }
soon() { n=0; until "$@"; do n=$((n + 1)); [ "$n" -lt 100 ] || return 1; sleep .1; done; }
closed() { ! open_now; }
stays_closed() { soon closed && sleep 1.5 && closed; }
dnd() { call PanelState | grep -q "'dnd': '$1'"; }

soon call PanelState > /dev/null || fail "the desktop didn't start"
sleep 2
[ ! -e "$HOME/microphone" ] || fail "the microphone opened before the wake word was turned on"
call SetSetting VoiceWakeWord true > /dev/null
soon open_now || fail "it isn't listening after being turned on"
sleep 3
open_now || fail "listening stopped at speech that wasn't for it"
dnd false || fail "a request without the wake word was carried out"
[ -z "$OUT" ] || grim "$OUT"

echo "Hey Crimson, turn on Do Not Disturb." > "$HOME/said"
first="$(cat "$HOME/microphone")"
soon dnd true || fail "the request after the wake word wasn't carried out"
echo "Something else." > "$HOME/said"
[ -z "$OUT" ] || grim "${OUT%.png}-answer.png"
again() { open_now && [ "$(cat "$HOME/microphone")" != "$first" ]; }
soon again || fail "it isn't listening again after the answer"

# said on its own, the phrase leaves the microphone open for the request
echo "Hey Crimson." > "$HOME/said"
sleep 2
echo "Turn off Do Not Disturb." > "$HOME/said"
soon dnd false || fail "the request after a pause wasn't carried out"
echo "Something else." > "$HOME/said"
soon open_now || fail "it isn't listening after the second answer"

# Models records: the desktop gives the microphone up, and takes it back
dbus-test-tool echo --name=org.crimsonbanner.Models.Voice &
models=$!
stays_closed || fail "it listens while Models uses the microphone"
kill "$models"
soon open_now || fail "it isn't listening after Models"

call SetSetting VoiceWakeWord false > /dev/null
stays_closed || fail "it listens after being turned off"
call SetSetting VoiceWakeWord true > /dev/null
soon open_now || fail "it isn't listening after being turned on again"
call PanelAction lock > /dev/null
stays_closed || fail "it listens on the lock screen"
kill -0 "$pid" 2>/dev/null || fail "crimson-shell stopped"
kill "$pid"
wait "$pid" 2>/dev/null || true
soon closed || fail "the microphone outlived the desktop"
echo "wake word: heard from the desktop, and only then"
