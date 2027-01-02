# SPDX-License-Identifier: GPL-3.0-or-later
# The Crimson Banner desktop in Vala and GTK 4. The session's services (session/), the desktop's own code without
# GTK, tested against its settings files and redstar-comp's lines (test/); the shell's D-Bus description (data/); and
# crimson-shell (src/): the desktop, the taskbar, Start, Task View and the rest, the session at the login screen
# (packaging/redstaros-session).
# Arch / CachyOS: sudo pacman -S --needed vala glib2 json-glib gtk4 meson ninja
project('crimson-shell', ['vala', 'c'], version: files('../VERSION'), license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 1.1')

base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('gio-unix-2.0'), dependency('json-glib-1.0', version: '>= 1.6'),
        meson.get_compiler('vala').find_library('posix'), meson.get_compiler('c').find_library('m', required: false)]

# the holidays Calendar shows, for Start's Calendar tile (utilities/src/holidays.vala, shared as the theme is)
holidays = configure_file(input: '../utilities/src/holidays.vala', output: 'holidays.vala', copy: true)
# Weather's forecast in words, for Start's Weather tile (apps/weather/src/forecast.vala: no GTK, no network)
forecast = configure_file(input: '../apps/weather/src/forecast.vala', output: 'weather-forecast.vala', copy: true)
# Daily Quotes' choice of the day's quotation, for its tile (apps/quotes/src/quotes.vala: no GTK, no network)
quotes = configure_file(input: '../apps/quotes/src/quotes.vala', output: 'daily-quotes.vala', copy: true)
# theme packs, for the accents they may have (crimson-gtk/themepack.vala: GLib only)
themepack = configure_file(input: '../crimson-gtk/themepack.vala', output: 'themepack.vala', copy: true)
# Settings' pages and settings, for Start's search
settingsindex = configure_file(input: '../crimson-gtk/settingsindex.vala', output: 'settingsindex.vala', copy: true)
# the people and folders on a Windows drive, for importing their browsers' bookmarks (Welcome copies their files)
windowsdrive = configure_file(input: '../utilities/src/windowsdrive.vala', output: 'windowsdrive.vala', copy: true)
# where the wallpapers are installed (session/paths.vala)
add_project_arguments('-DCRIMSON_DATADIR="' + (get_option('prefix') / get_option('datadir')) + '"', language: 'c')
install_subdir('../assets/wallpapers', install_dir: get_option('datadir') / 'backgrounds' / 'crimson-banner', strip_directory: true)
# the account pictures to choose from, and beside them the default one (Settings → Account)
install_subdir('../assets/avatars', install_dir: get_option('datadir') / 'crimson-banner' / 'avatars', strip_directory: true)
install_data('../assets/avatar.png', install_dir: get_option('datadir') / 'crimson-banner')
# an administrator's password for turning a child's account back (SetAccountType)
install_data('data/org.redstaros.shell.policy', install_dir: get_option('datadir') / 'polkit-1' / 'actions')

# Compile the session code once. A focused test needs only its services and
# their prerequisites. The GTK shell links the same libraries as the tests.
prefs = static_library('session-preferences', 'session/paths.vala', 'session/settings.vala',
  'session/taskbaredge.vala', dependencies: base)
programs = static_library('session-apps', settingsindex, 'session/apps.vala', 'session/search.vala',
  'session/autostart.vala', 'session/defaultapps.vala', 'session/windowsprogram.vala',
  link_with: prefs, dependencies: base)
crimson_core = subproject('crimson-core')
runner = crimson_core.get_variable('commands_dep')
updates = crimson_core.get_variable('updates_dep')
wifi = crimson_core.get_variable('wifi_dep')
sound = crimson_core.get_variable('sound_dep')
devices = static_library('session-devices', 'session/status.vala', 'session/soundvolume.vala',
  'session/keyboardlight.vala',
  'session/tablet.vala', 'session/nightlight.vala', link_with: prefs, dependencies: base + [sound, wifi])
windows = static_library('session-windows', 'session/windows.vala', 'session/desktops.vala',
  'session/comp.vala', 'session/switching.vala', 'session/idle.vala', 'session/cliphistory.vala',
  link_with: [prefs, devices], dependencies: base)
taskbar = static_library('session-taskbar', 'session/tasks.vala', 'session/taskprogress.vala',
  'session/notifications.vala', 'session/tray.vala',
  link_with: [prefs, programs, devices, windows], dependencies: base)
desktop = static_library('session-desktop', 'session/layout.vala', 'session/fileops.vala',
  'session/drives.vala', 'session/background.vala', link_with: prefs, dependencies: base + [updates])
recent = static_library('session-recent', 'session/recent.vala', 'session/jumplist.vala',
  link_with: prefs, dependencies: base)
tiles = static_library('session-tiles', holidays, forecast, quotes, 'session/tiles.vala',
  'session/live.vala', link_with: [prefs, recent], dependencies: base)
browser = static_library('session-browser', windowsdrive, 'session/browserdata.vala',
  'session/browserimport.vala', 'session/diagnostics.vala', link_with: prefs, dependencies: base)
