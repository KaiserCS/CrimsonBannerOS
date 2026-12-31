# Installing and maintaining Crimson Banner OS

Choose an [installation method](README.md#installing) before starting. Back up personal files
and other operating systems. The [native installer](installer/README.md) asks you to choose a layout
for each drive. Changing the drive clears the layout and disk passphrase. Older ISOs may preselect
**Erase the disk**. To have both systems, read [Keep Windows](#keep-windows) first.

## Prepare an installer USB

Download the Linux image and its matching `.iso.sha256` checksum from the same
[release](https://github.com/KaiserCS/CrimsonBannerOS/releases). Check the published size
against your USB drive. Writing an image erases the contents of the selected drive.

For an image distributed in parts, download every
`….iso.partNN`, the `.parts.sha256` and `.sha256` files and a [shell](tools/merge-iso.sh) or [PowerShell](tools/merge-iso.ps1) merge script from a trusted checkout into one folder, then run
`sh merge-iso.sh` (Linux, macOS) or `merge-iso.ps1` (Windows: right-click, Run with PowerShell). It checks each
part, joins them and checks the ISO (`tools/split-iso.sh` makes the parts).

[Verify the complete ISO](README.md#verify-an-installer-iso) before using an image writer.
On Linux, [USB Writer](usb-writer/README.md) can download the latest stable installer or
use an existing ISO. It checks a matching checksum file or a known image digest.
If prompted, paste the published SHA-256. Unmount the USB partitions, refresh
the drive list and check the model, capacity and device path before confirming.
Wait for the readback check to finish before ejecting the drive.

On Windows, [Rufus](https://rufus.ie/) is a free image writer. If it asks how to write the image, choose
**DD Image mode**. Confirm the USB device by name and capacity. Turn off Secure Boot in the computer's firmware
settings, as the installer doesn't support it. If Windows is encrypted, save its recovery key before you do. Boot from it and choose **Install Crimson Banner OS**.
Review every partition operation. Creating, deleting or resizing partitions and encrypting
a shared disk require **Advanced partitioning** (Calamares). See the
[layout and recovery limits](installer/README.md#choices-and-recovery) before enabling encryption.

## Keep Windows

Do this in Windows before installing beside it on the same disk.

1. Back up your files to another drive.
2. Save the BitLocker recovery key somewhere other than this computer. Windows may ask for it after the firmware
   settings or the disk change. Device encryption, found on many laptops, uses the same key.
3. Turn off fast startup in **Control Panel → Power Options → Choose what the power buttons do**. With it on,
   Windows doesn't fully close its drives, and they can't be opened safely from another system.
4. Open **Disk Management**, right-click `C:` and choose **Shrink Volume**. Free at least 20 GiB (20480 MB), or
   60 GiB to be comfortable. Leave the space unallocated.
5. Check the size of the **EFI System Partition** there. **Install alongside** needs 96 MiB with 16 MiB free, and
   the 100 MB one that Windows makes is enough. If yours is smaller, choose **Advanced partitioning** in the
   installer, and make a new 512 MiB EFI partition and a system partition in the free space. Leave the Windows
   partitions as they are.
6. Choose **Restart**, not Shut down, start from the USB drive, and choose **Install alongside**.

To start Windows afterwards, pick it in the start menu, or in the firmware's own boot menu if it isn't listed.

**If the clock is wrong in Windows** after using both, Windows is reading the computer's clock as local time while
Crimson Banner OS keeps it in UTC. Run this once in a Command Prompt opened as administrator, then restart:

```bat
reg add "HKLM\SYSTEM\CurrentControlSet\Control\TimeZoneInformation" /v RealTimeIsUniversal /t REG_DWORD /d 1 /f
```

**To bring files over**, open Welcome and go to **Bring your files and bookmarks**. It copies from the Windows drive
and changes nothing on it. If the drive is locked with BitLocker, turn BitLocker off in Windows first.

## Install on an existing system

On Arch, CachyOS or EndeavourOS, clone the source as your regular user.

```bash
git clone https://github.com/KaiserCS/CrimsonBannerOS.git
cd CrimsonBannerOS
```

Review the checkout before running `./install-arch.sh`. This builds the selected
sources. The first run creates or reuses a local signing key and repository
(`/srv/crimson-banner`), configures pacman to trust that key, and installs the packages.
A local signature authenticates your build. To install an official image, follow
the [ISO verification instructions](README.md#verify-an-installer-iso) instead.

The script asks for elevated access when needed and offers to replace the login screen.
Sign out and select **Crimson Banner OS** after installation.

| Command | Effect |
|---|---|
| `./install-arch.sh` | Install or update from the current checkout |
| `./install-arch.sh --pull` | Fast-forward the current branch before building. This may include unreleased work |
| `./install-arch.sh --extras` | Include optional desktop programs such as Orca and recording tools |
| `./install-arch.sh --login-screen` | Switch to the Crimson Banner login screen without prompting |
| `./install-arch.sh --uninstall` | Remove packages and repository configuration and restore the previous greeter where applicable |

**Removal keeps** settings in `~/.config/redstaros`, the local repository and its signing key.

On other systems with the required dependencies and a KMS graphics driver,
[build the desktop](DEVELOPMENT.md) first. `sudo ./install-session.sh` registers
the session with your login screen. This path is separate from the Arch packages.

## The login screen

```bash
crimson-greeter-setup preview        # look at it in a window first (any password works, nothing starts)
sudo crimson-greeter-setup enable    # use it from the next start
sudo crimson-greeter-setup disable   # back to the previous login screen
```

The login screen also opens the desktop's keyring, where Crimson Online keeps
[saved passwords](browser/PASSWORDS.md#opening-the-keyring). If it was switched on before
that was added, run `sudo crimson-greeter-setup enable` once more.

After two consecutive graphical greeter failures, greetd can offer a text login
until the next restart. Check `/var/cache/crimson-greeter/greeter.log` for the reason.
See [keyboard and screen reader controls](ACCESSIBILITY.md).

## Update channels

Run `crimson-repo status` and `crimson-repo channel` to check your installation.
On systems using the published repository, choose **Settings → Software Updates →
Update channel**. The equivalent commands are `sudo crimson-repo channel testing`
and `sudo crimson-repo channel releases`. Returning to releases may leave newer
testing packages installed. Local builds follow the checkout instead.

On Arch, Settings uses `checkupdates` to list updates and pacman for the full
system upgrade. Other supported package backends use PackageKit. See
[updates by source](README.md#updates) for separately installed programs.

## Space for updates

Software and Settings use pacman's `CheckSpace` for system upgrades. Pacman
checks the download cache and installation filesystems. New ISO installations
also enable this for terminal updates. On older systems, enable `CheckSpace`
under `[options]` in `/etc/pacman.conf` for the same terminal checks.

With Crimson Banner's Snapper or Timeshift hook active, pacman checks again
before and after snapshot creation, before changing packages. It reserves
512 MiB on the root filesystem and asks for the estimated full replacement
size plus 512 MiB on the filesystem holding `/usr`. The reserve is shared
when these are on the same filesystem. This conservative estimate uses
repository sizes and falls back to the installed size for local upgrades.
It cannot predict every change made by installation scripts. If space runs
short, free the amount shown on the named filesystem, then retry. Snapshots
already created are kept.

On new Btrfs installations with the Snapper hook, a missing or writable
snapshot stops the upgrade. On the standard layout with `/boot` inside
the root, the hook also checks for a GRUB entry that uses the new snapshot
for its kernel, matching initramfs and root. If this check fails, inspect
the snapshot and GRUB configuration before retrying. A separate `/boot`
leaves the kernel outside the snapshot. Keep a separate backup and plan
for boot repairs on that layout.

See [live ISO recovery](RECOVERY.md) for permanent Btrfs and ext4 restores from a text console.

## The camera of an Intel Mac

Intel Macs from about 2013 to 2017 have a FaceTime HD camera (Broadcom 1570) that Linux
has no driver of its own for. On such a Mac, open **Camera** and choose **Set up camera**,
or run `sudo crimson-facetime-camera enable`. It needs a connection, and it:

1. installs the system's updates, the kernel's headers and the `crimson-facetime-camera`
   package, a [community driver](https://github.com/patjak/facetimehd) that is built again
   for each new kernel;
2. downloads about 18 MB from Apple's update server, once, and takes the camera's firmware
   out of it. The firmware is Apple's and isn't free software, so we don't distribute it.
   Every file is compared with a known checksum before it is installed.

Restart if it asks you to. The driver is experimental. **Close programs that use the camera
before you close the lid:** the driver refuses to let the computer sleep while one is open.
`crimson-facetime-camera status` says whether it is on, and
`sudo crimson-facetime-camera disable` removes the driver and the firmware.

## Repairs from the command line

`crimson-hello` gathers common repairs: a package lock left behind, a broken
pacman keyring, slow mirrors, packages nothing needs. Run `crimson-hello --help`
for the list. [Its notes](packaging/fish/README.md) cover the Fish shell too.

## Recovery for an existing ext4 installation

Once the update containing `crimson-ext4-recovery` is installed, you can enable
system restore points without repartitioning. The first update that delivers
the helper is unprotected. Keep a separate backup of personal files.

1. Install Timeshift if needed with `sudo pacman -Syu --needed timeshift`.
   Open Timeshift, select **RSYNC**, and choose a trusted Linux filesystem
   with room for a system copy. A separate drive also protects against disk
   failure. The copy can contain system secrets. Choose an encrypted
   destination if needed.
2. Leave home directories excluded. Under **Filters**, add the exclusion
   pattern `/var/lib/pacman/db.lck` so restoring won't bring back a package
   manager lock. Save the settings.
3. Run `sudo crimson-ext4-recovery enable`. This takes the first snapshot
   before enabling automatic snapshots. Check `crimson-ext4-recovery status`
   and `sudo timeshift --list`.

Keep the selected drive connected during upgrades. A failed snapshot stops
the transaction. Reconnect the drive or free space and retry. Review and
remove older on-demand snapshots in Timeshift as needed. Running
`sudo crimson-ext4-recovery disable` stops automatic snapshots and keeps
the copies. Run enable again to confirm a new destination.

**If an update breaks the system**, boot a live ISO containing Timeshift,
connect and unlock the snapshot drive, and open Timeshift. Select RSYNC,
the snapshot drive, then the last working **Before pacman upgrade** snapshot
or the initial recovery point. Choose Restore. Verify the installed root,
boot and EFI partitions against `lsblk -f`. Leave personal files excluded.
Review the proposed changes before confirming. Restoration overwrites system
files, package versions and settings. Restart from the installed disk.
