# SPDX-License-Identifier: GPL-3.0-or-later
# Site Builder: makes the pages of a signed site by typing on them (README.md). Vala, GTK 4 and WebKitGTK on Crimson Banner's
# GTK theme (crimson-gtk/). Arch / CachyOS: sudo pacman -S --needed vala gtk4 webkitgtk-6.0 json-glib gst-plugins-good meson ninja
project('crimson-sitebuilder', ['vala', 'c'], version: '1.0.0', license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), dependency('gdk-pixbuf-2.0', version: '>= 2.40'), dependency('gstreamer-1.0', version: '>= 1.20'),
        meson.get_compiler('c').find_library('m', required: false)]
gnome = import('gnome')
tree = get_option('tree')

# the look of the pages is the homepage template's (browser/SITES.md), taken from it so that there's one of it
template = []
foreach f : ['style.css', 'stitch.svg']
  template += configure_file(input: tree / 'browser/templates/homepage' / f, output: f, copy: true)
endforeach
# and what plays sound and video in a site is Crimson Online's
template += configure_file(input: tree / 'browser/data/site-media.js', output: 'site-media.js', copy: true)
door = configure_file(input: tree / 'browser/src/media-door.vala', output: 'media-door.vala', copy: true)
resources = gnome.compile_resources('sitebuilder-resources', 'data/sitebuilder.gresource.xml',
  source_dir: [meson.current_build_dir(), 'data'], dependencies: template, c_name: 'sitebuilder')

# the site, its file, its pages and the look over them: no GTK, so the tests run anywhere
model = files('src/kinds.vala', 'src/model.vala', 'src/writer.vala', 'src/review.vala', 'src/starts.vala', 'src/picture.vala', 'src/recording.vala')
unit = executable('sitebuilder-unit', model, resources, 'test/unit.vala', dependencies: base, vala_args: ['--pkg=posix'])
test('the site, its folder, its pages and the look over them', unit)

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.14')
  webkit = [dependency('webkitgtk-6.0', version: '>= 2.42'), dependency('libsoup-3.0')]
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  window = [door] + files('src/canvas.vala', 'src/forms.vala', 'src/bring.vala', 'src/links.vala', 'src/window.vala', 'src/publish.vala')
  executable('crimson-sitebuilder', model, resources, theme, theme_resources, window, 'src/main.vala',
    dependencies: base + [gtk] + webkit, install: true)
  # the window itself, typed on and pressed; it needs a display (test/run.sh)
  executable('sitebuilder-editing', model, resources, theme, theme_resources, window, 'test/editing.vala', dependencies: base + [gtk] + webkit)
  install_data('crimson-sitebuilder.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-sitebuilder.png')
endif
