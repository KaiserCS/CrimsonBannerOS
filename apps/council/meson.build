# SPDX-License-Identifier: GPL-3.0-or-later
# Council: meetings and decisions for an organisation, as its own adopted rules say (README.md). Vala and GTK 4 on
# Crimson Banner's GTK theme (crimson-gtk/). Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib meson ninja
project('crimson-council', ['vala', 'c'], version: '1.1.0', license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

cc = meson.get_compiler('c')
base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), dependency('cairo'), dependency('pangocairo'),
        cc.find_library('m', required: false)]

# the records, the rules and the minutes: no GTK, so the tests run anywhere
model = files('src/model.vala', 'src/rules.vala', 'src/organization.vala', 'src/imports.vala', 'src/minutes.vala',
                'src/example.vala', 'src/local.vala')

model += [configure_file(input: get_option('tree') / 'apps/exchange/quota.vala', output: 'quota.vala', copy: true)]
# signed requests from Resources and decisions sent back (records.vala), and the detached signing they use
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
  records = declare_dependency(link_with: static_library('council-records', staged, dependencies: base))
endif

unit = executable('council-unit', model, 'test/unit.vala', dependencies: base + [records])
test('rules, votes, decisions, minutes, the audit chain and the file', unit)

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.12')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  tree = get_option('tree')
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  # Models' helper client (LOCAL-AI-PLAN.md, "Council"), copied as the theme is; Models itself is only needed at run time
  models_client = []
  foreach f : ['helper', 'answer', 'picker']
    models_client += configure_file(input: tree / 'apps/models/client' / f + '.vala', output: 'models-' + f + '.vala', copy: true)
  endforeach
  review = configure_file(input: tree / 'apps/exchange/review.vala', output: 'review.vala', copy: true)
  save_warning = configure_file(input: tree / 'apps/exchange/save-warning.vala', output: 'save-warning.vala', copy: true)
  app = executable('crimson-council', model, save_warning, review, theme, theme_resources, models_client, 'src/window.vala', 'src/local-panel.vala',
    'src/main.vala',
    dependencies: base + [records, gtk], install: true)
  open_test = configure_file(input: tree / 'apps/exchange/test-open.sh', output: 'test-open.sh', copy: true)
  test('private diagnostics on failed open', find_program('sh'), args: [open_test, app])
  install_data('crimson-council.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-council.png')
endif
