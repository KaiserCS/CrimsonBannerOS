# SPDX-License-Identifier: GPL-3.0-or-later
# Folio: read, comment on, fill in, sign, redact and arrange PDFs (README.md). Vala and GTK 4 on Crimson Banner's GTK theme
# (crimson-gtk/), Poppler to read them and qpdf to write them.
# Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib poppler-glib qpdf bubblewrap meson ninja
project('crimson-folio', ['vala', 'c'], version: '1.0.0', license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

glib = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'), dependency('gio-unix-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), dependency('cairo'), meson.get_compiler('c').find_library('m', required: false)]
base = glib + [dependency('pangocairo'), dependency('gdk-pixbuf-2.0')]
extra = ['--pkg=posix', '--vapidir=' + meson.current_source_dir() / 'vapi', '--pkg=folio-c']

# the half that touches PDFs, run on its own inside bubblewrap
reader = executable('crimson-folio-reader', 'src/reader-main.vala', dependencies: glib + dependency('poppler-glib', version: '>= 22.02'),
  vala_args: extra + ['--pkg=folio-poppler'], install: true, install_dir: get_option('prefix') / 'lib/crimson-folio')

# the document, its marks, form, pages and undo, and how it's read and written: no GTK, so the tests run anywhere
model = files('src/tools.vala', 'src/objects.vala', 'src/model.vala', 'src/source.vala', 'src/drawing.vala', 'src/writer.vala', 'src/make.vala', 'src/example.vala')

unit = executable('folio-unit', model, 'test/unit.vala', dependencies: base, vala_args: extra)
test('marks, forms, pages, undo, and reading, writing and redacting PDFs', unit, depends: reader, timeout: 240,
  env: ['CRIMSON_FOLIO_READER=' + reader.full_path()])

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.12')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  tree = get_option('tree')
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  # and its print prompt
  theme_print = configure_file(input: tree / 'crimson-gtk/print.vala', output: 'crimson-print.vala', copy: true)
  # the printers themselves are crimson-core's. -Dtree: a detached checkout compiles its own copy.
  if tree == '../..'
    crimson_core = subproject('crimson-core')
    printing = crimson_core.get_variable('printing_dep')
  else
    core_printing = []
    foreach module : ['commands', 'printing']
      core_printing += configure_file(input: tree / 'crimson-core' / module + '.vala', output: 'core-' + module + '.vala', copy: true)
    endforeach
    printing = declare_dependency(sources: core_printing, dependencies: [dependency('gio-unix-2.0'), meson.get_compiler('vala').find_library('posix')])
  endif
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  executable('crimson-folio', model, theme, theme_print, theme_resources, 'src/view.vala', 'src/thumbs.vala', 'src/parts.vala',
    'src/files.vala', 'src/dialogs.vala', 'src/sidebar.vala', 'src/document.vala', 'src/window.vala', 'src/main.vala', dependencies: base + [gtk, printing], vala_args: extra, install: true)
  install_data('crimson-folio.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-folio.png')
endif
