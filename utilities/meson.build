# SPDX-License-Identifier: GPL-3.0-or-later
# The shell's small apps, moved to Vala and GTK 4 (ROADMAP, 5), each its own program on Crimson Banner's GTK theme
# (crimson-gtk/): Calculator, Clock, Notes, Voice Memos, Image Viewer, Camera, Screenshot, Screen Recorder,
# Calendar, Task Manager, Disks, Backup, Terminal, Files, Unpack, Studio, Welcome, Wallpapers, Messenger, Video, and the games Ping Pong, Blocks, Chess, Mahjongg and Gems (crimson-*). The shell starts them (AppRegistry) and shows their windows as its own apps.
# Arch / CachyOS: sudo pacman -S --needed vala gtk4 vte4 json-glib meson ninja; at run time, as they're used: gstreamer
# (Voice Memos), ffmpeg (Camera; Screen Recorder on X11), grim and wf-recorder (Screenshot and Screen Recorder on Wayland),
# rsync (Backup), libsoup3 (Wallpapers' online search), libarchive's bsdtar (Files' archives), gvfs (Files' network folders and Trash on other drives), rclone (cloud drives)
project('crimson-utilities', ['vala', 'c'], version: files('../VERSION'), license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 1.1')

core = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), meson.get_compiler('c').find_library('m', required: false),
        meson.get_compiler('vala').find_library('posix')]
xml = dependency('libxml-2.0')
archive = dependency('libarchive')
# Music reads XML podcast feeds. Messenger uses GNU Nettle (vapi/).
nettle = [dependency('nettle', version: '>= 4.0'), dependency('hogweed', version: '>= 4.0')]
add_project_arguments('--vapidir', meson.current_source_dir() / 'vapi', language: 'vala')
# Keep each app's Vala interface separate. A change to a static library
# relinks every program that consumes it, even if it uses none of the symbols.
paths = static_library('utility-paths', 'src/paths.vala', dependencies: core)
playback = static_library('playback-model', 'src/playbackmodel.vala', dependencies: core)
helpers = static_library('model-helpers', 'src/modelhelpers.vala', dependencies: core)
times = static_library('time-formats', 'src/timeformats.vala', dependencies: core)
assertions = static_library('test-assertions', 'test/assertions.vala', dependencies: core)

clock = static_library('clock-model', 'src/clockmodel.vala', dependencies: core)
notes = static_library('notes-model', 'src/notesmodel.vala', link_with: paths, dependencies: core)
memos = static_library('memos-model', 'src/memosmodel.vala', dependencies: core)
images = static_library('image-model', 'src/imagemodel.vala', link_with: helpers, dependencies: core)
capture = static_library('capture-model', 'src/media.vala', dependencies: core)
calendar = static_library('calendar-model', 'src/calendarmodel.vala', 'src/holidays.vala', link_with: paths, dependencies: core)
panels = static_library('panels-model', 'src/panelsmodel.vala', 'src/emojimodel.vala', link_with: paths, dependencies: core)
scores = static_library('game-scores', 'src/scores.vala', link_with: paths, dependencies: core)
games = static_library('game-models', 'src/games.vala', dependencies: core)

disks = static_library('disks-model', 'src/disks.vala', link_with: helpers, dependencies: core)
system_model = static_library('system-model', 'src/system.vala', link_with: helpers, dependencies: core)
specs = static_library('specifications', 'src/specifications.vala', link_with: [system_model, disks, helpers], dependencies: core)
terminal = static_library('terminal-model', 'src/terminalmodel.vala', dependencies: core)
file_model = static_library('files-model', 'src/filesmodel.vala', dependencies: core)
windows = static_library('windows-copy', 'src/windowsdrive.vala', 'src/windowscopy.vala', link_with: file_model, dependencies: core)
studio = static_library('studio-model', 'src/studiomodel.vala', dependencies: core)
wallpaper = static_library('wallpaper-model', 'src/wallpapermodel.vala', dependencies: core)
vpn = static_library('vpn-model', 'src/vpnmodel.vala', dependencies: core)
messenger = static_library('messenger-model', 'src/messengermodel.vala', link_with: helpers, dependencies: core + nettle)
video_model = static_library('video-model', 'src/videomodel.vala', 'src/dvd.vala', link_with: [helpers, playback], dependencies: core)
music = static_library('music-model', 'src/musicmodel.vala', 'src/podcastmodel.vala',
  link_with: [helpers, playback], dependencies: core + [xml])

