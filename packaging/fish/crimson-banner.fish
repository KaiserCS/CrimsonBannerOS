# SPDX-License-Identifier: GPL-3.0-or-later AND MIT
# Crimson Banner OS's settings for the Fish shell. Forked from CachyOS's (github.com/CachyOS/cachyos-fish-config,
# commit cc78c7f, MIT, by Vladislav Nepogodin, Peter Jung and the CachyOS contributors); packaging/fish/README.md
# says what differs. ~/.config/fish/config.fish reads it: write your own settings after that line, not here.

status is-interactive; or exit

# Set before done.fish, which only fills in what isn't set. Your own set -U wins
set -q __done_min_cmd_duration; or set -g __done_min_cmd_duration 10000
set -q __done_notification_urgency_level; or set -g __done_notification_urgency_level low

# done.fish tells of a long command that ends while another window is in front, so it asks which window that is.
# Its own ways are for other desktops: ours is to ask redstar-comp, through its socket
if test -S "$REDSTAR_COMP_SOCKET"; and command -q python3
    set -g __done_enabled
    source (status dirname)/done.fish
    function __done_get_focused_window_id
        python3 -I -S -c '
import socket, sys
s = socket.socket(socket.AF_UNIX)
s.settimeout(0.3)
try:
    s.connect(sys.argv[1])
    s.sendall(b"focused\n")
    for line in s.makefile("r", errors="replace"):
        if line.startswith("focused\t"):
            print(line.split("\t")[1].strip())
            break
except OSError:
    pass' "$REDSTAR_COMP_SOCKET"
    end
else
    source (status dirname)/done.fish
end

# The computer at a glance, when a terminal opens
function fish_greeting
    command -q fastfetch; and fastfetch
end

# Manuals in colour
if command -q bat
    set -gx MANROFFOPT -c
    set -gx MANPAGER "sh -c 'col -bx | bat -l man -p'"
end

# Your own login settings, in Fish's language
test -f ~/.fish_profile; and source ~/.fish_profile

# For this terminal alone: fish_add_path would otherwise keep them for good
fish_add_path --global --path ~/.local/bin ~/.cargo/bin

# !! is the last command, and !$ its last word (from oh-my-fish/plugin-bang-bang, MIT)
function __history_previous_command
    switch (commandline -t)
        case "!"
            commandline -t -- $history[1]
            commandline -f repaint
        case "*"
            commandline -i !
    end
end

function __history_previous_command_arguments
    switch (commandline -t)
        case "!"
            commandline -t ""
            commandline -f history-token-search-backward
        case "*"
            commandline -i '$'
    end
end

if test "$fish_key_bindings" = fish_vi_key_bindings
    bind -Minsert ! __history_previous_command
    bind -Minsert '$' __history_previous_command_arguments
else
    bind ! __history_previous_command
    bind '$' __history_previous_command_arguments
end

function history --description "Commands typed before, with their dates"
    builtin history --show-time='%F %T ' $argv
end

function backup --argument-names file --description "Copy a file to FILE.bak"
    cp -- $file $file.bak
end

function copy --description "Copy files, or a folder with what is in it"
    if test (count $argv) = 2; and test -d "$argv[1]"
        command cp -r -- (string trim --right --chars=/ -- $argv[1]) $argv[2]
    else
        command cp $argv
    end
end

# Lists of files
if command -q eza
    alias ls='eza -al --color=always --group-directories-first --icons=auto'
    alias la='eza -a --color=always --group-directories-first --icons=auto'
    alias ll='eza -l --color=always --group-directories-first --icons=auto'
    alias lt='eza -aT --color=always --group-directories-first --icons=auto'
    alias l.='eza -d --color=always .*'
end

# Everyday
alias tarnow='tar -acf'
alias untar='tar -xvf'
alias wget='wget -c'
alias psmem='ps auxf | sort -nr -k 4'
alias psmem10='ps auxf | sort -nr -k 4 | head -10'
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias .....='cd ../../../..'
alias ......='cd ../../../../..'
alias dir='dir --color=auto'
alias vdir='vdir --color=auto'
alias grep='grep --color=auto'
alias jctl='journalctl -p 3 -xb'

# The system
alias update='crimson-hello fix update-system'
alias mirror='crimson-hello fix rank-mirrors'
alias cleanup='crimson-hello fix remove-orphans'
alias fixpacman='crimson-hello fix remove-lock'
command -q grub-mkconfig; and alias grubup='sudo grub-mkconfig -o /boot/grub/grub.cfg'
command -q hwinfo; and alias hw='hwinfo --short'
if command -q pacman
    alias apt='man pacman'
    alias apt-get='man pacman'
    alias gitpkg='pacman -Qq | grep -c -- -git'
end
if command -q expac
    alias big="expac -H M '%m\t%n' | sort -h | nl"
    alias rip="expac --timefmt='%Y-%m-%d %T' '%l\t%n %v' | sort | tail -200 | nl"
end
