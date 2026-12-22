# Crimson Online: GTK 4 + WebKitGTK web browser (GPL-3.0-or-later). The window is Vala on Crimson Banner's GTK theme
# (crimson-gtk/); the blocker, the bookmarks and history file and the address bar's rules are C.
# Arch / CachyOS: sudo pacman -S --needed vala webkitgtk-6.0 gtk4 json-glib libsoup3 meson ninja
# For sound and video in pages (WebKit plays media through GStreamer): gst-plugins-good gst-plugins-bad gst-libav
project('redstar-online', ['vala', 'c'], version: files('../VERSION'), license: 'GPL-3.0-or-later',
  default_options: ['c_std=gnu11', 'warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

# Crimson Banner OS's version: the release in ../VERSION, and this build's full version from tools/version.sh
version_h = vcs_tag(input: 'version.h.in', output: 'version.h',
  command: ['sh', meson.current_source_dir() / '..' / 'tools' / 'version.sh'],
  fallback: meson.project_version())

glib = dependency('glib-2.0', version: '>= 2.74')
gio = dependency('gio-2.0')
gtk = dependency('gtk4', version: '>= 4.12')
webkit = dependency('webkitgtk-6.0', version: '>= 2.42')
json = dependency('json-glib-1.0', version: '>= 1.6')
soup = dependency('libsoup-3.0')
gst = dependency('gstreamer-1.0')     # only to check that WebKit's media plugins are there

gnome = import('gnome')
# the built-in starter filter list and the reader-view script, inside the program
resources = gnome.compile_resources('online-resources', 'data/online.gresource.xml',
  source_dir: 'data', c_name: 'online')

# the C parts, with more warnings than Vala's generated C can take
engine = static_library('online-engine', 'src/store.c', 'src/filters.c', 'src/adblock.c', 'src/util.c',
  dependencies: [glib, gio, webkit, json, soup], override_options: ['warning_level=2'])

# Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside the
# project's folder)
tree = get_option('tree')
theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
  source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')

vala = meson.get_compiler('vala')
executable('redstar-online',
  'src/app.vala', 'src/window.vala', 'src/rack.vala', 'src/tuner.vala', 'src/tab.vala', 'src/pages.vala', 'src/permissions.vala', 'src/downloads.vala',
  'src/playback.vala', 'src/selftest.vala', 'src/ext-model.vala', 'src/extensions.vala', 'src/extension-pages.vala', theme, theme_resources, resources, version_h,
  dependencies: [glib, gio, gtk, webkit, json, soup, gst, vala.find_library('posix'),
                 meson.get_compiler('c').find_library('m', required: false), vala.find_library('online', dirs: meson.current_source_dir() / 'vapi')],
  link_with: engine, include_directories: include_directories('src'),
  install: true)

unit = executable('online-unit', 'test/unit.c', 'src/adblock.c', 'src/util.c', dependencies: [glib])
store_test = executable('online-store-test', 'test/store-test.c', 'src/store.c', dependencies: [glib, gio, json])
ext_test = executable('online-ext-test', 'test/ext-test.vala', 'src/ext-model.vala', dependencies: [glib, gio, json, vala.find_library('posix')])
test('extensions: manifests, sites, choices and rules', ext_test, args: [meson.current_source_dir() / 'test/extensions'])
test('converter and address bar', unit)
test('bookmarks and history file', store_test)

install_data('data/org.redstaros.Online.desktop', install_dir: get_option('datadir') / 'applications')
