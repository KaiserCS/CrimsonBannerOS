// SPDX-License-Identifier: GPL-3.0-or-later
// VPNs through NetworkManager, for Settings → VPN. nmcli adds, changes and connects them; what a VPN is
// and a password to remember go over NetworkManager's own D-Bus interface, because nmcli can't show a WireGuard
// server and can only be given a password to keep on its command line, where other programs can see it.
namespace Vpn {

// nmcli escapes colons and backslashes in terse fields.
private string[] nmcli_fields (string line) {
    string[] fields = {};
    var field = new StringBuilder ();
    bool escaped = false;
    for (int i = 0; i < line.length; i++) {
        char c = line[i];
        if (c == ':' && !escaped) {
            fields += field.str;
            field.truncate (0);
        } else if (c == '\\' && !escaped) {
            escaped = true;
            continue;
        } else field.append_c (c);
        escaped = false;
    }
    fields += field.str;
    return fields;
}

// The id in nmcli's "Connection 'name' (id) successfully added."
private string added_connection (string said) throws Error {
    int end = said.last_index_of (") successfully added"), start = end < 0 ? -1 : said.substring (0, end).last_index_of ("(");
    if (start < 0) throw new IOError.INVALID_DATA ("NetworkManager didn't say which connection it added.");
    return said.substring (start + 1, end - start - 1);
}

public class Service : Object {
    private const string NAME = "org.freedesktop.NetworkManager";
    private const string SETTINGS = "/org/freedesktop/NetworkManager/Settings";
    private DBusConnection? bus;
    private uint[] watches = {};
    private uint soon = 0;
    public string? nmcli { get; private set; }

    /// A VPN connected, dropped, was added or went: by this window, another program or the network itself.
    public signal void changed ();

    construct { nmcli = Environment.find_program_in_path ("nmcli"); }

    public async void watch () {
        if (nmcli == null || watches.length > 0) return;
        try { yield open (); }
        catch (Error e) { return; }
        foreach (var what in new string[] { "org.freedesktop.NetworkManager.Connection.Active\tStateChanged",
                                            "org.freedesktop.NetworkManager.Settings\tNewConnection",
                                            "org.freedesktop.NetworkManager.Settings\tConnectionRemoved",
                                            "org.freedesktop.NetworkManager.Settings.Connection\tUpdated" }) {
            var parts = what.split ("\t");
            watches += bus.signal_subscribe (NAME, parts[0], parts[1], null, null, DBusSignalFlags.NONE, () => {
                if (soon == 0) soon = Timeout.add (250, () => { soon = 0; changed (); return Source.REMOVE; });
            });
        }
    }

    public void stop () {
        foreach (var id in watches) bus.signal_unsubscribe (id);
        watches = {};
        if (soon != 0) { Source.remove (soon); soon = 0; }
    }

    private async void open () throws Error {
        if (bus == null) bus = yield Bus.get (BusType.SYSTEM);
    }

    private async string run (string[] args, uint seconds = 15) throws Error {
        if (nmcli == null) throw new IOError.NOT_FOUND ("Install NetworkManager to manage VPNs here.");
        string[] argv = { nmcli };
        foreach (var a in args) argv += a;
        return yield settings_command (argv, seconds);
    }

    private async string path_of (string uuid) throws Error {
        yield open ();
        var found = yield bus.call (NAME, SETTINGS, NAME + ".Settings", "GetConnectionByUuid", new Variant ("(s)", uuid),
                                    new VariantType ("(o)"), DBusCallFlags.NONE, 5000);
        return found.get_child_value (0).get_string ();
    }

    private async Variant settings_of (string path) throws Error {
        var answer = yield bus.call (NAME, path, NAME + ".Settings.Connection", "GetSettings", null,
                                     new VariantType ("(a{sa{sv}})"), DBusCallFlags.NONE, 5000);
        return answer.get_child_value (0);
    }

    public async Connection[] list () throws Error {
        var found = new GenericArray<Connection> ();
        foreach (var line in (yield run ({ "-t", "-f", "UUID,TYPE,STATE", "connection", "show" })).split ("\n")) {
            var f = nmcli_fields (line);
            if (f.length != 3 || (f[1] != "vpn" && f[1] != "wireguard")) continue;
            var one = new Connection.from_settings (yield settings_of (yield path_of (f[0])));
            one.state = f[2];
            found.add (one);
        }
        // nmcli puts the connected ones first, which would move a row from under the pointer as it connects
        found.sort ((a, b) => a.name.collate (b.name));
        return found.data;
    }

