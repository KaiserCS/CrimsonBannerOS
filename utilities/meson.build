# SPDX-License-Identifier: GPL-3.0-or-later
# The shell's small apps, moved to Vala and GTK 4 (ROADMAP, 5), each its own program on Crimson Banner's GTK theme
# (crimson-gtk/): Calculator, Clock, Notes, Voice Memos, Image Viewer, Camera, Screenshot, Screen Recorder,
# Calendar, Task Manager, Disks, Backup, Terminal, Files, Unpack, Studio, Welcome, Wallpapers, Messenger, Video, and the games Ping Pong, Blocks, Chess, Mahjongg and Gems (crimson-*). The shell starts them (AppRegistry) and shows their windows as its own apps.
# Arch / CachyOS: sudo pacman -S --needed vala gtk4 vte4 json-glib meson ninja; at run time, as they're used: gstreamer
# (Voice Memos), ffmpeg (Camera; Screen Recorder on X11), grim and wf-recorder (Screenshot and Screen Recorder on Wayland),
# rsync (Backup), libsoup3 (Wallpapers' online search), libarchive's bsdtar (Files' archives), gvfs (Files' network folders and Trash on other drives), rclone (cloud drives)
project('crimson-utilities', ['vala', 'c'], version: files('../VERSION'), license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 1.1')

base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), meson.get_compiler('c').find_library('m', required: false),
        meson.get_compiler('vala').find_library('posix'),
        # GNU Nettle: Messenger's keys, signatures and sealing (vapi/)
        dependency('nettle', version: '>= 4.0'), dependency('hogweed', version: '>= 4.0'),
        # libxml2: Music's podcast feeds and lists (OPML), Writer's documents; libarchive: Unpack and Writer's .odt and .docx (zips)
        dependency('libxml-2.0'), dependency('libarchive')]
add_project_arguments('--vapidir', meson.current_source_dir() / 'vapi', language: 'vala')
model = files('src/model.vala', 'src/calcmodel.vala', 'src/media.vala', 'src/holidays.vala', 'src/games.vala', 'src/system.vala', 'src/specifications.vala', 'src/disks.vala', 'src/terminalmodel.vala',
              'src/filesmodel.vala', 'src/studiomodel.vala', 'src/wallpapermodel.vala',
              'src/messengermodel.vala', 'src/videomodel.vala', 'src/dvd.vala',
              'src/musicmodel.vala', 'src/podcastmodel.vala', 'src/writermodel.vala', 'src/writerformats.vala',
              'src/panelsmodel.vala', 'src/emojimodel.vala', 'src/vpnmodel.vala', 'src/windowsdrive.vala', 'src/windowscopy.vala')
# compiled once, and linked into every program and test below (each used to compile all of it again)
model_lib = static_library('utilities-model', model, dependencies: base)

unit = executable('utilities-unit', 'test/unit.vala', link_with: model_lib,
  dependencies: base + [meson.get_compiler('vala').find_library('posix')])
test('the calculator, the clock, notes, voice memos, pictures, screenshots, recordings, the calendar, the games, the running programs, the drives, the terminal, files, studio, wallpapers, messenger, video, music and podcasts', unit, env: {'EMOJI_TSV': meson.current_source_dir() / 'data/emoji.tsv'})

# Sheets' model is tested independently of GTK and the legacy shell.
sheets_model = files('src/sheetsmodel.vala', 'src/sheetsformula.vala', 'src/sheetsformats.vala', 'src/sheetsxlsx.vala', 'src/sheetsods.vala', 'src/sheetschartmodel.vala')
sheets_unit = executable('sheets-unit', sheets_model, 'test/sheets-unit.vala', link_with: model_lib, dependencies: base)
test('native Sheets model and formulas', sheets_unit)

