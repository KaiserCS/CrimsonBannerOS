# SPDX-License-Identifier: GPL-3.0-or-later
# Resources: what a council has to plan with, kept as a ledger (README.md, RESOURCES-PLAN.md). Vala and GTK 4 on
# Crimson Banner's GTK theme (crimson-gtk/). Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib meson ninja
project('crimson-resources', ['vala', 'c'], version: '0.1.0', license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

cc = meson.get_compiler('c')
base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), cc.find_library('m', required: false)]

# the items, places and ledger, the stocktake, equipment and capacity, periods, requests and the Overview's words: no
# GTK, so the tests run anywhere
model = files('src/store.vala', 'src/trends.vala', 'src/commitments.vala', 'src/stocktake.vala', 'src/equipment.vala', 'src/overview.vala', 'src/period.vala',
              'src/requests.vala', 'src/imports.vala', 'src/example.vala')
# detached signatures for a closed period's files, and the signed requests and decisions exchanged with Council
# (apps/exchange, copied into the build as the theme is)
model += [configure_file(input: get_option('tree') / 'apps/exchange/imports.vala', output: 'exchange-imports.vala', copy: true),
          configure_file(input: get_option('tree') / 'apps/exchange/signed.vala', output: 'signed.vala', copy: true),
          configure_file(input: get_option('tree') / 'apps/exchange/records.vala', output: 'records.vala', copy: true)]

# One linked record reader for the window, the model and the tests.
# Keep -Dtree usable for a standalone checkout outside the source tree.
if get_option('tree') == '../..'
  crimson_core = subproject('crimson-core', default_options: ['desktop_services=false'])
  records = crimson_core.get_variable('documents_dep')
else
  staged = []
  foreach module : ['storage', 'errors', 'recovery', 'documents']
    staged += configure_file(input: get_option('tree') / 'crimson-core/' + module + '.vala',
      output: 'core-' + module + '.vala', copy: true)
  endforeach
  records = declare_dependency(link_with: static_library('resources-records', staged, dependencies: base))
endif

unit = executable('resources-unit', model, 'test/unit.vala', dependencies: base + [records])
test('stock, reversals, the ledger chain, Planner\'s figures, stocktakes, equipment, capacity, periods, quotas, requests, the Overview and the file', unit)

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.12')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  tree = get_option('tree')
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  review = configure_file(input: tree / 'apps/exchange/review.vala', output: 'review.vala', copy: true)
  save_warning = configure_file(input: tree / 'apps/exchange/save-warning.vala', output: 'save-warning.vala', copy: true)
  app = executable('crimson-resources', model, save_warning, review, theme, theme_resources, 'src/window.vala', 'src/commitment-panel.vala', 'src/main.vala',
    dependencies: base + [records, gtk], install: true)
  open_test = configure_file(input: tree / 'apps/exchange/test-open.sh', output: 'test-open.sh', copy: true)
  test('private diagnostics on failed open', find_program('sh'), args: [open_test, app])
  install_data('crimson-resources.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-resources.png')
endif
