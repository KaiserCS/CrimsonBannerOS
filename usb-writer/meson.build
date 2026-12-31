# SPDX-License-Identifier: GPL-3.0-or-later
project('crimson-usb-writer', ['vala', 'c'], version: '0.1.1', license: 'GPL-3.0-or-later')
gnome = import('gnome')
base = [dependency('gio-unix-2.0'), dependency('json-glib-1.0'), dependency('libsoup-3.0'),
        meson.get_compiler('c').find_library('m')]
add_project_arguments('--pkg=posix', language: 'vala')
model = files('image.vala', 'drives.vala', 'release.vala', 'linux.c')
test('image and drive safeguards', executable('writer-test', model, 'test.vala', dependencies: base))
theme = configure_file(input: '../crimson-gtk/theme.vala', output: 'theme.vala', copy: true)
resources = gnome.compile_resources('crimson-gtk-resources', '../crimson-gtk/data/crimson-gtk.gresource.xml',
  source_dir: '../crimson-gtk/data', c_name: 'crimson_gtk')
resources += gnome.compile_resources('writer-resources', 'writer.gresource.xml')
executable('crimson-usb-writer', model, theme, resources, 'window.vala',
  dependencies: base + [dependency('gtk4', version: '>= 4.14')], install: true)
install_data('crimson-usb-writer.desktop', install_dir: get_option('datadir') / 'applications')
install_data('crimson-usb-writer.svg', install_dir: get_option('datadir') / 'icons/hicolor/scalable/apps')
