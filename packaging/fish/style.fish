# SPDX-License-Identifier: GPL-3.0-or-later
# How Fish looks on Crimson Banner OS: a red star at the head of the prompt, the colours of what's
# typed, and the greeting. The star is red in every colour scheme of Terminal, the phosphor ones too. All else is in the
# terminal's own sixteen colours, so it goes with each scheme and is readable on light ones.
#
#   ★ ~/Projects/planner  main *↑1  took 2m 5s
#   ❯

# The Linux console's font has no star, and few programs draw there
set -g __crimson_red E3263F red         # the second for terminals of sixteen colours
set -g __crimson_marks ★ ❯ ✘
if test "$TERM" = linux -o "$TERM" = dumb; or not string match -qi '*utf*8*' -- "$LC_ALL$LC_CTYPE$LANG"
    set -g __crimson_marks '*' '>' x
end

# ── the prompt ──
# One chosen with fish_config, or written by hand in ~/.config/fish/functions, is left alone
if not test -e $__fish_config_dir/functions/fish_prompt.fish
    # the branch, * for changes, + for staged ones, and commits ahead or behind. Looking for new files is slow in a
    # big folder, so that is left to who wants it: set -g __fish_git_prompt_showuntrackedfiles 1
    set -q __fish_git_prompt_showdirtystate; or set -g __fish_git_prompt_showdirtystate 1
    set -q __fish_git_prompt_showupstream; or set -g __fish_git_prompt_showupstream informative
    set -q __fish_git_prompt_char_upstream_ahead; or set -g __fish_git_prompt_char_upstream_ahead ↑
    set -q __fish_git_prompt_char_upstream_behind; or set -g __fish_git_prompt_char_upstream_behind ↓
    set -q __fish_git_prompt_char_upstream_equal; or set -g __fish_git_prompt_char_upstream_equal ''

    function fish_prompt --description "The star, and where you are"
        set -l code $pipestatus
        set -l took $CMD_DURATION
        set -l star (set_color --bold $__crimson_red)$__crimson_marks[1](set_color normal)
        set -l dim (set_color brblack)
        set -l off (set_color normal)

        # who and where, only when it isn't the person at this computer
        set -l who ''
        if fish_is_root_user
            set who (set_color --bold red)root$off' '
        end
        if set -q SSH_TTY; or set -q SSH_CONNECTION
            set who (set_color yellow)$USER@(prompt_hostname)$off' '
        end

        set -l line $star' '$who(set_color --bold)(prompt_pwd --full-length-dirs 2)$off
        if command -q git
            set -l branch (fish_git_prompt '%s')
            test -n "$branch"; and set line "$line  "(set_color red)$branch$off
        end
        # not again under an empty line
        if test "$__crimson_seen" != "$status_generation"
            if string match -qv 0 -- $code
                set line "$line  "(set_color --bold brred)$__crimson_marks[3]' '(string join '|' -- $code)$off
            end
            if test -n "$took"; and test $took -ge 3000
                set line "$line  "$dim'took '(__crimson_time $took)$off
            end
        end
        set -g __crimson_seen $status_generation

        echo
        echo -s $line
        echo -ns (set_color --bold red)$__crimson_marks[2]$off' '
    end

    function __crimson_time --argument-names ms --description "125000 → 2m 5s"
        set -l s (math --scale=0 $ms / 1000)
        set -l h (math --scale=0 $s / 3600)
        set -l m (math --scale=0 $s % 3600 / 60)
        test $h -gt 0; and echo -n $h'h '
        test $s -ge 60; and echo -n $m'm '
        echo (math $s % 60)s
    end
end

# ── the colours of what's typed ──
# To use others: fish_config theme choose NAME, in config.fish after our line
set -g fish_color_normal normal
set -g fish_color_command --bold
set -g fish_color_keyword --bold red
set -g fish_color_param normal
set -g fish_color_option cyan
set -g fish_color_quote yellow
set -g fish_color_redirection magenta
set -g fish_color_end red
set -g fish_color_operator magenta
set -g fish_color_escape magenta
set -g fish_color_error brred --underline
set -g fish_color_comment brblack --italics
set -g fish_color_autosuggestion brblack
set -g fish_color_valid_path --underline
set -g fish_color_search_match --reverse
set -g fish_color_selection --reverse
set -g fish_color_cancel brblack --reverse
set -g fish_pager_color_prefix --bold red
set -g fish_pager_color_completion normal
set -g fish_pager_color_description brblack
set -g fish_pager_color_progress yellow
set -g fish_pager_color_selected_background --reverse

# ── the greeting ──
if not test -e $__fish_config_dir/functions/fish_greeting.fish
    function fish_greeting --description "The star and the computer at a glance"
        # only where a person will see it whole: not on the text console, nor in a small pane
        if test "$__crimson_marks[1]" = ★; and test "$COLUMNS" -ge 64; and test "$LINES" -ge 16; and command -q fastfetch
            fastfetch --config $__crimson_dir/fastfetch.jsonc --logo $__crimson_dir/star.txt
        else
            echo -s (set_color --bold $__crimson_red)$__crimson_marks[1](set_color normal)' Crimson Banner OS'
        end
    end
end
