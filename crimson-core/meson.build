# SPDX-License-Identifier: GPL-3.0-or-later
project('crimson-core', ['vala', 'c'], license: 'GPL-3.0-or-later', meson_version: '>= 0.60')

# Each consumer links only the modules it uses. The generated Vala interfaces
# and C headers stay in the build tree. There is no installed Core ABI.
base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0')]
headers = include_directories('.')
core = static_library('crimson-core', 'storage.vala', 'errors.vala', 'recovery.vala', dependencies: base)
storage_dep = declare_dependency(link_with: core, include_directories: headers, dependencies: base)

json = dependency('json-glib-1.0', version: '>= 1.6', required: false)
if json.found()
  documents = static_library('crimson-documents', 'documents.vala', dependencies: [storage_dep, json],
    build_by_default: not meson.is_subproject())
  documents_dep = declare_dependency(link_with: documents, include_directories: headers, dependencies: [storage_dep, json])
endif

if not meson.is_subproject() or get_option('network')
  soup = dependency('libsoup-3.0', required: meson.is_subproject())
endif
if (not meson.is_subproject() or get_option('network')) and soup.found()
  network = static_library('crimson-network', 'network.vala', dependencies: base + [soup],
    build_by_default: not meson.is_subproject())
  network_dep = declare_dependency(link_with: network, include_directories: headers, dependencies: base + [soup])
endif

if not meson.is_subproject() or get_option('desktop_services')
  posix = meson.get_compiler('vala').find_library('posix')
  runner = static_library('crimson-commands', 'commands.vala', build_by_default: not meson.is_subproject(),
    dependencies: base + [dependency('gio-unix-2.0'), posix])
  commands_dep = declare_dependency(link_with: runner, include_directories: headers, dependencies: base)
  discovery = static_library('crimson-updates', 'updates.vala', 'packagekit.vala',
    build_by_default: not meson.is_subproject(), dependencies: [storage_dep, commands_dep])
  updates_dep = declare_dependency(link_with: discovery, include_directories: headers, dependencies: [storage_dep, commands_dep])
  printers = static_library('crimson-printing', 'printing.vala', build_by_default: not meson.is_subproject(), dependencies: [commands_dep])
  printing_dep = declare_dependency(link_with: printers, include_directories: headers, dependencies: [commands_dep])
  if json.found()
    sound = static_library('crimson-sound', 'sound.vala', build_by_default: not meson.is_subproject(),
      dependencies: [commands_dep, json])
    sound_dep = declare_dependency(link_with: sound, include_directories: headers, dependencies: [commands_dep, json])
  endif
endif

if meson.is_subproject()
  subdir_done()
endif

unit = executable('core-unit', 'test/storage.vala', dependencies: storage_dep)
test('private records and preferences', unit)
test('failed write preserves original', find_program('sh'), args: [files('test/failed-write.sh'), unit])
diagnostics = executable('core-errors', 'test/errors.vala', dependencies: storage_dep)
test('document advice and private diagnostics', diagnostics)
recovery = executable('core-recovery', 'test/recovery.vala', dependencies: storage_dep)
test('interrupted sessions, recovery and retry', recovery)

commands = executable('core-commands', 'test/commands.vala', dependencies: [commands_dep, posix])
test('command output, cancellation and deadlines', commands, env: ['LC_ALL=C.UTF-8', 'G_DEBUG=fatal-warnings'])

updates = executable('core-updates', 'test/updates.vala', dependencies: updates_dep)
test('update discovery without network access', find_program('sh'), args: [files('test/updates.sh'), updates])

printing = executable('core-printing', 'test/printing.vala', dependencies: printing_dep)
test('printers, paper, pages, jobs and what lp is told', find_program('sh'), args: [files('test/printing.sh'), printing])
programs = [unit, diagnostics, recovery, commands, updates, printing]
if find_program('dbus-daemon', required: false).found()
  packagekit = executable('core-packagekit', 'test/packagekit.vala', dependencies: updates_dep)
  test('PackageKit discovery on a private bus', packagekit, env: ['GIO_USE_VFS=local', 'G_DEBUG=fatal-warnings'])
  programs += [packagekit]
endif
if json.found()
  versions = executable('core-versions', 'test/versions.vala', dependencies: documents_dep)
  test('JSON versions, comparisons and recent documents', versions)
  sounds = executable('core-sound', 'test/sound.vala', dependencies: sound_dep)
  test('volume, devices and changes with a stand-in sound server', find_program('sh'), args: [files('test/sound.sh'), sounds])
  programs += [versions, sounds]
endif
if soup.found()
  downloads = executable('core-network', 'test/network.vala', dependencies: network_dep)
  test('downloads, limits and failures with stand-in servers', downloads, env: ['GIO_USE_VFS=local', 'G_DEBUG=fatal-warnings'])
  programs += [downloads]
endif
test('toolkit-independent API and runtime', find_program('sh'), args: [files('test/toolkits.sh')] + programs)
