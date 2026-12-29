# Recover a failed Crimson Banner OS upgrade

These steps cover the standard Linux installation with /boot inside the root
filesystem and a working bootloader. Leave Secure Boot off. For a damaged
bootloader, a separate /boot, disk errors or an unfamiliar layout, stop and
get help before writing to the disk.

Boot a verified current Linux installer ISO. Skip the installer. Press
Ctrl+Alt+F3 and sign in as liveuser with an empty password. Read this copy
offline with `more /usr/share/doc/crimson-banner/RECOVERY.md`.

    lsblk -fp
    findmnt
    root=/dev/disk/by-uuid/REPLACE-WITH-INSTALLED-ROOT-UUID

Identify the installed root by filesystem, size and UUID. Exclude the USB
stick. Back up important files to another drive first, including any changes
since the snapshot. Close file managers and unmount all mounts of the
installed filesystem before continuing. Never format a partition here.

## Btrfs with Snapper

For temporary access try the GRUB snapshot menu first. Changes to home
persist even during a temporary boot. For permanent recovery from the ISO,
start with a read-only mount. This procedure requires the standard Linux
kernel, with `@`, `@home`, `@cache` and `@log` on the same filesystem.
It excludes encrypted installations with a separate `/boot` and layouts
with a separate home partition. Leave `/boot/efi` alone.

Inspect the dates and descriptions. The read-only mount skips journal
replay so inspection leaves the disk untouched.

    top=/mnt/crimson-top
    sudo mkdir -p "$top"
    sudo mount -t btrfs -o ro,rescue=nologreplay,subvolid=5 "$root" "$top"
    sudo ls "$top"
    sudo find "$top/@/.snapshots" -mindepth 2 -maxdepth 2 -name info.xml -exec grep -HE 'date|description' {} +

Choose the last working snapshot before the upgrade. Replace 42 below with
its number. Check the UUID and the home mount against the installed system.

    sudo cat "$top/@/etc/fstab"
    sudo cat "$top/@/.snapshots/42/info.xml"
    sudo cat "$top/@/.snapshots/42/snapshot/etc/fstab"
    sudo crimson-restore-btrfs --check "$top" 42

The check inspects the mount layout, snapshot, boot files, package lock
and recovery directories. It cannot prove the kernel will boot. If it
fails, keep the disk read-only and investigate. If the helper does not
recognise `--check`, use a newer verified ISO.

Only after a successful check, unmount and mount again for writing. The
last command repeats the checks and immediately replaces the active root.
Stop if any step fails or the snapshot has changed after the new mount.

    sudo umount "$top"
    sudo mount -t btrfs -o subvolid=5 "$root" "$top"
    sudo cat "$top/@/.snapshots/42/info.xml"
    sudo crimson-restore-btrfs --restore "$top" 42

On success a writable copy becomes @. The old root remains as @failed-42.
The Snapper history stays under @/.snapshots. Home, cache and logs remain
separate. If interrupted or refused, stop and inspect @, @restore-42 and
@failed-42 from the top level. If the exchange failed, @restore-42
may contain the snapshot history. If only the final rename failed,
@restore-42 holds the previous root and @ already holds the restored system.
Keep all copies and get help before retrying or moving anything.

    sync
    sudo umount "$top"

## ext4 with Timeshift

This requires an existing RSYNC snapshot. Connect and unlock the backup
drive. Set backup to its filesystem UUID, or use `backup="$root"` only
if snapshots are stored on the installed root.

    backup=/dev/disk/by-uuid/REPLACE-WITH-SNAPSHOT-UUID
    sudo timeshift --list --rsync --snapshot-device "$backup"

Replace the timestamp with the last good pre-upgrade snapshot. This writes
to the installed root and can remove changes made since that snapshot.
Review the destination, exclusions and proposed changes before confirming.
Cancel if the wrong disk or personal files appear in the changes.

    sudo timeshift --restore --rsync --snapshot 'YYYY-MM-DD_HH-MM-SS' \
      --snapshot-device "$backup" --target "$root" --skip-grub

If Timeshift reports an error, keep the snapshot and save the log before
trying anything else. RSYNC can skip changed files with identical size and
modification time. Check the affected packages after reboot with
`pacman -Qkk PACKAGE` and investigate unexpected differences before use.

## After a successful restore

Run `sync`, reboot, remove the USB stick and choose the normal boot entry.
Sign in, check recent personal files and run the following.

    findmnt /
    pacman -Qk crimson-banner-shell
    crimson-repo status

Wait for the faulty update to be fixed before upgrading again. Keep signature
checks enabled. Keep the backup and any failed root until you verify recovery.
