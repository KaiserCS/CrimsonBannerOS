# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How Encyclopedia is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit ui screenshot"
PACMAN="zstd xapian-core"

check_app() {
  requires "it needs Vala, GTK 4, WebKitGTK 6.0, json-glib, libsoup 3, Zstandard, Xapian and meson — Arch/CachyOS: pacman -S vala gtk4 webkitgtk-6.0 json-glib libsoup3 zstd xapian-core meson" \
    eval 'gtk_ok && has_pkgs webkitgtk-6.0 json-glib-1.0 libsoup-3.0 libzstd xapian-core' || return 0
  build_and_test "Encyclopedia" apps/encyclopedia || return 0
  local B=apps/encyclopedia/build
  with_comp ui "Encyclopedia's articles shown" && check ui "an article shown, and shut in (inside redstar-comp)" \
    crimson-gtk/test/in-compositor.sh env GTK_A11Y=none WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 $B/view-test
  if with_comp screenshot "Encyclopedia drawn"; then
    check screenshot "an example encyclopedia written" $B/make-example "$LOGS/example.zim"
    WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 shot "an article drawn" $B/crimson-encyclopedia --sample "$LOGS/example.zim" --page article --article Printing_press
  fi
}

ci_part() {
  # WebKit's own sandbox needs user namespaces, which CI's container may not allow
  export WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1
  model apps/encyclopedia
  apps/encyclopedia/build.sh
  crimson-gtk/test/in-compositor.sh apps/encyclopedia/build/view-test
  apps/encyclopedia/build/make-example "$OUT/example.zim"
  E="apps/encyclopedia/build/crimson-encyclopedia --sample $OUT/example.zim"
  for page in home saved get about none; do draw encyclopedia-$page $E --page $page; done
  draw encyclopedia-article $E --page article --article Printing_press
  draw encyclopedia-search $E --page search --search paper
  draw encyclopedia-light $E --page article --article Printing_press --light
  draw encyclopedia-narrow $E --page article --article Printing_press --size 420x760
  rm "$OUT/example.zim"
}
