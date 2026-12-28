# SPDX-License-Identifier: GPL-3.0-or-later
# People's Archive: free books from public archives, kept on a shelf of your own and read in a quiet reading room
# (README.md). Vala and GTK 4 on Crimson Banner's GTK theme (crimson-gtk/).
# Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib libsoup3 libxml2 libarchive meson ninja
project('crimson-archive', ['vala', 'c'], version: '2.1.0', license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

cc = meson.get_compiler('c')
base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), dependency('libsoup-3.0'), dependency('libxml-2.0'),
        dependency('libarchive'), meson.get_compiler('vala').find_library('posix'), cc.find_library('m', required: false)]

# books, the shelf and the sources: no GTK, so the tests run anywhere
model = files('src/book.vala', 'src/xhtml.vala', 'src/library.vala', 'src/samples.vala', 'src/sources.vala', 'src/prolewiki.vala',
              'src/wikitext.vala', 'src/passage.vala')

unit = executable('archive-unit', model, 'test/unit.vala', dependencies: base)
test('books, the shelf and the sources (through a stand-in server)', unit, timeout: 120)

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.12')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  tree = get_option('tree')
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  # Models' helper client (Summarise: LOCAL-AI-PLAN.md), copied as the theme is; Models itself is only needed at run time
  models_client = []
  foreach f : ['helper', 'answer', 'picker']
    models_client += configure_file(input: tree / 'apps/models/client' / f + '.vala', output: 'models-' + f + '.vala', copy: true)
  endforeach
  executable('crimson-archive', model, theme, theme_resources, models_client, 'src/window.vala', 'src/reader.vala',
    'src/summarypanel.vala', 'src/main.vala',
    dependencies: base + [gtk], install: true)
  install_data('crimson-archive.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-archive.png')
endif
