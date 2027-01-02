# SPDX-License-Identifier: GPL-3.0-or-later
# Weather: forecasts for the places you follow, from Open-Meteo (README.md). Vala and GTK 4 on Crimson Banner's GTK
# theme (crimson-gtk/); the pictures drawn with cairo.
# Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib libsoup3 cairo meson ninja
project('crimson-weather', ['vala', 'c'], version: '1.0.0', license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

cc = meson.get_compiler('c')
base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), dependency('cairo'),
        cc.find_library('m', required: false)]

# one shared client for downloads, as the other apps get it. -Dtree: a detached checkout compiles its own copy.
if get_option('tree') == '../..'
  crimson_core = subproject('crimson-core', default_options: ['desktop_services=false', 'network=true'])
  base += crimson_core.get_variable('network_dep')
else
  network = configure_file(input: get_option('tree') / 'crimson-core/network.vala', output: 'core-network.vala', copy: true)
  base += declare_dependency(link_with: static_library('weather-network', network, dependencies: base + [dependency('libsoup-3.0')]))
endif

# the forecast, places, settings, the server and the pictures: no GTK, so the tests run anywhere
model = files('src/forecast.vala', 'src/places.vala', 'src/settings.vala', 'src/openmeteo.vala', 'src/alerts.vala',
              'src/nws.vala', 'src/sample.vala',
              'src/glyph.vala')

unit = executable('weather-unit', model, 'test/unit.vala', dependencies: base + [dependency('libsoup-3.0')])
test('forecasts, places, units, settings, pictures and the server (through a stand-in server)', unit, timeout: 60)

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.12')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  tree = get_option('tree')
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  executable('crimson-weather', model, theme, theme_resources, 'src/skyart.vala', 'src/station.vala', 'src/widgets.vala', 'src/window.vala', 'src/main.vala',
    dependencies: base + [gtk], install: true)
  install_data('crimson-weather.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-weather.png')
endif
