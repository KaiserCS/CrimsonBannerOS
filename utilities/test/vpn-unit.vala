// SPDX-License-Identifier: GPL-3.0-or-later
// Settings → VPN's model (vpnmodel.vala): keys, addresses and names checked, the file written, what's in a file, what
// NetworkManager keeps, passwords handed over, and its errors in plain words.
using Vpn;

const string KEY = "yAnz5TF+lXXJte14tji3zlMNq+hd2rYUIgJBgB3fBmk=";

WireGuard good () {
    var w = new WireGuard ();
    w.private_key = w.server_key = KEY;
    w.address = "10.0.0.2/24, fd00::2/64";
    w.endpoint = "vpn.example.org:51820";
    return w;
}

Variant parse (string text) {
    try { return Variant.parse (new VariantType ("a{sa{sv}}"), text); }
    catch (VariantParseError e) { error ("%s", e.message); }
}

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/vpn/checks", () => {
        assert (valid_key (KEY) && !valid_key ("") && !valid_key (KEY + "\nPostUp = x") && !valid_key (KEY.substring (1)));
        foreach (var ok in new string[] { "vpn.example.org:51820", "192.0.2.1:1", "[2001:db8::1]:65535" }) assert (valid_endpoint (ok));
        foreach (var bad in new string[] { "", "vpn.example.org", ":51820", "vpn.example.org:0", "vpn.example.org:65536", "2001:db8::1:5x",
                                           "[192.0.2.1]:5", "a b:5", "a:5\nx" }) assert (!valid_endpoint (bad));
        assert (family_of ("10.0.0.2/24") == SocketFamily.IPV4 && family_of ("fd00::2/64") == SocketFamily.IPV6);
        foreach (var bad in new string[] { "10.0.0.2/33", "fd00::2/129", "10.0.0/24", "10.0.0.2/", "10.0.0.2/1/2", "x" })
            assert (family_of (bad) == SocketFamily.INVALID);
        string v4, v6;
        assert (split_dns ("10.0.0.1, fd00::1 9.9.9.9", out v4, out v6) && v4 == "10.0.0.1,9.9.9.9" && v6 == "fd00::1");
        assert (split_dns ("", out v4, out v6) && v4 == "" && v6 == "");
        assert (!split_dns ("dns.example.org", out v4, out v6) && !split_dns ("10.0.0.1/24", out v4, out v6));
    });

    Test.add_func ("/vpn/tunnel-name", () => {
        assert (tunnel_name ("Committee network, east", {}) == "committee-netwo");
        assert (tunnel_name ("Büro", {}) == "b-ro" && tunnel_name ("委员会", {}) == "vpn" && tunnel_name ("all", {}) == "vpn");
        assert (tunnel_name ("wg0", { "lo", "wg0", "wg02" }) == "wg03");
        assert (tunnel_name ("Committee network, east", { "committee-netwo" }) == "committee-netw2");
        assert (tunnel_name ("../etc/x y", {}) == "etc-x-y");
    });

    Test.add_func ("/vpn/by-hand", () => {
        var w = good ();
        assert (w.problem () == "");
        assert (w.text () == "[Interface]\nPrivateKey = %s\nAddress = 10.0.0.2/24, fd00::2/64\n\n[Peer]\nPublicKey = %s\nEndpoint = vpn.example.org:51820\nAllowedIPs = 0.0.0.0/0, ::/0\nPersistentKeepalive = 25\n".printf (KEY, KEY));
        w.dns = "10.0.0.1"; w.shared_key = KEY;
        assert (w.problem () == "" && w.text ().contains ("DNS = 10.0.0.1\n") && w.text ().contains ("PresharedKey = " + KEY));
        w = good (); w.private_key = "x"; assert (w.problem ().contains ("private key"));
        w = good (); w.address = ""; assert (w.problem ().contains ("address"));
        w = good (); w.dns = "10.0.0.1/8"; assert (w.problem ().contains ("DNS"));
        w = good (); w.server_key = ""; assert (w.problem ().contains ("public key"));
        w = good (); w.shared_key = "x"; assert (w.problem ().contains ("shared key"));
        w = good (); w.endpoint = "vpn.example.org"; assert (w.problem ().contains ("port"));
        w = good (); w.allowed = " , "; assert (w.problem ().contains ("networks"));
    });

    Test.add_func ("/vpn/files", () => {
        assert (kind_of_file ("# ours\r\n[Interface]\r\nPrivateKey = x\r\n") == Kind.WIREGUARD);
        assert (kind_of_file ("client\nremote a 1194\n") == Kind.OPENVPN && kind_of_file ("  remote a 1194") == Kind.OPENVPN);
        assert (kind_of_file ("nameserver 10.0.0.1\n") == Kind.OTHER && kind_of_file ("") == Kind.OTHER);
        assert (file_notes (good ().text ()) == "");
        assert (file_notes ("[Interface]\n[Peer]\nAllowedIPs=0.0.0.0/0\n").contains ("IPv4 only"));
        assert (file_notes ("[Interface]\n[Peer]\nAllowedIPs = 10.0.0.0/8\n") == "");
        assert (file_notes ("[Interface]\nPostUp = iptables -A x\n").contains ("commands"));
        assert (file_notes ("[Interface]\n#PostUp = iptables\n") == "");
        assert (file_notes ("client\nup /etc/openvpn/x.sh\n").contains ("commands") && file_notes ("client\nremote up 1\n") == "");
    });

    Test.add_func ("/vpn/kept", () => {
        var w = new Connection.from_settings (parse ("""{'connection': {'id': <'Committee'>, 'uuid': <'u1'>, 'type': <'wireguard'>, 'autoconnect': <false>},
            'ipv4': {'dns-data': <['10.0.0.1']>, 'never-default': <true>}, 'ipv6': {'dns-data': <['fd00::1']>},
            'wireguard': {'peers': <[{'endpoint': <'vpn.example.org:51820'>, 'allowed-ips': <['0.0.0.0/0']>}]>}}"""));
        assert (w.kind == Kind.WIREGUARD && w.uuid == "u1" && !w.automatic && !w.all_traffic && w.offers_all && w.dns == "10.0.0.1, fd00::1");
        assert (w.about () == "WireGuard · vpn.example.org:51820");
        w = new Connection.from_settings (parse ("""{'connection': {'id': <'Lab'>, 'uuid': <'u2'>, 'type': <'wireguard'>},
            'wireguard': {'peers': <[{'allowed-ips': <['10.0.0.0/8']>}]>}}"""));
        assert (w.automatic && w.all_traffic && !w.offers_all && w.about () == "WireGuard · Connects automatically");
        var settings = parse ("""{'connection': {'id': <'Archive'>, 'uuid': <'u3'>, 'type': <'vpn'>}, 'ipv4': {'method': <'auto'>},
            'vpn': {'service-type': <'org.freedesktop.NetworkManager.openvpn'>, 'data': <{'remote': 'a.example:1194:udp, b.example:1194',
            'connection-type': 'password-tls', 'password-flags': '1', 'key': '/k.pem'}>}}""");
        var o = new Connection.from_settings (settings);
        o.state = "activated";
        assert (o.kind == Kind.OPENVPN && o.wants_password && !o.remembers && o.key_file == "/k.pem" && o.offers_all);
        assert (o.on && o.about () == "OpenVPN · a.example:1194 · Connected");

        // a password to remember goes in, everything else stays; not to remember, none does
        var kept = with_sign_in (settings, "rosa, r", "p a,ss", "key", true);
        o = new Connection.from_settings (kept);
        assert (o.user == "rosa, r" && o.remembers && o.remembers_key && o.server == "a.example:1194" && o.uuid == "u3");
        assert (kept.n_children () == 3);
        var secrets = kept.lookup_value ("vpn", new VariantType ("a{sv}")).lookup_value ("secrets", new VariantType ("a{ss}"));
        string secret = "";
        assert (secrets.lookup ("password", "s", out secret) && secret == "p a,ss" && secrets.lookup ("cert-pass", "s", out secret) && secret == "key");
        kept = with_sign_in (kept, "rosa", "p a,ss", "key", false);
        o = new Connection.from_settings (kept);
        assert (o.user == "rosa" && !o.remembers && !o.remembers_key && !kept.print (false).contains ("p a,ss"));
    });

    Test.add_func ("/vpn/said", () => {
        assert (secret_line ("p", "plain:x,#") == "p:plain:x,#\n");
        assert (secret_line ("p", " a\\b c ") == "p:\\040a\\\\b c\\040\n" && secret_line ("p", " ") == "p:\\040\n");
        assert (failure ("Error: Connection activation failed: Could not find source connection.", "Lab").contains ("Connect to a network first"));
        assert (failure ("Error: Connection activation failed: No valid secrets\nHint: use…", "Lab").contains ("name or password"));
        assert (failure ("That isn’t a VPN’s file.", "Lab") == "That isn’t a VPN’s file.");
        assert (failure ("The system command failed.", "Lab").contains ("didn't answer"));
        assert (failure ("Error: Something new.\nHint: x", "Lab") == "That didn’t work: Something new.");
    });

    return Test.run ();
}