calculator_model = static_library('calculator-model', 'src/calcmodel.vala', link_with: paths, dependencies: core)
calculator_unit = executable('calculator-unit', 'test/calculator-unit.vala',
  link_with: [calculator_model, paths, assertions], dependencies: core)
test('Calculator arithmetic, history and finance', calculator_unit, suite: 'calculator')

# Unpack writes ZIPs. The office apps also share XML, image and archive readers.
zip_writer = static_library('zip-writer', 'src/zipwriter.vala', dependencies: core)
office_deps = core + [xml, archive]
office_formats = static_library('office-formats', 'src/officeformats.vala', dependencies: office_deps)
office_sources = []
foreach module : ['storage', 'errors', 'recovery', 'documents']
  office_sources += configure_file(input: '../crimson-core/' + module + '.vala',
    output: 'core-' + module + '.vala', copy: true)
endforeach
office_storage = static_library('office-storage', office_sources, dependencies: core)
office_libs = [zip_writer, office_formats, office_storage]

# Files creates blank Writer documents. Only it and Writer need the document model.
writer_model = static_library('writer-model', 'src/writermodel.vala', 'src/writerformats.vala',
  link_with: office_libs + [helpers], dependencies: office_deps)
writer_libs = [writer_model, helpers] + office_libs
writer_unit = executable('writer-unit', 'test/writer-unit.vala',
  link_with: writer_libs + [assertions], dependencies: office_deps)
test('Writer editing, protected imports and formats', writer_unit, suite: 'writer')

# Compile each model once for its app and tests. Only the panels tests need the emoji list.
foreach group : [
    ['clock', [clock, times]],
    ['notes', [notes, paths]],
    ['voice-memos', [memos]],
    ['image-viewer', [images, helpers]],
    ['capture', [capture]],
    ['calendar', [calendar, paths]],
    ['games', [games, scores, paths]],
    ['system', [specs, system_model, disks, helpers]],
    ['terminal', [terminal]],
    ['files', [file_model, windows]],
    ['studio', [studio]],
    ['wallpaper', [wallpaper]],
    ['messenger', [messenger, helpers], nettle],
    ['video', [video_model, times, helpers, playback]],
    ['music', [music, playback, helpers], [xml]],
    ['panels', [panels, calendar, times, paths]],
  ]
  name = group[0]
  unit = executable(name + '-unit', 'test/' + name + '-unit.vala',
    link_with: [assertions] + group[1], dependencies: core + group.get(2, []))
  test(name + ' model', unit, suite: name,
    env: name == 'panels' ? {'EMOJI_TSV': meson.current_source_dir() / 'data/emoji.tsv'} : {})
endforeach

# Files creates blank spreadsheets and presentations. It needs the native
# Slides model, but only Slides itself imports and exports ODP and PPTX.
sheets_model = static_library('sheets-model', 'src/sheetsmodel.vala', 'src/sheetsformula.vala',
  'src/sheetsformats.vala', 'src/sheetsxlsx.vala', 'src/sheetsods.vala', 'src/sheetschartmodel.vala',
  link_with: office_libs, dependencies: office_deps)
sheets_libs = [sheets_model] + office_libs
sheets_unit = executable('sheets-unit', 'test/sheets-unit.vala', link_with: sheets_libs, dependencies: office_deps)
test('native Sheets model and formulas', sheets_unit, suite: 'sheets')

slides_model = static_library('slides-model', 'src/slidesmodel.vala', link_with: office_storage, dependencies: core)
slides_formats = static_library('slides-formats', 'src/slidesodp.vala', 'src/slidespptxread.vala', 'src/slidespptxwrite.vala',
  link_with: [slides_model] + office_libs, dependencies: office_deps)
slides_libs = [slides_model, slides_formats] + office_libs
slides_unit = executable('slides-unit', 'test/slides-unit.vala', link_with: slides_libs, dependencies: office_deps)
test('native Slides document round trips', slides_unit, suite: 'slides')

# Backup uses a temporary directory as the drive when testing rsync.
backup_model = static_library('backup-model', 'src/backupmodel.vala', 'src/backuprun.vala', 'src/backuprestore.vala',
  link_with: [paths, disks, times], dependencies: core)
backup_unit = executable('backup-unit', 'test/backup-unit.vala', link_with: [backup_model, paths, disks, times], dependencies: core)
test('Backup names, retention, rsync, settings, history and recovery', backup_unit, suite: 'backup')

