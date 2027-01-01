#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Signs the committee's members' directory for Messenger: members.json, signed with the project's key (which stays
# on this computer) into members.json.sig. Messenger takes a directory only with that signature, checked against the
# key every system ships (software/crimson-banner.gpg), and then passes it on to the members it's in touch with, so
# it needs no server. Nothing here is uploaded, and the list isn't kept in the source tree: who the members are is
# the Party's business.
#
#   tools/sign-directory.sh members.json
#
# members.json:
#   { "kind": "crimson-directory", "issued": <now, in seconds; newer replaces older>, "title": "Workers' Party of America",
#     "members": [ { "code": "CB1:…", "group": "Digital Infrastructure" }, … ] }
# Each code is the member's invite code (Messenger → Network → Copy my code), given by them.
# $REDSTAR_REPO_KEY signs with another key (systems only trust the project's).
set -euo pipefail
cd "$(dirname "$0")/.."
PROJECT_KEY=$(sed -n 's/^PROJECT_KEY=\([0-9A-F]*\)$/\1/p' tools/publish-os.sh)
KEY="${REDSTAR_REPO_KEY:-$PROJECT_KEY}"
FILE="${1:?usage: tools/sign-directory.sh members.json}"
die() { echo "sign-directory: $*" >&2; exit 1; }
[ -f "$FILE" ] || die "no such file: $FILE"
python3 - "$FILE" <<'PY' || exit 1
import json, sys, time
d = json.load(open(sys.argv[1]))
if d.get("kind") != "crimson-directory": sys.exit("sign-directory: its \"kind\" must be \"crimson-directory\"")
if not isinstance(d.get("issued"), int) or d["issued"] <= 0: sys.exit("sign-directory: \"issued\" must be the time, in seconds")
if d["issued"] > time.time() + 3600: sys.exit("sign-directory: \"issued\" is in the future")
bad = [i for i, m in enumerate(d.get("members", [])) if not str(m.get("code", "")).startswith("CB1:")]
if bad: sys.exit("sign-directory: members %s have no invite code (CB1:…)" % bad)
print("%d members, issued %s" % (len(d.get("members", [])), time.strftime("%d %b %Y %H:%M", time.localtime(d["issued"]))))
PY
gpg --list-secret-keys "$KEY" >/dev/null 2>&1 || die "the key $KEY isn't in this computer's GnuPG keyring"
gpg --batch --yes --local-user "$KEY" --detach-sign --output "$FILE.sig" "$FILE"
echo "Signed: $FILE.sig. Give both files to a member (Messenger → Directory → Open a directory file…); it spreads from there."
