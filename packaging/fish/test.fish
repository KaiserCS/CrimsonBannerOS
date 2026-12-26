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

function plain
    string replace -ra '\e\[[0-9;]*m|\e\(B|\x0f' '' -- $argv | string join '/'
end

# the prompt: the folder, a failure once, how long, the branch; who and where over SSH; and one chosen is left alone
mkdir -p $t/home/repo
git -C $t/home/repo init -q -b hoist; or fail "git"
set -l me -c user.name=t -c user.email=t@example.invalid
git -C $t/home/repo $me commit -q --allow-empty -m one
git clone -q $t/home/repo $t/home/clone
git -C $t/home/clone $me commit -q --allow-empty -m two
string match -q '*hoist*1*' -- (plain (run 'cd ~/clone; fish_prompt') | string replace -r '.*~/clone' ''); or fail "a commit to push isn't counted"
set -l p (plain (run 'cd ~/repo; false; set CMD_DURATION 125000; fish_prompt'))
string match -q '*~/repo*hoist*took 2m 5s*' -- $p; or fail "the prompt: $p"
string match -q '*1*' -- (plain (run 'false; fish_prompt') | string replace -r '.*~' ''); or fail "a failure isn't shown"
set extra SSH_TTY=x
string match -q '*@*~*' -- (plain (run 'cd; fish_prompt')); or fail "over SSH the prompt doesn't say where"
set extra LANG=C LC_ALL=C
string match -q '* \* *~*> *' -- (plain (run 'cd; fish_prompt')); or fail "the prompt without UTF-8"
set extra
test "$(run '__crimson_time 3000; __crimson_time 60000; __crimson_time 7322000' | string join ,)" = '3s,1m 0s,2h 2m 2s'; or fail "times"
mkdir -p $t/home/.config/fish/functions
echo 'function fish_prompt; echo mine; end' >$t/home/.config/fish/functions/fish_prompt.fish
test "$(run fish_prompt)" = mine; or fail "a person's own prompt was replaced"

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
