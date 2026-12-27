# Crimson Banner OS installer

This describes development on main. Check the version on your ISO before following these steps.
Back up other systems and files before changing any partition. Choose a layout even if the disk
appears empty. Changing drives clears the layout, partition choices and encryption passphrase.
Older ISOs may preselect **Erase the disk**.

## Choosing a layout

| Disk page choice | What changes | Requirements |
| --- | --- | --- |
| Erase the disk | Replaces the partition table, creates BIOS and EFI boot partitions and installs the system | A writable disk of at least 20 GiB |
| Install alongside | Adds one system partition in the largest unallocated area and adds a Crimson EFI loader | UEFI, GPT and at least 20 GiB of contiguous unallocated space |
| Choose partitions | Formats the selected Linux root and any extra partitions explicitly marked for formatting. Reuses your chosen EFI partition | UEFI, GPT and a Linux partition of at least 20 GiB |
| Advanced partitioning | Opens Calamares with its own choices and confirmation | Use to create, delete or resize partitions, set other mount points or encrypt a shared disk |

Both shared layouts require a FAT EFI system partition of at least 96 MiB with 16 MiB free. The
100 MB one that Windows makes is enough, as the kernels are in `/boot` on the system partition. For a smaller one, see
[Keep Windows](../INSTALLATION.md#keep-windows).
Install alongside requires exactly one eligible EFI partition. **Choose partitions** lets you select one.
They leave partition sizes, the EFI filesystem, other vendors' boot files and the fallback boot path intact.
The installer refuses a conflicting EFI/crimson-banner directory. Use the firmware boot menu to choose another OS
if it does not appear in GRUB. Space available *inside* a filesystem is not unallocated space.

The page draws the disk as it is now and as it will be. **Install alongside** says how much room no partition has, and
can't be chosen when that is under 20 GiB. When Windows is on the disk, **How to keep Windows** lists what to do there first.

## Choosing partitions on an existing GPT disk

1. Start the USB in UEFI mode. Select the disk and **Choose partitions**. All partitions must be on that
   disk and unmounted. A table lists the partitions the installer can use. Press **Change…** beside one to
   choose what it is used as. Use one EFI partition as `/boot/efi` (chosen for you when there is only one)
   and a Linux data or x86-64 root partition as `/`. **The root partition is always formatted** with your
   chosen system filesystem. **Start over** goes back to how the table began.
2. Leave extra partitions **Not used** to skip them. Linux data and Linux home partitions of at least
   512 MiB can be assigned once each. Choose a new ext4, Btrfs or XFS filesystem to erase and format one.
3. For a separate `/home`, select a new format. A separate home replaces the Btrfs `@home` subvolume.
   The installer creates users there. Use advanced partitioning if you need to reuse an existing home.
4. For `/srv`, `/data` or a folder under `/mnt`, such as `projects`, choose **Keep its files** to retain an
   existing ext4, Btrfs or XFS filesystem. These partitions mount at boot by PARTUUID with
   `nosuid,nodev,nofail`, so the computer still starts if one is missing. The installer does not mount
   them during the system copy.
5. Check the device names and actions on Review. Return to Disk to correct any selection before you press Install
   (**Erase and install** when the whole disk is used).

A disk that holds LVM volumes is left alone by the native installer, whichever layout you pick: use
Advanced partitioning for it.

## Choices and recovery

- The window is in English. Choose a UTF-8 locale for the installed system, keyboard layout and time zone. Pressing the
  map picks the nearest time zone's city. The map is drawn from `data/land.txt`, which [`land-dots.py`](../tools/land-dots.py)
  makes from Natural Earth's coastlines. Nothing is looked up online.
  Root uses the account password unless you choose a separate password. Automatic login is optional.
- **File system and swap** at the foot of the Disk page opens both choices. Btrfs is the default. The root, home, package cache and logs have separate subvolumes. With /boot in the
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
`installer/build/crimson-installer --sample disk` opens one page with made-up disks and touches nothing (`--help` lists
the pages). With the compositor built, `installer/test/ui-flow.sh installer/build` uses a fake backend.
The real backend test `sudo installer/test/backend.sh` creates disposable loop disks and stops after fstab.
It tests shared disk preservation, filesystem signatures, subvolumes, swap, encrypted storage and refusals.

The Installer ISOs workflow boots the live system, installs Btrfs and ext4 on separate QEMU disks, then
tests login failure and recovery. Select `test_encryption` to exercise the LUKS2 boot prompt on a third disk.
Leave `publish` off for testing. The live ISO's `--test-plan` mode erases the named disk and is intended
only for disposable VMs. It requires an explicit device and `layout=erase`. Older test plans without this line are refused.
