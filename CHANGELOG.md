# Changes in Crimson Banner OS

Versions are YY.MM.N (README, "Versions"). `tools/release.sh` adds each release's section here.

## 27.1.1 (not released yet)

- **Council and Resources** refuse a file whose member or item list is missing or damaged, and leave it as it is.
  Before, it opened without them and the next save made the loss permanent.

## 27.1.0 (2027-01-01)

**Codename Monoceros**, the first release of a new era after Project Andromeda. It is named for the
constellation where the Cone Nebula lies, the picture on the new default wallpaper. The browser, the
installer and Software are rebuilt or redesigned, the whole desktop is glass, and a set of apps for
study circles joins the catalogue.

### Before you update

- **Login screen.** If you already use ours, run `sudo crimson-greeter-setup enable` once more after updating.
  Signing in then opens the keyring that holds the browser's saved passwords and passkeys.
- **Tested in virtual machines.** Installing this release and upgrading to it from 26.12.7 were tested only in virtual
  machines, not on physical computers. The desktop itself was tried on an AMD desktop. Back up your files first.
- **Two optional packages.** Systems installed earlier may need `gnome-keyring` for saved passwords and passkeys, and
  `networkmanager-openvpn` for OpenVPN. Software has both.
- **Coming from Windows?** Systems installed earlier can add `gvfs-smb` for Windows shared folders, and `ttf-liberation`,
  `ttf-carlito` and `ttf-caladea` for fonts as wide as Word's.
- **Wallpapers.** The red-star wallpapers and the galaxy are gone. If you had chosen one, you get the new default.
- **Settings.** Desktop & Taskbar is now Taskbar, Windows & desktops and Notifications. Glass is under Appearance.

### Desktop

- **Glass.** Every app's window is a pane of glass in a tint and opacity you choose, as are Start, the taskbar, the sidebar,
  notifications, right-click menus and drop-downs. What's behind a pane is softly blurred, as much as you choose, so its words stay easy to read. Title
  bars can be glass or brushed metal. High contrast stays solid.
- **Title bar lights.** On glass title bars, Minimise lights amber under the pointer, Maximise and Restore emerald, and
  Close crimson. Brushed metal keeps your accent, with red for Close.
- **Glass and chrome buttons.** Buttons, drop-downs and switches in every app, Start, title bars, the lock and login screens and
  the installer are dark glass in a chrome rim, as in Crimson Online. Sliders, tick boxes, sidebars and the on-screen keyboard match. One that is on is lit from its foot in your accent, and the main one has a thin line of it.
- **Running programs** stand on plates of glass on the taskbar, in place of the dot under each icon. The one in front is
  brighter and lit in your accent, and a second edge shows that a program has several windows.
- **Taskbar buttons** fill as Files copies and Crimson Online downloads, and show when that's paused or has failed. The button
  under the pointer glows in its icon's own colour.
- **Windows shortcuts.** Super+I opens Settings, Super+X a menu on Start, Super+A Quick Settings, Super+R Start's search,
  Super+P the display settings and Ctrl+Shift+Esc Task Manager. Super+M minimises every window, and Super+Shift+S copies and
  saves an area of the screen. In Files, F5 now reloads the folder, and Shift+F5 copies to the other side.
- **Windows programs.** Opening an `.exe` or `.msi` file now explains that it was made for Windows, and offers to look in Software or
  find Bottles, a free program that runs many of them. If you have Bottles or Wine, the file opens there.
- **Windows shares and Word's fonts.** New installations open shared folders of Windows computers in Files, and come with free
  fonts as wide as Arial, Times New Roman, Courier New, Calibri and Cambria, so documents from Word break their lines alike.
- **Welcome for people from Windows.** Welcome has a page with the names of things here, and copies your documents, pictures
  and other folders from a Windows drive. The drive is only read. Bookmarks and history come from the browsers there too.
- **Emoji.** Super+. opens a panel of every emoji, with search, skin tones and the ones you used lately. The one you pick is
  typed into the window you were in. Over a hundred are our own drawings: brass faces, enamel hearts, a raised fist, a red
  flag, the hammer and sickle. They show wherever this desktop shows emoji, and other people see their own.
- **Theme packs.** Save your accent, glass and title bars in one `.cbtheme` file, share it, or start from one of four.
- **Wallpapers.** The Cone Nebula leads a new collection and is on the login screen too. Wallpapers shows each picture's
  credit. Seven of them follow your accent. Choose Cover, Tile, Center or Stretch at the top of Wallpapers.
  The choice applies to slideshows too, and My wallpapers previews it. Cover and Stretch size accent pictures
  for the connected displays to save memory. Tile and Center retain the original resolution.
- **Desktop icons.** Select by dragging a box, move files by drag and drop, see pictures as thumbnails, and keep the Trash and
  your home folder on the desktop.
- **Opening and saving.** Programs that open, save or upload files through the desktop now get our own chooser. It has your
  pinned folders and drives, a view of pictures, search, and remembers each program's last folder. It stays over the window that asked.
- **Printing.** Writer, Whiteboard, Lessons, Quizzes and Crimson Online have a print prompt of our own, and so do programs that
  print through the desktop. It shows the pages in our own apps and the browser, says how many sheets they take, remembers each
  printer's paper, sides and colour, and saves as PDF.
- **Start.** Tiles have live previews and groups that fold, and search finds single settings. Education and Economics are
  new categories.
- **Tablet mode, pens and touch.** Folding the keyboard back makes controls larger and windows fill the screen, and swipes
  from the edges open Task View, the sidebar and Start. Pen pressure and touch reach the programs that use them.
