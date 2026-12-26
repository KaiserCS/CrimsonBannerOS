# SPDX-License-Identifier: GPL-3.0-or-later
# Encyclopedia: Wikipedia and its sisters kept on the computer and read without the network (README.md). Vala and GTK 4 on
# Crimson Banner's GTK theme (crimson-gtk/), with WebKitGTK to show the articles and Xapian to search them.
# Arch / CachyOS: sudo pacman -S --needed vala gtk4 webkitgtk-6.0 json-glib libsoup3 zstd xapian-core meson ninja
project('crimson-encyclopedia', ['vala', 'c', 'cpp'], version: '1.0.0', license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized', 'cpp_std=c++17'], meson_version: '>= 0.60')
# (files are often larger than 2 GB)
add_project_arguments('-D_FILE_OFFSET_BITS=64', language: 'c')

glib = dependency('glib-2.0', version: '>= 2.74')
base = [glib, dependency('gobject-2.0'), dependency('gio-2.0'), dependency('gio-unix-2.0'), dependency('json-glib-1.0', version: '>= 1.6'),
        dependency('libsoup-3.0'), dependency('libzstd'), meson.get_compiler('c').find_library('m', required: false)]
xapian = dependency('xapian-core', version: '>= 1.4')
vapi = ['--pkg=posix', '--vapidir=' + meson.current_source_dir() / 'vapi', '--pkg=index']
inc = include_directories('src', 'test')

# reading ZIM files, searching them, the library and downloads: no GTK, so the tests run anywhere
index = static_library('index', 'src/index.cpp', dependencies: [glib, xapian])
model = files('src/zim.vala', 'src/page.vala', 'src/search.vala', 'src/library.vala', 'src/kiwix.vala')

# the example encyclopedia, written by the tests and for the pictures CI draws; not installed
maker = static_library('maker', 'test/maker.cpp', dependencies: [glib, xapian])
example = files('test/example.vala')
unit = executable('encyclopedia-unit', model, example, 'test/unit.vala', dependencies: base, link_with: [index, maker],
  include_directories: inc, vala_args: vapi + ['--pkg=maker'], link_language: 'cpp')
test('ZIM files, search, the library, and downloads', unit, timeout: 120)
executable('make-example', model, example, 'test/make-example.vala', dependencies: base, link_with: [index, maker],
  include_directories: inc, vala_args: vapi + ['--pkg=maker'], link_language: 'cpp')

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.14')
  webkit = dependency('webkitgtk-6.0', version: '>= 2.42')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  tree = get_option('tree')
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  navkeys = configure_file(input: tree / 'crimson-gtk/navkeys.vala', output: 'crimson-navkeys.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  resources = gnome.compile_resources('encyclopedia-resources', 'data/encyclopedia.gresource.xml', source_dir: 'data', c_name: 'encyclopedia')
  executable('crimson-encyclopedia', model, theme, navkeys, theme_resources, resources, 'src/article.vala', 'src/getpage.vala', 'src/window.vala', 'src/main.vala',
    dependencies: base + [gtk, webkit], link_with: index, include_directories: inc, vala_args: vapi, link_language: 'cpp', install: true)
  # a real page in a real WebKit: what it shows, and that nothing in it reaches the network or runs
  view_test = executable('view-test', model, example, resources, 'src/article.vala', 'test/view.vala', dependencies: base + [gtk, webkit],
    link_with: [index, maker], include_directories: inc, vala_args: vapi + ['--pkg=maker'], link_language: 'cpp')
  test('an article shown, and shut in', view_test, timeout: 90)
  install_data('crimson-encyclopedia.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('crimson-encyclopedia.xml', install_dir: get_option('datadir') / 'mime/packages')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-encyclopedia.png')
endif
