# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=sh
# For the two headless session tests. A hung D-Bus peer must not stall every poll.
call() {
  method=$1
  shift
  gdbus call --session --timeout 2 --dest org.redstaros.Shell --object-path /org/redstaros/Shell \
    --method "org.redstaros.Shell.$method" "$@"
}

soon() {
  # Some CI screenshots have a fixed wall clock. Use kernel uptime instead.
  read -r uptime _ < /proc/uptime
  deadline=$((${uptime%.*} + 10))
  until "$@"; do
    read -r uptime _ < /proc/uptime
    [ "${uptime%.*}" -lt "$deadline" ] || return 1
    sleep .1
  done
}

stop_child() {
  [ -n "$1" ] || return 0
  kill "$1" 2>/dev/null || true
  wait "$1" 2>/dev/null || true
}
