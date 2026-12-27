# SPDX-License-Identifier: GPL-3.0-or-later
# Crimson Banner OS's installer (ROADMAP, 5): crimson-installer, the window, in Vala and GTK 4, and
# crimson-install-system, the half that runs as root and does the installing. On the live ISO only.
# Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib meson ninja
project('crimson-installer', ['vala', 'c'], version: files('../VERSION'), license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

glib = dependency('glib-2.0', version: '>= 2.74')
gobject = dependency('gobject-2.0')
gio = dependency('gio-2.0')
giounix = dependency('gio-unix-2.0')
json = dependency('json-glib-1.0', version: '>= 1.6')
math = meson.get_compiler('c').find_library('m', required: false)

core = files('src/plan.vala', 'src/disks.vala', 'src/regions.vala', 'src/progress.vala', 'src/layout.vala')

unit = executable('installer-unit', core, 'test/unit.vala', dependencies: [glib, gobject, gio, json, math])
test('choices, disks, keyboards, time zones and progress', unit,
  env: ['INSTALLER_BACKEND=' + meson.current_source_dir() / 'crimson-install-system'])

gtk = dependency('gtk4', version: '>= 4.14')
gnome = import('gnome')
# Crimson Banner's GTK theme (crimson-gtk/), compiled in, as the login screen does
theme = configure_file(input: '../crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
theme_resources = gnome.compile_resources('crimson-gtk-resources', '../crimson-gtk/data/crimson-gtk.gresource.xml',
  source_dir: '../crimson-gtk/data', c_name: 'crimson_gtk')
resources = gnome.compile_resources('installer-resources', 'data/installer.gresource.xml',
  source_dir: ['data', '../iso/calamares/branding/crimson', '../assets/apps'], c_name: 'installer')
executable('crimson-installer', core, theme, theme_resources, resources,
  'src/parts.vala', 'src/rail.vala', 'src/worldmap.vala', 'src/diskbar.vala', 'src/regionpage.vala', 'src/diskpage.vala',
  'src/accountpage.vala', 'src/reviewpage.vala', 'src/installpages.vala', 'src/window.vala', 'src/main.vala',
  dependencies: [glib, gobject, gio, giounix, json, gtk, math],
  install: true)
executable('installer-disk-test', core, theme, theme_resources, resources,
  'src/parts.vala', 'src/diskbar.vala', 'src/diskpage.vala', 'test/diskpage.vala',
  dependencies: [glib, gobject, gio, giounix, json, gtk, math])
install_data('crimson-install-system', install_dir: get_option('libexecdir') / 'crimson-installer', install_mode: 'rwxr-xr-x')
install_data('data/crimson-installer.desktop', install_dir: get_option('datadir') / 'applications')
