#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
export GNUPGHOME="$work/keys"
mkdir -m700 "$GNUPGHOME"
trap 'gpgconf --kill gpg-agent || true; rm -rf "$work"' EXIT
gpg --batch --pinentry-mode loopback --passphrase '' --quick-generate-key 'Quota Test <quota@example.invalid>' ed25519 sign 0
TEST_FINGERPRINT=$(gpg --batch --with-colons --list-keys | awk -F: '$1 == "fpr" {print $10; exit}')
export TEST_FINGERPRINT
valac --directory "$work" -o "$work/test" --pkg gio-2.0 --pkg json-glib-1.0 --pkg pangocairo -X -lm -X -w \
    ../crimson-core/storage.vala ../crimson-core/recovery.vala ../crimson-core/errors.vala ../crimson-core/documents.vala \
    planner/src/plan.vala planner/src/ledger.vala planner/src/engine.vala planner/src/decisions.vala \
    planner/src/csv.vala planner/src/imports.vala planner/src/example.vala planner/src/needs.vala planner/src/results.vala planner/src/scenario.vala planner/src/closing.vala council/src/model.vala council/src/rules.vala \
    council/src/organization.vala council/src/imports.vala council/src/minutes.vala exchange/quota.vala exchange/signed.vala \
    exchange/records.vala exchange/imports.vala resources/src/store.vala resources/src/commitments.vala resources/src/stocktake.vala resources/src/equipment.vala \
    resources/src/overview.vala resources/src/period.vala resources/src/requests.vala resources/src/imports.vala exchange/ashford.vala exchange/test.vala
(umask 022; "$work/test" --storage-only)
TMPDIR="$work" "$work/test"
valac --directory "$work" -o "$work/test-signed" --pkg gio-2.0 -X -w exchange/signed.vala exchange/test-signed.vala
"$work/test-signed"
