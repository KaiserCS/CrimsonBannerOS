# Crimson Banner OS installer

This describes development on main. Check the version on your ISO before following these steps.
Back up other systems and files before changing any partition. **Erase** is the default selection.

## Choosing a layout

| Disk page choice | What changes | Requirements |
| --- | --- | --- |
| Erase the disk | Replaces the partition table, creates BIOS and EFI boot partitions and installs the system | A writable disk of at least 20 GiB |
| Install alongside | Adds one system partition in the largest unallocated area and adds a Crimson EFI loader | UEFI, GPT and at least 20 GiB of contiguous unallocated space |
| Replace a Linux partition | Formats only the Linux data or x86-64 root partition you select and adds a Crimson EFI loader | UEFI, GPT and a Linux partition of at least 20 GiB |
| Advanced partitioning | Opens Calamares with its own choices and confirmation | Use for resizing, custom mount points, LVM and encryption on a shared disk |

The two native shared layouts need one usable FAT EFI system partition of at least 256 MiB.
They leave partition sizes, the EFI filesystem, other vendors' boot files and the fallback boot path intact.
The installer refuses a conflicting EFI/crimson-banner directory. Use the firmware boot menu to choose another OS
if it does not appear in GRUB. Space available *inside* a filesystem is not unallocated space.

## Choices and recovery

- The window is in English. Choose a UTF-8 locale for the installed system, keyboard layout and time zone.
  Root uses the account password unless you choose a separate password. Automatic login is optional.
- Btrfs is the default. The root, home, package cache and logs have separate subvolumes. With /boot in the
  root subvolume, GRUB can start a Snapper snapshot with a temporary writable overlay.
  See [recovery](../RECOVERY.md) for the difference between temporary access and a permanent restore.
  Ext4 and XFS are also available. The ext4 recovery test uses Timeshift.
- Automatic swap starts at 32 GiB of target space and uses 1–8 GiB based on RAM. It uses a partition on an
  unencrypted whole disk and a file on encrypted or shared installs. You can choose a file or no swap.
  A dedicated swap partition is available only on an unencrypted whole disk. Btrfs files live on @swap.
- Whole-disk mode offers LUKS2 for the system and swap file. **The EFI partition and a separate 2 GiB
  /boot stay unencrypted.** The disk passphrase is required before login. Check the early console keyboard
  layout, which may differ from the desktop. Keep a secure copy of the passphrase.
  Snapper can still take snapshots, but this layout cannot boot them from GRUB. The standard
  [restore procedure](../RECOVERY.md) excludes a separate /boot.

## Testing changes

Build with `installer/build.sh` and run `meson test -C installer/build --print-errorlogs`.
With the compositor built, `installer/test/ui-flow.sh installer/build` uses a fake backend.
The real backend test `sudo installer/test/backend.sh` creates disposable loop disks and stops after fstab.
It tests shared disk preservation, filesystem signatures, subvolumes, swap, encrypted storage and refusals.

The Installer ISOs workflow boots the live system, installs Btrfs and ext4 on separate QEMU disks, then
tests login failure and recovery. Select `test_encryption` to exercise the LUKS2 boot prompt on a third disk.
Leave `publish` off for testing. The live ISO's `--test-plan` mode erases the named disk and is intended
only for disposable VMs. It requires an explicit device and rejects unknown filesystem names.