appearance = static_library('session-appearance', 'session/sessionenv.vala', 'session/lookandfeel.vala',
  'session/sounds.vala', link_with: prefs, dependencies: base + [sound])
icons = static_library('session-icons', 'session/icontiles.vala',
  link_with: [prefs, programs, appearance], dependencies: base)
services = static_library('session-services', 'session/lockpassword.vala', 'session/net.vala',
  'session/vpn.vala', 'session/netaddr.c', link_with: prefs, dependencies: base)
settings = static_library('session-settings', themepack, 'session/shellsettings.vala',
  link_with: [prefs, programs, devices, browser, services], dependencies: base)

# Only the taskbar tests need to send application progress as well as receive it.
taskprogress = configure_file(input: '../crimson-gtk/taskprogress.vala', output: 'crimson-taskprogress.vala', copy: true)
support = static_library('shell-test-support', 'test/support.vala', dependencies: base)
test_env = {
  'SHELL_FIXTURES': meson.current_source_dir() / 'test' / 'fixtures',
  'SHELL_DATA': meson.current_source_dir() / 'data',
  'CRIMSON_WALLPAPERS': meson.current_source_dir() / '..' / 'assets' / 'wallpapers',
}
foreach group : [
    ['apps', [programs]],
    ['windows', [devices, windows]],
    ['taskbar', [programs, devices, windows, taskbar], [taskprogress]],
    ['desktop', [desktop]],
    ['tiles', [recent, tiles]],
    ['browser', [browser]],
    ['appearance', [programs, appearance, icons]],
    ['services', [devices, recent, appearance, services]],
    ['settings', [programs, devices, windows, browser, appearance, services, settings]],
  ]
  name = group[0]
  unit = executable('shell-' + name + '-unit', 'test/' + name + '-unit.vala', group.get(2, []),
    link_with: [support, prefs] + group[1], dependencies: base + (name == 'desktop' ? [updates] : []))
  test('Shell ' + name, unit, suite: name, env: test_env, protocol: 'tap')
endforeach

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.14')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in (copied: Meson's Vala won't compile a source from outside the project)
  theme = configure_file(input: '../crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  # the wallpapers that follow the accent, as Wallpapers shows them too
  wallpaper_view = configure_file(input: '../crimson-gtk/wallpaper.vala', output: 'wallpaper-view.vala', copy: true)
  accentpicture = configure_file(input: '../crimson-gtk/accentpicture.vala', output: 'accentpicture.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', '../crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: '../crimson-gtk/data', c_name: 'crimson_gtk')
  # our apps' pictures and the default avatar (data/shell.gresource.xml)
  pictures = gnome.compile_resources('shell-resources', 'data/shell.gresource.xml',
    source_dir: ['../assets/apps', '../assets'], c_name: 'shell')
  built = configure_file(input: 'src/built.vala.in', output: 'built.vala', configuration: {'VERSION': meson.project_version()})
  # the painted skies, shared with Weather's own window
  skyart = configure_file(input: '../apps/weather/src/skyart.vala', output: 'weather-skyart.vala', copy: true)
  gauge = configure_file(input: '../utilities/src/gauge.vala', output: 'gauge.vala', copy: true)
  # Weather's kept alerts, for the taskbar's assistant (no GTK, no network)
  alerts = configure_file(input: '../apps/weather/src/alerts.vala', output: 'weather-alerts.vala', copy: true)
  # The optional Models app provides the helper at runtime. Keep recording, voice preferences
  # and desktop requests identical in both interfaces.
  voice = [alerts]
  foreach part : ['client/helper', 'src/assistant', 'src/desktop', 'src/system', 'src/speech', 'src/microphone']
    voice += configure_file(input: '../apps/models/' + part + '.vala', output: 'models-' + part.split('/')[1] + '.vala', copy: true)
  endforeach
  executable('crimson-shell', voice, 'src/voice.vala', 'src/wake.vala', gauge, skyart, theme, accentpicture, wallpaper_view, theme_resources, pictures, built,
    'src/main.vala', 'src/look.vala', 'src/desktop.vala', 'src/taskbar.vala', 'src/taskrow.vala', 'src/start.vala', 'src/service.vala',
    'src/tasklight.vala', 'src/switcher.vala', 'src/taskview.vala', 'src/notify.vala', 'src/tiles.vala', 'src/notetile.vala', 'src/tileart.vala', 'src/stationarytile.vala', 'src/tray.vala', 'src/touch.vala', 'src/lock.vala', 'src/snapassist.vala', 'src/windowpicture.vala', 'src/windowcard.vala', 'src/desktoptray.vala', 'src/sign.vala', 'src/icontiles.vala', 'src/drives.vala', 'src/background.vala', 'src/pam.c',
    link_with: [prefs, programs, devices, windows, taskbar, desktop, recent, tiles,
                browser, appearance, icons, services, settings],
    dependencies: base + [updates, sound, gtk, meson.get_compiler('c').find_library('dl', required: false)], install: true)
  # test/in-session.sh's key presser (Alt+Tab held, Super+Tab): a virtual keyboard of our own, not installed
  executable('keys', 'test/keys.c', dependencies: [dependency('wayland-client'), dependency('xkbcommon')])
endif
