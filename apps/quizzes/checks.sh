# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How Quizzes is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit screenshot"
ALSO='^apps/learning/|^crimson-core/((commands|printing)\.vala|meson\.build|meson_options\.txt)$'

check_app() {
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "Quizzes" apps/quizzes || return 0
  with_comp screenshot "Quizzes drawn" && shot "a card drawn" apps/quizzes/build/crimson-quizzes --example --page answer
}

ci_part() {
  model apps/quizzes
  apps/quizzes/build.sh
  Q=apps/quizzes/build/crimson-quizzes
  for page in questions question practise answer present presenting present-answer print; do draw quizzes-$page $Q --example --page $page; done
  draw quizzes-list $Q
  draw quizzes-question-light $Q --example --page question --light
  draw quizzes-narrow $Q --example --page question --size 420x760
}
