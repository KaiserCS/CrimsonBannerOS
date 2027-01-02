# SPDX-License-Identifier: GPL-3.0-or-later
# News: the feeds a person follows (RSS and Atom), read on this computer, as text (README.md). Vala and GTK 4 on
# Crimson Banner's GTK theme (crimson-gtk/).
# Arch / CachyOS: sudo pacman -S --needed vala gtk4 json-glib libsoup3 libxml2 meson ninja
project('crimson-news', ['vala', 'c'], version: '1.0.0', license: 'GPL-3.0-or-later',
  default_options: ['warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0'),
        dependency('json-glib-1.0', version: '>= 1.6'), dependency('libxml-2.0'),
        meson.get_compiler('vala').find_library('posix')]

# one shared client for downloads, as the other apps get it. -Dtree: a detached checkout compiles its own copy.
if get_option('tree') == '../..'
  crimson_core = subproject('crimson-core', default_options: ['desktop_services=false', 'network=true'])
  base += crimson_core.get_variable('network_dep')
else
  network = configure_file(input: get_option('tree') / 'crimson-core/network.vala', output: 'core-network.vala', copy: true)
  base += declare_dependency(link_with: static_library('news-network', network, dependencies: base + [dependency('libsoup-3.0')]))
endif

# feeds, articles, what's kept and the network: no GTK, so the tests run anywhere
model = files('src/feed.vala', 'src/article.vala', 'src/store.vala', 'src/fetch.vala', 'src/samples.vala')

unit = executable('news-unit', model, 'test/unit.vala', dependencies: base + [dependency('libsoup-3.0')])
test('feeds, articles, what is kept, and the network (through a stand-in server)', unit, timeout: 120)

if get_option('app')
  gtk = dependency('gtk4', version: '>= 4.12')
  gnome = import('gnome')
  # Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside
  # the project's folder)
  tree = get_option('tree')
  theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
  theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
    source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')
  pictures = gnome.compile_resources('news-pictures', 'data/news.gresource.xml', source_dir: 'data', c_name: 'news_pictures')
  executable('crimson-news', model, theme, theme_resources, pictures, 'src/edition.vala', 'src/reader.vala', 'src/window.vala', 'src/main.vala',
    dependencies: base + [gtk], install: true)
  install_data('crimson-news.desktop', install_dir: get_option('datadir') / 'applications')
  install_data('icon.png', install_dir: get_option('datadir') / 'icons/hicolor/256x256/apps', rename: 'crimson-news.png')
endif
