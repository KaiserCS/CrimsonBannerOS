# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How Council is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit screenshot"
ALSO='^crimson-core/((storage|errors|documents|recovery)\.vala|meson\.build|meson_options\.txt)$|^apps/(exchange|models/client)/'

check_app() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "Council" apps/council || return 0
  with_comp screenshot "Council drawn" && {
    shot "the meeting page drawn" apps/council/build/crimson-council --example --page meeting
    CRIMSON_MODELS_HELPER="$PWD/apps/models/test/fake-helper.py" shot "a motion explained, with a stand-in helper" \
      apps/council/build/crimson-council --example --page proposal --local --scroll 0.4
  }
}

ci_part() {
  model apps/council
  apps/council/build.sh
  C=apps/council/build/crimson-council
  for page in overview meeting proposal rules members history; do draw council-$page $C --example --page $page; done
  draw council-meeting-light $C --example --page meeting --light
  draw council-agenda $C --example --page meeting --scroll 0.5
  draw council-agenda-end $C --example --page meeting --scroll 1
  draw council-minutes $C --example --page minutes --scroll 0.6
  CRIMSON_MODELS_HELPER=$PWD/apps/models/test/fake-helper.py draw council-explain-motion $C --example --page proposal --local --scroll 0.4
  CRIMSON_MODELS_HELPER=$PWD/apps/models/test/fake-helper.py draw council-draft-agenda $C --example --page meeting --local --scroll 0.8
}

check_package() {
  # published again at the same version: it's release 2 (a new file name, so no computer's pacman cache holds a stale
  # copy), the first is gone, and it installs over the first
  local v repo=/srv/crimson-banner-apps/x86_64
  sudo -u builder -H tools/publish-app.sh --local apps/council
  v=$(sed -n 's/^pkgver=//p' apps/council/PKGBUILD)
  test -f "$repo/crimson-council-$v-2-x86_64.pkg.tar.zst"
  test -f "$repo/crimson-council-$v-2-x86_64.pkg.tar.zst.sig"
  test ! -e "$repo/crimson-council-$v-1-x86_64.pkg.tar.zst"
  pacman -Sy --noconfirm crimson-council
  [ "$(pacman -Q crimson-council)" = "crimson-council $v-2" ]
}
