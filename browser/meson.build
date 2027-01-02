# Crimson Online: GTK 4 + WebKitGTK web browser (GPL-3.0-or-later). The window is Vala on Crimson Banner's GTK theme
# (crimson-gtk/); the blocker, the bookmarks and history file and the address bar's rules are C.
# Arch / CachyOS: sudo pacman -S --needed vala webkitgtk-6.0 gtk4 json-glib libsoup3 libfido2 libsecret meson ninja
# For sound and video in pages (WebKit plays media through GStreamer): gst-plugins-good gst-plugins-bad gst-libav
project('redstar-online', ['vala', 'c'], version: files('../VERSION'), license: 'GPL-3.0-or-later',
  default_options: ['c_std=gnu11', 'warning_level=1', 'buildtype=debugoptimized'], meson_version: '>= 0.60')

# Crimson Banner OS's version: the release in ../VERSION, and this build's full version from tools/version.sh
version_h = vcs_tag(input: 'version.h.in', output: 'version.h',
  command: ['sh', meson.current_source_dir() / '..' / 'tools' / 'version.sh'],
  fallback: meson.project_version())

glib = dependency('glib-2.0', version: '>= 2.74')
gio = dependency('gio-2.0')
gio_unix = dependency('gio-unix-2.0')
gtk = dependency('gtk4', version: '>= 4.14')
webkit = dependency('webkitgtk-6.0', version: '>= 2.42')
json = dependency('json-glib-1.0', version: '>= 1.6')
soup = dependency('libsoup-3.0')
secret = dependency('libsecret-1', version: '>= 0.20')     # saved passwords, in the desktop's keyring
fido = dependency('libfido2', version: '>= 1.12')     # security keys on USB
crypto = dependency('libcrypto', version: '>= 3.0')     # passkeys kept on this computer
gst = dependency('gstreamer-1.0')     # only to check that WebKit's media plugins are there

gnome = import('gnome')
# the built-in starter filter list and the reader-view script, inside the program
resources = gnome.compile_resources('online-resources', 'data/online.gresource.xml',
  source_dir: 'data', c_name: 'online')

# the C parts, with more warnings than Vala's generated C can take
engine = static_library('online-engine', 'src/store.c', 'src/filters.c', 'src/adblock.c', 'src/util.c', 'src/seckey.c',
  dependencies: [glib, gio, webkit, json, soup, fido], override_options: ['warning_level=2'])

softkey = static_library('online-softkey', 'src/softkey.c', dependencies: [glib, crypto], override_options: ['warning_level=2'])

# Crimson Banner's GTK theme, compiled in (copied into the build: Meson's Vala won't compile a source from outside the
# project's folder)
tree = get_option('tree')
theme = configure_file(input: tree / 'crimson-gtk/theme.vala', output: 'crimson-theme.vala', copy: true)
# and its print prompt
# what it says of its downloads to the taskbar
taskprogress = configure_file(input: tree / 'crimson-gtk/taskprogress.vala', output: 'crimson-taskprogress.vala', copy: true)
navkeys = configure_file(input: tree / 'crimson-gtk/navkeys.vala', output: 'crimson-navkeys.vala', copy: true)
theme_print = configure_file(input: tree / 'crimson-gtk/print.vala', output: 'crimson-print.vala', copy: true)
# the printers themselves are crimson-core's. -Dtree: a detached checkout compiles its own copy.
if tree == '..'
  crimson_core = subproject('crimson-core')
  printing = crimson_core.get_variable('printing_dep')
else
  core_printing = []
  foreach module : ['commands', 'printing']
    core_printing += configure_file(input: tree / 'crimson-core' / module + '.vala', output: 'core-' + module + '.vala', copy: true)
  endforeach
  printing = declare_dependency(sources: core_printing, dependencies: [dependency('gio-unix-2.0'), meson.get_compiler('vala').find_library('posix')])
endif
theme_resources = gnome.compile_resources('crimson-gtk-resources', tree / 'crimson-gtk/data/crimson-gtk.gresource.xml',
  source_dir: tree / 'crimson-gtk/data', c_name: 'crimson_gtk')

# Models' helper client, copied as the theme is, to explain and translate pages. Models itself is only needed at run time
models_client = []
foreach f : ['helper', 'answer', 'picker']
  models_client += configure_file(input: tree / 'apps/models/client' / f + '.vala', output: 'models-' + f + '.vala', copy: true)
endforeach

