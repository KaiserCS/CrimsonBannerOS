# SPDX-License-Identifier: GPL-3.0-or-later
# Theater Mode: films, shows, music, pictures and the web from the couch (README.md). Vala and GTK 4 on Crimson Banner's
# GTK theme (crimson-gtk/), playing through the same GStreamer player as Video (utilities/) and showing pages with
# WebKitGTK and Crimson Online's ad blocker (browser/).
# Arch / CachyOS: sudo pacman -S --needed vala gtk4 webkitgtk-6.0 json-glib libsoup3 gstreamer gst-plugins-base-libs cairo pango meson ninja
project('crimson-theater', ['vala', 'c'], version: '0.3.1', license: 'GPL-3.0-or-later',
  default_options: ['c_std=gnu11', 'warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

cc = meson.get_compiler('c')
base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), meson.get_compiler('vala').find_library('posix'),
        cc.find_library('m', required: false)]
# (copied into the build: Meson's Vala won't compile a source from outside the project's folder)
tree = get_option('tree')
shared = []
foreach f : ['paths', 'modelhelpers', 'playbackmodel', 'videomodel', 'musicmodel', 'dvd']
  shared += configure_file(input: tree / 'utilities/src' / f + '.vala', output: 'utilities-' + f + '.vala', copy: true)
endforeach

# the library, the choices, the remote and the keyboard: no GTK, so the tests run anywhere
model = [shared, files('src/library.vala', 'src/store.vala', 'src/remote.vala', 'src/keys.vala', 'src/light.vala', 'src/icons.vala')]
unit = executable('theater-unit', model, 'test/unit.vala', dependencies: base)
test('films, shows, .nfo files, sites, choices, the remote and the keyboard', unit, args: files('data/sites.json'), timeout: 60)

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.14')
  webkit = dependency('webkitgtk-6.0', version: '>= 2.42')
  gst = [dependency('gstreamer-1.0', version: '>= 1.20'), dependency('gstreamer-app-1.0'), dependency('gstreamer-video-1.0')]
  gnome = import('gnome')
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  resources = gnome.compile_resources('theater-resources', 'data/theater.gresource.xml', source_dir: 'data', c_name: 'theater')
  # Video's player and Music's place on the session bus
  playing = []
  foreach f : ['videoplayer', 'dvdplayer', 'mpris']
    playing += configure_file(input: tree / 'utilities/src' / f + '.vala', output: 'utilities-' + f + '.vala', copy: true)
  endforeach
  # Crimson Online's ad blocker, bookmarks and address rules, and what it does about pages that crash
  online_src = tree / 'browser/src'
  online = files(online_src / 'store.c', online_src / 'util.c', online_src / 'adblock.c', online_src / 'filters.c')
  online_resources = gnome.compile_resources('online-resources', tree / 'browser/data/online.gresource.xml',
    source_dir: tree / 'browser/data', c_name: 'online')
  playback = configure_file(input: online_src / 'playback.vala', output: 'online-playback.vala', copy: true)
  # and what runs Cordon there, the blocker that comes with it. src/cordon.vala stands in for the rest of the browser
  cordon = []
  foreach f : ['ext-model', 'ext-turns', 'zip-read', 'ext-package', 'ext-ports', 'ext-frames', 'ext-shortcuts', 'ext-programs', 'ext-cookies', 'ext-requests',
      'ext-catalogue', 'extensions', 'cordon']
    cordon += configure_file(input: online_src / f + '.vala', output: 'online-' + f + '.vala', copy: true)
  endforeach
  face = 'NotoSans-ExtraCondensedBold.ttf'
  face_args = ['-DINSTALLED_FACE="@0@"'.format(get_option('prefix') / get_option('datadir') / 'crimson-theater' / face),
    '-DSOURCE_FACE="@0@"'.format(meson.current_source_dir() / 'data/fonts' / face)]
  # (by itself: fontconfig has no Vala bindings to look for)
  face_part = static_library('face', 'src/face.c', c_args: face_args, dependencies: [base[0], dependency('fontconfig')])
  executable('crimson-theater', model, theme, theme_resources, resources, playing, playback, cordon, online, online_resources, 'src/pad.c',
    'vapi/pad.vapi', files(tree / 'browser/vapi/online.vapi', tree / 'browser/vapi/webkit-more.vapi'),
    'src/look.vala', 'src/room.vala', 'src/marquee.vala', 'src/wall.vala', 'src/sheets.vala', 'src/keyboard.vala', 'src/screens.vala', 'src/pictures.vala', 'src/cordon.vala', 'src/couch.vala', 'src/pages.vala',
    'src/window.vala', 'src/sample.vala', 'src/main.vala',
    include_directories: include_directories('src', tree / 'browser/src'),
    dependencies: base + [gtk, webkit, dependency('libsoup-3.0'), dependency('cairo'), dependency('pangocairo'), dependency('gdk-pixbuf-2.0'),
      dependency('gio-unix-2.0')] + gst, link_with: face_part, install: true)
  # couch.js in a real page: hopping, scrolling, typing, choosing
  couch_test = executable('couch-test', 'test/couch.vala', resources, dependencies: base + [gtk, webkit])
  test('going round a web page with the arrows', couch_test, args: files('test/page.html'), timeout: 60)
  install_data('data/fonts' / face, 'data/fonts/OFL.txt', install_dir: get_option('datadir') / 'crimson-theater')
  install_data('crimson-theater.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-theater.png')
endif
