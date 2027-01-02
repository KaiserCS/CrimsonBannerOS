# Hardware checks

**Gate B passed for the maintainer’s Ryzen 7 5700X / Radeon RX 7600 desktop.**
For 27.1.0 see the [Monoceros results](#monoceros-results). The owner confirmed both a fresh installation
and an upgrade on physical hardware. The full older Intel Mesa laptop checklist remains open.

## How to test
Use a test account and harmless sample data. Record each result as pass,
fail, blocked or untested. Record the date, OS build, machine model, GPU,
driver, display layout and scale. Leave out serial numbers, network names,
call links and personal files. Link a reproducible issue for each failure.

## Record a test session

Run `crimson-hardware-report` as your normal desktop user with the test
displays connected. It prints a Markdown worksheet with the UTC date,
kernel, graphics PCI IDs and kernel drivers, active display modes, positions,
scales and selected package versions. Missing data stays unknown or unavailable.
Check acceleration separately. An installed Mesa package or a detected driver
does not establish which renderer the session used.

After working through the checks below, run this once per machine and build.
Choose a fresh filename for each run.

```sh
crimson-hardware-report --record > "hardware-$(date +%Y%m%d-%H%M%S).md"
```

From a checkout, use `./packaging/crimson-hardware-report` in place of the
installed command. The package also installs this checklist at
`/usr/share/crimson-banner/HARDWARE.md`.

Enter `p`, `f #issue`, `b reason` or leave a check blank for untested.
Record the call receiver's observations, and separate keyboard-only and
Orca outcomes. The command reads local facts and your answers. It never
starts a call, changes settings, captures screenshots, collects logs or
uploads anything. Review all fields before publishing. Keep blocked and
untested rows visible in the published record.

## Monoceros release checks

Use a separate record for each installation path. Identify the candidate by
commit or package version and record the ISO checksum for a fresh install.
The December desktop results below predate this candidate.

- **Fresh install.** Use a spare physical disk with no personal data. Boot the
  installed system without the USB drive and sign in to the desktop.
- **Upgrade.** Start with a separate 26.12.7 system. Create a test document,
  record its checksum and change a visible setting. Apply the candidate update,
  restart, sign in and compare the file and setting. Mark preservation untested
  if the upgrade did not reach the desktop.
- **AMD desktop.** Repeat the desktop checklist. In Crimson Online use test
  accounts to check passkey sign-in after restarting the browser and separate
  sign-ins to one site in two rooms. Inspect a test profile in Settings → VPN.
  Switch to a second user, then verify that the first session requires unlocking
  and still has its work open. In Software install, launch and remove an optional
  test program and confirm that it is gone.
- **Accessibility.** Record keyboard and Orca separately for the installer,
  Crimson Online, Software and Settings. Test installer navigation from the live
  session and stop before writing to disk. These checks can follow the release.

Use public test details only. Omit account names, VPN endpoints and credentials.
The worksheet records observations and performs none of these operations itself.

### Monoceros results

The owner reported the VM and AMD results on **29 December 2026** and the physical installation,
upgrade and MacBook results on **1 January 2027**. The revisions, virtual
machine's configuration and individual outcomes weren't recorded.

| Check | Where | Result |
| --- | --- | --- |
| Fresh install | Virtual machine | Worked |
| Upgrade from 26.12.7 | Virtual machine | Worked |
| Desktop | AMD desktop, run from the repository | Worked. Separate worksheet outcomes unrecorded |
| Fresh install from the published 26.12.7 ISO | [MacBook Pro 2015](#macbook-pro-2015-macbookpro114) | Worked |
| Fresh install from the 27.1.0 ISO | Physical computer | Worked. Model unrecorded |
| Touchpad and suspend/resume | MacBook Pro 2015 | Worked |
| Upgrade from 26.12.7 to the published 27.1.0 | [MacBook Pro 2015](#macbook-pro-2015-macbookpro114) | Worked. Files, settings and saved browser passwords came through |

On 29 December the owner [decided](ROADMAP.md#p0--release-2710-monoceros) to release on the
virtual-machine evidence. It doesn't count as physical coverage.

## Published results

The maintainer reported the following three results on **14 December 2026**. The support
claim covers only the tested AMD desktop. The maintainer previously reported
daily Wayland use with Mesa on 29 November.

| System | Result | Coverage |
| --- | --- | --- |
| Ryzen 7 5700X, Radeon RX 7600, bare metal | Pass | All applicable desktop checks, six real-call checks, keyboard and English Orca |
| Oracle VirtualBox | Tested | Guest configuration and individual outcomes unrecorded. Excluded from physical coverage |
| Intel Mesa laptop | Untested | All checks open, including panel brightness and battery suspend |

### MacBook Pro 2015 (MacBookPro11,4)

The maintainer tested a fourth-generation Core i7 with 16 GB RAM and reported
good general usability. The keyboard backlight and FaceTime camera did not work then.
It was installed from a development ISO candidate for 27.1.0, as reported on 30 December 2026.
The candidate's revision, test date and individual checklist results are unrecorded.

On 1 January 2027 the maintainer reported that it was installed from the published 26.12.7
ISO and upgraded in place to the published 27.1.0, and that these worked afterwards:

- files, settings and saved browser passwords came through the upgrade;
- the keyboard backlight, with its keys and the slider in Settings;
- the FaceTime camera, set up from Camera.

The owner also confirmed that the touchpad and suspend/resume worked.
The camera's checks below (photo, video, a call, suspend and removal) weren't reported separately.
For repeat tests, record the build and individual outcomes using these steps.

- In Settings → Mouse, try tap to click, two-finger natural scrolling and typing
  protection. Check the mouse wheel separately. Restore Default and repeat after
  suspend and resume.
- In Settings → Power & battery, check the keyboard backlight slider, then
  its keys (F5 and F6). If the slider is missing, compare the names in
  `/sys/class/leds/` with the result of
  `busctl --system call org.freedesktop.UPower /org/freedesktop/UPower/KbdBacklight org.freedesktop.UPower.KbdBacklight GetMaxBrightness`.
- Record the camera controller ID and driver from `lspci -nnk` if present. If the ID is
  `14e4:1570`, open Camera, choose **Set up camera** ([what it does](INSTALLATION.md#the-camera-of-an-intel-mac))
  and restart if asked. Check a live preview, a photo, a video and a call in a browser.
- With the camera set up and no program using it, suspend and resume three times and check
  the preview after each. Then close the lid with the preview on. The driver should refuse to
  sleep. Record whether the Mac stays usable, and `journalctl -k -b | grep -i -e fthd -e facetimehd`.
- Run `sudo crimson-facetime-camera disable`, restart, and check that Camera offers the setup again.

The camera's driver is still marked experimental.

### AMD desktop observations

| Check | Maintainer result |
| --- | --- |
| Desktop | Passed applicable boot, graphics, Wi-Fi reconnect, three suspend and resume cycles, display and locking checks. Laptop brightness and battery operation remain untested. |
| Call cancellation and window selection | Cancellation gave the receiver no stream. Covered and same-title windows stayed isolated. Closing the source did not expose another window or display. |
| Monitor sharing | The receiver saw only the selected monitor as the window moved between displays. |
| Lock during sharing | Both window and monitor streams stopped updating through lock and unlock. The receiver saw no private lock content. A fresh share worked in both cases. |
| Login and lock | Keyboard and English Orca passed, including failed authentication, retry and password privacy. |
| Shell and utilities | Keyboard and English Orca passed in Start, taskbar, tray, sidebar, Settings and Software. |
| Office | Keyboard and English Orca passed the Writer, Sheets and Slides tasks below, including saving and reopening. |

The test date, exact OS build, driver version, display models and scale values,
call app and version, and shared app protocol were not recorded. The date above
is the report date. No specific release or other machine is certified by this
record. The checkboxes below are reusable instructions for the next run.

## Desktop and hardware

- [ ] Boot to the greeter, sign in and open Settings. Check the expected GPU
      and driver. Record any software rendering, corruption or black screen.
- [ ] Join a Wi-Fi network, load a page, disconnect and reconnect. Repeat
      after suspend without re-entering stored credentials.
- [ ] Change brightness with the keyboard and Settings. Confirm that the
      physical display changes and the on-screen level agrees.
- [ ] Suspend and resume three times, including once on battery. Require
      a locked session, a working keyboard and pointer, and intact documents.
- [ ] Connect a second display, rearrange the screens, move a window across
      them, disconnect and reconnect. Verify focus and that no window is stranded.
- [ ] On a HiDPI screen check scaling, pointer alignment and readable text
      in a native app and an Xwayland app. Repeat across mixed display scales.
- [ ] Lock with both displays active. Confirm neither reveals desktop content
      or accepts desktop input before authentication.

## Real call with a second participant

Use a build containing the window picker. Record the call app and version,
the receiver's observations and whether the shared app uses Wayland or Xwayland.
Use a second device to see what the receiver gets.

1. Request sharing and cancel. The receiver must get no stream.
2. Select one window and change its contents. Cover it with a different
   window containing a visible test phrase. Only the chosen window should
   update remotely. Repeat with a second window with the same title.
3. Close the shared window. The stream must stop updating and must never
   switch to another window or the entire monitor.
4. Share one monitor. Move a test window between displays and verify the
   receiver sees only the chosen display.
5. Lock while sharing. A receiver may retain the last delivered frame.
   No lock-screen pixels, password entry or subsequent desktop activity
   may appear. After unlock change the test document and verify the old
   stream stays stopped. Start a fresh share and confirm it works.
6. Repeat the lock and fresh-share check for a single window.

## Keyboard and Orca

**14 Dec 2026** — Automated GTK preview tests on Xvfb verified the named
password role, masked text, Tab and Shift+Tab, Escape, failed submission
and keyboard retry through AT-SPI. On headless Wayland, Orca listed
the greeter. In an isolated Xvfb session under a test greeter account, F2
started and stopped Orca. See [published results](#published-results) for
the separate physical sign-in and lock checks.

The [headless Wayland test](shell/test/accessibility.py) also checks AT-SPI
focus in Start, on taskbar buttons, in the empty tray fallback, in Quick
Settings and on a notification. It verifies a Dark mode change and dismissal
of a test notification. The physical run covered a populated tray.

The [office keyboard test](shell/test/office-accessibility.py) creates,
edits and saves a Writer document, a Sheets workbook and a Slides deck in
a disposable home directory. It restarts each app with the saved file and
checks the focused paragraph, cell or object through AT-SPI. This checks
accessible descriptions. The physical run covered English Orca reading and
navigation. Other languages remain untested.

With the mouse set aside, repeat the following first using the keyboard
alone, then with Orca enabled. Record both results for each application.
Require visible focus, announced control names, roles and state, a way out
of each dialog, and no spoken passwords.

- [ ] Start Orca with F2 at login. Confirm the account and prompt are spoken.
      Try an incorrect password, check that the error is announced and retry
      without moving focus. Confirm the reader exits when the session starts.
- [ ] Start the desktop reader with Super+Alt+S, lock and unlock. Test Escape
      and a failed unlock. Verify the password stays private throughout.
- [ ] Open Start, search for an app, press Down and Shift+F10, then Escape.
      Launch the app, switch windows, use Super+T and the arrow keys to find
      it on the taskbar, and open its menu. Check Super+B with a populated tray.
- [ ] Press Super+N. Use F6 to switch sections, change and restore Dark mode,
      and dismiss a test notification. Verify focus after each action and
      check that Do Not Disturb suppresses alerts. Cancel a sharing request.
- [ ] In Settings, use Ctrl+F to find Orca, then Down and Enter. Use Tab
      to reach high contrast. Toggle it twice with Space. Check the spoken
      states and press F6 to return to Accessibility.
- [ ] In Software, use Ctrl+F, Down and Enter to inspect a program and a
      package. Check the spoken source and description. Press Escape and
      confirm the same result has focus. Open a build review and cancel
      before installation. Confirm no transaction starts.

- [ ] In the live installer, navigate to the disk and layout choices.
      Verify that the selected disk, capacity and warnings are announced.
      Go back and exit without starting installation.
- [ ] In Crimson Online follow the [browser checklist](ACCESSIBILITY.md#crimson-online-with-a-screen-reader).
      Confirm that focus moves between the address bar and the page and
      returns to the page after dismissing a dialog.

In each office app, save with Ctrl+S, close and reopen with Ctrl+O.
Check that the saved content is spoken and can be edited again.

- [ ] In Writer, press Ctrl+N and type two paragraphs. Check character,
      word and paragraph navigation, selection and F6 focus return.
- [ ] In Sheets, edit A1 with F2. Use Enter and the arrows to move.
      Check addresses, range selection and formula results. Use F6 to
      read the formula and return to the grid.
- [ ] In Slides, press F6 and cycle objects with Left and Right. Check
      the title prompt, edit it with Enter and return with Escape.

## Tablet mode

Automated tests simulate the touchscreen and the folding switch. On a folding or detachable computer:

- [ ] Fold the keyboard back or take it off. Check that the taskbar grows, open windows fill the screen and
      Settings → Tablet mode says why it's on. Unfold it and check that windows return to their size and place.
- [ ] Swipe in from each edge, over a window, over a game and with the taskbar on each side. Check that scrolling
      and drawing near an edge still reach the program.
- [ ] Hold a finger on a desktop icon, a taskbar button and an app in Start. Check that each menu opens once.
- [ ] With Squeekboard, tap a text field and check that the keyboard comes up without covering it.
- [ ] Turn tablet mode off in the sidebar while folded, then unfold and fold again. Check that it comes back.
- [ ] Lock while folded. Check that swipes open nothing until you unlock.

## Result template

| Date and OS build | Machine, GPU and driver | Screens and scale | Check and app version | Result | Observation or issue |
| --- | --- | --- | --- | --- | --- |
| | | | | | |