unpack_model = static_library('unpack-model', 'src/unpackmodel.vala', link_with: file_model, dependencies: core + [archive])
unpack_libs = [unpack_model, file_model, zip_writer]
unpack_unit = executable('unpack-unit', 'test/unpack-unit.vala', link_with: unpack_libs, dependencies: core + [archive])
test('Unpack archives', unpack_unit, suite: 'unpack')

chooser_model = static_library('file-chooser-model', 'src/filechoosermodel.vala', link_with: file_model, dependencies: core)
chooser_unit = executable('file-chooser-unit', 'test/file-chooser-unit.vala', link_with: [chooser_model, file_model], dependencies: core)
test('File chooser requests, save names and responses', chooser_unit, suite: 'file-chooser')

# Writer's revisions by a local model, without GTK.
revise_deps = office_deps + [dependency('pango')]
revise_model = static_library('revise-model', 'src/revisemodel.vala', link_with: writer_libs, dependencies: revise_deps)
revise_unit = executable('revise-unit', 'test/revise-unit.vala', link_with: [revise_model] + writer_libs, dependencies: revise_deps)
test('Writer revisions, figures and formatting', revise_unit, suite: 'writer')

chess_model = files('src/chessmodel.vala')
chess_unit = executable('chess-unit', chess_model, 'test/chess-unit.vala', dependencies: core)
test('Chess rules and computer moves', chess_unit, suite: 'chess')

breaker_unit = executable('breaker-unit', 'src/breaker-model.vala', 'test/breaker-unit.vala', dependencies: core)
test('Brick Breaker physics and rounds', breaker_unit, suite: 'breaker')

mine_unit = executable('minefield-unit', 'src/minefield-model.vala', 'test/minefield-unit.vala', dependencies: core)
test('Minefield rules', mine_unit, suite: 'minefield')

displays_unit = executable('displays-unit', 'src/displayarrange.vala', 'test/displays-unit.vala', dependencies: core)
test('Displays keep their places', displays_unit, suite: 'displays')

vpn_unit = executable('vpn-unit', 'test/vpn-unit.vala', link_with: vpn, dependencies: core)
test('VPNs: WireGuard settings, files, what NetworkManager keeps and says', vpn_unit, suite: 'vpn')

