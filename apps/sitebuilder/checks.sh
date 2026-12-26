# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How Site Builder is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit ui screenshot"
ALSO='^browser/templates/homepage/|^browser/(data/site-media\.js|src/media-door\.vala)$'

check_app() {
  requires "it needs Vala, GTK 4, WebKitGTK 6.0, json-glib and meson — Arch/CachyOS: pacman -S vala gtk4 webkitgtk-6.0 json-glib meson" \
    eval 'gtk_ok && has_pkgs webkitgtk-6.0 json-glib-1.0' || return 0
  build_and_test "Site Builder" apps/sitebuilder || return 0
  with_comp ui "Site Builder typed on" && check ui "a site made by typing on its pages (apps/sitebuilder/test/run.sh)" apps/sitebuilder/test/run.sh
  with_comp screenshot "Site Builder drawn" && shot "a site being made drawn" /usr/bin/env WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 WEBKIT_DISABLE_DMABUF_RENDERER=1 apps/sitebuilder/build/crimson-sitebuilder --example --page part
}

ci_part() {
  model apps/sitebuilder
  apps/sitebuilder/build.sh
  # (CI's container allows no user namespaces for WebKit's sandbox, and its virtual screen has no graphics card)
  B="/usr/bin/env WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 WEBKIT_DISABLE_DMABUF_RENDERER=1 apps/sitebuilder/build/crimson-sitebuilder"
  # the page typed on in the real window
  apps/sitebuilder/test/run.sh
  draw sitebuilder-list $B
  for page in part site page2 new try publish; do draw sitebuilder-$page $B --example --page $page; done
  draw sitebuilder-light $B --example --page part --light
  draw sitebuilder-narrow $B --example --page part --size 420x760
}
