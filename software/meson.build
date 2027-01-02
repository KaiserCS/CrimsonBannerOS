# SPDX-License-Identifier: GPL-3.0-or-later
# Software, the software centre, in Vala and GTK 4 (ROADMAP, 5): Crimson Banner's own programs (our signed
# catalogue), Arch's packages, the AUR (built with yay), Flatpaks from Flathub and AppImages from AppImageHub, and the
# system's updates. catalog.json and
# crimson-banner.gpg beside this file are the catalogue it ships with and the key the catalogue is checked with.
# Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib libsoup3 libxml2 meson ninja
project('crimson-software', ['vala', 'c'], version: files('../VERSION'), license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 1.1')

vala = meson.get_compiler('vala')
base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), dependency('libxml-2.0'), vala.find_library('posix')]
model = files('src/item.vala', 'src/licences.vala', 'src/arch.vala', 'src/programs.vala', 'src/catalog.vala', 'src/flatpak.vala', 'src/appimages.vala',
              'src/runner.vala', 'src/updatewords.vala')
# the system's updates, found as Settings and the desktop find them
crimson_core = subproject('crimson-core')
base += crimson_core.get_variable('updates_dep')

unit = executable('software-unit', model, 'test/unit.vala', dependencies: base)
test('licences, our catalogue and its signature, Flathub, AppImageHub, releases, records and updates', unit,
     timeout: 120, env: {'SOFTWARE_SOURCE': meson.current_source_dir()})

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.12')
  gnome = import('gnome')
  tree = meson.current_source_dir() / '..'
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  pictures = gnome.compile_resources('software-resources', 'data/software.gresource.xml',
    source_dir: tree / 'assets/apps', c_name: 'software')
  data_dir = get_option('prefix') / get_option('datadir') / 'crimson-banner' / 'software'
  config = configure_file(input: 'src/config.vala.in', output: 'config.vala', configuration: {
    'VERSION': meson.project_version(), 'DATA': data_dir, 'SOURCE': meson.current_source_dir() })
  executable('crimson-software', model, config, theme, theme_resources, pictures, 'src/online.vala', 'src/actions.vala', 'src/window.vala',
    'src/main.vala', dependencies: base + [gtk, dependency('libsoup-3.0'), dependency('pangocairo')], install: true)
  install_data('catalog.json', install_dir: data_dir)
  install_data('crimson-software.desktop', install_dir: get_option('datadir') / 'applications')
  install_data(tree / 'assets/apps/software.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
    rename: 'crimson-software.png')
  # the project's public key, and os-repo once tools/publish-os.sh has published updates: crimson-repo trusts the
  # key, and the installer turns updates on only when os-repo is there (crimson-live-cleanup)
  if import('fs').exists('crimson-banner.gpg')
    install_data('crimson-banner.gpg', install_dir: data_dir)
  endif
  if import('fs').exists('os-repo')
    install_data('os-repo', install_dir: data_dir)
  endif
endif
