# SPDX-License-Identifier: GPL-3.0-or-later
project('crimson-core', ['vala', 'c'], license: 'GPL-3.0-or-later', meson_version: '>= 0.60')

base = [dependency('glib-2.0', version: '>= 2.74'), dependency('gobject-2.0'), dependency('gio-2.0')]
core = static_library('crimson-core', 'storage.vala', 'errors.vala', 'recovery.vala', dependencies: base)
unit = executable('core-unit', 'test/storage.vala', dependencies: base, link_with: core)
test('private records and preferences', unit)
test('failed write preserves original', find_program('sh'), args: [files('test/failed-write.sh'), unit])
diagnostics = executable('core-errors', 'test/errors.vala', dependencies: base, link_with: core)
test('document advice and private diagnostics', diagnostics)

json = dependency('json-glib-1.0', version: '>= 1.6', required: false)
if json.found()
  versions = executable('core-versions', 'documents.vala', 'test/versions.vala', dependencies: base + [json], link_with: core)
  test('JSON versions, comparisons and recent documents', versions)
endif

recovery = executable('core-recovery', 'test/recovery.vala', dependencies: base, link_with: core)
test('interrupted sessions, recovery and retry', recovery)

programs = [unit, diagnostics, recovery]
if json.found()
  programs += [versions]
endif
test('toolkit-independent API and runtime', find_program('sh'), args: [files('test/toolkits.sh')] + programs)
