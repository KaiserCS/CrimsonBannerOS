# The installer ISOs

Three live, installable ISOs of Crimson Banner OS, built with archiso. Each one boots the whole desktop and opens
the installer (`installer/`), which copies that live system to the disk as it is. See [disk layouts and recovery limits](../installer/README.md).
Manual partitioning assigns existing partitions. Advanced partitioning opens Calamares for creating, deleting or resizing partitions and for shared-disk encryption.
Installation works offline.

**The Linux ISO is built on request and on release tags.** The `libre` and `mac` ones are put aside until
later: their recipes stay here, and `tools/iso.sh all libre` or the workflow's `libre_and_mac` option still builds them.

| Variant | Kernel | Firmware | Built from |
|---|---|---|---|
| `linux` | Arch's `linux` | linux-firmware, AMD/Intel microcode, sof-firmware | Arch's repositories |
| `libre` | `linux-libre` | none (`tools/iso.sh` fails the build if any non-free package gets on it) | `pkgs/linux-libre` (FSFLA's source, Arch's patch and configuration) |
| `mac` | `linux-t2` (t2linux) | as `linux`, plus Broadcom's `wl` (DKMS) for older Macs; T2 Macs' Wi-Fi/Bluetooth firmware is copied from their macOS when the live session starts | `pkgs/linux-t2`, `pkgs/t2fanrd`, `pkgs/tiny-dfr`, `pkgs/apple-*` |

## Building

On any Arch-based machine, with `archiso` and `base-devel` installed:

```bash
tools/iso.sh all                 # all three: builds the packages (as you), then the ISOs (asks for sudo)
tools/iso.sh all libre           # just one
tools/iso.sh packages mac        # only the packages (the kernels take an hour or two each; built once per version)
sudo tools/iso.sh image mac      # only the ISO, from packages already built
```

The ISOs go to `out/`, each with a `.sha256` file. CI does the same (`.github/workflows/iso.yml`): it keeps the two
kernels between runs, starts each ISO in QEMU to check that the live session comes up, and attaches the ISOs to a
release when it's tagged.

## What's where

| | |
|---|---|
| `profile/` | the archiso profile every variant shares: boot menus (`syslinux/` for BIOS, `grub/` for UEFI and for starting the ISO from a file), the live system's files (`airootfs/`: the live user, its automatic sign-in through greetd, the installer's launcher, `crimson-live-cleanup`) |
| `packages.common` | the packages every ISO carries (the desktop, its optional programs, the installer, file systems) |
| `variants/*/` | each variant's kernel and firmware (`packages`), its settings (`variant.conf`: kernel, boot parameters, services) and extra files (`airootfs/`) |
| `installer/` | `install.conf`: the variant's kernel, boot parameters and services, for crimson-install-system |
| `calamares/` | the advanced installer's settings, its modules' configuration and its branding |
| `pkgs/` | recipes for what Arch doesn't ship: Calamares, ckbcomp, Linux-libre, and t2linux's kernel and tools |

`tools/iso.sh` fills in the `@…@` values (kernel, boot parameters, version) for each variant.

## How installing works

crimson-installer gathers the choices as the live user; nothing is touched until Install, when it hands them to
`crimson-install-system` (as root, through sudo, on its standard input) and follows the steps it reports. It prepares the selected whole disk or partition, makes the file
systems (Btrfs with `@`, `@home`, `@cache` and `@log`, or ext4, or XFS) and copies the live system with rsync; its
record is `/var/log/crimson-install.log`, kept in the installed system too. Calamares does the same with its own
modules (`unpackfs` for the copy). Next, `crimson-live-cleanup`
turns the copy into an installed system: it removes the live user's automatic sign-in and passwordless sudo, puts the
kernel back in `/boot`, makes a fresh pacman keyring, switches greetd to Crimson Banner OS's login screen, names
the system (`/etc/os-release`) and, once `tools/publish-os.sh` has published it, turns on the `[crimson-banner]`
update repository, so Software Updates brings each release. After
that, the installer creates the person's account, removes the installer's packages, builds the initramfs and installs
GRUB. Whole-disk installs include the fallback EFI path. Shared layouts use only their own UEFI loader.

## Still to do

- On the libre edition, a blacklist of Arch's non-free packages (like Parabola's `your-freedom`).
- Free firmware for the libre ISO (`linux-libre-firmware`).

## Snapshots before upgrades

On new Btrfs installations with a separately mounted home directory, pacman asks
Snapper for one read-only root snapshot before each transaction that upgrades
packages. If it fails, pacman stops before changing packages. Check the error and
free space with `sudo btrfs filesystem usage /` before retrying. List snapshots
with `sudo snapper -c root list`. The cleanup timer targets five numbered
snapshots and keeps them for at least an hour. Timeline snapshots are off.

These snapshots stay on the system disk. They exclude the separate home,
cache and log subvolumes. Personal files still need an external backup
(see [the backup plan](../BACKUP-PLAN.md)). Existing installations are unchanged.

## Starting a previous system

On a new standard Btrfs install with /boot inside @, choose **Crimson Banner OS
snapshots (temporary system)** in GRUB, then a date before the failed update
and the matching kernel. The menu appears after the first upgrade snapshot.
The system runs with a temporary writable layer in memory. Reboot normally
to return to the installed system. This does not permanently undo an update.

**Home is still live.** Edits to personal files and changes on separately
mounted drives persist. Avoid installing software during recovery. Save any
system diagnostics you want to keep outside the temporary root before rebooting.
If the upgrade hook cannot verify the new menu entry, check free space and
run `sudo /etc/grub.d/41_snapshots-btrfs` from the normal installation to
see the generator diagnostics before retrying.

### How CI checks recovery

The Linux workflow builds one ISO and shares it as a one-day Actions artifact.
Each runner verifies its SHA-256 against the build job. Live desktop, greeter,
firmware menus, Btrfs and ext4 run in parallel. Select `test_encryption` for
a separate LUKS2 install and unlock test. A failed job can be rerun while the
artifact is available. After it expires, rerun the whole workflow.
Publishing requires all selected jobs to pass.

The Btrfs and ext4 jobs first boot a normal desktop on each disposable disk.
It then installs two versions of a test package inside the guest. A test-only
login check rejects version 2. CI requires both that rejection and a failed
greetd service. An unrelated failure to boot cannot satisfy the test.

On Btrfs the VM must also start the old desktop from a read-only snapshot
with a writable overlay. On ext4 the VM first exercises a signed upgrade
from the previous release packages and signs in again after reboot.

CI boots the [live recovery environment](../RECOVERY.md) to replace the
Btrfs root or run a full Timeshift RSYNC restore. A normal boot must show
version 1 and its pacman record, undo unrelated system file changes, keep
recent home files and sustain a signed-in desktop session.