- **Touchpad.** Settings → Mouse can change tap to click, natural scrolling and whether the touchpad rests while you type.
- **Keyboard backlight.** Settings → Power & battery has a slider on laptops, and the keyboard light keys now work.
- **On-screen keyboard.** It is now a pane of your glass with glazed keys and Enter in your accent. High contrast has it in black and white.
- **Switching people.** A second person can sign in while the first stays signed in and locked. Choose a profile picture in
  Settings → Account.
- **Settings.** Redrawn with one kind of row. Controls that did nothing now work.
- **VPN.** Add WireGuard and OpenVPN connections in Settings → VPN. There is no kill switch: if the VPN drops, traffic uses
  the ordinary connection.
- **Sound.** Choose where sound plays from the sidebar. A playing video's title has its room there beside
  the picture, on two lines when it's long.
- **Less work while idle.** The taskbar waits to be told that the volume changed, where it used to ask every 8 seconds.

- **Repairs in one command.** `crimson-hello`, forked from CachyOS Hello, removes a package lock left behind, makes pacman's
  keyring anew, finds the fastest mirrors, clears unneeded packages and sets a DNS server, encrypted if you like.
- **Fish** is the command line of new installations, with a look of our own: a red star at the prompt, the git
  branch, how long a command took, and a greeting with the computer at a glance. It follows Terminal's colour scheme. The settings
  are forked from CachyOS's: short names for common commands, and a notice when a long command ends behind another window.
  Accounts you already have keep Bash. [How to switch](packaging/fish/README.md#using-fish).

### Crimson Online

- **A new window.** Tabs sit down the side or across the top, and come back after a crash. The home page has covers of your
  bookmarks and recent pages, with pinned sites below. Right-click a tab for its own menu, and let the folded tabs open when the pointer rests on them:
  the page draws back and the names appear beside the pictures. Every button, in the window, its panels
  and dialogs and on its own pages, is glass in a chrome rim and lights up in your accent under the pointer. The main
  one has a line of the accent, and bookmarks and tabs behind the open one have a quieter rim.
- **Reopening tabs.** Crimson Online restores tabs in their saved order, including in rooms. The first opens immediately.
  Other saved web pages wait until you select them, reload them, bookmark them or pin them. Bookmarking or
  pinning a waiting tab loads that page in the background to get its title and cover. If you keep copies of
  bookmarks in the Library, the browser saves a copy too.
- **Search for selected words.** Select text on a page, right-click it, and search for it in a new tab with your search engine.
- **Staying signed in.** Sites no longer sign you out when the browser closes.
- **Passwords, addresses and passkeys.** Save them on this computer and choose when each is filled in. Bring bookmarks and
  passwords in from another browser. Sites can also use a security key on USB.
- **Library.** Keep whole pages on the computer, find them by any word, and read them when the site is gone. Their
  videos are kept too, those of YouTube and the like by way of `yt-dlp`, which
  now comes with the browser.
- **Rooms.** Windows with sign-ins of their own, to keep two accounts on one site apart.
- **Shelves.** Collect pages with a note on each, and give them to others as a signed file.
- **Signed sites.** Turn a folder of web pages into one file signed with your Messenger key. Others can read it offline, see who
  signed it, and pass it on.
  A site can be up to 2 GB, so it can carry video and sound.
- **Intranet Hub.** The front page of the intranet, sponsored by the Workers' Party of America, is on every new tab. It lists signed
  sites by section, looks once a day for a newer listing signed by the committee, and works without a network.
- **Turn back the dial.** Reopen the tabs you had earlier, for up to a week.
- **Cordon.** A blocker made from uBlock Origin. It blocks ads and trackers from the start, in private windows and Theater Mode too, and
  its panel names every site a page reaches. The sites where you had blocking off stay that way. The simpler blocker from before
  works if you take Cordon off.
- **Extensions.** The store offers 119 made for Firefox that were tried here. Developer mode opens others. Extensions can save files,
  search, have a panel in a window, and send requests elsewhere by rules. Extensions can have keyboard
  shortcuts, which you can change in the Extensions window, and work in frames and on sites with strict rules. Once a day they
  are updated directly from Mozilla, which you can turn off there. A version that asks for more waits until you agree.
- **Pass a page on** to News, People's Archive or Theater Mode, or have a model on this computer explain or translate it.
- **Downloads** can be paused, and go on after the network or the browser stops.

### Installing and finding programs

- **Installer.** It draws the disk as it is now and as it will be before you confirm, and a map sets your time zone.
  Install alongside requires 20 GiB of free room. Every disk requires an explicit layout choice.
  Changing drives clears the layout and encryption passphrase. The page explains [how to keep Windows](INSTALLATION.md#keep-windows).
  Install alongside now accepts the 100 MB EFI partition that Windows makes.
- **Software.** Browse by category, open programs from their page, and confirm before removing one.
  Software reads the Arch and Flathub catalogues one entry at a time to reduce memory use.

### Apps

- **Files** has a large preview on Space, Redo, new Writer, Sheets and Slides files, and pictures for videos. Type a name to go
  to it, narrow a search by date and size, and select several files in Columns. Each folder keeps the view you choose there.
  Every button is in the glass and chrome of Crimson Online's keys.
- **Video** plays DVDs with their menus, chapters and subtitles, including copy-protected ones.
- **Camera** can set up the FaceTime HD camera of Intel Macs from about 2013 to 2017. It offers this only on a Mac that has one.
  The driver is experimental and Apple's firmware for it, which isn't free software, is downloaded from Apple when you agree.
- **Task Manager** has a Specifications page, and shows graphics memory where the driver reports it.
- **Games.** Chess, Minefield and Brick Breaker are new. Chess lists the moves and taken pieces beside the
  board. Blocks is redesigned, with music.
- **Paint** has refined tools and a new palette, and protects saved images.
- **Slides** opens and saves PowerPoint files (`.pptx`). One made elsewhere opens as a copy, and Slides says first what it can't keep.
- **Writer** can draft a revision of selected text with a model on this computer, and shows each change before you accept it.
- **Writer** has a **Page layout** menu with the paper size, portrait or landscape, and page numbers. New documents are
  US Letter; A4 is there too, and documents you already have keep their paper. The layout is saved in Writer, OpenDocument
  and Word files, and Print and Export as PDF follow it.
- **One family of file names.** Files of our own kinds now end in `.cb` and what they are, as Writer's `.cbdoc` does: `.cbslides`,
  `.cbboard`, `.cbquiz`, `.cbcourse`, `.cbtheme`, `.cbshelf` and `.cbsite`. Files you already have still open, and keep their
  names when you save them. An earlier version can't open the new names, so update both computers before passing one on.

### Optional apps

These come from Software and update separately from the system.

- **Theater Mode** (new). Films, music, pictures, DVDs and websites on a television, with a remote, a gamepad or a keyboard.
- **Quizzes, Lessons and Whiteboard** (new). Write and print questions, plan and share a course, and draw together on pages
  without edges.
- **Site Builder** (new). Make a signed site by typing on its pages and adding ready-made parts, without knowing HTML. Crimson Online
  signs it. Sound and video are made smaller for the site, without where they were recorded, and can have captions.
- **Sound and video in signed sites** now play in Crimson Online. The player used to refuse them.
- **Daily Quotes** (new). A quotation a day from the Marxist-Leninist tradition, with its source, when you sign in
  and on its live tile in Start.
- **Voice Assistant** (new, part of Models). Ask by voice or typing, with answers worked out on this computer. Listening for
  a wake word is off until you turn it on.
- **Atlas** plans routes by car, by bicycle or on foot, measures distances and shows street names. Your routes stay on the computer.
- **News and Weather** are redesigned. Weather shows official alerts in the United States.
- **Encyclopedia** reads and searches local ZIM files offline. Download a copy from Kiwix
  or choose **Copy ProleWiki** to make one on your computer.
- **Planner, Council and Resources** show what would change before importing a record.
  Reopen a recent document from outside the usual folder or choose **Clear history**
  to forget the paths while keeping the files.
- **Resources** distinguishes stock on hand from stock available after reservations.
  Track dispatches and receipts between stores.
- **Planner** compares labour and reserve choices without changing the plan. Council
  can attach a signed comparison to a proposal for members to review.
- **Planner and Council** can explain plans and motions and draft notes and agenda items with a local model. A person
  reviews every draft.
- **People's Archive** finds texts in ProleWiki's library and makes them into books on your computer. Its row of sources is no longer
  cut off after the first.
- **People's Archive** summarises a selected passage with a local model, and no longer freezes on Project Gutenberg's catalogue.

### Fixed

- **All apps.** The Ours, Linux and Both buttons have more space between them so their borders stay distinct.
- **Screen during videos.** The screen no longer turns off or locks while Video is playing. Other players that ask the
  desktop to keep the screen on are heard too, and one that crashes doesn't leave it on.
- **Writer** keeps a recovery copy if it cannot reopen it or save a fresh checkpoint.
  Closing the recovery prompt leaves the copy for the next launch. Writer also warns
  when a newer document version needs a newer reader.
- **Writer, Slides and Sheets** reject embedded zero bytes in native Writer and Slides
  files and in delimited spreadsheets. This prevents opening only part of the file.
- **Planner, Council and Resources** save working records with owner-only permissions on Linux
  filesystems. A failed save leaves a warning and a **Retry save** button in the sidebar.
  If another window changed the file, save a separate copy or review the changes before
  replacing it. A confirmed replacement keeps the previous file alongside it as a backup.
  After an interruption, open the app without a filename to recover any available
  checkpoint into a separate file.
- **Btrfs recovery.** The [recovery instructions](RECOVERY.md) use the current kernel option for inspecting
  a snapshot read-only before replacing the system.
  On new installations with the standard layout, upgrades require a GRUB
  entry that references the new snapshot's kernel, initramfs and root together.
- **Backup** warns about partial copies and failed file checks and keeps older backups on those runs.
  Restore compares file contents even when sizes and timestamps match.
- **Planner** checks circular input requirements, avoids cutting output twice for shared limits,
  remembers capacity periods across imports and counts council replies to the same proposal revision.
- Closing the taskbar's Voice Assistant while a model was answering could end the session and return to the login screen.
- Opening the taskbar while a program was running could crash the desktop.
- Files showed an empty Trash for what was deleted on a USB drive, and Undo said it was back when it wasn't. The Trash now
  holds the drives' files too.
- Files could crash after asking what to do about a name that's taken. Cancelling there no longer empties the Shelf.
- In Files, Ctrl+V works in an empty folder, Pin works on a new account, stars and tags come back with Undo, Columns shows new
  files and follows the order and kinds chosen, and the list stays put while its folder changes.
- In Files, a selection box marks files as it passes over them, and files can be dragged by their names.
  Dragging a file no longer starts a box as well.
- In Files, folders in the grid are the glass folders of the desktop, in the accent chosen, no longer one folder drawn on
  another.
- In Files' sidebar, the bars that show how full a drive is take the accent chosen, in the style of the system's others.
- The displays' figures take the accent chosen, lit up, in every app: Calculator, Clock, Files, Disks, Task Manager, Music, Video
  and the rest. So do the password prompt's lock, selected text in Archive, the rival's bat in Ping Pong and the tile picked in
  Mahjongg.
- Open windows change to a new accent as soon as it's chosen, without starting the app again.
- Open windows follow the glass tint and opacity again when Settings changes them.
- Desktop icons could change their look when a Qt program opened.
- On the desktop, the first selection box after moving an icon is drawn again.
- The close button on a taskbar preview opened the window instead of closing it.
- Long notifications lost their last lines and buttons.
- Clear data in Settings now clears the browser's cookies and cache.
- In Music, **← Your music** and Esc did nothing in the full player, so there was no way back to your albums.
- Writer and Mahjongg could crash as they started.
- Writer draws centred and right-aligned text where it belongs, on the page and in print.
- With Orca, pages with a password box no longer crash.
- Messenger gave the members' directory to any computer on the network that asked. It now gives it only to the members listed.
- An address on the Crimson Banner network typed in Crimson Online opens, instead of being sent to the search engine.
- **Security, development builds only.** In builds of Crimson Online from 22 December to 1 January, a site with a specially made
  address might have run code of its own as one of your extensions, when that extension ran a script on it. 26.12.7 and
  earlier releases aren't affected.
- Updates run on any x86-64 processor again. The published 26.12.7 packages, and some optional apps, needed one with AVX2,
  which many Pentium and Celeron computers don't have.

## 26.12.7 (2026-12-18)

- **Desktop.** Move the taskbar to any screen edge, adjust its opacity and drag pinned
  apps into a different order. Task View fits window previews to the screen. In Settings,
  choose a row or a stack of windows for Alt+Tab. Start search lists built-in apps and
  Settings ahead of other programs.
- **Backup.** Choose an external drive for hourly backups while it’s connected.
  Use **Get files back** to browse earlier copies. If a file has changed, Backup restores
  the older copy alongside it. After reinstalling, choose **Restore from a backup** in
  Welcome to recover your home folder. Test a restore before relying on a new backup.
- **Unpack.** Search inside compressed files and extract a selection of files and folders
  or the whole archive into a new folder. The original archive stays untouched.
- **Music and Video.** Album covers now appear on the Albums shelf, and seeking in Music
  no longer ends the song early. Video shows thumbnails in the playlist and **Carry on
  watching**. During fullscreen playback, the controls fade when the pointer rests.
  Move the pointer or pause to bring them back.
- **Everyday tools.** Calculator adds history and Scientific, Engineering and Financial
  modes. Press Ctrl+H for history or Alt+1 through Alt+4 to switch modes. Paint adds a
  colour wheel alongside the palette.
- **Appearance.** The login screen, installer, desktop and built-in apps share a new
  look with raised controls and redesigned icons. High contrast removes the gloss and
  shadows. System file pickers for uploads, Open and Save follow the Crimson Banner
  theme. Apps that draw their own pickers can look different.

## 26.12.6 (2026-12-15)

- **Installation.** The native installer defaults to Btrfs and offers ext4 and XFS. Whole-disk
  installs can use LUKS2 encryption. On UEFI systems you can install alongside another system in
  unallocated GPT space or assign existing partitions to root, EFI, home and data mounts.
  **Erase the disk is the default choice. Manual partitioning always formats the selected root.**
  Back up first and review the [partitioning guide](https://github.com/KaiserCS/CrimsonBannerOS/blob/v26.12.6/installer/README.md).
  Calamares remains available under Advanced partitioning.
- **Updates and recovery.** Software checks available space before upgrades. Eligible Btrfs
  installations take pre-upgrade snapshots. On ext4 you can opt into Timeshift restore points.
  See the [recovery guide](https://github.com/KaiserCS/CrimsonBannerOS/blob/v26.12.6/RECOVERY.md)
  for restoring a system. Keep separate backups of personal files.
- **Files and Software.** Files checks copied data before removing the originals during
  cross-drive moves. Replace applies only to the conflicts you reviewed. Software shows
  suggested next steps alongside the package manager's error.
- **Office.** Writer warns before saving copies of documents with unsupported review features.
  Sheets protects workbooks with multiple worksheets, including hidden sheets. Slides opens
  OpenDocument presentations as editable copies and exports new ODP files. Complex formatting,
  charts, tables and animations can be lost. Keep the original presentation.
- **Desktop.** Share an individual window or a display. Locking ends screen sharing.
  Keyboard navigation and screen reader support now extend through sign-in, the desktop,
  Settings, Software and the office apps.
  Calendar and the clock sidebar show U.S. federal holidays by default. Turn them off in Calendar.

## 26.12.5 (2026-12-12)

The first of this month's releases with published ISOs: 26.12.3 and 26.12.4 were tagged, but their ISOs failed
their tests and weren't published. Everything in those two sections, below, is in this one.

- **Installed systems get updates again.** The update repository was left off, and the project's key out of
  pacman's, because the installer looked for them where the old desktop kept them. Systems installed from this
  release have updates on, trusting the new signing key (26.12.3, below, has the one step for older systems).
- **btrfs and XFS install as chosen.** Choosing either in the installer quietly gave ext4. And a btrfs install,
  once it was btrfs, didn't mount /home, so the new account couldn't sign in. Both came from a change in KPMcore,
  the library the installer partitions with: our build of the installer is patched for it, and the ISO's tests now
  install onto btrfs and check the result.

## 26.12.4 (2026-12-12)

- **The installer starts again on the live ISO.** 26.12.3's ISOs weren't published: on the new desktop, the installer
  (which runs as the administrator) wasn't let onto the screen and closed at once. Everything else is as in 26.12.3,
  below, including the new signing key and the one step for systems installed before it.

## 26.12.3 (2026-12-12)

Tagged, but its ISOs weren't published: 26.12.4 is the same, with the installer fixed.

- **A new desktop, in Vala and GTK 4.** It is the session now ("Crimson Banner OS" at the login screen, and the
  live ISO's). Everything you had carries over: pins, desktop icons, the wallpaper and slideshow, settings.
  - **Start:** Home with your pins and Recent; pinned apps as tiles in groups, with live tiles; All apps; search
    that finds programs, Settings' pages and the web. It can be resized, or fill the screen.
  - **The taskbar:** one on each screen, with jump lists, previews that show what each window shows (kept up to
    date while open), a Task View button, and Super showing each program's number.
  - **Alt+Tab, Task View and Snap Assist** show pictures of the windows themselves. Task View's desktops can be
    renamed, closed, added, and have windows dragged to them.
  - **One panel at the right:** the clock's calendar with the day's events, what's playing, the notifications
    grouped by program, and Quick Settings, opened from the clock or Super+N.
  - **Also:** a lock screen, the clipboard history (Super+V), other programs' tray icons (Steam, Discord), an
    on-screen keyboard (Squeekboard), night light, and the new desktop running in a window on top of another one.
- **Wayland only.** The X11 session and redstar-wm are gone. Programs written for X11 (Steam, Discord, many
  games) keep running through Xwayland. A computer with no graphics device the desktop can draw on (some virtual
  machines and old graphics) gets the text login, with a line saying why.
- **.NET and Avalonia have left the system.** The last C# went with the old desktop: every layer of Crimson Banner
  OS is now our own or community-run free software, apart from where its code is hosted and tested (GitHub)
  (PRINCIPLES.md: 15 of 16 layers, 93% weighted). The AppImage is no longer made.
- **Settings, in Vala:** all twenty-one pages, each with a line saying what it's for. Wi-Fi, Bluetooth, printers,
  screens (undone after 15 seconds unless kept), users and passwords, and "Tell the committee" in About.
- **Slides, Sheets and Paint are native programs.** Sheets has charts that stay live in the sheet and are kept in
  XLSX files. It opens OpenDocument spreadsheets (`.ods`) from LibreOffice, and saves them as XLSX. Paint has shapes, text, selections and turning and resizing pictures.
- **Clocks:** a 12-hour clock by default, and dates written out ("Thursday, the 10th of December").
- **A new signing key.** Updates, Software's catalogue of our apps and the Messenger directory are signed with
  `8BCE A98F E6BB 2144 80D1 3B7B 566D CBDB 8C51 87D4` from this release on. The first key
  (`19E7 1BAC DC32 A511 D657 F1FA 9EC9 146D 98BE ECA0`) was lost when the computer it was on was wiped; it is
  retired, and nothing signed with it from now on is ours. ISOs from this release trust the new key.
- **Updating an installed system:** a system installed before this release trusts only the old key, so it needs
  one step, once, before it can update:
  ```
  curl -LO https://raw.githubusercontent.com/KaiserCS/CrimsonBannerOS/main/software/crimson-banner.gpg
  sudo pacman-key --add crimson-banner.gpg
  sudo pacman-key --lsign-key 8BCEA98FE6BB214480D13B7B566DCBDB8C5187D4
  ```
  Then update as usual: the update brings the new key to Software and Messenger too. The redstar-wm package stays
  installed but is no longer used: remove it with `sudo pacman -Rns redstar-wm` (`./install-arch.sh` removes it
  for you). If you signed in to the X11 session, the login screen now offers the Wayland one.

## 26.12.2 (2026-12-05)

- **The shell's own programs move to Vala and GTK 4.** Each is now a program of its own, and the shell starts it.
  Your files, notes, documents, music and settings carry over.
  - **Utilities:** Calculator, Clock, Notes, Voice Memos, Image Viewer, Camera, Screenshot, Screen Recorder,
    Calendar, Task Manager, Disks and Terminal (now on VTE).
  - **Games:** Ping Pong, Blocks, Mahjongg and Gems.
  - **Files:** the same features as before, including archives, the Trash, undo, renaming many files at once and
    earlier versions. Narrow windows work, and long names and paths end in an ellipsis.
  - **Software:** redesigned around programs rather than sources. It covers Arch's repositories and the AUR
    through yay, Flathub and AppImages, and lists free software first. It has an Updates page.
  - **Studio, Welcome and Wallpapers.** Wallpapers can search online collections.
- **Messenger is Crimson Banner's own network,** not a Matrix client. It goes computer to computer, sealed end to
  end, with no servers, over Yggdrasil. It works across the public internet, with invite codes and a directory.
- **Video and Music are new, on GStreamer.** libVLC has left the system.
  - **Video:** a playlist, subtitles and full screen.
  - **Music:** opens on your shelf of albums. An open album shows its disc halfway out of the case, and the deck
    has the disc turning. There's also a mini deck.
  - **Podcasts in Music:** subscriptions; new, in-progress and downloaded episodes; downloads; and OPML import and
    export. You add a podcast by its feed's address or by searching gpodder.net (you can turn the search off).
  - **Also in Music:** audio CDs, Up next, and media keys.
- **Writer, rewritten for real pages.**
  - **The window:** one row of tools, and an outline of the headings beside the page. Drag a heading in the
    outline to move its section.
  - **Editing:** find and replace, a strip of tools for a table or a picture while you're in one, and spelling
    checked as you type, on the computer.
  - **Starting:** a start page of templates and recent documents.
  - **Files:** documents save as Writer's own .cbdoc by default. They open and save as OpenDocument (.odt) and
    Word (.docx) too, and as Markdown, web pages and text. Export as PDF or print, page for page as on screen.
  - **Safety:** unsaved documents are offered back if Writer stops.
- **Windows and dialogs:**
  - Dialogs stay above their windows and can't be maximised. Crimson Banner's own questions replace GTK's alerts.
  - The Ctrl+Alt+Delete menu is a popup with only a Close button.
  - Drop-downs keep to one surface, with no GTK or Qt blue in the session.
- Fixes:
  - USB drives now open in Files as soon as they're plugged in.
  - Selecting many files no longer crashes Files.
  - The password prompt now answers for the signed-in user.

## 26.12.1 (2026-12-02)

- **Every app of ours is now Vala and GTK 4.** People's Archive 2.0 and Atlas 2.0 join Council and Planner, so
  none of them needs .NET any more. Your shelf, maps, places and settings open as they are.
  - **People's Archive:** "Add a book…" opens a file chooser. The reading room sets the text as a centred column
    about 70 characters wide, so quotes and lists indent from it. It still has paper, sepia and night, A− and
    A+, contents and bookmarks.
  - **Atlas:** maps are drawn with cairo on several threads, and place names with Pango. Search results show over
    the map. Everything else works as before: dragging, zooming, Day and Night, and resumable map downloads.
- **New system sounds:** Modern Minimal UI by cadecomposer (CC BY-SA 4.0) is the default. Settings → Sound now has
  a sound theme menu, a Play button for each sound, and the switch. The old chimes stay as "Crimson Banner chimes",
  and any other installed sound theme can be chosen. GTK and GNOME programs follow the choice.
- **Window title bars, redrawn to the design guideline:**
  - graphite, with the accent's line along the top of the window you're using;
  - the red star back before the title, always in the brand red and dimmed on other windows;
  - semibold titles;
  - wider buttons whose highlight fills the whole button on hover, with close in red.

  GTK programs' own window buttons match.
- Fixes:
  - Switching the monitor off ended the session and closed every program. DisplayPort and HDMI monitors disconnect
    when they're off; the session now carries on, and the screen comes back when the monitor does.

## 26.12.0 (2026-12-01)

- **Planner 2.0**, rewritten in Vala and GTK 4, in Software. .NET is no longer needed. Plans made with Planner 1
  open as they are, and their ledgers still check out. Its simple and advanced views are as before.
- **GTK programs take the Crimson frame.** Firefox, the printer settings, Council, Planner and other GTK 3 and 4
  programs now get the compositor's title bar and window buttons, like the shell's own windows. Dragging them by
  the title bar works every time. Programs with their own controls in the title bar keep theirs, with small round
  buttons and a slimmer header.
- **Crimson Online has a toolbar of its own**, in place of GNOME Web's header bar:
  - round, frameless buttons;
  - a pill-shaped address field with a crimson ring;
  - rounded tabs, with a crimson line under the open one;
  - full screen shows only the page.
- **Games can capture the mouse.** The compositor now supports pointer locking and raw mouse movement, which
  Xwayland needs for X11 games such as Minecraft. Switching windows always lets the mouse go.
- Fixes:
  - A text selection carried on after the button was released (Firefox, the terminal), and clicks were sometimes
    ignored until a right-click. The window a button goes down in now keeps the pointer until it's released.
  - Council and Planner jumped back to Overview after every action.
  - Planner's Ratify, Amend and Change seemed to do nothing when a decision was refused. The reason now shows under
    the button, votes count as they're typed, and the deciding council is remembered.
  - Publishing an app again at the same version broke installing it. A rebuild is now the next release (1.0.0-2),
    and its signature is always uploaded.
- The roadmap: AMD graphics are confirmed, NVIDIA isn't a focus, and Council is in use. The old name goes as each
  part is rewritten.

## 26.11.8 (2026-11-29)

- **Council 1.0**, the first of Planner's sister apps, in Vala and GTK 4 and published to Software. It holds an
  organisation's meetings and decisions, and enforces only the rules the organisation adopts: either a named
  authority, as the Digital Infrastructure Committee works now, or voting rules (quorum, thresholds, abstentions, open
  or secret ballots, proxies, ties). Meetings run in order, from opening to minutes. Amendments are decided before
  the motion, and each vote fixes its electorate and rules when it begins. Corrections make a new revision of the
  minutes, and every action goes into a tamper-evident history. Minutes export as Markdown or PDF, records as JSON.
- **The Crimson Banner GTK theme** (crimson-gtk) for GTK 4 and GTK 3 programs, and the default in a Crimson Banner
  session: crimson rather than blue in selections, buttons, switches, menus, menu bars and toolbars, dark or light
  with the desktop. A person's own copy in their accent is made again when the system's is updated.
- **A new login screen**, crimson-login, in Vala and GTK 4: the first part of the system off .NET and Avalonia.
  The old one is removed.
- **New system sounds**: chimes, synthesised by tools/make-sounds.py (no recordings). Screenshots now have the
  shutter sound they asked for. The sounds are also installed as the "crimson-banner" sound theme for other
  programs.
- **The Crimson Banner icon theme**: every Linux program's icon on the graphite tile.
- **CD Player is now Music**, with CD playback, ripping and more planned on the roadmap.
- **Planner 1.1.0** has a simple view, for anyone.
- The shell:
  - Start hangs from the taskbar as the banner and opens on pinned and recent apps.
  - The taskbar groups an app's windows.
  - The office apps work as one suite: one toolbar, tab row, colour picker and zoom. Studio is redone.
  - Settings takes in Account, Software Updates and Network.
  - Icons replace emoji, and button order and wording are the same everywhere.
- Fixes:
  - Crimson Online's menu was as wide as the screen with long page titles.
  - The login screen's picture was far too large.
  - Links in the source tarball pointed nowhere.
  - ./check.sh's picture tests now draw as CI does.
- PRINCIPLES.md:
  - The project's governance: the Workers Party of America, with the head of its Digital Infrastructure Committee
    deciding.
  - The mass line, and who the system serves.
  - A worker's record is their own.
  - A weighted score, and exceptions with review dates, both checked by tools/test-principles.sh.

## 26.11.7 (2026-11-26)

- Installing onto btrfs works: the installed system stopped at "premature end of file /@/boot/vmlinuz-linux", because
  GRUB couldn't read the kernel btrfs had compressed. /boot now has no compression and plain copies of the kernel and
  initramfs, kept that way after every kernel update. Every ISO build now installs onto both ext4 and btrfs and starts
  the result.

## 26.11.6 (2026-11-26)

- Virtual desktops, as on Windows 10: Task View (Super+Tab, or the new button next to Start) shows this desktop's
  windows and every desktop; add, rename and close desktops, drag windows between them. Super+Ctrl+D adds one,
  Super+Ctrl+Left/Right switch (with Shift the active window comes along), Super+Ctrl+F4 closes the one in use. The
  taskbar, Alt+Tab and Snap Assist show the desktop in use; a window's taskbar menu has "Move to". In redstar-wm and
  redstar-comp alike.
- Night light: a warmer screen by hand (Quick Settings), from sunset to sunrise (worked out on the computer from the
  time zone) or between set hours, with a strength slider (Settings → Displays). Through each screen's gamma ramp:
  XRandR on X11, the display hardware inside redstar-comp.
- The clock's panel redone: round days, today in the accent, event dots, an agenda with times.
- Taskbar previews show the whole window, stay open while the pointer rests, and sit 8 px above the taskbar like the
  other panels.
- Image Viewer: Zoom to fit, and Ctrl+arrows to scroll a zoomed picture.
- A design guideline (DESIGN.md), and the two contrast gaps it found closed: muted text is lighter, and small text in
  the accent colour uses a lighter tone of it.

## 26.11.5 (2026-11-26)

- Snap Assist: an app's picture when its window's class names a Crimson Banner app
- Desktop icons: tooltip is the file's name
- Desktop icons: the menu through the ContextRequested event (no override on Canvas)
- Desktop and taskbar, the Windows way: real desktop icons, snap previews in the accent, Snap Assist, Show desktop
- Blocks: Space drops the piece instead of pressing New game
- Gems: cut stones instead of flat shapes
- Screenshots: the Start menu at its own width (750), so its app list is pictured
- Icons: the plate's rim as an immutable brush made the usual way
- Icons redrawn for the deck look: every app a drawn picture on the graphite tile, the line icons on one grid
- Atlas: its screenshot for Software
- Atlas: tiles placed on whole pixels (no seams between them), and a map opens whole
- Atlas: ways summed in whole micro-degrees, so a closed ring (the island's coast) reads back closed
- Atlas: maps of the world that work offline, from the Mapsforge project's maps of OpenStreetMap

## 26.11.4 (2026-11-25)

- Start menu: our own apps (Planner, People's Archive…) with the shell's apps, not under Linux Apps
- People's Archive: Project Gutenberg from its catalogue file and its own mirror, as it asks programs to; refusals in plain words
- People's Archive: its screenshot for Software, and the roadmap item done
- People's Archive: its PKGBUILD's error message without an apostrophe (it opened a quote in ${:?}); check.sh checks every app's PKGBUILD
- People's Archive: the reading room's bar in three columns (no more overlap); the shelf's search on the left
- People's Archive: a plain separator between table cells; the line between results follows the theme
- People's Archive: free books from public-domain archives, a shelf and a reading room
- Planner: its screenshot for Software, and the roadmap item done
- Planner: the Plan table puts what to decide first (signal, need, proposal, change, decision), the working after
- Planner: a capacity trim lands exactly on capacity; pages fit the window; only a limited product shows a shortfall
- Planner: the first of our own apps, an advisory Economic Planning Algorithm after The Economic Structure
- ISOs over 2 GiB go up to the release in parts, with scripts that check and join them
- ISO 1.42 GiB (from 1.76): the roadmap item done; the live test's log line reads properly
- ISO: UEFI through GRUB and no kms in the live initramfs, so the boot files are on it once and smaller; boot tests through the ISO's own menus
- Roadmap: firmware and modules are about half of the live system, not two-thirds
- ISO size report: tidy up without failing; the roadmap has what it found
- ISO builds print what takes the room: files, boot files, the initramfs, the live system by folder and by package
- A testing channel: builds of main for those who choose them
- Roadmap: the upgrade test put aside
- Roadmap: the install test is done
- Install test: recognise the driver's verdict through the console's colour codes; Check: the update channel's version taken before publishing
- Install test: done when Calamares's log says so; Check: restore the committed key after the apps test
- Install test: watch for the installer's failure while it runs, print its log, picture every two minutes
- A roadmap, and an install test: the ISO installed onto an empty disk by CI, checked, and started

## 26.11.3 (2026-11-25)

The first release with an installer, updates for installed systems, and a new look throughout.

- **Installer ISO.** A live, offline installer for Crimson Banner OS (archiso and Calamares): it boots the whole
  desktop, opens the installer, and copies the live system to the disk. It's attached to the release. The libre and
  Intel Mac editions are put aside for now; their recipes are in `iso/`.
- **Updates for installed systems.** Each release's packages are published as the signed `[crimson-banner]` pacman
  repository (`tools/publish-os.sh`, signed with the project's key `19E7 1BAC DC32 A511 D657 F1FA 9EC9 146D 98BE
  ECA0` on the owner's computer). Systems installed from this ISO turn it on themselves, so Settings → Software
  Updates brings each release with the rest of the system. `crimson-repo` turns it on or off by hand.
- **A new look for every window**, after CD Player's deck: a graphite backdrop with panels lifted off it, rounder
  controls, small spaced capitals for labels, lists with the chosen row in a soft wash of the accent, and flyouts and
  menus as panels, in the light and dark themes. Software is rebuilt in it (a red-digit display of what's there,
  cards that fill the window, a program's page as panels), and Settings has a sidebar like Software's.
- **Dark with the Crimson accent** is now the default for new accounts, the live session and the login screen.
- **New branding**, all drawn from source in `branding/`: one mark (a crimson swallowtail banner with the star) on the
  app icon, the Start button, the start-up splash, Welcome and the installer; four 4K wallpapers (Banner, the new
  default; Folds; Deck; and Daylight, the default in the light theme); the login screen on a blurred Banner; and
  Studio's own icons. The earlier wallpapers are still in Settings → Wallpaper.
- **Virtual machines.** VMware's display adapter (and VirtualBox's, QXL, Bochs…) now draws in software, as safe
  graphics did: the login screen comes up first time, and the Wayland and X11 sessions no longer crash or go black.
  Where redstar-comp has no display device at all, the login screen and the Wayland session use X11 instead.
- **Installed systems are named Crimson Banner OS**, not Arch Linux, at the text login and in `/etc/os-release`.
- **Fixed: a crash in text shaping** (Skia's and HarfBuzz's native libraries now keep their own symbols).

## 26.11.2 (2026-11-22)

A second fix release, with a new app.

- **CD Player**, a music player built like a hi-fi CD deck, after [CDPlayer](https://github.com/Kizarov3/CDPlayer)
  by Kizarov3 (MIT). The album cover spins on a disc in its jewel case. A deck display shows the track, the time and
  the PLAY / PAUSE / SHUFFLE / REPEAT lights. The shelf holds the albums in your Music folder, and audio CDs play from
  the drive. It runs natively in the shell, played through libVLC, with no Electron and no streaming accounts.
  Music files now open in it, and Default apps has its own Music entry.
- **Video** has the same deck look: a faceplate with the deck display, hi-fi transport keys, and the playlist as a
  booklet.
- **Fixed: system updates on Arch** failed with "url contained $arch, which is not set". Settings → Software Updates
  now lists updates with `checkupdates` and installs them with `pacman -Syu`, behind the password prompt.
- **Fixed: programs installed from Software** didn't appear in the Start menu until the next sign-in.
- **Fixed: Software's pages were empty** in every tab.
- **The repository is KaiserCS/CrimsonBannerOS**, and the README is rewritten: shorter, and up to date.
- **Settings → Diagnostics → Record pointer activity**, for tracking down highlights that blink.

## 26.11.1 (2026-11-21)

The first fix release: a menu bug in the Wayland session, and three additions.

- **Software**, a new app for installing more programs. It covers Crimson Banner OS's own apps, Flatpaks from
  Flathub and AppImages from AppImageHub, plus what's installed and its updates, all in one place. It has an
  Explore page, categories, one search across everything, and a page for each program with screenshots. Only free
  software is shown.
- **Our own apps, published without an OS release**: `tools/publish-app.sh` builds and signs each app in `apps/`
  into the `[crimson-banner-apps]` pacman repository and a signed catalogue on GitHub Releases. Software checks
  that signature against the project's key before showing anything.
- **Crimson Banner OS's own login screen**, on greetd, to use instead of SDDM. It shares the lock screen's look,
  with people to pick from, the desktop to start, and sleep, restart and shut down. `crimson-greeter-setup preview`
  shows it in a window; `sudo crimson-greeter-setup enable` switches to it (`disable` goes back). If it ever fails to
  start, the text login takes over.
- **Fixed (Wayland session)**: a context menu that reached past the bottom of its window had the window's border
  drawn through it, and its lower items couldn't be clicked. This affected every app with native Wayland menus.

## 26.11.0 (2026-11-21)

The first version in the new numbering (it follows 1.3.0), and the first since the change of name.

- **Crimson Banner OS**: the new name everywhere you see it. The apps lost their "Red Star" prefix and the browser
  is Crimson Online; internal names and settings folders stay as they were.
- **A distribution base**: Arch Linux. Five pacman packages, built from this tree and signed into our own pacman
  repository (`packaging/arch`, `tools/repo.sh`). `./install-arch.sh` builds and installs them in one command; run
  it again to update.
- **Versions**: one version for every part, worked out by `tools/version.sh`, with `--version` on every program, a
  release script and this changelog.
- **No Electron**: Crimson Online (GTK 4 + WebKitGTK) is the only browser engine. Video uses LibVLC.
- **Our own package feed**: every NuGet package at a locked version and hash, so the shell builds with no registry
  (`tools/packages.sh`).
- **Messenger** is a Matrix client (rooms, direct chats, pictures and files; encrypted rooms are marked and can't be
  written to yet).
- **New apps**: Blocks, Mahjongg (GNOME Mahjongg's tile sets), Gems, Screenshot, Screen Recorder and Voice Memos.
  Pong has difficulty levels.
- **Desktop plumbing**:
  - a notification server for other apps;
  - an administrator-password prompt (polkit), which works with polkit 126's socket-activated helper;
  - the lock screen can use your system password (PAM);
  - removable drives, and a Disks app;
  - idle, screen off and sleep;
  - startup apps.
- **New Settings pages**: Power, Date & time, Region & keyboard, Users, system updates (PackageKit), and
  Accessibility (screen reader and on-screen keyboard). Fonts, cursor and theme also apply to other apps (GTK and Qt).
- **redstar-comp** (Wayland):
  - cursor themes and keyboard layouts;
  - idle and screen-off, with idle inhibit;
  - Super+Alt+S starts the screen reader;
  - X11 windows map reliably.
- **Smaller things**: the Start menu's category column is wider, so "All Crimson Banner apps" fits; the taskbar's
  hidden-icons arrow is centred.
