#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# crimson-network-setup, tried with a pretend yggdrasil: the settings are JSON, this computer's key is kept, the
# group password and peers are written, and nothing that isn't a peer address gets in.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
mkdir -p "$t/share" "$t/etc"
cp "$here/network.conf" "$t/share/"
cat > "$t/ygg" <<'YGG'
#!/bin/sh
k=""; i=0; while [ $i -lt 64 ]; do k="${k}ab"; i=$((i + 1)); done
printf '{\n  "PrivateKey": "%s",\n  "Peers": []\n}\n' "$k"
YGG
chmod +x "$t/ygg"
printf 'tls://peer.example.org:443  # the committee\nnot a peer\nquic://[200::1]:9001\n' > "$t/share/peers"
printf 'tls://peer.example.org:443\ntcp://10.0.0.2:1234\n' > "$t/etc/network-peers"
run() { CRIMSON_NET_SHARE="$t/share" CRIMSON_NET_ETC="$t/etc" CRIMSON_YGG="$t/ygg" CRIMSON_YGG_CONF="$t/conf" "$here/crimson-network-setup" "$@"; }
fail() { echo "network setup: $*" >&2; exit 1; }
run
python3 -c "import json,sys; c=json.load(open(sys.argv[1])); assert c['GroupPassword']=='crimson-banner-network-1', c; assert c['Peers']==['tls://peer.example.org:443','quic://[200::1]:9001','tcp://10.0.0.2:1234'], c['Peers']; assert c['MulticastInterfaces'][0]['Password']==c['GroupPassword']; assert c['PrivateKey']=='ab'*64" "$t/conf" || fail "the settings written"
printf 'PrivateKey: %s\n' "$(printf 'cd%.0s' $(seq 64))" > "$t/conf"; run
grep -q "\"PrivateKey\": \"$(printf 'cd%.0s' $(seq 64))\"" "$t/conf" || fail "this computer's key wasn't kept"
[ "$(stat -c %a "$t/conf")" = 600 ] || fail "the settings must be readable by root alone"
run --add-peer 'tls://x"; rm -rf /' 2>/dev/null && fail "took something that isn't a peer address"
run --add-peer 'tls://ok.example:443?key=abc' && grep -qx 'tls://ok.example:443?key=abc' "$t/etc/network-peers" || fail "adding a peer"
echo "network setup: ok"