if get_option('app')
  install_data('crimson-install-cursor', install_dir: get_option('bindir'), install_mode: 'rwxr-xr-x')
  test('Every setting shown is one the desktop keeps', find_program('python3'), args: files('test/settings-keys.py'))
  test('Install custom cursor archives', find_program('python3'), args: files('test/cursor-install.py'))
  if meson.backend() == 'ninja'
    # Ninja 1.11 added the inputs tool for inspecting transitive dependencies.
    ninja = find_program('ninja', 'ninja-build', version: '>= 1.11', required: false)
    if ninja.found()
      test('Utility model dependencies', find_program('python3'), suite: ['build', 'writer', 'calculator'],
        args: [files('test/model-inputs.py'), ninja.full_path(), meson.current_build_dir()])
    endif
  endif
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
  common_lib = static_library('utilities-common', theme, themepack, settingsindex, 'src/common.vala', link_with: paths,
    dependencies: core + [gtk, posix] + pixbuf)
  common = [theme_resources, pictures]
  shared = [common_lib, paths]
  # the games' pictures (the ball, Mahjongg's tile sets), only in the games that draw them
  game_pictures = gnome.compile_resources('games-resources', 'data/games.gresource.xml', source_dir: 'data', c_name: 'games')
  blocks_music = gnome.compile_resources('blocks-music', 'data/blocks.gresource.xml', source_dir: 'data', c_name: 'blocks_music')
  paint_unit = executable('paint-unit', 'src/paintdocument.vala', 'test/paint-unit.vala', dependencies: [gtk] + pixbuf)
  test('Paint colour sampling, transparency and save targets', paint_unit, suite: 'paint')
  paint_icons = gnome.compile_resources('paint-icons', 'data/paint.gresource.xml', source_dir: 'data', c_name: 'paint_icons')
  settings_picture = gnome.compile_resources('settings-picture', 'data/settings.gresource.xml', source_dir: 'data', c_name: 'settings_picture')
  computer_parts = gnome.compile_resources('computer-parts', 'data/parts.gresource.xml', source_dir: 'data', c_name: 'computer_parts')
  chess_art = gnome.compile_resources('chess-art', 'data/chess.gresource.xml', source_dir: 'data', c_name: 'chess_art')
  game = ['src/play.vala']
  # libxcrypt: Settings hashes a new password before AccountsService sees it
  crypt = meson.get_compiler('c').find_library('crypt')
  # Each program lists its sources and icon, then any extra libraries and dependencies.
  foreach p : [['crimson-calculator', ['src/calculator.vala'], 'calculator', [calculator_model]],
               ['crimson-clock', ['src/clock.vala'], 'clock', [clock]],
               ['crimson-notes', ['src/notes.vala', 'src/notepaper.vala'], 'notes', [notes]],
               ['crimson-voice-memos', ['src/voicememos.vala', 'src/capturedeck.vala', 'src/cassette.vala'], 'voicememos', [memos, times]],
               ['crimson-image-viewer', ['src/imageviewer.vala'], 'imageviewer', [images, helpers]],
               ['crimson-paint', ['src/paint.vala', 'src/paintwheel.vala', 'src/paintdocument.vala', paint_icons], 'paint'],
               ['crimson-camera', ['src/camera.vala', 'src/capturedeck.vala'], 'camera', [capture, times]],
               ['crimson-screenshot', ['src/screenshot.vala', 'src/capture.vala', 'src/capturedeck.vala'], 'screenshot', [capture]],
               ['crimson-screen-recorder', ['src/screenrecorder.vala', 'src/capture.vala', 'src/capturedeck.vala'], 'recorder', [capture, times]],
               ['crimson-calendar', ['src/calendar.vala'], 'calendar', [calendar, times]],
               ['crimson-breaker', ['src/breaker.vala', 'src/breaker-model.vala', 'src/breaker-art.vala'] + game, 'breaker', [scores]],
               ['crimson-minefield', ['src/minefield.vala', 'src/minefield-model.vala'] + game, 'minefield'],
               ['crimson-pong', ['src/pong.vala', game_pictures] + game, 'pong', [games, scores]],
               ['crimson-blocks', ['src/blocks.vala', blocks_music] + game, 'blocks', [games, scores]],
               ['crimson-chess', [chess_model, 'src/chess.vala', 'src/chesspanel.vala', chess_art] + game, 'chess', [scores]],
               ['crimson-mahjongg', ['src/mahjongg.vala', game_pictures] + game, 'mahjongg', [games, scores]],
               ['crimson-gems', ['src/gems.vala'] + game, 'gems', [games, scores]],
               ['crimson-task-manager', ['src/taskmanager.vala', 'src/specificationspage.vala', 'src/gauge.vala', computer_parts], 'taskmgr', [specs, system_model, disks, helpers]],
               ['crimson-settings', ['src/settings.vala', 'src/settings-snapshot.vala', 'src/settings-audio.vala', 'src/settings-time.vala', 'src/settings-panels.vala', 'src/settings-rows.vala', 'src/settings-pictures.vala', 'src/settings-power.vala', 'src/settings-applications.vala', 'src/settings-diagnostics.vala', 'src/settings-region.vala', 'src/settings-devices.vala', 'src/settings-vpn.vala', 'src/vpnservice.vala', 'src/settings-system.vala', 'src/settings-about.vala', 'src/settings-users.vala', 'src/settings-displays.vala', 'src/displayarrange.vala', 'src/settings-tablet.vala', 'src/settings-online.vala', 'src/settings-updates.vala', 'src/settings-themes.vala', settings_picture], 'settings', [scores, system_model, times, vpn, messenger, helpers], nettle + [crypt]],
               ['crimson-disks', ['src/diskswindow.vala', 'src/gauge.vala'], 'disks', [disks, helpers]],
               ['crimson-unpack', ['src/unpack.vala', 'src/zipper.vala'], 'unpack', unpack_libs, [archive]],
               ['crimson-backup', ['src/backuprestorewindow.vala', 'src/backup.vala', 'src/gauge.vala'], 'backup', [backup_model, disks, times]]]
    executable(p[0], common, p[1], link_with: shared + p.get(3, []),
      dependencies: core + [gtk, posix] + pixbuf + p.get(4, []), install: true)
    install_data(p[0] + '.desktop', install_dir: get_option('datadir') / 'applications')
    install_data('../assets/apps' / p[2] + '.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
      rename: p[0] + '.png')
  endforeach
  # Terminal, on VTE (GNOME's terminal widget, LGPL-3.0-or-later): Arch's vte4
  vte = dependency('vte-2.91-gtk4', version: '>= 0.76')
  executable('crimson-terminal', common, 'src/terminal.vala', link_with: shared + [terminal], dependencies: core + [gtk, posix, vte] + pixbuf, install: true)
  install_data('crimson-terminal.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('../assets/apps/terminal.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-terminal.png')
  # Files, on GIO (GLib's files, drives and network folders)
  # the view switcher's icons, drawn on the line-icon grid (DESIGN.md, "Line icons"): no theme has a columns view
  files_icons = gnome.compile_resources('files-icons', 'data/files.gresource.xml', source_dir: 'data', c_name: 'files_icons')
  navkeys = configure_file(input: '../crimson-gtk/navkeys.vala', output: 'crimson-navkeys.vala', copy: true)
  taskprogress = configure_file(input: '../crimson-gtk/taskprogress.vala', output: 'crimson-taskprogress.vala', copy: true)
  executable('crimson-files', common, taskprogress, navkeys, 'src/files.vala', 'src/fileswindow.vala', 'src/filesdialogs.vala', 'src/filespreview.vala', 'src/filesthumbs.vala',
    files_icons,
    link_with: shared + [file_model, sheets_model, slides_model] + writer_libs, dependencies: office_deps + [gtk, posix] + pixbuf, install: true)
  install_data('crimson-files.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('../assets/apps/files.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-files.png')
  # The file chooser: Open, Save and uploads for every program, as the desktop portal's own backend (D-Bus starts it)
  executable('crimson-file-chooser', common, 'src/filechooser.vala', 'src/filechooserwindow.vala', 'src/filesthumbs.vala',
    link_with: shared + [chooser_model, file_model], dependencies: core + [gtk, dependency('gtk4-wayland'), posix] + pixbuf, install: true)
  install_data('crimson-file-chooser.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('data/portal/crimson.portal', install_dir: get_option('datadir') / 'xdg-desktop-portal' / 'portals')
  configure_file(input: 'data/portal/org.freedesktop.impl.portal.desktop.crimson.service.in',
    output: 'org.freedesktop.impl.portal.desktop.crimson.service', configuration: {'bindir': get_option('prefix') / get_option('bindir')},
    install_dir: get_option('datadir') / 'dbus-1' / 'services')
  # The print prompt for every program that asks the portal, the same way
  executable('crimson-print', common, print_prompt, 'src/print.vala', 'src/printterms.vala',
    link_with: shared, dependencies: core + [gtk, dependency('gtk4-wayland'), dependency('gio-unix-2.0'), posix] + pixbuf, install: true)
  install_data('crimson-print.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('data/portal/crimson-print.portal', install_dir: get_option('datadir') / 'xdg-desktop-portal' / 'portals')
  configure_file(input: 'data/portal/org.freedesktop.impl.portal.desktop.crimson_print.service.in',
    output: 'org.freedesktop.impl.portal.desktop.crimson_print.service', configuration: {'bindir': get_option('prefix') / get_option('bindir')},
    install_dir: get_option('datadir') / 'dbus-1' / 'services')
  # The shell's panels: Quick Settings, notifications, the clock's calendar, the clipboard history, the emoji and
  # Ctrl+Alt+Delete's menu (the shell starts them; redstar-comp and redstar-wm put them above the taskbar)
  emoji_list = gnome.compile_resources('emoji-list', 'data/emoji.gresource.xml', source_dir: 'data', c_name: 'emoji_list')
  executable('crimson-panels', common, 'src/panels.vala', 'src/emojipanel.vala', emoji_list, link_with: shared + [panels, calendar, times], dependencies: core + [gtk, dependency('gio-unix-2.0'), posix] + pixbuf,
    install: true)
  # the administrator password prompt: the session's polkit authentication agent (libpolkit-agent-1, polkit's own)
  executable('crimson-polkit-agent', common, 'src/polkitagent.vala',
    link_with: shared, dependencies: core + [gtk, posix, dependency('polkit-gobject-1'), dependency('polkit-agent-1')],
    c_args: ['-DPOLKIT_AGENT_I_KNOW_API_IS_SUBJECT_TO_CHANGE'], install: true)
  # Studio, the native office suite's front door
  executable('crimson-studio', common, 'src/studio.vala', link_with: shared + [studio], dependencies: core + [gtk], install: true)
  install_data('crimson-studio.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('../assets/apps/studio.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-studio.png')
  # Welcome, the first-run tour (its choices are the shell's, made through it)
  executable('crimson-welcome', common, 'src/welcome.vala', 'src/shortcuts.vala', link_with: shared + [windows, file_model, disks], dependencies: core + [gtk], install: true)
  # Wallpapers: online (Wallhaven, Openverse, over libsoup) and your own; the wallpaper itself is the shell's
  # (and the wallpapers that follow the accent, as the desktop shows them)
  wallpaper_view = configure_file(input: '../crimson-gtk/wallpaper.vala', output: 'wallpaper-view.vala', copy: true)
  accentpicture = configure_file(input: '../crimson-gtk/accentpicture.vala', output: 'accentpicture.vala', copy: true)
  executable('crimson-wallpaper', common, accentpicture, wallpaper_view, 'src/wallpaper.vala', link_with: shared + [wallpaper], dependencies: core + [gtk, dependency('libsoup-3.0')] + pixbuf,
    install: true)
  install_data('crimson-wallpaper.desktop', install_dir: get_option('datadir') / 'applications')
  # Messenger: Crimson Banner's own network, computer to computer over Yggdrasil (packaging/network), sealed with
  # GNU Nettle; it runs in the background from sign-in, to receive and to hold messages for contacts who are away
  executable('crimson-messenger', common, 'src/messenger.vala', link_with: shared + [messenger, helpers], dependencies: core + nettle + [gtk], install: true)
  install_data('crimson-messenger.desktop', install_dir: get_option('datadir') / 'applications')
  # Video, on GStreamer (playbin; GTK 4's own video sink when gst-plugin-gtk4 is installed, else an appsink); its
  # thumbnails made by itself (crimson-video --thumbnail), into the freedesktop.org thumbnail cache
  gst = [dependency('gstreamer-1.0', version: '>= 1.20'), dependency('gstreamer-app-1.0'), dependency('gstreamer-video-1.0')]
  video = executable('crimson-video', common, 'src/video.vala', 'src/videoplayer.vala', 'src/dvdplayer.vala', 'src/videothumbs.vala', link_with: shared + [video_model, playback, times, helpers],
    dependencies: core + [gtk] + pixbuf + gst, install: true)
  dvd = executable('dvd-test', 'test/dvd.vala', 'src/videoplayer.vala', 'src/dvdplayer.vala', link_with: shared + [video_model, playback, times, helpers], dependencies: core + [gtk] + gst)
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
  executable('crimson-writer', common, print_prompt, models_client, 'src/writerview.vala', 'src/writerrevise.vala', 'src/writer.vala',
    link_with: shared + [times, revise_model] + writer_libs, dependencies: revise_deps + [gtk, dependency('libspelling-1')] + pixbuf,
    install: true)
  install_data('crimson-writer.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('../assets/apps/writer.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-writer.png')
  install_data('crimson-writer.xml', install_dir: get_option('datadir') / 'mime/packages')
  # Slides: native GTK editor, its own files .cbslides (.rsslides before, still opened).
  executable('crimson-slides', common, 'src/office.vala', 'src/slidesrender.vala', 'src/slides.vala',
    link_with: shared + slides_libs, dependencies: office_deps + [gtk] + pixbuf, install: true)
  install_data('crimson-slides.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('../assets/apps/slides.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-slides.png')
  install_data('crimson-slides.xml', install_dir: get_option('datadir') / 'mime/packages')
  # Sheets: native GTK spreadsheet editor, for XLSX, CSV and TSV, and opening ODS.
  executable('crimson-sheets', common, 'src/office.vala', 'src/sheetsgrid.vala', 'src/sheetschart.vala', 'src/sheets.vala',
    link_with: shared + sheets_libs, dependencies: office_deps + [gtk] + pixbuf, install: true)
  install_data('crimson-sheets.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('../assets/apps/sheets.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-sheets.png')
  # Music: albums from the Music folder, podcasts, audio CDs; GStreamer for the sound, libsoup for the feeds
  executable('crimson-music', common, 'src/musicparts.vala', 'src/mpris.vala', 'src/music.vala',
    link_with: shared + [music, playback, times, helpers], dependencies: core + [xml, gtk, dependency('libsoup-3.0'), dependency('gstreamer-1.0', version: '>= 1.20'), dependency('gstreamer-pbutils-1.0')] + pixbuf,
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
