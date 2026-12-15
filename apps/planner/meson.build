# SPDX-License-Identifier: GPL-3.0-or-later
# Planner: the advisory Economic Planning Algorithm (README.md). Vala and GTK 4 on Crimson Banner's GTK theme
# (crimson-gtk/). Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib meson ninja
project('crimson-planner', ['vala', 'c'], version: '2.1.0', license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

cc = meson.get_compiler('c')
base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), cc.find_library('m', required: false)]

# the plan, its ledger and its arithmetic: no GTK, so the tests run anywhere
model = files('src/plan.vala', 'src/ledger.vala', 'src/engine.vala', 'src/decisions.vala', 'src/csv.vala',
              'src/example.vala')

model += [configure_file(input: get_option('tree') / 'apps/exchange/quota.vala', output: 'quota.vala', copy: true)]

unit = executable('planner-unit', model, 'test/unit.vala', dependencies: base)
test('the arithmetic, the ledger, decisions, the files and the earlier Planner\'s plans', unit,
  env: ['PLANNER_TEST_DIR=' + meson.current_source_dir() / 'test'])

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.12')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  tree = get_option('tree')
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  executable('crimson-planner', model, theme, theme_resources, 'src/parts.vala', 'src/window.vala', 'src/simple.vala',
    'src/main.vala', dependencies: base + [gtk], install: true)
  install_data('crimson-planner.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-planner.png')
endif
