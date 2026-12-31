# USB Writer

Create a bootable Crimson Banner OS installer on a removable USB flash drive.
This is a standalone Linux utility for use before installation. It does not
change the live ISO, package repositories or installed operating system.

## Use it

Run `crimson-usb-writer` as your normal desktop user. For the standalone
executable, run `./crimson-usb-writer` from its directory. The Arch package
adds **USB Writer** to the applications menu. The x86_64 AppImage uses the
host GTK and other runtime libraries listed below. If FUSE mounting is
unavailable, run `./Crimson-USB-Writer-0.1.1-x86_64.AppImage --appimage-extract-and-run`.

1. Choose **Download latest** to fetch the latest stable x86_64 Linux ISO and
   checksum from the project's GitHub release. Only this button uses the
   network. Split release assets are joined in numerical order and checked
   against the complete image digest.
2. Alternatively use **Choose ISO** for an existing image, including a development
   build. The app loads the ISO even when the checksum is elsewhere.
   If a matching file such as `installer.iso.sha256` is beside `installer.iso`,
   the app checks it and rejects mismatches. Without that file, it recognizes
   the stable 26.12.7 release and Monoceros builds 0966ab53 and 103db9f1 by
   SHA-256. These three images have the same filename but different contents.
   For any other image, paste the publisher's SHA-256 and press **Verify**.
   Never use the calculated value itself as the expected checksum.
   For a local split image, merge the parts first.
   Use a trusted source. An unsigned checksum detects damage but cannot prove
   who published the image. The app checks the hybrid boot and ISO markers,
   not whether a particular computer can boot the image.
3. Leave enough free space in your user cache for one copy of the ISO. The
   verified copy lives in an unlinked temporary file until you replace the
   image or close the app. Images larger than 16 GiB are rejected.
4. Back up the target and disconnect unrelated removable drives. Unmount
   all partitions on the intended stick in Disks, leaving the stick connected.
   Press **Refresh**, then select the drive by model, capacity and device path.
   Fixed USB disks, mounted or busy media and internal drives are excluded.
5. Choose **Review drive** and recheck the image and drive. **Erase and write**
   destroys the target's existing partition layout and data. This is not a
   secure erase of unused space. Cancel is the default. UDisks may request
   authentication through the session's polkit agent.
6. Leave the drive connected through the write, flush and SHA-256 readback.
   After success, safely eject it and use your computer's boot menu.
   Cancellation or failure after writing starts can leave the drive unusable.
   Recreate the installer from the beginning before attempting to boot it.

## Build and test

Use a recent Linux system with GTK 4.14+, GLib/GIO, JSON-GLib, libsoup 3,
SVG support, UDisks2, polkit and a kernel with disk sequence numbers. The
app uses UDisks2 Block.OpenDevice and Linux BLKGETDISKSEQ. It accepts
removable USB disks named /dev/sd… and refuses an unidentifiable drive.

From the directory containing both usb-writer and crimson-gtk, with Vala,
Meson, Ninja, pkg-config and a C compiler installed, run

```sh
meson setup usb-writer/build usb-writer --buildtype=release
meson compile -C usb-writer/build
meson test -C usb-writer/build --print-errorlogs
usb-writer/build/crimson-usb-writer
```

For Arch or CachyOS, build the package using
`export CRIMSON_TREE="$PWD"` followed by `cd usb-writer && makepkg -s`.
Install the resulting package with pacman only if you want system integration.

The tests use disposable regular files. For a full image test, pass an ISO
path to `usb-writer/build/writer-test` or use `--latest` to exercise the live
download. These tests require free space for the staged image and the test
copy. The optional `--scan` check counts eligible devices without opening
them for writing. Run the GUI with `--sample` for a noninteractive preview.

Physical-device authorization, write and boot testing remain outstanding.
Use only a disposable test stick for hardware validation. Test cancellation,
removal and replacement before authorization, and full readback and boot.