vala = meson.get_compiler('vala')
needs = [glib, gio, gio_unix, gtk, webkit, json, soup, gst, secret, meson.get_compiler('c').find_library('m', required: false)]
browser = static_library('online-browser',
  'src/app.vala', 'src/window.vala', 'src/slide.vala', 'src/rack.vala', 'src/tab-menu.vala', 'src/search-menu.vala', 'src/tuner.vala', 'src/tab.vala', 'src/pages.vala', 'src/covers.vala', 'src/library-model.vala', 'src/library.vala', 'src/films.vala', 'src/shelf-model.vala', 'src/shelves.vala', 'src/site-model.vala', 'src/sites.vala', 'src/hub-news.vala', 'src/media-door.vala', 'src/room-model.vala', 'src/rooms.vala', 'src/finds.vala', 'src/dial-model.vala', 'src/dial.vala', 'src/epub.vala', 'src/offers.vala', 'src/page-text.vala', 'src/explain.vala', 'src/permissions.vala', 'src/download-model.vala', 'src/resume.vala', 'src/downloads.vala',
  'src/playback.vala', 'src/selftest.vala', 'src/ext-model.vala', 'src/ext-turns.vala', 'src/zip-read.vala', 'src/ext-package.vala', 'src/ext-ports.vala', 'src/ext-frames.vala', 'src/ext-shortcuts.vala', 'src/ext-programs.vala', 'src/ext-extras.vala', 'src/ext-saves.vala', 'src/ext-signin.vala', 'src/ext-cookies.vala', 'src/ext-requests.vala', 'src/ext-catalogue.vala', 'src/ext-updates.vala', 'src/ext-shop.vala', 'src/extensions.vala', 'src/extension-pages.vala', 'src/extension-icon.vala', 'src/cordon.vala', 'src/cordon-panel.vala', 'src/cordon-sites.vala', 'src/passkey-model.vala', 'src/passkey-safe.vala', 'src/passkeys.vala', 'src/password-model.vala', 'src/page-list.vala', 'src/passwords.vala', 'src/form-model.vala', 'src/forms.vala', 'src/import-model.vala', 'src/import.vala', 'src/print-pages.vala', theme, theme_print, navkeys, taskprogress, theme_resources, models_client, resources, version_h,
  dependencies: needs + [printing, vala.find_library('posix'), vala.find_library('online', dirs: meson.current_source_dir() / 'vapi'),
    vala.find_library('webkit-more', dirs: meson.current_source_dir() / 'vapi')],
  include_directories: include_directories('src', 'test'))
executable('redstar-online', link_whole: browser, link_with: [engine, softkey], dependencies: needs + [fido], install: true)
install_data('data/org.redstaros.online.passkey.policy', install_dir: get_option('datadir') / 'polkit-1/actions')     # who may use a passkey kept here

# what runs beside each page, in WebKit's own process, to ask about its requests for extensions (request-watch.c) and to give
# the right-click menu the words that are selected (selection.c), and an extension's pages its background's window (ext-windows.c)
shared_module('crimson-online-requests', 'src/request-watch.c', 'src/screen-reader.c', 'src/selection.c', 'src/ext-windows.c', install: true, install_dir: get_option('prefix') / 'lib/crimson-online',
  dependencies: [dependency('webkitgtk-web-process-extension-6.0', version: '>= 2.42'), gio, gio_unix], override_options: ['warning_level=2'])

# the same browser with a pretend security key in it, for the self-test: never installed
cbor = dependency('libcbor')
executable('redstar-online-fake-key', 'test/fake-key.c', link_whole: browser, link_with: [engine, softkey], dependencies: needs + [fido, cbor, crypto])

unit = executable('online-unit', 'test/unit.c', 'src/adblock.c', 'src/util.c', 'src/screen-reader.c', dependencies: [glib, gio])
store_test = executable('online-store-test', 'test/store-test.c', 'src/store.c', dependencies: [glib, gio, json])
ext_test = executable('online-ext-test', 'test/ext-test.vala', 'src/ext-model.vala', 'src/ext-turns.vala', 'src/ext-shortcuts.vala', 'src/ext-programs.vala', 'src/zip-read.vala', 'src/ext-package.vala', 'src/ext-catalogue.vala', 'src/ext-updates.vala', dependencies: [glib, gio, gio_unix, json, vala.find_library('posix')])
test('extensions: manifests, sites, choices and rules', ext_test, args: [meson.current_source_dir() / 'test/extensions', meson.current_source_dir() / 'data/catalogue.json'])
key_test = executable('online-key-test', 'test/seckey-test.c', 'test/fake-key.c', 'src/seckey.c', dependencies: [glib, fido, cbor, crypto])
passkey_test = executable('online-passkey-test', 'test/passkey-test.vala', 'src/passkey-model.vala',
  dependencies: [glib, gio, json, soup, webkit, gtk, vala.find_library('online', dirs: meson.current_source_dir() / 'vapi')],
  include_directories: include_directories('src'))
