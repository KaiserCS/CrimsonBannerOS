#!/usr/bin/env fish
# SPDX-License-Identifier: GPL-3.0-or-later
# The Fish settings, read by an interactive Fish with an empty home: nothing is said that shouldn't be, nothing is
# kept for good, and the functions do what they say. With a pretend redstar-comp, a long command asks for the window.
#   fish --no-config packaging/fish/test.fish
set -g here (path resolve (status dirname))
set -g t (mktemp -d)
function fail
    echo "fish settings: $argv" >&2
    rm -rf $t
    exit 1
end
function run --description "Runs a command in a Fish that has read the settings"
    env -u REDSTAR_COMP_SOCKET HOME=$t/home XDG_CONFIG_HOME=$t/home/.config XDG_DATA_HOME=$t/home/.local $extra \
        fish -i -C "source $here/crimson-banner.fish" -c "$argv" 2>&1
end
mkdir -p $t/home/.local/bin $t/work/from/in
set -g extra

for f in $here/*.fish
    fish --no-execute $f; or fail "$f doesn't parse"
end
set -l said (run true); test -z "$said"; or fail "reading them says: $said"
test -z "$(run 'set -U --names | string match -r "__done.*|fish_user_paths"')"; or fail "something is kept for good"
test "$(run 'contains ~/.local/bin $PATH; and echo yes')" = yes; or fail "~/.local/bin isn't in PATH"

echo hi >$t/work/from/in/a
run "cd $t/work; copy from/ to; backup from/in/a" >/dev/null
test "$(cat $t/work/to/in/a $t/work/from/in/a.bak | string collect)" = hi\nhi; or fail "copy or backup"
test "$(run 'functions update | string match -q "*crimson-hello fix update-system*"; and echo yes')" = yes; or fail "update"

# the window in front, from redstar-comp
python3 -c '
import socket, sys
s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.listen()
c, _ = s.accept()
assert c.recv(64) == b"focused\n"
c.sendall(b"stack\t7\nfocused\t4294967299\n")' $t/comp &
for i in (seq 100)
    test -S $t/comp; and break
    sleep 0.05
end
set extra REDSTAR_COMP_SOCKET=$t/comp
test "$(run __done_get_focused_window_id)" = 4294967299; or fail "the window in front"
test "$(run 'functions -q __done_ended; and echo yes')" = yes; or fail "long commands aren't watched"
rm -rf $t
echo "fish settings: ok"
