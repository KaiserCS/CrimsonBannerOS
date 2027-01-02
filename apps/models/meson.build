# SPDX-License-Identifier: GPL-3.0-or-later
# Models: local GGUF models, downloaded or added, asked on this computer (README.md, PLAN.md). The window is Vala and
# GTK 4 on Crimson Banner's GTK theme (crimson-gtk/); the helper it drives, crimson-models-helper, is Python's
# standard library over engine.py. Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib meson ninja python
project('crimson-models', ['vala', 'c'], version: '0.2.1', license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

cc = meson.get_compiler('c')
base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), cc.find_library('m', required: false)]

# the volume, as the desktop and Settings reach it. -Dtree: a detached checkout compiles its own copy.
if get_option('tree') == '../..'
  crimson_core = subproject('crimson-core')
  base += crimson_core.get_variable('sound_dep')
else
  staged = []
  foreach module : ['commands', 'sound']
    staged += configure_file(input: get_option('tree') / 'crimson-core/' + module + '.vala', output: 'core-' + module + '.vala', copy: true)
  endforeach
  base += declare_dependency(link_with: static_library('models-sound', staged,
    dependencies: base + [dependency('gio-unix-2.0'), meson.get_compiler('vala').find_library('posix')]))
endif

# the helper's client (shared with Planner) and the library with its words: no GTK, so the tests run anywhere
forecast = configure_file(input: get_option('tree') / 'apps/weather/src/forecast.vala', output: 'weather-forecast.vala', copy: true)
alerts = configure_file(input: get_option('tree') / 'apps/weather/src/alerts.vala', output: 'weather-alerts.vala', copy: true)
model = [forecast, alerts] + files('client/helper.vala', 'src/library.vala', 'src/assistant.vala', 'src/desktop.vala', 'src/system.vala', 'src/speech.vala')
unit = executable('models-unit', model, 'test/unit.vala', 'test/system.vala', dependencies: base)
test('discover read, each model once, the sentences, answers kept in memory', unit)

python = find_program('python3', required: false)
if python.found()
  test('Kokoro voice files and spoken text', python, args: ['-B', meson.current_source_dir() / 'test_voice.py'],
    workdir: meson.current_source_dir())
  # alone: it checks that no socket folder is left in /tmp, where the test below makes its own
  test('the helper against a stand-in llama-server', python, args: ['-B', meson.current_source_dir() / 'test_helper.py'],
    workdir: meson.current_source_dir(), timeout: 120, is_parallel: false)
  test('downloads, imports and the sandbox', python, args: ['-B', meson.current_source_dir() / 'test_models.py'],
    workdir: meson.current_source_dir())
endif

# the helper: Python's standard library, installed beside its catalogue, run by a two-line wrapper
libdir = get_option('prefix') / 'lib' / 'crimson-models'
install_data('engine.py', 'helper.py', 'project_guide.py', 'guide_readings.py', 'catalog.json', 'voice-requirements.txt', install_dir: libdir)
wrapper = configure_file(output: 'crimson-models-helper', configuration: {'LIBDIR': libdir},
  input: 'crimson-models-helper.in')
install_data('voice.py', rename: 'crimson-models-voice', install_dir: get_option('bindir'), install_mode: 'rwxr-xr-x')
install_data(wrapper, install_dir: get_option('bindir'), install_mode: 'rwxr-xr-x')

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.14')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  tree = get_option('tree')
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  executable('crimson-models', model, theme, theme_resources, 'client/answer.vala', 'src/downloads.vala',
    'src/library-page.vala', 'src/conversations.vala', 'src/ask-page.vala', 'src/assistant-page.vala', 'src/microphone.vala', 'src/window.vala', 'src/main.vala',
    dependencies: base + [gtk], install: true)
  install_data('crimson-models.desktop', 'crimson-assistant.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-models.png')
  install_data('assistant.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-assistant.png')
endif
