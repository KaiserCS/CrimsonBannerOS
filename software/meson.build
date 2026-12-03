# SPDX-License-Identifier: GPL-3.0-or-later
# Software, the software centre, in Vala and GTK 4 (ROADMAP, 5): Crimson Banner's own programs (our signed
# catalogue), Flatpaks from Flathub and AppImages from AppImageHub, and the system's updates. catalog.json and
# crimson-banner.gpg beside this file are the catalogue it ships with and the key the catalogue is checked with.
# Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib libsoup3 libxml2 meson ninja
project('crimson-software', ['vala', 'c'], version: files('../VERSION'), license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 1.1')

vala = meson.get_compiler('vala')
base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), dependency('libxml-2.0'), vala.find_library('posix')]
model = files('src/item.vala', 'src/licences.vala', 'src/catalog.vala', 'src/flatpak.vala', 'src/appimages.vala',
              'src/runner.vala')

unit = executable('software-unit', model, 'test/unit.vala', dependencies: base)
test('licences, our catalogue and its signature, Flathub, AppImageHub, releases, records and updates', unit,
     timeout: 120, env: {'SOFTWARE_SOURCE': meson.current_source_dir()})
