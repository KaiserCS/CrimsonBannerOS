#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Invoked by the test-only greetd drop-in on a disposable QEMU installation.
[[ $0 == /opt/recovery-test/check && -f /opt/recovery-test/2.pkg.tar ]] || exit 1
set -euo pipefail
exec >/dev/ttyS0 2>&1
# Reopen the console for diagnostics even if the original descriptor failed.
trap 'echo "Recovery check failed at line $LINENO (status $?)" > /dev/ttyS0' ERR
fixture=/usr/share/crimson-snapshot-test
if [[ ! -f $fixture ]]; then
  echo before > /etc/crimson-recovery-probe
  touch /home/tester/.crimson-before-update
  pacman -U --noconfirm /opt/recovery-test/1.pkg.tar
  if [[ $(findmnt -nro FSTYPE -M /) == ext4 ]]; then
    # Use the virtual root as the Timeshift destination. Seed the opt-in so
    # the only snapshot available for restoration must come from the hook.
    uuid=$(findmnt -nro UUID -M /)
    test -n "$uuid"
    mkdir -p /etc/timeshift
    echo "$uuid" > /etc/crimson-ext4-recovery.uuid
    echo "{\"backup_device_uuid\":\"$uuid\",\"btrfs_mode\":\"false\",\"do_first_run\":\"false\",\"exclude\":[\"/var/lib/pacman/db.lck\"]}" > /etc/timeshift/timeshift.json
  fi
  pacman -U --noconfirm /opt/recovery-test/2.pkg.tar
  echo after > /etc/crimson-recovery-probe
  touch /usr/share/crimson-after-upgrade
  echo keep-me > /home/tester/after-upgrade
  sync
fi
version=$(cat "$fixture")
test "$(pacman -Q crimson-snapshot-test)" = "crimson-snapshot-test $version-1"
if [[ $version == 2 ]]; then
  echo CRIMSON_V2_BLOCKED_LOGIN
  exit 42
fi
test "$version" = 1
test -e /home/tester/.crimson-before-update
test "$(cat /home/tester/after-upgrade)" = keep-me
case $(findmnt -nro FSTYPE -M /) in
  overlay) touch /etc/test-overlay; echo CRIMSON_RECOVERY_OK ;;
  ext4|btrfs) test ! -e /var/lib/pacman/db.lck; echo CRIMSON_ROLLBACK_OK ;;
  *) exit 1 ;;
esac
