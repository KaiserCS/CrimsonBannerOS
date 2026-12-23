// SPDX-License-Identifier: GPL-3.0-or-later
// Settings → VPN without GTK or NetworkManager: a VPN as NetworkManager describes it, WireGuard's settings checked
// and written, what an imported file does, and NetworkManager's errors in plain words.
namespace Vpn {

public enum Kind { WIREGUARD, OPENVPN, OTHER }

/// A VPN's file asks for the most that fits in a sensible one: anything larger isn't a VPN's file.
public const int64 LARGEST_FILE = 1024 * 1024;

public string[] list_of (string text) {
    string[] found = {};
    foreach (var part in text.replace (";", ",").replace (" ", ",").split (","))
        if (part.strip () != "") found += part.strip ();
    return found;
}

/// An address, with or without its prefix ("10.0.0.2/24"): its family, or INVALID.
public SocketFamily family_of (string text, bool prefix_allowed = true) {
    var parts = text.split ("/");
    if (parts.length > 2 || (parts.length == 2 && !prefix_allowed)) return SocketFamily.INVALID;
    var address = new InetAddress.from_string (parts[0]);
    if (address == null) return SocketFamily.INVALID;
    // GLib also takes the old short forms ("10.1" is 10.0.0.1), which are a slip here
    if (address.family == SocketFamily.IPV4 && parts[0].split (".").length != 4) return SocketFamily.INVALID;
    if (parts.length == 2) {
        uint64 prefix = 0;
        if (parts[1] == "" || !uint64.try_parse (parts[1], out prefix, null, 10) || prefix > (address.family == SocketFamily.IPV6 ? 128 : 32))
            return SocketFamily.INVALID;
    }
    return address.family;
}

private bool all_addresses (string text, bool prefix_allowed = true) {
    foreach (var one in list_of (text)) if (family_of (one, prefix_allowed) == SocketFamily.INVALID) return false;
    return true;
}

/// DNS servers as NetworkManager takes them, by family. False when one isn't an address.
public bool split_dns (string text, out string v4, out string v6) {
    string[] four = {}, six = {};
    v4 = v6 = "";
    foreach (var one in list_of (text)) {
        switch (family_of (one, false)) {
        case SocketFamily.IPV4: four += one; break;
        case SocketFamily.IPV6: six += one; break;
        default: return false;
        }
    }
    v4 = string.joinv (",", four);
    v6 = string.joinv (",", six);
    return true;
}

// ── WireGuard ──

/// A WireGuard key: 32 bytes in base64.
public bool valid_key (string text) {
    return Regex.match_simple ("^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$", text);
}

/// "vpn.example.org:51820", "192.0.2.1:51820" or "[2001:db8::1]:51820".
public bool valid_endpoint (string text) {
    int colon = text.last_index_of (":");
    uint64 port = 0;
    if (colon < 1 || !uint64.try_parse (text.substring (colon + 1), out port, null, 10) || port < 1 || port > 65535) return false;
    var host = text.substring (0, colon);
    if (host.has_prefix ("[") && host.has_suffix ("]"))
        return family_of (host.substring (1, host.length - 2), false) == SocketFamily.IPV6;
    return Regex.match_simple ("^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$", host);
}

/// The name of a tunnel's network interface: what NetworkManager takes a WireGuard file by, 15 plain characters at
/// most, and not one that's in use. The name people see is kept beside it.
public string tunnel_name (string name, string[] taken) {
    var plain = new StringBuilder ();
    foreach (char c in name.down ().to_utf8 ()) {
        if (c.isalnum ()) plain.append_c (c);
        else if (plain.len > 0 && plain.str[plain.len - 1] != '-') plain.append_c ('-');
    }
    string start = plain.str.substring (0, long.min (15, plain.len));
    while (start.has_suffix ("-")) start = start.substring (0, start.length - 1);
    if (start == "" || start == "all" || start == "default") start = "vpn";
    string found = start;
    for (int i = 2; found in taken; i++) {
        string end = i.to_string ();
        found = start.substring (0, int.min (start.length, 15 - end.length)) + end;
    }
    return found;
}

/// WireGuard's settings, written by hand.
public class WireGuard : Object {
    public string private_key = "";
    public string address = "";
    public string dns = "";
    public string server_key = "";
    public string shared_key = "";
    public string endpoint = "";
    public string allowed = "0.0.0.0/0, ::/0";

