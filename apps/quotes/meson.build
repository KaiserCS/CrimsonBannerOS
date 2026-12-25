# SPDX-License-Identifier: GPL-3.0-or-later
# Daily Quotes: a quotation a day from the Marxist-Leninist tradition, shown at sign-in (README.md). Vala and GTK 4 on
# Crimson Banner's GTK theme (crimson-gtk/). Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib meson ninja
project('crimson-quotes', ['vala', 'c'], version: '1.1.0', license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

gnome = import('gnome')
base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), meson.get_compiler('c').find_library('m', required: false)]

# the quotations, whose day it is and starting at sign-in: no GTK, so the tests run anywhere
model = [files('src/quotes.vala', 'src/signin.vala')]
model += gnome.compile_resources('quotes-data', 'data/quotes.gresource.xml', source_dir: 'data', c_name: 'quotes_data')

unit = executable('quotes-unit', model, 'test/unit.vala', dependencies: base)
test('the quotations, a day\'s choice, copying and starting at sign-in', unit)

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.12')
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  tree = get_option('tree')
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  executable('crimson-quotes', model, theme, theme_resources, 'src/window.vala', 'src/main.vala',
    dependencies: base + [gtk], install: true)
  install_data('crimson-quotes.desktop', install_dir: get_option('datadir') / 'applications')
  # the same name in the autostart folder: Settings → Apps → Startup lists it, and either place can turn it off
  install_data('crimson-quotes-autostart.desktop', install_dir: get_option('sysconfdir') / 'xdg' / 'autostart', rename: 'crimson-quotes.desktop')
  # the quotations as a file too, for Start's live tile (shell/session/live.vala), so it always has the app's own
  install_data('data/quotes.json', install_dir: get_option('datadir') / 'crimson-quotes')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-quotes.png')
endif