# Backup's model and the backup itself (rsync into a folder standing for the drive, when rsync is installed)
backup_model = files('src/backupmodel.vala', 'src/backuprun.vala', 'src/backuprestore.vala')
backup_unit = executable('backup-unit', backup_model, 'test/backup-unit.vala', link_with: model_lib, dependencies: base)
test('Backup: names, keeping old ones, rsync, settings, history, two real backups, and getting files back', backup_unit)

unpack_model = files('src/unpackmodel.vala')
unpack_unit = executable('unpack-unit', unpack_model, 'test/unpack-unit.vala', link_with: model_lib, dependencies: base)
test('Unpack archives', unpack_unit)

chooser_unit = executable('file-chooser-unit', 'src/filechoosermodel.vala', 'test/file-chooser-unit.vala', link_with: model_lib,
  dependencies: base)
test('The file chooser: what programs ask for, names to save, what goes back', chooser_unit)

slides_model = files('src/slidesmodel.vala', 'src/slidesodp.vala', 'src/slidespptxread.vala', 'src/slidespptxwrite.vala')
slides_unit = executable('slides-unit', slides_model, 'test/slides-unit.vala', link_with: model_lib,
  dependencies: base)
test('native Slides document round trips', slides_unit)

# Writer's revisions by a local model: what a draft changes, without GTK
revise_unit = executable('revise-unit', 'src/revisemodel.vala', 'test/revise-unit.vala', link_with: model_lib,
  dependencies: base + [dependency('pango')])
test('Writer: a draft read, its changes and figures, the formatting kept', revise_unit)

chess_model = files('src/chessmodel.vala')
chess_unit = executable('chess-unit', chess_model, 'test/chess-unit.vala', dependencies: base)
test('Chess rules and computer moves', chess_unit)

breaker_unit = executable('breaker-unit', 'src/breaker-model.vala', 'test/breaker-unit.vala', dependencies: base)
test('Brick Breaker physics and rounds', breaker_unit)

mine_unit = executable('minefield-unit', 'src/minefield-model.vala', 'test/minefield-unit.vala', dependencies: base)
test('Minefield rules', mine_unit)

displays_unit = executable('displays-unit', 'src/displayarrange.vala', 'test/displays-unit.vala', dependencies: base)
test('Displays keep their places', displays_unit)

vpn_unit = executable('vpn-unit', 'test/vpn-unit.vala', link_with: model_lib, dependencies: base)
test('VPNs: WireGuard settings, files, what NetworkManager keeps and says', vpn_unit)