    /// What's wrong with them, for the person to put right; empty when nothing is.
    public string problem () {
        if (!valid_key (private_key)) return "This computer's private key isn't a WireGuard key: 44 characters, ending in =.";
        if (list_of (address).length == 0 || !all_addresses (address))
            return "Write the address the VPN gave this computer, such as 10.0.0.2/24.";
        if (!all_addresses (dns, false)) return "DNS servers are addresses, such as 10.0.0.1.";
        if (!valid_key (server_key)) return "The server's public key isn't a WireGuard key: 44 characters, ending in =.";
        if (shared_key != "" && !valid_key (shared_key)) return "The shared key isn't a WireGuard key. Leave it empty if you weren't given one.";
        if (!valid_endpoint (endpoint)) return "Write the server with its port, such as vpn.example.org:51820.";
        if (list_of (allowed).length == 0 || !all_addresses (allowed))
            return "Write which networks go through the VPN, such as 10.0.0.0/24, or 0.0.0.0/0, ::/0 for everything.";
        return "";
    }

    /// As the file wg-quick and NetworkManager read.
    public string text () {
        var s = new StringBuilder ("[Interface]\n");
        s.append_printf ("PrivateKey = %s\nAddress = %s\n", private_key, string.joinv (", ", list_of (address)));
        if (list_of (dns).length > 0) s.append_printf ("DNS = %s\n", string.joinv (", ", list_of (dns)));
        s.append_printf ("\n[Peer]\nPublicKey = %s\n", server_key);
        if (shared_key != "") s.append_printf ("PresharedKey = %s\n", shared_key);
        // the keepalive is for a computer behind a router, as nearly every one is: the way back stays open
        s.append_printf ("Endpoint = %s\nAllowedIPs = %s\nPersistentKeepalive = 25\n", endpoint, string.joinv (", ", list_of (allowed)));
        return s.str;
    }
}

// ── a VPN's file ──

/// What a VPN's file is, by what's in it: a WireGuard file is often called .conf, and so is an OpenVPN one.
public Kind kind_of_file (string text) {
    foreach (var raw in text.split ("\n")) {
        var line = raw.strip ().down ();
        if (line == "[interface]") return Kind.WIREGUARD;
        if (line == "client" || line == "tls-client" || line.has_prefix ("remote ") || line.has_prefix ("remote\t")) return Kind.OPENVPN;
    }
    return Kind.OTHER;
}

/// What the person should know about a VPN's file once it's added; empty when there's nothing.
public string file_notes (string text) {
    bool four = false, six = false, scripts = false;
    bool wireguard = kind_of_file (text) == Kind.WIREGUARD;
    foreach (var raw in text.split ("\n")) {
        var line = raw.strip ();
        if (line.has_prefix ("#") || line.has_prefix (";")) continue;
        if (wireguard) {
            int equals = line.index_of ("=");
            if (equals < 0) continue;
            var key = line.substring (0, equals).strip ().down ();
            if (key == "preup" || key == "postup" || key == "predown" || key == "postdown") scripts = true;
            if (key != "allowedips") continue;
            foreach (var net in list_of (line.substring (equals + 1))) {
                if (net == "0.0.0.0/0") four = true;
                if (net == "::/0") six = true;
            }
        } else if (Regex.match_simple ("^(up|down|route-up|ipchange)\\s", line)) scripts = true;
    }
    string[] notes = {};
    if (scripts) notes += "The file also has commands to run when connecting. They aren't run here.";
    if (four && !six) notes += "This VPN carries IPv4 only: IPv6 traffic goes outside it.";
    return string.joinv (" ", notes);
}

// ── a VPN NetworkManager keeps ──

public class Connection : Object {
    public string uuid = "";
    public string name = "";
    public Kind kind = Kind.OTHER;
    public string state = "";              // nmcli's: "activated", "activating"… or empty
    public string server = "";
    public bool automatic;
    public bool all_traffic;               // the default route goes through it, when it has one to offer
    public bool offers_all = true;         // WireGuard's file says which networks may go through it
    public string dns = "";
    public string user = "";
    public bool wants_password;
    public bool remembers;                 // NetworkManager has the password
    public string key_file = "";           // the person's own key, which can have a password of its own
    public bool remembers_key;

