# SPDX-License-Identifier: GPL-3.0-or-later
# Atlas: maps of the world that work without the network (README.md). Vala and GTK 4 on Crimson Banner's GTK theme
# (crimson-gtk/); the maps drawn with cairo and their names with Pango.
# Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib libsoup3 cairo pango meson ninja
project('crimson-atlas', ['vala', 'c'], version: '2.2.0', license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

cc = meson.get_compiler('c')
base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), dependency('libsoup-3.0'), dependency('cairo'),
        cc.find_library('m', required: false)]

# map files, drawing, places and the download server: no GTK, so the tests run anywhere
model = files('src/mercator.vala', 'src/mapsforge.vala', 'src/overview.vala', 'src/writer.vala', 'src/sample.vala', 'src/places.vala',
              'src/useful.vala', 'src/linenames.vala',
              'src/nearby.vala', 'src/roads.vala', 'src/routing.vala', 'src/measure.vala', 'src/renderer.vala', 'src/mirror.vala')

unit = executable('atlas-unit', model, 'test/unit.vala', dependencies: base)
test('map files, tiles, places and the server (through a stand-in server)', unit, timeout: 120)

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.12')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  tree = get_option('tree')
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  executable('crimson-atlas', model, theme, theme_resources, 'src/symbols.vala', 'src/mappieces.vala', 'src/mapview.vala',
    'src/routepanel.vala', 'src/window.vala', 'src/main.vala',
    dependencies: base + [gtk, dependency('pangocairo')], install: true)
  install_data('crimson-atlas.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-atlas.png')
endif