library_test = executable('online-library-test', 'test/library-test.vala', 'src/library-model.vala', dependencies: [glib, gio, json, vala.find_library('posix')])
download_test = executable('online-download-test', 'test/download-test.vala', 'src/download-model.vala', dependencies: [glib, gio, json, vala.find_library('posix')])
epub_test = executable('online-epub-test', 'test/epub-test.vala', 'src/epub.vala', dependencies: [glib, gio])
page_text_test = executable('online-page-text-test', 'test/page-text-test.vala', 'src/page-text.vala', dependencies: [glib, gio, json])
dial_test = executable('online-dial-test', 'test/dial-test.vala', 'src/dial-model.vala', dependencies: [glib, gio, json, vala.find_library('posix')])
password_test = executable('online-password-test', 'test/password-test.vala', 'src/password-model.vala', dependencies: [glib, gio, secret])
safe_test = executable('online-safe-test', 'test/passkey-safe-test.vala', 'src/passkey-safe.vala', 'src/passkey-model.vala', link_with: softkey,
  dependencies: [glib, gio, json, soup, webkit, gtk, secret, vala.find_library('online', dirs: meson.current_source_dir() / 'vapi')],
  include_directories: include_directories('src'))
test('passkeys kept on this computer', safe_test)     # (test/keyring.sh, with a real keyring)
shelf_test = executable('online-shelf-test', 'test/shelf-test.vala', 'src/shelf-model.vala', 'src/util.c', link_with: softkey,
  dependencies: [glib, gio, json, soup, webkit, gtk, vala.find_library('posix'), vala.find_library('online', dirs: meson.current_source_dir() / 'vapi')],
  include_directories: include_directories('src'))
test('shelves: the file, its signature, and whose is whose', shelf_test)
site_test = executable('online-site-test', 'test/site-test.vala', 'src/site-model.vala', 'src/hub-news.vala', 'src/zip-read.vala', 'src/epub.vala', link_with: softkey,
  dependencies: [glib, gio, json, soup, webkit, gtk, vala.find_library('posix'), vala.find_library('online', dirs: meson.current_source_dir() / 'vapi')],
  include_directories: include_directories('src'))
door_test = executable('online-media-door-test', 'test/media-door-test.vala', 'src/media-door.vala', dependencies: [glib, gio, soup])
test('sound and video of sites: who gets them, and which piece', door_test)
test('signed sites: the file, its signature, and which edition stays', site_test, args: [meson.current_source_dir() / 'templates/homepage', meson.current_source_dir() / 'hub'])
room_test = executable('online-room-test', 'test/room-test.vala', 'src/room-model.vala', dependencies: [glib, gio, json, vala.find_library('posix')])
test('rooms: names, colours and what is kept of them', room_test)
import_test = executable('online-import-test', 'test/import-test.vala', 'src/import-model.vala', 'src/password-model.vala', 'src/passkey-model.vala',
  dependencies: [glib, gio, json, soup, webkit, gtk, secret, vala.find_library('online', dirs: meson.current_source_dir() / 'vapi')],
  include_directories: include_directories('src'))
test('bookmarks and passwords from other browsers', import_test)
form_test = executable('online-form-test', 'test/form-test.vala', 'src/form-model.vala', dependencies: [glib, gio, json, vala.find_library('posix')])
test('addresses: keeping them, and what goes in a form', form_test)
test('saved passwords: what to offer, and keeping them', password_test)     # (and test/keyring.sh, with a real keyring)
test('a web page as a book', epub_test)
test('a page for a model: parts, references and translations', page_text_test, env: ['TREE=' + meson.current_source_dir() / tree])
test('the dial, which tabs were open when', dial_test)
test('downloads: going on from where they stopped', download_test)
test('the Library: keeping, finding and removing pages', library_test)
test('security keys: registering, signing in, PINs', key_test)
test('security keys: which site may ask for what', passkey_test)
test('converter and address bar', unit)
test('bookmarks and history file', store_test)

install_data('data/org.redstaros.Online.xml', install_dir: get_option('datadir') / 'mime/packages')     # .cbshelf, .cbsite
install_subdir('hub', install_dir: get_option('datadir') / 'crimson-online')     # the intranet's hub (SITES.md)
install_data('data/org.redstaros.Online.desktop', install_dir: get_option('datadir') / 'applications')