    public bool on { get { return state == "activated"; } }

    public string kind_name () {
        switch (kind) {
        case Kind.WIREGUARD: return "WireGuard";
        case Kind.OPENVPN: return "OpenVPN";
        default: return "VPN";
        }
    }

    public string about () {
        string[] parts = { kind_name () };
        if (server != "") parts += server;
        if (on) parts += "Connected";
        else if (state == "activating") parts += "Connecting";
        else if (automatic && kind == Kind.WIREGUARD) parts += "Connects automatically";
        return string.joinv (" · ", parts);
    }

    private static Variant? value (Variant settings, string group, string key, string type) {
        var g = settings.lookup_value (group, new VariantType ("a{sv}"));
        return g == null ? null : g.lookup_value (key, new VariantType (type));
    }

    private static bool flag (Variant settings, string group, string key, bool otherwise) {
        var v = value (settings, group, key, "b");
        return v == null ? otherwise : v.get_boolean ();
    }

    private static string word (Variant settings, string group, string key) {
        var v = value (settings, group, key, "s");
        return v == null ? "" : v.get_string ();
    }

    /// From what NetworkManager's GetSettings answers (a{sa{sv}}), which never has the secrets.
    public Connection.from_settings (Variant settings) {
        uuid = word (settings, "connection", "uuid");
        name = word (settings, "connection", "id");
        automatic = flag (settings, "connection", "autoconnect", true);
        all_traffic = !flag (settings, "ipv4", "never-default", false);
        string[] servers = {};
        foreach (var family in new string[] { "ipv4", "ipv6" }) {
            var given = value (settings, family, "dns-data", "as");
            if (given != null) foreach (var one in given.get_strv ()) servers += one;
        }
        dns = string.joinv (", ", servers);
        if (word (settings, "connection", "type") == "wireguard") {
            kind = Kind.WIREGUARD;
            offers_all = false;
            var peers = value (settings, "wireguard", "peers", "aa{sv}");
            for (size_t i = 0; peers != null && i < peers.n_children (); i++) {
                var peer = peers.get_child_value (i);
                var end = peer.lookup_value ("endpoint", VariantType.STRING);
                if (end != null && server == "") server = end.get_string ();
                var nets = peer.lookup_value ("allowed-ips", new VariantType ("as"));
                if (nets != null) foreach (var net in nets.get_strv ()) if (net.has_suffix ("/0")) offers_all = true;
            }
            return;
        }
        if (word (settings, "vpn", "service-type") != "org.freedesktop.NetworkManager.openvpn") return;
        kind = Kind.OPENVPN;
        var data = value (settings, "vpn", "data", "a{ss}");
        if (data == null) return;
        var it = data.iterator ();
        string key, text;
        while (it.next ("{ss}", out key, out text)) {
            switch (key) {
            case "remote": server = text.split (",")[0].strip ().split (" ")[0]; break;
            case "username": user = text; break;
            case "connection-type": wants_password = text == "password" || text == "password-tls"; break;
            case "password-flags": remembers = text == "0"; break;
            case "cert-pass-flags": remembers_key = text == "0"; break;
            case "key": key_file = text; break;
            }
        }
        // "vpn.example.org:1194:udp": the server's name is what tells one VPN from another
        if (server.has_suffix (":udp") || server.has_suffix (":tcp")) server = server.substring (0, server.length - 4);
    }
}

/// The same settings with the person's name and passwords in them, to give back to NetworkManager. Remembered, the
/// passwords go with them, and NetworkManager keeps them where only the system can read; not remembered, it's told to
/// ask each time and any it kept are gone.
public Variant with_sign_in (Variant settings, string user, string password, string key_password, bool remember) {
    var all = new VariantDict ();
    var whole = new VariantBuilder (new VariantType ("a{sa{sv}}"));
    var it = settings.iterator ();
    string group;
    Variant values;
    while (it.next ("{s@a{sv}}", out group, out values)) {
        if (group == "vpn") all = new VariantDict (values);
        else whole.add ("{s@a{sv}}", group, values);
    }
    var data = new VariantBuilder (new VariantType ("a{ss}"));
    var had = all.lookup_value ("data", new VariantType ("a{ss}"));
    if (had != null) {
        var pairs = had.iterator ();
        string key, text;
        while (pairs.next ("{ss}", out key, out text))
            if (key != "username" && key != "password-flags" && key != "cert-pass-flags") data.add ("{ss}", key, text);
    }
    if (user != "") data.add ("{ss}", "username", user);
    // NetworkManager's flags: 0 keeps the secret itself, 2 has it asked for each time
    data.add ("{ss}", "password-flags", remember ? "0" : "2");
    if (key_password != "" || !remember) data.add ("{ss}", "cert-pass-flags", remember ? "0" : "2");
    all.insert_value ("data", data.end ());
    var secrets = new VariantBuilder (new VariantType ("a{ss}"));
    if (remember) {
        if (password != "") secrets.add ("{ss}", "password", password);
        if (key_password != "") secrets.add ("{ss}", "cert-pass", key_password);
    }
    all.insert_value ("secrets", secrets.end ());
    whole.add ("{s@a{sv}}", "vpn", all.end ());
    return whole.end ();
}

/// A line of the file nmcli takes passwords from. It undoes backslashes and drops the spaces at a value's ends, so
/// those are written as it reads them.
public string secret_line (string property, string secret) {
    var s = new StringBuilder (property + ":");
    for (int i = 0; i < secret.length; i++) {
        char c = secret[i];
        if (c == '\\') s.append ("\\\\");
        else if (c == ' ' && (i == 0 || i == secret.length - 1)) s.append ("\\040");
        else s.append_c (c);
    }
    s.append_c ('\n');
    return s.str;
}

/// Why NetworkManager couldn't connect, in plain words (its own, when they're not known here).
public string failure (string said, string name) {
    if (said.contains ("source connection")) return "Connect to a network first, then to %s.".printf (name);
    if (said.contains ("No valid secrets") || said.contains ("login failed") || said.contains ("Login failed"))
        return "%s didn't accept the name or password. Try them again.".printf (name);
    if (said.contains ("VPN plugin") || said.contains ("VPN service") && said.contains ("not installed"))
        return "This kind of VPN needs a NetworkManager plugin that isn't installed (for OpenVPN, networkmanager-openvpn).";
    if (said.contains ("Not authorized") || said.contains ("Insufficient privileges") || said.contains ("PermissionDenied"))
        return "That needs an administrator's password.";
    if (said.contains ("timed out") || said == "" || said == "The system command failed.")
        return "%s didn't answer. Check the server's address, your network and any name and password.".printf (name);
    var line = said.split ("\n")[0].strip ();
    if (line.has_prefix ("Error: ")) line = line.substring (7);
    else if (!line.has_prefix ("GDBus.Error")) return line;         // our own words already
    return "That didn’t work: " + line;
}
}
