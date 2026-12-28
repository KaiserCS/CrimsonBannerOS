# Phase I verification record

## Scope and status

Review date 28 December 2026 UTC. The starting revision was
[`01433f08`](https://github.com/KaiserCS/CrimsonBannerOS/commit/01433f08e663a5106770db1a5bafe7eaea28c1f2).
Its [29 CI jobs](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/52190308933)
passed, including the [installer on loop disks](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/52190308933/job/161388290899).
That job checked Btrfs, ext4, XFS, a LUKS2 header and encrypted swap.
The local exercises below include subsequent changes to the tests and build tools.
They do not certify a release.

## Offline build and delivery

A source archive lets the second build start without the first checkout or its
generated files. On a prepared Linux computer, preserve the archive, a trusted
copy of its digest and the toolchain packages. Keep the digest separately from
the transfer medium. Use an authenticated source revision. A checksum alone
does not establish its origin.

```bash
git archive --format=tar HEAD > ../source.tar
sha256sum ../source.tar
tools/test-offline-build.sh ../source.tar "$EXPECTED_SHA256"
unshare --user --map-current-user --net bash tools/test-signing-key.sh
unshare --user --map-current-user --net bash tools/test-install-updates.sh
```

Set `EXPECTED_SHA256` from the trusted record before running the build.
The [build script](tools/test-offline-build.sh) requires Git, Bash, GNU tar,
coreutils, util-linux, pkg-config and the [shell build dependencies](shell/meson.build).
It stops if the hash differs or the host cannot create a network namespace.
Use a prepared disposable Linux VM that permits these namespaces if needed.
Restore missing packages from the preserved set before retrying.

| Input or observation | Local result |
| --- | --- |
| Archive SHA-256 for the starting revision | `779e652099ba00e09023e0df9421f3360605381c47564b166a78f0edb074c33c` |
| Debian x86-64 toolchain | GCC 14.2.0, Vala 0.56.18, Meson 1.13.1, Ninja 1.13.2.git.kitware.jobserver-pipe-1 |
| Libraries | GLib 2.84.4, GTK 4.18.6, JSON-GLib 1.10.6, Wayland client 1.23.1, xkbcommon 1.7.0 |
| Two clean compilations, three jobs, optimisation level 1 | 43.130 s and 38.018 s. Both passed all nine suites. |
| Executables | Byte-identical shell, key helper and nine test programs. Shell SHA-256 `df1dedc4338d47e04f61a061d7a57145e2747d2d3630240d886b88f7dba9dadc`. |
| Rename one desktop test in the second disposable copy | 1.575 s to rebuild. Only the desktop test executable changed. Its suite passed. |

These times exclude Meson setup and test execution. Both builds used one
machine and its prepared libraries. Preserve the compiler and library versions
with the source when repeating the experiment. This run does not establish
that an independent machine can recreate a complete Arch installation image.

The [signing drill](tools/test-signing-key.sh) transferred a signed sample
archive through a local directory to a disposable client. The old certificate
rejected an unknown subkey. Refreshing the certificate allowed installation.
A modified archive was rejected without replacing the installed version.
Backup, recovery and isolated revocation of the test key passed.
[Offline repository configuration](tools/test-install-updates.sh) passed
with a stand-in for pacman-key. Neither exercise uses the project secret key.
On a verification failure retain the previous installation and check the
certificate and payload through the trusted channel before retrying.

## Desktop and test reliability

- [Vala lint](tools/lint-vala.py) checked the same 616 files including the
  installer with zero diagnostics before and after indexing. The two observed
  wall times were 150.5 s and 12.2 s on a shared machine. These are single
  observations. Run `python3 -B tools/test-check-helpers.py` for known collisions,
  valid names, readiness failures and screenshot failures.
- The [session test](shell/test/in-session.sh) passed under headless
  redstar-comp with Files and Calculator, and in light and dark modes with
  Writer and Calculator. It waits for the mapped taskbar, application PIDs,
  D-Bus services, browser handoff and notification frames. Timed key holds
  remain deliberate. The wake-word test passed.
- The [compositor tests](compositor/test/run-tests.sh) passed locally with
  wlroots 0.20.2, Xwayland and software rendering, including input, locking
  and nested display tests. The local shared-library build used a temporary
  pkg-config description for the installed headers. A separate on-screen
  keyboard test used a disposable compositor build pointed at the extracted
  Squeekboard executable. The repository's trusted executable path is unchanged.
- [Paired screenshots](crimson-gtk/test/render.py) share one compositor for
  compatible samples. Each launch gets a separate home, settings, data and
  cache. All 24 utility pairs and the GTK gallery pair produced valid images
  with different pixels between modes. Startup and interactive tests retain
  fresh sessions. Run `./check.sh --app checks --strict` for the local selection
  and helper regressions. Both passed here without skips.

## Backup and rollback

The [backup test](utilities/test/backup-unit.vala) can now check the same
fixture across two processes. Use a fresh, disposable mounted volume with a
filesystem supporting hard links. Do not use a personal backup. Set
`TEST_MOUNT` to its absolute mount point. The write step refuses to reuse the
`crimson-backup-test` directory.

```bash
meson compile -C utilities/build backup-unit
meson test -C utilities/build --suite backup --print-errorlogs
utilities/build/backup-unit --write-media "${TEST_MOUNT:?}"
```

Unmount the test volume. For an encrypted volume, close it, verify that a
wrong key fails and unlock it with the test key. Remount read-only at the
same path. Run the following with rsync available.

```bash
utilities/build/backup-unit --read-media "${TEST_MOUNT:?}"
bash tools/test-root-recovery.sh
python3 -B tools/test-ext4-recovery.py
python3 -B tools/test-update-space.py
```

In a network-disabled QEMU guest, both a plain Btrfs volume and a LUKS2
Btrfs volume on simulated USB storage passed the write, remount, selected
file and whole-home checks. The read step uses fresh temporary destinations.
It verifies the latest document, a read-only folder and exclusions. A separate
[rollback exercise](.github/scripts/iso-live-restore.sh) restored an earlier
Btrfs root, retained the failed root and preserved newer home and log data.
The guest used a synthetic root. The ext4 checks exercised recovery logic
with fixtures. Neither exercise booted a fully reinstalled desktop.

## Open acceptance work

- Repeat the [installation and upgrade checks](ROADMAP.md#p0--release-2710-monoceros)
  with a complete ISO, including encrypted installation, reboot, graphical
  login, interrupted update recovery and a whole-home restore after reinstall.
  Verify hourly backups against real removable storage.
- Record [physical hardware results](HARDWARE.md) for the AMD desktop and
  Intel laptop, including suspend, networking, accessibility and display recovery.
- Have a second authorised maintainer repeat the [independence exercises](PRINCIPLES.md#4-build-and-verify-without-the-platforms)
  from preserved packages and source without this workspace or a hosted assistant.
  Compare the results with the existing release checks, including a signed
  package upgrade and alternate delivery. The official publication and signing
  requirements remain in effect.
