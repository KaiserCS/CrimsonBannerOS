# Disk encryption and personal backups (design, 11 Dec 2026)

A plan for the first of the missing features ([ROADMAP-ARCHIVE](ROADMAP-ARCHIVE.md)): keeping a person's files safe from a lost or stolen computer,
and from a dead disk. The owner answered the open questions on 11 Dec 2026 (the end of this page); the plan below
follows those answers.

**Built so far (15 Dec 2026): steps 1 and 2 of "Order of work".** Backup (`crimson-backup`): choosing the drive
(used as it is, or erased and formatted as ext4, encrypted with LUKS2 only when the person ticks the box), a locked
drive's password typed in the window, the hourly timer and the plug-in watcher (systemd user units), rsync with
`--link-dest`, the check of 100 files, keeping old backups and making room, the history, what's left out, and
notifications only when the person is needed. "Get files back…" opens a window with the backups down the side, a day
at a time, and the chosen one's files, each marked "Not here now" or "Changed since"; Restore never overwrites a file
on the computer (a different one gets the backup's copy beside it, "name (from 11 December)"). Welcome's first page
offers "Restore from a backup" (`crimson-backup --restore-all`): the whole home folder back from the newest backup on
any plugged-in drive, the apps listed in it installed again, and that drive kept for backups. Not yet: exercising it on
a real external drive (ROADMAP, P1), remembering an encrypted drive's password (it needs `crimson-crypt-helper`), and
steps 3 and 4.

**Encryption is the person's choice, never the default.** Nothing is encrypted unless the person asks for it: not the
installed disk, not a USB drive, not the backup drive.

## What a person should be able to do

1. **See whether this computer is encrypted,** in one sentence: "This computer's disk is encrypted. Without its
   password, no one can read your files." or "This computer's disk isn't encrypted. Anyone who takes it can read your
   files."
2. **Change the disk's password,** and **make a recovery key:** a 48-digit number, shown once, to print or write down,
   that opens the disk if the password is forgotten.
3. **Encrypt a USB drive or an external disk,** and open it by typing its password when it's plugged in.
4. **Back up their files to an external drive,** every hour while it's plugged in, without thinking about it, and
   encrypted if they choose.
5. **Get files back:** one file as it was last Tuesday, a deleted folder, or everything onto a new computer.
6. **Move an unencrypted computer to an encrypted one** safely: back up, reinstall with encryption, restore.

Out of scope for the first version: encrypting an installed system in place (see "Encrypting an installed system"),
and backups over the network (see "Later").

## What exists already

- **The [native installer](installer/README.md)** offers opt-in LUKS2 for a whole-disk install.
  The system and optional swap file are encrypted. The EFI partition and /boot remain readable.
  Calamares remains available for advanced layouts (`iso/calamares/modules/partition.conf`).
- **Disks** (`utilities/src/disks.vala`) talks to UDisks2, which already offers what encrypted drives need:
  `Format` with an `encrypt.passphrase` option (LUKS2 around a new file system), and the `Encrypted` interface's
  `Unlock`, `Lock` and `ChangePassphrase`. UDisks2 asks polkit, so the password prompt is our own agent
  (crimson-polkit-agent). Files already mounts drives through UDisks2.
- **cryptsetup** is on every install (the installer's initramfs uses it).

## Two places (question 5)

**Encryption is a setting:** Settings gains a page, "Privacy and safety: Encryption", with this computer's status,
its password, the recovery key and the TPM option. **Backup is an app** of its own, Backup, for the backups and getting
files back. Each links to the other where it helps ("Back up first" from an unencrypted computer's page; "This drive
isn't encrypted: Encrypt it…" in Backup).

```
┌ Backup ──────────────────────────────────────────────────────────────┐
│ Backups       │  Your files are backed up                          │
│ History       │  Last backup: today at 2:00 PM, to "Red drive"     │
│               │  ██████████████████░░░░  412 GB of 1 TB used       │
│               │                                                     │
│               │  [ Back up now ]   [ Get files back… ]             │
│               │                                                     │
│               │  Back up every hour while "Red drive" is plugged in │
│               │  What's backed up: your home folder, except         │
│               │  Downloads, caches and the Trash.  [ Change… ]      │
└───────────────┴─────────────────────────────────────────────────────┘
```

### Settings: Encryption (this computer)

- The status sentence, worked out from the mounts: `/` and `/home` are each checked for a `crypt` device under them
  (`/sys/block/dm-*/dm/uuid` starts with `CRYPT-LUKS2`).
- **Change the disk's password:** UDisks2 `ChangePassphrase` on the LUKS device.
- **Make a recovery key:** the app makes 48 random digits (8 groups of 6, as they are easy to read out and type) and
  adds them as a second key slot. UDisks2 has no call to add a key slot, so a small helper does it as root:
  `crimson-crypt-helper add-recovery-key DEVICE`, run through pkexec, which asks for the administrator password and
  then the disk's current password, reading both on standard input (never on a command line). Making a new recovery key
  removes the old one (its key slot is recorded in the LUKS2 header as a token, `crimson-recovery`). The key is shown
  once, large, with "Print" and "Save to a USB drive" and the sentence "Keep it somewhere other than this computer."
- **Unencrypted computers** see what encryption would protect against and, for those who want it, the way there: "Back
  up, then reinstall with encryption, then get your files back", with the backup steps first. It's offered, not urged.
- **Unlock with this computer's security chip (TPM)** (question 4: offered as an option, off by default): the disk opens
  at start without its password, through `systemd-cryptenroll --tpm2-device=auto` run by the helper, which keeps the
  password as a second way in. The option says plainly what it trusts: "The chip's firmware isn't free software, and
  anyone who takes the whole computer can start it. Your password still works." It's tied to the system's start-up
  measurements (PCR 7, Secure Boot's state), so a changed boot loader asks for the password again.

### Disks (drives other than this computer's)

- **Format** gains a checkbox, "Encrypt it with a password", off unless the person ticks it. The password is
  typed twice, with a strength line ("Strong enough: 4 words").
- An encrypted drive shows as locked: "Unlock" asks for its password (UDisks2 `Unlock`), "Lock" closes it.
- Files does the same when a locked drive is plugged in: its place in the sidebar asks for the password.
- Exchanging files with Windows or a Mac: a note under the checkbox says those can't open LUKS drives, so leave it
  off for a stick that's carried between them.

### Backups

- **Where:** an external drive the person chooses. Backup uses it as it is when it has a Linux file system (ext4,
  btrfs) with room, encrypted or not. A drive that needs preparing (FAT, exFAT, NTFS, which can't keep hard links or
  Linux permissions) is formatted as ext4 ("Everything on Red drive will be erased"), **unencrypted** unless the person
  ticks "Encrypt the backups with a password" (question 3).
- **An encrypted backup drive's password, remembered:** so that backups run without typing it, the drive can get a
  second key, a random key file kept on this computer only (`/var/lib/crimson-banner/backup-keys/UUID.key`, readable
  by root). It's kept only with the person's explicit permission (a checkbox, off, "Remember the password on this
  computer"); on an unencrypted computer the checkbox says that a thief who takes both could open the backups.
  Without it, Backup asks for the password when the drive is plugged in.
- **When:** every hour while the drive is plugged in, and as soon as it's plugged in when the last backup is more than
  an hour old. A systemd user timer starts `crimson-backup run`; plugging the drive in is heard through UDisks2.
- **What:** the home folder, without `~/.cache`, the Trash, `Downloads` (a setting) and anything in "Leave out". The
  system itself isn't backed up: Crimson Banner and the apps come back from the installer and Software, which also
  keeps the list of installed apps in the backup (`installed-apps.txt`) so they can come back too.
- **How:** each backup is a dated folder of plain files, `Crimson Banner backups/HOSTNAME - USER/2026-12-11 14.00/`,
  made by rsync with `--link-dest` against the previous one, so a file that didn't change takes no more room (a
  hard link). Every backup is complete on its own, and readable in Files without Backup at all.
- **Keeping old ones:** every backup for the last day, one a day for the last month, one a week before that; when
  the drive is 90% full, the oldest go first. Backup never deletes the newest.
- **Getting files back:** "Get files back…" opens a window with a timeline of backups down the side and the files of
  the chosen one, as in Files; "Restore" puts the chosen files back where they were (or beside them, "name (from 11
  December)", when the current one is newer). After a reinstall, the first-start screen offers "Restore from a
  backup", which copies the whole home folder back and offers to reinstall the listed apps.
- **Checking:** after each backup, a sample of files is read back and compared (100 files, chosen at random), and the
  result is in the history: "Checked 100 files, all match."
- **Telling the person:** a notification only when something needs them: "Plug in Red drive to back up (last backup
  8 days ago)" after a week, "Red drive is full", "The backup failed: …". No notification for a backup that worked.

## Encrypting an installed system

LUKS2 can encrypt a file system in place (`cryptsetup reencrypt --encrypt`), but it needs the file system shrunk by
32 MiB first, it must run from outside the system (the ISO), and a power cut in the middle can lose data unless the
resilience settings are right. For the first version, the safe path is the one above: back up, reinstall with
encryption, restore. A guided in-place encryption from the live ISO can come later, and only with a backup made first.

## Dependencies

| Dependency | Used for | Controlled by | Licence | Status |
|---|---|---|---|---|
| UDisks2 | drives: format with encryption, unlock, lock, change passphrase | freedesktop.org (community) | GPL-2.0-or-later (daemon), LGPL-2.0+ (library) | already recorded in PRINCIPLES.md and used by Disks and Files |
| cryptsetup | the recovery key's key slot, through our helper; systemd-cryptenroll for the TPM option (systemd, already accepted) | the cryptsetup project (community, Milan Brož and others) | GPL-2.0-or-later | already on every install; recorded in PRINCIPLES.md |
| rsync | making each backup | Samba team / Wayne Davison (community) | GPL-3.0-or-later | new; in Arch's core repository |
| systemd user timers, polkit | the hourly backup, the helper's administrator check | community | LGPL-2.1+ | already accepted |

**Why rsync, not a backup program.** restic and BorgBackup are better at some things: they keep only the changed parts
of a changed file (rsync keeps a whole new copy), they compress, and they encrypt each backup themselves, which matters
when the backup lives on someone else's computer. Both are community projects and free software, but both are permissively
licensed (BSD), and their backups can only be read with them.
rsync is GPL-3.0-or-later and in every distribution, and its backups are plain
folders that any computer can read, which suits a tool meant to outlast us. Encryption comes from LUKS2 on the drive,
which protects a lost drive as well as restic's would. The cost is room: a changed 4 GB virtual machine image is
copied whole each hour it changes (it can go in "Leave out"). For backups to another person's computer (Later), the
choice should be made again, and restic or duplicity (GPL, encrypted with GnuPG) are the candidates.

The FSF's advice: everything above is free software; rsync and cryptsetup are GPL, and the GNU licence list counts
all of these licences as free. Nothing here sends anything anywhere.

## How it's built

- `utilities/src/backupmodel.vala` (no GTK, unit-tested): the status of this computer's encryption from given
  mount and device-mapper data; the backup folder names and their dates; which backups to keep (a pure function of
  the dates, the newest and the free room); the rsync command line; the recovery key's format and check digits.
- `utilities/src/backup.vala`: the app's window; `crimson-backup run`: the timer's command, which does one backup and
  exits.
- Settings' Encryption page (`settings/`), using the same model and helper.
- `utilities/helpers/crimson-crypt-helper` (C, small, root through pkexec, its own polkit action): add or replace
  the recovery key; add the backup drive's key file (only after the person allowed it); enrol or remove the TPM. It reads secrets only from standard input and checks that the
  device it's given is a LUKS device.
- Disks: the "Encrypt it with a password" checkbox, and Unlock and Lock.
- Run the [model tests and remount exercise](PHASE-I.md#backup-and-rollback) on
  disposable media. The two-process check can restore from a read-only drive
  after disconnecting it or closing and reopening its LUKS2 volume.

## Order of work

1. Backup: the first backup, the timer, keeping old ones, the history; encryption of the drive as an option.
2. Getting files back, and "Restore from a backup" on the first start.
3. Settings' Encryption page: the status, the password and the recovery key; Disks' optional encrypted format,
   unlock and lock.
4. The TPM option, and the backup, reinstall and restore guide for those who want an encrypted computer.

## Later

- **Backups to a comrade's computer over the mesh** (Yggdrasil, as Messenger uses): a backup the other person can't
  read, so encrypted before it leaves (restic or duplicity, a new dependency to decide on then).
- **Guided in-place encryption** from the live ISO.
- **Messenger's secrets** in the keyring that opens at sign-in. The browser's passwords have been there since 23 Dec 2026
  ([Saved passwords](browser/PASSWORDS.md)).

## The owner's answers (11 Dec 2026)

1. **Should the installer encrypt by default?** No: the checkbox stays off, and encryption is the person's choice.
2. **rsync or restic?** rsync: plain folders, GPL.
3. **The backup drive's key on unencrypted computers?** Backups stay unencrypted unless the person explicitly allows
   encryption, and the drive's key is kept on the computer only with their explicit permission.
4. **Unlocking with the TPM chip?** Yes, as an option, off by default and saying what it trusts.
5. **One app or two places?** Two: encryption is a setting (Settings), backups are an app (Backup).