    private async void change (string uuid, string[] what) throws Error {
        string[] args = { "connection", "modify", "uuid", uuid };
        foreach (var w in what) args += w;
        yield run (args, 60);
    }

    // ── adding and forgetting ──

    /// Adds a VPN from a file, and answers its id, its name and what the person should know about it.
    public async string add_file (File file, out string name, out string notes) throws Error {
        name = notes = "";
        var info = yield file.query_info_async (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE);
        if (info.get_size () > LARGEST_FILE) throw new IOError.INVALID_DATA ("That isn’t a VPN’s file.");
        uint8[] data;
        yield file.load_contents_async (null, out data, null);
        unowned string text = (string) data;
        name = file.get_basename ();
        int dot = name.last_index_of (".");
        if (dot > 0) name = name.substring (0, dot);
        if (!text.validate ()) throw new IOError.INVALID_DATA ("That isn’t a VPN’s file.");
        notes = file_notes (text);
        switch (kind_of_file (text)) {
        case Kind.WIREGUARD: return yield add_wireguard (name, text);
        case Kind.OPENVPN:
            var path = file.get_path ();
            if (path == null) throw new IOError.INVALID_DATA ("Copy the file to this computer first.");
            // from where it is: it can name certificates beside it
            var uuid = added_connection (yield run ({ "connection", "import", "type", "openvpn", "file", path }));
            yield settle (uuid, name);
            return uuid;
        default:
            throw new IOError.INVALID_DATA ("That isn’t a WireGuard or OpenVPN file.");
        }
    }

    public async string add_wireguard (string name, string text) throws Error {
        string[] taken = {};
        try {
            var dir = Dir.open ("/sys/class/net");
            string? n;
            while ((n = dir.read_name ()) != null) taken += n;
        } catch (FileError e) { }
        foreach (var line in (yield run ({ "-t", "-f", "UUID,TYPE", "connection", "show" })).split ("\n")) {
            var f = nmcli_fields (line);
            if (f.length != 2 || f[1] != "wireguard") continue;
            taken += (yield run ({ "-g", "connection.interface-name", "connection", "show", "uuid", f[0] })).strip ();
        }
        // nmcli names the tunnel after the file, so it gets a copy with a name that fits: in a folder only this person
        // can open, in memory, and gone straight after
        string? folder = DirUtils.mkdtemp (Path.build_filename (Environment.get_user_runtime_dir (), "crimson-vpn-XXXXXX"));
        if (folder == null) throw new IOError.FAILED ("Couldn’t prepare the VPN’s file.");
        var copy = Path.build_filename (folder, tunnel_name (name, taken) + ".conf");
        string uuid = "";
        try {
            FileUtils.set_contents (copy, text);
            uuid = added_connection (yield run ({ "connection", "import", "type", "wireguard", "file", copy }));
        } finally {
            FileUtils.remove (copy);
            DirUtils.remove (folder);
        }
        yield settle (uuid, name);
        // NetworkManager connects a WireGuard VPN as it's added; connecting is the person's to ask for
        try { yield run ({ "connection", "down", "uuid", uuid }); } catch (Error e) { }
        return uuid;
    }

    /// A VPN just added: its name, connecting only when asked, and its own DNS servers in place of the network's.
    private async void settle (string uuid, string name) throws Error {
        try {
            yield change (uuid, { "connection.id", name, "connection.autoconnect", "no",
                                  "ipv4.dns-priority", ONLY_ITS_DNS, "ipv6.dns-priority", ONLY_ITS_DNS });
        } catch (Error e) {
            // half set up, it could connect by itself: better not there at all
            try { yield run ({ "connection", "delete", "uuid", uuid }); } catch (Error gone) { }
            throw e;
        }
    }

    // below zero, a VPN's servers replace the network's; at NetworkManager's own value both are asked, and the network
    // learns what's looked up
    private const string ONLY_ITS_DNS = "-50";

    public async void forget (string uuid) throws Error {
        yield run ({ "connection", "delete", "uuid", uuid }, 60);
    }

    // ── settings ──

    public async void set_automatic (string uuid, bool on) throws Error {
        yield change (uuid, { "connection.autoconnect", on ? "yes" : "no" });
    }

