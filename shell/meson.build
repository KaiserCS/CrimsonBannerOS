# SPDX-License-Identifier: GPL-3.0-or-later
# The Crimson Banner desktop in Vala and GTK 4 (DESKTOP-PLAN.md): it takes over from the C# shell (RedStarOS/) a
# part at a time. Now: the session's services (session/), the desktop's own code without GTK, tested against the
# files the C# shell writes (test/fixtures/), and the shell's D-Bus description (data/), shared with the C# shell.
# Arch / CachyOS: sudo pacman -S --needed vala glib2 json-glib meson ninja
project('crimson-shell', ['vala', 'c'], version: files('../VERSION'), license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 1.1')

base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6')]

session = files('session/paths.vala', 'session/settings.vala')

unit = executable('shell-unit', session, 'test/unit.vala', dependencies: base)
test('the session: settings, and the shell\'s D-Bus description', unit,
  env: ['SHELL_FIXTURES=' + meson.current_source_dir() / 'test' / 'fixtures',
        'SHELL_DATA=' + meson.current_source_dir() / 'data'])
