# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash disable=SC2034
# How Models is checked: read by check.sh, tools/ci-part.sh and CI (apps/README.md, "Its checks").
CHECKS="unit screenshot"
ALSO='^crimson-core/((commands|sound)\.vala|meson\.build|meson_options\.txt)$|^apps/weather/src/(forecast|alerts)\.vala$'

check_app() {
  # the helper is Python's standard library: its tests run anywhere, before the window's build
  check unit "downloads, imports and answers (test_models.py)" python3 -B apps/models/test_models.py
  check unit "the helper against a stand-in llama-server (test_helper.py)" python3 -B apps/models/test_helper.py
  requires "$GTK_NEEDS" gtk_ok || return 0
  build_and_test "Models" apps/models || return 0
  if with_comp screenshot "Models drawn"; then
    CRIMSON_MODELS_HELPER="$PWD/apps/models/test/fake-helper.py" shot "the library drawn, with a stand-in helper" \
      apps/models/build/crimson-models --page library
    CRIMSON_MODELS_HELPER="$PWD/apps/models/test/fake-helper.py" shot "answers drawn, with a stand-in helper" \
      apps/models/build/crimson-models --page ask --sample answers
  fi
}

ci_part() {
  model apps/models
  apps/models/build.sh
  M=apps/models/build/crimson-models
  F=$PWD/apps/models/test/fake-helper.py
  # a stand-in helper describes a library and writes the answers: no model, no network
  CRIMSON_MODELS_HELPER=$F draw models-library $M --page library
  CRIMSON_MODELS_HELPER=$F draw models-library-light $M --page library --light
  CRIMSON_MODELS_HELPER=$F draw models-downloading $M --page library --download Qwen3.5-4B-Q4_K_M
  CRIMSON_MODELS_HELPER=$F FAKE_HELPER=empty draw models-empty $M --page library
  CRIMSON_MODELS_HELPER=$F draw models-ask $M --page ask --sample answers
  CRIMSON_MODELS_HELPER=$F draw models-ask-stopped $M --page ask --sample stopped
  CRIMSON_MODELS_HELPER=$F draw models-conversation $M --page ask --sample conversation
  CRIMSON_MODELS_HELPER=$F FAKE_HELPER=no-runtime draw models-ask-missing $M --page ask
  CRIMSON_MODELS_HELPER=$F draw models-asking $M --page ask --ask "Why does a plan keep a stock buffer?"
  CRIMSON_MODELS_HELPER=$F draw models-assistant $M --page assistant
  CRIMSON_MODELS_HELPER=$F FAKE_HELPER=no-runtime draw models-assistant-missing $M --page assistant --light
  CRIMSON_MODELS_HELPER=$F draw models-how $M --page how
}

check_package() {
  test -x /usr/bin/crimson-models-helper
  test -f /usr/share/icons/hicolor/256x256/apps/crimson-assistant.png
  [ "$(pacman -Ql crimson-models | grep -c models.py)" = 0 ]
  # its helper answers discover, and removing the package leaves the person's models where they were
  # (LOCAL-AI-PLAN.md, step 1)
  local home=/tmp/models-home
  mkdir -p $home/crimson-models
  printf 'GGUF\003\0\0\0' > "$home/crimson-models/Local - kept.gguf"
  echo '{"version":1,"id":"ci","task":"discover"}' | XDG_DATA_HOME=$home crimson-models-helper \
    | python3 -c "import json,sys; e=json.loads(sys.stdin.readline()); assert e['event']=='done' and len(e['catalog'])==len(json.load(open('apps/models/catalog.json'))), e"
}

check_removed() {
  test -f "/tmp/models-home/crimson-models/Local - kept.gguf"
}