    public async void set_all_traffic (string uuid, bool all) throws Error {
        string never = all ? "no" : "yes", priority = all ? ONLY_ITS_DNS : "0";
        yield change (uuid, { "ipv4.never-default", never, "ipv6.never-default", never,
                              "ipv4.dns-priority", priority, "ipv6.dns-priority", priority });
    }

    /// DNS servers of the person's own; none, and the VPN's are used.
    public async void set_dns (string uuid, string servers) throws Error {
        string v4, v6;
        if (!split_dns (servers, out v4, out v6)) throw new IOError.INVALID_DATA ("DNS servers are addresses, such as 10.0.0.1.");
        string ignore = v4 + v6 == "" ? "no" : "yes";
        yield change (uuid, { "ipv4.dns", v4, "ipv6.dns", v6, "ipv4.ignore-auto-dns", ignore, "ipv6.ignore-auto-dns", ignore });
    }

    public async void forget_password (Connection vpn) throws Error { yield sign_in (vpn, vpn.user, "", "", false); }

    private async void sign_in (Connection vpn, string user, string password, string key_password, bool remember) throws Error {
        var path = yield path_of (vpn.uuid);
        var settings = with_sign_in (yield settings_of (path), user, password, key_password, remember);
        yield bus.call (NAME, path, NAME + ".Settings.Connection", "Update", new Variant.tuple ({ settings }), null,
                        DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, 60000);
    }

    // ── connecting ──

    // NetworkManager's NMVpnConnectionState
    private const uint32 NEEDS_SIGN_IN = 2;
    private const uint32 CONNECTING = 3;
    private bool asked_again;

    public async void disconnect_from (string uuid) throws Error { yield run ({ "connection", "down", "uuid", uuid }, 30); }

    public async void connect_to (string uuid, string[] more = {}) throws Error {
        string[] args = { "connection", "up", "uuid", uuid };
        foreach (var m in more) args += m;
        try { yield run (args, 45); }
        catch (Error e) {
            // NetworkManager goes on trying after nmcli has given up
            try { yield run ({ "connection", "down", "uuid", uuid }); } catch (Error off) { }
            throw e;
        }
    }

    /// With the name and passwords just written. Remembered ones that don't work aren't kept.
    public async void connect_with (Connection vpn, string user, string password, string key_password, bool remember) throws Error {
        yield sign_in (vpn, user, password, key_password, remember);
        if (remember) {
            try { yield connect_to (vpn.uuid); }
            catch (Error e) {
                try { yield sign_in (vpn, user, "", "", false); } catch (Error kept) { }
                throw e;
            }
            return;
        }
        // in a file only this person can read, never on a command line
        var secrets = Path.build_filename (Environment.get_user_runtime_dir (), "crimson-vpn-XXXXXX");
        int fd = FileUtils.mkstemp (secrets);
        if (fd < 0) throw new IOError.FAILED ("Couldn’t hand over the password.");
        Posix.close (fd);
        uint watch = 0;
        try {
            string lines = "";
            if (password != "") lines += secret_line ("vpn.secrets.password", password);
            if (key_password != "") lines += secret_line ("vpn.secrets.cert-pass", key_password);
            // written into the file made above: replacing it would lose its permissions
            FileUtils.set_contents_full (secrets, lines, -1, FileSetContentsFlags.NONE, 0600);
            // refused, NetworkManager asks again, and nmcli would wait for an answer it can't get: stop it there
            bool tried = false;
            asked_again = false;
            watch = bus.signal_subscribe (NAME, NAME + ".VPN.Connection", "VpnStateChanged", null, null, DBusSignalFlags.NONE,
                (c, sender, path, iface, signal_name, args) => {
                    uint32 state, reason;
                    args.get ("(uu)", out state, out reason);
                    if (state == CONNECTING) tried = true;
                    else if (state == NEEDS_SIGN_IN && tried && !asked_again) {
                        asked_again = true;
                        disconnect_from.begin (vpn.uuid, (o, r) => { try { disconnect_from.end (r); } catch (Error e) { } });
                    }
                });
            yield connect_to (vpn.uuid, { "passwd-file", secrets });
        } catch (Error e) {
            if (asked_again) throw new IOError.PERMISSION_DENIED ("No valid secrets");
            throw e;
        } finally {
            if (watch != 0) bus.signal_unsubscribe (watch);
            FileUtils.remove (secrets);
        }
    }
}
}
