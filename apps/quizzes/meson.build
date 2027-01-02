# SPDX-License-Identifier: GPL-3.0-or-later
# Quizzes: questions written once, then practised, presented and printed (README.md). Vala and GTK 4 on Crimson Banner's
# GTK theme (crimson-gtk/). Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib meson ninja
project('crimson-quizzes', ['vala', 'c'], version: '1.0.0', license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), dependency('cairo'), dependency('pangocairo')]

# the quiz, its file, the import, practice and the printed sheet: no GTK, so the tests run anywhere
model = files('src/model.vala', 'src/import.vala', 'src/practice.vala', 'src/sheet.vala', 'src/example.vala')
# the pages it prints on, shared with the suite's other apps (copied into the build: Meson's Vala won't compile a source
# from outside the project's folder)
model += [configure_file(input: get_option('tree') / 'apps/learning/pages.vala', output: 'pages.vala', copy: true)]

unit = executable('quizzes-unit', model, 'test/unit.vala', dependencies: base, vala_args: ['--pkg=posix'])
test('questions, the file, the import, practice and the sheet', unit)

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.12')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in, copied the same way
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
  executable('crimson-quizzes', model, theme, theme_print, theme_resources, 'src/present.vala', 'src/window.vala', 'src/main.vala',
    dependencies: base + [gtk, printing, meson.get_compiler('c').find_library('m', required: false)], install: true)
  install_data('crimson-quizzes.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('crimson-quizzes.xml', install_dir: get_option('datadir') / 'mime/packages')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-quizzes.png')
endif