if get_option('app')
  install_data('crimson-install-cursor', install_dir: get_option('bindir'), install_mode: 'rwxr-xr-x')
  test('Every setting shown is one the desktop keeps', find_program('python3'), args: files('test/settings-keys.py'))
  test('Install custom cursor archives', find_program('python3'), args: files('test/cursor-install.py'))
  gtk = dependency('gtk4', version: '>= 4.12')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  theme = configure_file(input: '../crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  # the print prompt, for the programs that print
  print_prompt = [configure_file(input: '../crimson-gtk/print.vala', output: 'crimson-print.vala', copy: true),
    configure_file(input: '../crimson-gtk/printmodel.vala', output: 'crimson-printmodel.vala', copy: true)]
  # theme packs (Settings → Appearance), GLib only
  themepack = configure_file(input: '../crimson-gtk/themepack.vala', output: 'themepack.vala', copy: true)
  # Settings' pages and settings, which its search and Start's share, GLib only
  settingsindex = configure_file(input: '../crimson-gtk/settingsindex.vala', output: 'settingsindex.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', '../crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: '../crimson-gtk/data', c_name: 'crimson_gtk')
  # the shell's own app pictures, for each one's header
  pictures = gnome.compile_resources('utilities-resources', 'data/utilities.gresource.xml',
    source_dir: '../assets/apps', c_name: 'utilities')
  posix = meson.get_compiler('vala').find_library('posix')
  pixbuf = [dependency('gdk-pixbuf-2.0'), dependency('cairo'), dependency('pangocairo')]
  # the theme and what every program shares, compiled once; the resources stay in each program, as nothing calls
  # them by name and a static library's linker would leave them out
  common_lib = static_library('utilities-common', theme, themepack, settingsindex, 'src/common.vala', link_with: model_lib,
    dependencies: base + [gtk, posix] + pixbuf)
  common = [theme_resources, pictures]
  shared = [common_lib, model_lib]
  # the games' pictures (the ball, Mahjongg's tile sets), only in the games that draw them
  game_pictures = gnome.compile_resources('games-resources', 'data/games.gresource.xml', source_dir: 'data', c_name: 'games')
  blocks_music = gnome.compile_resources('blocks-music', 'data/blocks.gresource.xml', source_dir: 'data', c_name: 'blocks_music')
  paint_unit = executable('paint-unit', 'src/paintdocument.vala', 'test/paint-unit.vala', dependencies: [gtk] + pixbuf)
  test('Paint colour sampling, transparency and save targets', paint_unit)
  paint_icons = gnome.compile_resources('paint-icons', 'data/paint.gresource.xml', source_dir: 'data', c_name: 'paint_icons')
  settings_picture = gnome.compile_resources('settings-picture', 'data/settings.gresource.xml', source_dir: 'data', c_name: 'settings_picture')
  computer_parts = gnome.compile_resources('computer-parts', 'data/parts.gresource.xml', source_dir: 'data', c_name: 'computer_parts')
  chess_art = gnome.compile_resources('chess-art', 'data/chess.gresource.xml', source_dir: 'data', c_name: 'chess_art')
  game = ['src/play.vala']
  # libxcrypt: Settings hashes a new password before AccountsService sees it
  crypt = meson.get_compiler('c').find_library('crypt')
  foreach p : [['crimson-calculator', ['src/calculator.vala'], 'calculator'], ['crimson-clock', ['src/clock.vala'], 'clock'],
               ['crimson-notes', ['src/notes.vala', 'src/notepaper.vala'], 'notes'], ['crimson-voice-memos', ['src/voicememos.vala', 'src/capturedeck.vala', 'src/cassette.vala'], 'voicememos'],
               ['crimson-image-viewer', ['src/imageviewer.vala'], 'imageviewer'],
               ['crimson-paint', ['src/paint.vala', 'src/paintwheel.vala', 'src/paintdocument.vala', paint_icons], 'paint'], ['crimson-camera', ['src/camera.vala', 'src/capturedeck.vala'], 'camera'],
               ['crimson-screenshot', ['src/screenshot.vala', 'src/capture.vala', 'src/capturedeck.vala'], 'screenshot'],
               ['crimson-screen-recorder', ['src/screenrecorder.vala', 'src/capture.vala', 'src/capturedeck.vala'], 'recorder'],
               ['crimson-calendar', ['src/calendar.vala'], 'calendar'],
               ['crimson-breaker', ['src/breaker.vala', 'src/breaker-model.vala', 'src/breaker-art.vala'] + game, 'breaker'],
               ['crimson-minefield', ['src/minefield.vala', 'src/minefield-model.vala'] + game, 'minefield'],
               ['crimson-pong', ['src/pong.vala', game_pictures] + game, 'pong'], ['crimson-blocks', ['src/blocks.vala', blocks_music] + game, 'blocks'],
               ['crimson-chess', [chess_model, 'src/chess.vala', 'src/chesspanel.vala', chess_art] + game, 'chess'],
               ['crimson-mahjongg', ['src/mahjongg.vala', game_pictures] + game, 'mahjongg'], ['crimson-gems', ['src/gems.vala'] + game, 'gems'],
               ['crimson-task-manager', ['src/taskmanager.vala', 'src/specificationspage.vala', 'src/gauge.vala', computer_parts], 'taskmgr'], ['crimson-settings', ['src/settings.vala', 'src/settings-snapshot.vala', 'src/settings-audio.vala', 'src/settings-time.vala', 'src/settings-panels.vala', 'src/settings-rows.vala', 'src/settings-pictures.vala', 'src/settings-power.vala', 'src/settings-applications.vala', 'src/settings-diagnostics.vala', 'src/settings-region.vala', 'src/settings-devices.vala', 'src/settings-vpn.vala', 'src/vpnservice.vala', 'src/settings-system.vala', 'src/settings-about.vala', 'src/settings-users.vala', 'src/settings-displays.vala', 'src/displayarrange.vala', 'src/settings-tablet.vala', 'src/settings-online.vala', 'src/settings-updates.vala', 'src/settings-themes.vala', settings_picture], 'settings'], ['crimson-disks', ['src/diskswindow.vala', 'src/gauge.vala'], 'disks'],
               ['crimson-unpack', [unpack_model, 'src/unpack.vala', 'src/zipper.vala'], 'unpack'],
               ['crimson-backup', [backup_model, 'src/backuprestorewindow.vala', 'src/backup.vala', 'src/gauge.vala'], 'backup']]
    executable(p[0], common, p[1], link_with: shared, dependencies: base + [gtk, posix, crypt] + pixbuf, install: true)
    install_data(p[0] + '.desktop', install_dir: get_option('datadir') / 'applications')
    install_data('../assets/apps' / p[2] + '.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
      rename: p[0] + '.png')
  endforeach
  # Terminal, on VTE (GNOME's terminal widget, LGPL-3.0-or-later): Arch's vte4
  vte = dependency('vte-2.91-gtk4', version: '>= 0.76')
  executable('crimson-terminal', common, 'src/terminal.vala', link_with: shared, dependencies: base + [gtk, posix, vte] + pixbuf, install: true)
  install_data('crimson-terminal.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('../assets/apps/terminal.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-terminal.png')
  # Files, on GIO (GLib's files, drives and network folders)
  # the view switcher's icons, drawn on the line-icon grid (DESIGN.md, "Line icons"): no theme has a columns view
  files_icons = gnome.compile_resources('files-icons', 'data/files.gresource.xml', source_dir: 'data', c_name: 'files_icons')
  navkeys = configure_file(input: '../crimson-gtk/navkeys.vala', output: 'crimson-navkeys.vala', copy: true)
  taskprogress = configure_file(input: '../crimson-gtk/taskprogress.vala', output: 'crimson-taskprogress.vala', copy: true)
  executable('crimson-files', common, taskprogress, navkeys, 'src/files.vala', 'src/fileswindow.vala', 'src/filesdialogs.vala', 'src/filespreview.vala', 'src/filesthumbs.vala',
    sheets_model, 'src/slidesmodel.vala', files_icons,   # (for a new spreadsheet or presentation)
    link_with: shared, dependencies: base + [gtk, posix] + pixbuf, install: true)
  install_data('crimson-files.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('../assets/apps/files.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-files.png')
  # The file chooser: Open, Save and uploads for every program, as the desktop portal's own backend (D-Bus starts it)
  executable('crimson-file-chooser', common, 'src/filechooser.vala', 'src/filechooserwindow.vala', 'src/filechoosermodel.vala', 'src/filesthumbs.vala',
    link_with: shared, dependencies: base + [gtk, dependency('gtk4-wayland'), posix] + pixbuf, install: true)
  install_data('crimson-file-chooser.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('data/portal/crimson.portal', install_dir: get_option('datadir') / 'xdg-desktop-portal' / 'portals')
  configure_file(input: 'data/portal/org.freedesktop.impl.portal.desktop.crimson.service.in',
    output: 'org.freedesktop.impl.portal.desktop.crimson.service', configuration: {'bindir': get_option('prefix') / get_option('bindir')},
    install_dir: get_option('datadir') / 'dbus-1' / 'services')
  # The print prompt for every program that asks the portal, the same way
  executable('crimson-print', common, print_prompt, 'src/print.vala', 'src/printterms.vala',
    link_with: shared, dependencies: base + [gtk, dependency('gtk4-wayland'), dependency('gio-unix-2.0'), posix] + pixbuf, install: true)
  install_data('crimson-print.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('data/portal/crimson-print.portal', install_dir: get_option('datadir') / 'xdg-desktop-portal' / 'portals')
  configure_file(input: 'data/portal/org.freedesktop.impl.portal.desktop.crimson_print.service.in',
    output: 'org.freedesktop.impl.portal.desktop.crimson_print.service', configuration: {'bindir': get_option('prefix') / get_option('bindir')},
    install_dir: get_option('datadir') / 'dbus-1' / 'services')
  # The shell's panels: Quick Settings, notifications, the clock's calendar, the clipboard history, the emoji and
  # Ctrl+Alt+Delete's menu (the shell starts them; redstar-comp and redstar-wm put them above the taskbar)
  emoji_list = gnome.compile_resources('emoji-list', 'data/emoji.gresource.xml', source_dir: 'data', c_name: 'emoji_list')
  executable('crimson-panels', common, 'src/panels.vala', 'src/emojipanel.vala', emoji_list, link_with: shared, dependencies: base + [gtk, dependency('gio-unix-2.0'), posix] + pixbuf,
    install: true)
  # the administrator password prompt: the session's polkit authentication agent (libpolkit-agent-1, polkit's own)
  executable('crimson-polkit-agent', common, 'src/polkitagent.vala',
    link_with: shared, dependencies: base + [gtk, posix, dependency('polkit-gobject-1'), dependency('polkit-agent-1')],
    c_args: ['-DPOLKIT_AGENT_I_KNOW_API_IS_SUBJECT_TO_CHANGE'], install: true)
  # Studio, the native office suite's front door
  executable('crimson-studio', common, 'src/studio.vala', link_with: shared, dependencies: base + [gtk], install: true)
  install_data('crimson-studio.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('../assets/apps/studio.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-studio.png')
  # Welcome, the first-run tour (its choices are the shell's, made through it)
  executable('crimson-welcome', common, 'src/welcome.vala', 'src/shortcuts.vala', link_with: shared, dependencies: base + [gtk], install: true)
  # Wallpapers: online (Wallhaven, Openverse, over libsoup) and your own; the wallpaper itself is the shell's
  # (and the wallpapers that follow the accent, as the desktop shows them)
  accentpicture = configure_file(input: '../crimson-gtk/accentpicture.vala', output: 'accentpicture.vala', copy: true)
  executable('crimson-wallpaper', common, accentpicture, 'src/wallpaper.vala', link_with: shared, dependencies: base + [gtk, dependency('libsoup-3.0')] + pixbuf,
    install: true)
  install_data('crimson-wallpaper.desktop', install_dir: get_option('datadir') / 'applications')
  # Messenger: Crimson Banner's own network, computer to computer over Yggdrasil (packaging/network), sealed with
  # GNU Nettle; it runs in the background from sign-in, to receive and to hold messages for contacts who are away
  executable('crimson-messenger', common, 'src/messenger.vala', link_with: shared, dependencies: base + [gtk], install: true)
  install_data('crimson-messenger.desktop', install_dir: get_option('datadir') / 'applications')
  # Video, on GStreamer (playbin; GTK 4's own video sink when gst-plugin-gtk4 is installed, else an appsink); its
  # thumbnails made by itself (crimson-video --thumbnail), into the freedesktop.org thumbnail cache
  gst = [dependency('gstreamer-1.0', version: '>= 1.20'), dependency('gstreamer-app-1.0'), dependency('gstreamer-video-1.0')]
  video = executable('crimson-video', common, 'src/video.vala', 'src/videoplayer.vala', 'src/dvdplayer.vala', 'src/videothumbs.vala', link_with: shared,
    dependencies: base + [gtk] + pixbuf + gst, install: true)
  dvd = executable('dvd-test', 'test/dvd.vala', 'src/videoplayer.vala', 'src/dvdplayer.vala', link_with: shared, dependencies: base + [gtk] + gst)
  test('Video: a DVD, its menu, chapters, languages and subtitles', find_program('test/dvd.sh'), args: [dvd], timeout: 120)
  test('Video: a thumbnail from a real video, as the freedesktop.org specification has it', find_program('test/video-thumbnail.sh'),
    args: [video], timeout: 60)
  install_data('crimson-video.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('../assets/apps/video.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-video.png')
  # Writer: documents on real pages; libspelling (on Enchant's dictionaries) for spelling. Its revisions ask Models'
  # helper (apps/models/client, copied as the theme is), which is needed only at run time, if at all
  models_client = []
  foreach f : ['helper', 'answer', 'picker']
    models_client += configure_file(input: '../apps/models/client' / f + '.vala', output: 'models-' + f + '.vala', copy: true)
  endforeach
  executable('crimson-writer', common, print_prompt, models_client, 'src/revisemodel.vala', 'src/writerview.vala', 'src/writerrevise.vala', 'src/writer.vala',
    link_with: shared, dependencies: base + [gtk, dependency('libspelling-1')] + pixbuf,
    install: true)
  install_data('crimson-writer.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('../assets/apps/writer.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-writer.png')
  install_data('crimson-writer.xml', install_dir: get_option('datadir') / 'mime/packages')
  # Slides: native GTK editor, its own files .cbslides (.rsslides before, still opened).
  executable('crimson-slides', common, slides_model, 'src/office.vala', 'src/slidesrender.vala', 'src/slides.vala',
    link_with: shared, dependencies: base + [gtk] + pixbuf, install: true)
  install_data('crimson-slides.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('../assets/apps/slides.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-slides.png')
  install_data('crimson-slides.xml', install_dir: get_option('datadir') / 'mime/packages')
  # Sheets: native GTK spreadsheet editor, for XLSX, CSV and TSV, and opening ODS.
  executable('crimson-sheets', common, sheets_model, 'src/office.vala', 'src/sheetsgrid.vala', 'src/sheetschart.vala', 'src/sheets.vala',
    link_with: shared, dependencies: base + [gtk] + pixbuf, install: true)
  install_data('crimson-sheets.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('../assets/apps/sheets.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-sheets.png')
  # Music: albums from the Music folder, podcasts, audio CDs; GStreamer for the sound, libsoup for the feeds
  executable('crimson-music', common, 'src/musicparts.vala', 'src/mpris.vala', 'src/music.vala',
    link_with: shared, dependencies: base + [gtk, dependency('libsoup-3.0'), dependency('gstreamer-1.0', version: '>= 1.20'), dependency('gstreamer-pbutils-1.0')] + pixbuf,
    install: true)
  install_data('crimson-music.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('../assets/apps/cdplayer.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-music.png')
  # Backup's hourly timer and its plug-in watcher, on for everyone (they do nothing until a drive is chosen)
  user_units = get_option('prefix') / 'lib' / 'systemd' / 'user'
  install_data('data/systemd/crimson-backup.service', 'data/systemd/crimson-backup.timer',
    'data/systemd/crimson-backup-watch.service', install_dir: user_units)
  install_symlink('crimson-backup.timer', pointing_to: '../crimson-backup.timer', install_dir: user_units / 'timers.target.wants')
  install_symlink('crimson-backup-watch.service', pointing_to: '../crimson-backup-watch.service',
    install_dir: user_units / 'default.target.wants')
  install_data('crimson-messenger-background.desktop', install_dir: get_option('sysconfdir') / 'xdg' / 'autostart')
  install_data('../assets/apps/messenger.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-messenger.png')
endif
