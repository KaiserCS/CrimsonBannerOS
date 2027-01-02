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
              'src/example.vala', 'src/trace.vala', 'src/local.vala', 'src/copilot.vala',
              'src/imports.vala', 'src/needs.vala', 'src/results.vala', 'src/scenario.vala', 'src/closing.vala')

# One linked record reader for the window, model and Resources round trip.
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
  records = declare_dependency(link_with: static_library('planner-records', staged, dependencies: base))
endif

model += [configure_file(input: get_option('tree') / 'apps/exchange/quota.vala', output: 'quota.vala', copy: true)]
# detached signatures, for the councils' signed reports and capacity files, and the councils' signed decisions on the
# plan's proposals (records.vala; copied as quota.vala is)
model += [configure_file(input: get_option('tree') / 'apps/exchange/imports.vala', output: 'exchange-imports.vala', copy: true),
          configure_file(input: get_option('tree') / 'apps/exchange/signed.vala', output: 'signed.vala', copy: true),
          configure_file(input: get_option('tree') / 'apps/exchange/records.vala', output: 'records.vala', copy: true)]

unit = executable('planner-unit', model, 'test/unit.vala', dependencies: base + [records])
test('the arithmetic, the ledger, decisions, the files and the earlier Planner\'s plans', unit,
  env: ['PLANNER_TEST_DIR=' + meson.current_source_dir() / 'test'])

# Models' helper client (Explain locally, a pilot: LOCAL-AI-PLAN.md), copied as quota.vala is; Models itself is only
# needed at run time, and only for that
models_client = configure_file(input: get_option('tree') / 'apps/models/client/helper.vala', output: 'models-helper.vala',
                               copy: true)
helper_client = executable('planner-helper-client', models_client, 'test/helper-client.vala', dependencies: base)
test('Models\' helper client, against a stand-in helper', helper_client,
  env: ['PLANNER_TEST_DIR=' + meson.current_source_dir() / 'test'], timeout: 120)

# Resources to Planner and back, where Resources is in the tree: its report and capacity files taken in, Planner's
# quotas read back (copies of its model, renamed so they don't meet Planner's own example.vala)
fs = import('fs')
res_src = get_option('tree') / 'apps/resources/src'
if fs.exists(res_src / 'requests.vala')
  res_model = []
  foreach f : ['store', 'commitments', 'stocktake', 'equipment', 'overview', 'period', 'requests', 'imports', 'example']
    res_model += [configure_file(input: res_src / f + '.vala', output: 'resources-' + f + '.vala', copy: true)]
  endforeach
  round_trip = executable('planner-resources', model, res_model, 'test/resources.vala', dependencies: base + [records])
  test('Resources to Planner and back', round_trip)
endif

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.12')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  tree = get_option('tree')
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  answer_sheet = configure_file(input: tree / 'apps/models/client/answer.vala', output: 'models-answer.vala', copy: true)
  review = configure_file(input: tree / 'apps/exchange/review.vala', output: 'review.vala', copy: true)
  save_warning = configure_file(input: tree / 'apps/exchange/save-warning.vala', output: 'save-warning.vala', copy: true)
  app = executable('crimson-planner', model, save_warning, review, theme, theme_resources, models_client, answer_sheet, 'src/parts.vala',
    'src/window.vala', 'src/simple.vala', 'src/explain.vala', 'src/local-panel.vala', 'src/copilot-page.vala', 'src/period-pages.vala', 'src/scenario-panel.vala',
    'src/main.vala',
    dependencies: base + [records, gtk], install: true)
  open_test = configure_file(input: tree / 'apps/exchange/test-open.sh', output: 'test-open.sh', copy: true)
  test('private diagnostics on failed open', find_program('sh'), args: [open_test, app])
  install_data('crimson-planner.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-planner.png')
endif
