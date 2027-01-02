# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How Folio is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit screenshot"
ALSO='^crimson-core/((commands|printing)\.vala|meson\.build|meson_options\.txt)$'
PACMAN="poppler-glib qpdf bubblewrap"

check_app() {
  requires "it needs Vala, GTK 4, json-glib, poppler-glib, qpdf 11, bubblewrap and meson — Arch/CachyOS: pacman -S vala gtk4 json-glib poppler-glib qpdf bubblewrap meson" \
    eval 'gtk_ok && has_pkgs json-glib-1.0 poppler-glib && command -v qpdf >/dev/null && command -v bwrap >/dev/null' || return 0
  build_and_test "Folio" apps/folio || return 0
  with_comp screenshot "Folio drawn" && shot "a commented PDF drawn" apps/folio/build/crimson-folio --example --page comments
}

ci_part() {
  # CI's container may allow no user namespaces, or none with a /proc of its own; the reader then runs without bubblewrap, as in its tests
  bwrap --unshare-all --ro-bind / / --proc /proc --dev /dev --tmpfs /tmp true 2>/dev/null || export CRIMSON_FOLIO_SANDBOX=off
  model apps/folio
  apps/folio/build.sh
  F=apps/folio/build/crimson-folio
  draw folio-home $F
  draw folio-read $F --example
  for page in comments sign pages redact find bookmarks signature details; do draw folio-$page $F --example --page $page; done
  draw folio-light $F --example --page comments --light
  draw folio-narrow $F --example --page sign --size 420x760
  draw folio-pages-narrow $F --example --page pages --light --size 420x760
}

check_package() {
  test -x /usr/lib/crimson-folio/crimson-folio-reader
}
