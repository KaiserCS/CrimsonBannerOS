# SPDX-License-Identifier: GPL-3.0-or-later
# The shell's small apps, moved to Vala and GTK 4 (ROADMAP, 5), each its own program on Crimson Banner's GTK theme
# (crimson-gtk/): crimson-calculator, crimson-clock, crimson-notes and crimson-voice-memos. The shell starts them
# (AppRegistry) and shows their windows as its own apps.
# Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib meson ninja (and gstreamer for Voice Memos, at run time)
project('crimson-utilities', ['vala', 'c'], version: files('../VERSION'), license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 1.1')

base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6')]
model = files('src/model.vala')

unit = executable('utilities-unit', model, 'test/unit.vala', dependencies: base)
test('the calculator, the clock, notes and voice memos', unit)

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.12')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  theme = configure_file(input: '../crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', '../crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: '../crimson-gtk/data', c_name: 'crimson_gtk')
  # the shell's own app pictures, for each one's header
  pictures = gnome.compile_resources('utilities-resources', 'data/utilities.gresource.xml',
    source_dir: '../RedStarOS/Assets/apps', c_name: 'utilities')
  common = [model, theme, theme_resources, pictures, 'src/common.vala']
  foreach p : [['crimson-calculator', 'src/calculator.vala', 'calculator'], ['crimson-clock', 'src/clock.vala', 'clock'],
               ['crimson-notes', 'src/notes.vala', 'notes'], ['crimson-voice-memos', 'src/voicememos.vala', 'voicememos']]
    executable(p[0], common, p[1], dependencies: base + [gtk], install: true)
    install_data(p[0] + '.desktop', install_dir: get_option('datadir') / 'applications')
    install_data('../RedStarOS/Assets/apps' / p[2] + '.png', install_dir: get_option('datadir') / 'icons/hicolor/128x128/apps',
      rename: p[0] + '.png')
  endforeach
endif
