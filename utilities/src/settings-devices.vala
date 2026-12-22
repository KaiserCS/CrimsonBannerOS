// SPDX-License-Identifier: GPL-3.0-or-later

private void clear_rows (Gtk.Box rows) {
    while (rows.get_first_child () != null) rows.remove (rows.get_first_child ());
}

private void device_note (Gtk.Box rows, string detail) {
    var text = Crimson.muted (detail);
    text.xalign = 0;
    rows.append (text);
}

// A thing on a device page (a network, a Bluetooth device, a printer, a print job): its icon, its name and a line about
// it, and what can be done with it at the end of the row.
private Gtk.Box device_row (string icon, string title, string detail, Gtk.Widget[] actions) {
    var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
    row.add_css_class ("settings-network");
    var image = new Gtk.Image.from_icon_name (icon);
    image.valign = Gtk.Align.CENTER;
    row.append (image);
    var names = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    names.hexpand = true;
    names.valign = Gtk.Align.CENTER;
    var name = new Gtk.Label (title);
    name.xalign = 0;
    name.ellipsize = Pango.EllipsizeMode.END;
    names.append (name);
    if (detail != "") {
        var line = Crimson.muted (detail);
        line.xalign = 0;
        line.add_css_class ("caption");
        line.wrap = true;
        names.append (line);
    }
    row.append (names);
    foreach (var action in actions) {
        action.valign = Gtk.Align.CENTER;
        row.append (action);
    }
    return row;
}

private Gtk.Button row_button (string label, string tip) {
    var b = new Gtk.Button.with_label (label);
    b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
    return b;
}

private Gtk.Button row_icon_button (string icon, string tip) {
    var b = new Gtk.Button.from_icon_name (icon);
    b.add_css_class ("flat");
    b.tooltip_text = tip;
    b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
    return b;
}

private Gtk.Box device_switch (string title, Gtk.Switch control) {
    control.valign = Gtk.Align.CENTER;
    control.update_property (Gtk.AccessibleProperty.LABEL, title, -1);
    return settings_labelled_row (title, control);
}

// nmcli escapes colons and backslashes in terse fields. Keep the original SSID for display.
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

// The Wi-Fi networks NetworkManager keeps, by network name, each with its connection's id: a connection can have
// another name than its network, and two can have the same one. The connection in use comes before the others.
private async HashTable<string, string> saved_networks (string nmcli) throws Error {
    var saved = new HashTable<string, string> (str_hash, str_equal);
    string[] active = {}, idle = {};
    foreach (string line in (yield settings_command ({ nmcli, "-t", "-f", "UUID,TYPE,DEVICE", "connection", "show" })).split ("\n")) {
        var f = nmcli_fields (line);
        if (f.length != 3 || f[1] != "802-11-wireless") continue;
        if (f[2] != "" && f[2] != "--") active += f[0]; else idle += f[0];
    }
    if (active.length + idle.length == 0) return saved;
    string[] ask = { nmcli, "-t", "-f", "connection.uuid,802-11-wireless.ssid", "connection", "show" };
    foreach (string id in active) { ask += "uuid"; ask += id; }
    foreach (string id in idle) { ask += "uuid"; ask += id; }
    string uuid = "";
    foreach (string line in (yield settings_command (ask)).split ("\n")) {
        if (line.has_prefix ("connection.uuid:")) uuid = line.substring ("connection.uuid:".length);
        else if (line.has_prefix ("802-11-wireless.ssid:")) {
            string ssid = line.substring ("802-11-wireless.ssid:".length);
            if (!saved.contains (ssid)) saved.insert (ssid, uuid);
        }
    }
    return saved;
}

// The id in nmcli's "Connection 'name' (id) successfully added."
private string added_connection (string said) throws Error {
    int end = said.last_index_of (") successfully added"), start = end < 0 ? -1 : said.substring (0, end).last_index_of ("(");
    if (start < 0) throw new IOError.INVALID_DATA ("NetworkManager didn't say which connection it added.");
    return said.substring (start + 1, end - start - 1);
}

// "Forget?", asked before a connection's password or file goes.
private async bool ask_to_forget (Gtk.Widget from, string name) {
    var window = from.get_root () as Gtk.Window;
    return window == null || (yield Crimson.ask (window, "Forget “%s”?".printf (name),
        "To use it again you'll need its password or file.", { "Cancel", "Forget" }, 0, 1, true)) == 1;
}

private class NetworkControls : Gtk.Box {
    private Gtk.Box networks = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Box interfaces = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Label status = Utility.status_line ();
    private Gtk.Switch wifi = new Gtk.Switch ();
    private Gtk.Switch airplane = new Gtk.Switch ();
    private Gtk.Button scan = new Gtk.Button.with_label ("Scan for networks");
    private bool busy = true;
    private bool sample;
    private DBusConnection? bus;
    private string? nmcli;
    private HashTable<string, string> saved = new HashTable<string, string> (str_hash, str_equal);   // network → connection

    public NetworkControls (DBusConnection? bus, bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.bus = bus;
        this.sample = sample;
        nmcli = Environment.find_program_in_path ("nmcli");
        append (device_switch ("Wi-Fi", wifi));
        append (device_switch ("Airplane mode", airplane));
        scan.halign = Gtk.Align.START;
        append (scan);
        append (status);
        networks.add_css_class ("settings-networks");
        append (networks);
        append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        var adapters = Crimson.kicker ("This computer");
        adapters.xalign = 0;
        append (adapters);
        append (interfaces);
        wifi.sensitive = false;
        airplane.sensitive = false;
        scan.sensitive = false;
        if (sample) {
            wifi.active = true;
            saved.insert ("Office Wi-Fi", "");
            networks.append (network_row ("Office Wi-Fi", true, 80, "WPA2"));
            networks.append (network_row ("Library", false, 64, "WPA2 WPA3"));
            networks.append (network_row ("Guest Wi-Fi", false, 41, ""));
            device_note (interfaces, "wlan0 (Wireless)  ·  Connected\nIPv4 192.168.1.24  ·  MAC 3c:52:82:0a:11:7e");
            return;
        }
        wifi.notify["active"].connect (() => {
            if (!busy) change_radio.begin ("wifi", wifi.active);
        });
        airplane.notify["active"].connect (() => {
            if (!busy) change_radio.begin ("all", !airplane.active);
        });
        scan.clicked.connect (() => load.begin (true));
        load.begin ();
    }

    private async void read_interfaces () {
        clear_rows (interfaces);
        if (bus == null) return;
        try {
            var result = yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell",
                "NetworkInterfaces", null, new VariantType ("(a(ssssb))"), DBusCallFlags.NO_AUTO_START, 5000);
            var rows = result.get_child_value (0).iterator ();
            string name, kind, ip, mac;
            bool up;
            while (rows.next ("(ssssb)", out name, out kind, out ip, out mac, out up)) {
                var state = up ? "Connected" : "Off";
                device_note (interfaces, "%s (%s)  ·  %s\nIPv4 %s  ·  MAC %s".printf (name, kind, state, ip, mac));
            }
            if (interfaces.get_first_child () == null) device_note (interfaces, "No network interfaces were found.");
        } catch (Error error) { device_note (interfaces, "Could not read the computer’s network interfaces."); }
    }

    private async void load (bool rescan = false, string failure = "") {
        busy = true;
        wifi.sensitive = false;
        airplane.sensitive = false;
        scan.sensitive = false;
        read_interfaces.begin ();
        if (nmcli == null) {
            status.label = "Install NetworkManager to manage Wi-Fi here.";
            return;
        }
        bool have_radio = false;
        try {
            var radio = yield settings_command ({ nmcli, "-t", "-f", "WIFI,WWAN", "radio" });
            var state = nmcli_fields (radio.strip ());
            if (state.length < 2) throw new IOError.INVALID_DATA ("Invalid radio status.");
            wifi.active = state[0] == "enabled";
            airplane.active = state[0] == "disabled" && state[1] == "disabled";
            have_radio = true;
            if (wifi.active) {
                status.label = rescan ? "Scanning for Wi-Fi networks…" : "Reading nearby networks…";
                var found = yield settings_command ({ nmcli, "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "device", "wifi", "list",
                    "--rescan", rescan ? "yes" : "auto" }, 30);
                try { saved = yield saved_networks (nmcli); }
                catch (Error error) { saved.remove_all (); }
                clear_rows (networks);
                var seen = new GenericSet<string> (str_hash, str_equal);
                foreach (string line in found.split ("\n")) {
                    var fields = nmcli_fields (line);
                    if (fields.length != 4 || fields[1] == "" || seen.contains (fields[1])) continue;
                    seen.add (fields[1]);
                    networks.append (network_row (fields[1], fields[0] == "*", int.parse (fields[2]),
                                                  fields[3] == "--" ? "" : fields[3]));
                }
                status.label = networks.get_first_child () == null ? "No nearby Wi-Fi networks found." : "";
            } else {
                clear_rows (networks);
                status.label = "Wi-Fi is off.";
            }
        } catch (Error error) { status.label = "Could not read the NetworkManager status. Refresh settings and try again."; }
        if (failure != "") status.label = failure;
        wifi.sensitive = have_radio;
        airplane.sensitive = have_radio;
        scan.sensitive = have_radio && wifi.active;
        busy = false;
    }

    // One network: its strength, its name, whether it's locked or known, and the one thing to do with it.
    private Gtk.Widget network_row (string ssid, bool connected, int level, string security) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        row.add_css_class ("settings-network");
        string strength = level >= 75 ? "excellent" : level >= 50 ? "good" : level >= 25 ? "ok" : "weak";
        var bars = new Gtk.Image.from_icon_name ("network-wireless-signal-%s-symbolic".printf (strength));
        bars.tooltip_text = "Signal %d%%".printf (level);
        row.append (bars);
        var names = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        names.hexpand = true;
        var title = new Gtk.Label (ssid);
        title.xalign = 0;
        title.ellipsize = Pango.EllipsizeMode.END;
        names.append (title);
        string[] facts = {};
        if (connected) facts += "Connected";
        else if (saved.contains (ssid)) facts += "Saved";
        facts += security == "" ? "Open" : security.replace (" ", ", ");
        var detail = Crimson.muted (string.joinv (" · ", facts));
        detail.xalign = 0;
        detail.add_css_class ("caption");
        names.append (detail);
        row.append (names);
        if (security != "") {
            var padlock = new Gtk.Image.from_icon_name ("changes-prevent-symbolic");
            padlock.tooltip_text = "Needs a password";
            row.append (padlock);
        }
        string? profile = saved.lookup (ssid);
        if (profile != null && !connected) {
            var forget = new Gtk.Button.from_icon_name ("user-trash-symbolic");
            forget.add_css_class ("flat");
            forget.valign = Gtk.Align.CENTER;
            forget.tooltip_text = "Forget this network";
            forget.update_property (Gtk.AccessibleProperty.LABEL, "Forget " + ssid, -1);
            forget.clicked.connect (() => forget_network.begin (ssid, profile));
            row.append (forget);
        }
        if (connected) {
            var off = new Gtk.Button.with_label ("Disconnect");
            off.valign = Gtk.Align.CENTER;
            off.sensitive = profile != null;
            off.clicked.connect (() => run_wifi.begin ({ "connection", "down", "uuid", profile }, "Disconnected from " + ssid + "."));
            row.append (off);
        } else if (profile != null || security == "") {
            var on = new Gtk.Button.with_label ("Connect");
            on.valign = Gtk.Align.CENTER;
            if (profile != null) on.clicked.connect (() => run_wifi.begin ({ "connection", "up", "uuid", profile }, "Connected to " + ssid + ".", 45));
            else on.clicked.connect (() => run_wifi.begin ({ "device", "wifi", "connect", ssid }, "Connected to " + ssid + ".", 45));
            row.append (on);
        } else if (security.contains ("802.1X")) {
            // a user name, certificates and more: NetworkManager's own editor asks for them
            var on = new Gtk.Button.with_label ("Set up…");
            on.valign = Gtk.Align.CENTER;
            on.clicked.connect (() => {
                var editor = Environment.find_program_in_path ("nm-connection-editor");
                if (editor == null) {
                    status.label = ssid + " needs a user name too. Install nm-connection-editor to set it up.";
                    return;
                }
                try {
                    new Subprocess.newv ({ editor, "--create", "--type=802-11-wireless" }, SubprocessFlags.NONE);
                    status.label = "Add %s in the connection editor, then scan again.".printf (ssid);
                } catch (Error error) { status.label = "Couldn’t open the connection editor."; }
            });
            row.append (on);
        } else {
            var on = new Gtk.MenuButton ();
            on.label = "Connect";
            on.valign = Gtk.Align.CENTER;
            on.always_show_arrow = false;
            var pop = new Gtk.Popover ();
            var ask = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            ask.margin_start = 10;
            ask.margin_end = 10;
            ask.margin_top = 10;
            ask.margin_bottom = 10;
            var what = new Gtk.Label ("Password for “%s”".printf (ssid));
            what.xalign = 0;
            ask.append (what);
            var password = new Gtk.PasswordEntry ();
            password.show_peek_icon = true;
            password.width_chars = 24;
            password.update_property (Gtk.AccessibleProperty.LABEL, "Wi-Fi password", -1);
            ask.append (password);
            var go = new Gtk.Button.with_label ("Connect");
            go.add_css_class ("suggested-action");
            go.halign = Gtk.Align.END;
            ask.append (go);
            pop.child = ask;
            on.popover = pop;
            go.clicked.connect (() => submit_password (pop, password, ssid, security));
            password.activate.connect (() => submit_password (pop, password, ssid, security));
            row.append (on);
        }
        return row;
    }

    private void submit_password (Gtk.Popover pop, Gtk.PasswordEntry password, string ssid, string security) {
        pop.popdown ();
        connect_secured.begin (ssid, password.text, security.contains ("WPA3") && !security.contains ("WPA2"));
        password.text = "";
    }

    private async void forget_network (string ssid, string profile) {
        if (sample || !(yield ask_to_forget (this, ssid))) return;
        yield run_wifi ({ "connection", "delete", "uuid", profile }, "Forgot " + ssid + ".");
    }

    private async void run_wifi (string[] args, string done, uint seconds = 15) {
        if (sample || nmcli == null || busy) return;
        busy = true;
        string[] argv = { nmcli };
        foreach (string a in args) argv += a;
        status.label = "Working…";
        string failure = "";
        try { yield settings_command (argv, seconds); }
        catch (Error error) { failure = "That didn’t work: " + error.message; }
        yield load (false, failure == "" ? done : failure);
    }

    // A new network with a password: the password goes to NetworkManager in a file only this user can read, never
    // on a command line other programs can see, and the file is removed straight after.
    private async void connect_secured (string ssid, string password, bool sae) {
        if (sample || nmcli == null || busy) return;
        if (password.length < 8) { status.label = "A Wi-Fi password has at least 8 characters."; return; }
        busy = true;
        status.label = "Connecting to %s…".printf (ssid);
        string failure = "";
        string secrets = "";
        string made = "";
        try {
            made = added_connection (yield settings_command ({ nmcli, "connection", "add", "type", "wifi", "ifname", "*", "con-name", ssid,
                                                               "ssid", ssid, "wifi-sec.key-mgmt", sae ? "sae" : "wpa-psk" }));
            string path;
            int fd = FileUtils.open_tmp ("crimson-wifi-XXXXXX", out path);
            secrets = path;
            Posix.close (fd);
            FileUtils.set_contents (secrets, "802-11-wireless-security.psk:" + password + "\n");
            yield settings_command ({ nmcli, "connection", "up", "uuid", made, "passwd-file", secrets }, 45);
        } catch (Error error) {
            failure = "Couldn’t connect to %s. Check the password and try again.".printf (ssid);
        }
        if (secrets != "") FileUtils.remove (secrets);
        if (failure != "" && made != "") {
            try { yield settings_command ({ nmcli, "connection", "delete", "uuid", made }); } catch (Error e) { }
        }
        yield load (false, failure == "" ? "Connected to %s.".printf (ssid) : failure);
    }

    private async void change_radio (string kind, bool on) {
        busy = true;
        wifi.sensitive = false;
        airplane.sensitive = false;
        scan.sensitive = false;
        string failure = "";
        try { yield settings_command ({ nmcli, "radio", kind, on ? "on" : "off" }); }
        catch (Error error) { failure = "Could not change the radio settings. Check NetworkManager and try again."; }
        yield load (false, failure);
    }
}

// Connections NetworkManager keeps: Wi-Fi it has joined, wired profiles, VPNs. Joining a hidden network and adding
// a VPN from its file (WireGuard .conf, OpenVPN .ovpn) happen here too.
private class SavedConnections : Gtk.Box {
    private Gtk.Box rows = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Label status = Utility.status_line ();
    private string? nmcli;
    private bool sample;

    public SavedConnections (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.sample = sample;
        nmcli = Environment.find_program_in_path ("nmcli");
        append (rows);
        append (status);
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.append (hidden_button ());
        var vpn = new Gtk.Button.with_label ("Add a VPN from a file…");
        vpn.tooltip_text = "A WireGuard (.conf) or OpenVPN (.ovpn) file from your VPN's provider";
        vpn.clicked.connect (() => import_vpn.begin ());
        actions.append (vpn);
        var editor = Environment.find_program_in_path ("nm-connection-editor");
        if (editor != null) {
            var more = new Gtk.Button.with_label ("Every detail…");
            more.tooltip_text = "NetworkManager's connection editor: addresses, DNS, proxies, 802.1X";
            more.clicked.connect (() => {
                try { new Subprocess.newv ({ editor }, SubprocessFlags.NONE); }
                catch (Error error) { status.label = "Couldn’t open the connection editor."; }
            });
            actions.append (more);
        }
        append (actions);
        if (sample) {
            rows.append (device_row ("network-wireless-symbolic", "Office Wi-Fi", "Wi-Fi · In use", new Gtk.Widget[] { row_icon_button ("user-trash-symbolic", "Forget") }));
            rows.append (device_row ("network-vpn-symbolic", "Committee VPN", "WireGuard", new Gtk.Widget[] { row_icon_button ("user-trash-symbolic", "Forget"), row_button ("Connect", "Connect") }));
            rows.append (device_row ("network-wired-symbolic", "Wired connection 1", "Wired", new Gtk.Widget[] { row_icon_button ("user-trash-symbolic", "Forget") }));
            return;
        }
        load.begin ();
    }

    private async void load (string message = "") {
        clear_rows (rows);
        if (nmcli == null) { status.label = "Install NetworkManager to manage connections here."; return; }
        try {
            var found = yield settings_command ({ nmcli, "-t", "-f", "NAME,TYPE,DEVICE,UUID", "connection", "show" });
            foreach (var line in found.split ("\n")) {
                var f = nmcli_fields (line);
                if (f.length != 4 || f[0] == "" || f[1] == "loopback" || f[1] == "bridge" || f[1] == "tun") continue;
                rows.append (connection_row (f[0], f[1], f[2] != "" && f[2] != "--", f[3]));
            }
            if (rows.get_first_child () == null) device_note (rows, "No saved connections yet.");
            status.label = message;
        } catch (Error error) { status.label = "Could not read the saved connections."; }
    }

    private Gtk.Widget connection_row (string name, string kind, bool active, string uuid) {
        bool vpn = kind == "vpn" || kind == "wireguard";
        string icon = vpn ? "network-vpn-symbolic" : kind == "802-11-wireless" ? "network-wireless-symbolic" : "network-wired-symbolic";
        string label = kind == "802-11-wireless" ? "Wi-Fi" : kind == "802-3-ethernet" ? "Wired" : kind == "wireguard" ? "WireGuard"
                     : kind == "vpn" ? "VPN" : kind;
        Gtk.Widget[] actions = {};
        var forget = row_icon_button ("user-trash-symbolic", "Forget " + name);
        forget.clicked.connect (() => forget_connection.begin (name, uuid));
        actions += forget;
        if (vpn) {
            var toggle = row_button (active ? "Disconnect" : "Connect", (active ? "Disconnect " : "Connect ") + name);
            toggle.clicked.connect (() => run.begin ({ "connection", active ? "down" : "up", "uuid", uuid },
                                                    (active ? "Disconnected from " : "Connected to ") + name + "."));
            actions += toggle;
        }
        return device_row (icon, name, label + (active ? " · In use" : ""), actions);
    }

    private async void forget_connection (string name, string uuid) {
        if (yield ask_to_forget (this, name)) yield run ({ "connection", "delete", "uuid", uuid }, "Forgot " + name + ".");
    }

    private async void run (string[] args, string done) {
        if (sample || nmcli == null) return;
        string[] argv = { nmcli };
        foreach (var a in args) argv += a;
        string message = done;
        sensitive = false;
        try { yield settings_command (argv, 45); }
        catch (Error error) { message = "That didn’t work: " + error.message; }
        sensitive = true;
        yield load (message);
    }

    private Gtk.MenuButton hidden_button () {
        var button = new Gtk.MenuButton ();
        button.label = "Join a hidden network…";
        button.always_show_arrow = false;
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        box.margin_start = 10;
        box.margin_end = 10;
        box.margin_top = 10;
        box.margin_bottom = 10;
        var ssid = new Gtk.Entry ();
        ssid.placeholder_text = "Network name";
        ssid.update_property (Gtk.AccessibleProperty.LABEL, "Network name", -1);
        box.append (ssid);
        var password = new Gtk.PasswordEntry ();
        password.show_peek_icon = true;
        password.placeholder_text = "Password (empty for an open network)";
        password.update_property (Gtk.AccessibleProperty.LABEL, "Password", -1);
        box.append (password);
        var go = new Gtk.Button.with_label ("Join");
        go.add_css_class ("suggested-action");
        go.halign = Gtk.Align.END;
        box.append (go);
        pop.child = box;
        button.popover = pop;
        go.clicked.connect (() => {
            string name = ssid.text.strip (), secret = password.text;
            if (name == "") { status.label = "Write the network's name."; return; }
            if (secret != "" && secret.length < 8) { status.label = "A Wi-Fi password has at least 8 characters."; return; }
            pop.popdown ();
            password.text = "";
            join_hidden.begin (name, secret);
        });
        return button;
    }

    // As with a visible network, the password reaches NetworkManager in a file only this user can read.
    private async void join_hidden (string ssid, string password) {
        if (sample || nmcli == null) return;
        sensitive = false;
        status.label = "Joining %s…".printf (ssid);
        string message = "Connected to %s.".printf (ssid);
        string secrets = "";
        string made = "";
        try {
            string[] create = { nmcli, "connection", "add", "type", "wifi", "ifname", "*", "con-name", ssid, "ssid", ssid, "wifi.hidden", "yes" };
            if (password != "") { create += "wifi-sec.key-mgmt"; create += "wpa-psk"; }
            made = added_connection (yield settings_command (create));
            if (password != "") {
                string path;
                int fd = FileUtils.open_tmp ("crimson-wifi-XXXXXX", out path);
                secrets = path;
                Posix.close (fd);
                FileUtils.set_contents (secrets, "802-11-wireless-security.psk:" + password + "\n");
                yield settings_command ({ nmcli, "connection", "up", "uuid", made, "passwd-file", secrets }, 45);
            } else yield settings_command ({ nmcli, "connection", "up", "uuid", made }, 45);
        } catch (Error error) { message = "Couldn’t join %s. Check its name and password.".printf (ssid); }
        if (secrets != "") FileUtils.remove (secrets);
        if (made != "" && message.has_prefix ("Couldn’t")) {
            try { yield settings_command ({ nmcli, "connection", "delete", "uuid", made }); } catch (Error e) { }
        }
        sensitive = true;
        yield load (message);
    }

    private async void import_vpn () {
        if (sample || nmcli == null) return;
        var chooser = new Gtk.FileDialog ();
        chooser.title = "Choose the VPN's file";
        var types = new Gtk.FileFilter ();
        types.name = "VPN files (.conf, .ovpn)";
        types.add_pattern ("*.conf");
        types.add_pattern ("*.ovpn");
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (types);
        chooser.filters = filters;
        try {
            var file = yield chooser.open (get_root () as Gtk.Window, null);
            var path = file.get_path ();
            if (path == null) return;
            string kind = path.has_suffix (".ovpn") ? "openvpn" : "wireguard";
            yield run ({ "connection", "import", "type", kind, "file", path }, "Added the VPN. Connect to it below.");
        } catch (Error error) {
            if (!(error is Gtk.DialogError.DISMISSED || error is Gtk.DialogError.CANCELLED))
                status.label = "Couldn’t add that VPN. OpenVPN needs NetworkManager's OpenVPN plugin (networkmanager-openvpn).";
        }
    }
}

private class BluetoothControls : Gtk.Box {
    private Gtk.Box devices = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Label status = Utility.status_line ();
    private Gtk.Switch power = new Gtk.Switch ();
    private Gtk.Button scan = new Gtk.Button.with_label ("Search for devices");
    private string? bluetooth;
    private bool busy = true;
    private bool sample;

    public BluetoothControls (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.sample = sample;
        bluetooth = Environment.find_program_in_path ("bluetoothctl");
        append (device_switch ("Bluetooth", power));
        scan.halign = Gtk.Align.START;
        append (scan);
        append (status);
        append (devices);
        power.sensitive = false;
        scan.sensitive = false;
        if (sample) {
            power.active = true;
            devices.append (device_row ("input-keyboard-symbolic", "Wireless keyboard", "Connected", new Gtk.Widget[] { row_button ("Disconnect", "Disconnect") }));
            devices.append (device_row ("audio-headphones-symbolic", "Headphones", "Paired", new Gtk.Widget[] { row_icon_button ("user-trash-symbolic", "Remove"), row_button ("Connect", "Connect") }));
            devices.append (device_row ("phone-symbolic", "Phone", "Not paired", new Gtk.Widget[] { row_button ("Pair", "Pair") }));
            return;
        }
        power.notify["active"].connect (() => {
            if (!busy) run_action.begin ({ "power", power.active ? "on" : "off" }, "");
        });
        scan.clicked.connect (() => run_action.begin ({ "--timeout", "10", "scan", "on" }, "", true));
        load.begin ();
    }

    private async string command (string[] parts, uint seconds = 20) throws Error {
        string[] args = { bluetooth };
        foreach (var part in parts) args += part;
        return yield settings_command (args, seconds);
    }

    private static string field (string info, string key) {
        foreach (var line in info.split ("\n")) {
            var t = line.strip ();
            if (t.has_prefix (key + ": ")) return t.substring (key.length + 2).strip ();
        }
        return "";
    }

    private async void load (string message = "") {
        busy = true;
        if (bluetooth == null) { status.label = "Install BlueZ to manage Bluetooth here."; return; }
        var adapter = false;
        try {
            var state = yield command ({ "show" });
            adapter = state.contains ("Controller");
            power.active = state.contains ("Powered: yes");
            clear_rows (devices);
            if (adapter) {
                var found = yield command ({ "devices" });
                foreach (var raw in found.split ("\n")) {
                    var parts = raw.strip ().split (" ", 3);
                    if (parts.length != 3 || parts[0] != "Device" || parts[1].length != 17) continue;
                    string mac = parts[1], name = parts[2];
                    string info = "";
                    try { info = yield command ({ "info", mac }); } catch (Error e) { }
                    bool connected = field (info, "Connected") == "yes", paired = field (info, "Paired") == "yes";
                    string icon = field (info, "Icon");
                    devices.append (device (mac, name, icon == "" ? "bluetooth-active-symbolic" : icon + "-symbolic", connected, paired));
                }
                status.label = devices.get_first_child () == null
                    ? "No devices yet. Put your device in pairing mode and search for it." : "";
            } else status.label = "No Bluetooth adapter was found.";
        } catch (Error error) { status.label = "Could not read Bluetooth devices. Check that BlueZ is running."; }
        if (message != "") status.label = message;
        power.sensitive = adapter;
        scan.sensitive = adapter && power.active;
        busy = false;
    }

    private Gtk.Widget device (string mac, string name, string icon, bool connected, bool paired) {
        Gtk.Widget[] actions = {};
        if (paired) {
            var remove = row_icon_button ("user-trash-symbolic", "Remove " + name);
            remove.clicked.connect (() => run_action.begin ({ "remove", mac }, "Removed " + name + "."));
            actions += remove;
        }
        if (connected) {
            var off = row_button ("Disconnect", "Disconnect " + name);
            off.clicked.connect (() => run_action.begin ({ "disconnect", mac }, "Disconnected " + name + "."));
            actions += off;
        } else if (paired) {
            var on = row_button ("Connect", "Connect " + name);
            on.clicked.connect (() => run_action.begin ({ "connect", mac }, "Connected to " + name + "."));
            actions += on;
        } else {
            var pair = row_button ("Pair", "Pair with " + name);
            pair.clicked.connect (() => pair_device.begin (mac, name));
            actions += pair;
        }
        return device_row (icon, name, connected ? "Connected" : paired ? "Paired" : "Not paired", actions);
    }

    // Pairing, then trusting (so it reconnects by itself), then connecting.
    private async void pair_device (string mac, string name) {
        if (busy) return;
        busy = true;
        devices.sensitive = false;
        status.label = "Pairing with %s… Accept on the device if it asks.".printf (name);
        string message = "Connected to " + name + ".";
        try {
            yield command ({ "pair", mac }, 40);
            yield command ({ "trust", mac });
            yield command ({ "connect", mac }, 30);
        } catch (Error error) { message = "Couldn’t pair with %s. Make sure it’s in pairing mode, then try again.".printf (name); }
        devices.sensitive = true;
        yield load (message);
    }

    private async void run_action (string[] parts, string done, bool scanning = false) {
        if (busy) return;
        busy = true;
        power.sensitive = false;
        scan.sensitive = false;
        devices.sensitive = false;
        if (scanning) status.label = "Searching for devices for 10 seconds…";
        string message = done;
        try { yield command (parts, 30); }
        catch (Error error) { message = scanning ? "Could not scan for devices." : "That didn’t work: " + error.message; }
        devices.sensitive = true;
        yield load (message);
    }
}

private class PrinterControls : Gtk.Box {
    private Gtk.Box printers = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Box jobs = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Label status = Utility.status_line ();
    private string? lpstat;
    private bool sample;
    private const string[] TEST_PAGES = { "/usr/share/cups/data/testprint", "/usr/share/cups/data/default-testpage.pdf" };

    public PrinterControls (bool sample, Gtk.Box queue) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.sample = sample;
        lpstat = Environment.find_program_in_path ("lpstat");
        append (status);
        append (printers);
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var add = new Gtk.Button.with_label ("Add a printer…");
        add.tooltip_text = "Printer setup (system-config-printer), or CUPS's own page in the browser";
        add.clicked.connect (() => add_printer.begin ());
        actions.append (add);
        var again = new Gtk.Button.with_label ("Refresh");
        again.clicked.connect (() => load.begin ());
        actions.append (again);
        append (actions);
        queue.append (jobs);
        if (sample) {
            printers.append (device_row ("printer-symbolic", "Office printer", "Default · Idle", new Gtk.Widget[] { row_button ("Test page", "Print a test page") }));
            printers.append (device_row ("printer-symbolic", "Library colour printer", "Idle", new Gtk.Widget[] { row_button ("Make default", "Make default"), row_button ("Test page", "Print a test page") }));
            jobs.append (device_row ("document-print-symbolic", "Minutes, 14 November", "Office printer · 2 pages", new Gtk.Widget[] { row_button ("Cancel", "Cancel the job") }));
            return;
        }
        load.begin ();
    }

    private async void load (string message = "") {
        clear_rows (printers);
        clear_rows (jobs);
        if (lpstat == null) { status.label = "Install CUPS to set up printers and see what they're printing."; return; }
        try {
            var found = yield settings_command ({ lpstat, "-p" });
            string preferred = "";
            try {
                var default_result = yield settings_command ({ lpstat, "-d" });
                string prefix = "system default destination: ";
                if (default_result.has_prefix (prefix)) preferred = default_result.substring (prefix.length).strip ();
            } catch (Error error) { /* CUPS can run without a default destination. */ }
            foreach (var line in found.split ("\n")) {
                var words = line.split (" ", 3);
                if (words.length != 3 || words[0] != "printer") continue;
                printers.append (printer_row (words[1], words[2], preferred == words[1]));
            }
            if (printers.get_first_child () == null) device_note (printers, "No printers are set up yet.");
            var queued = yield settings_command ({ lpstat, "-o" });
            foreach (var line in queued.split ("\n")) {
                var t = line.strip ();
                if (t == "") continue;
                string id = t.split (" ", 2)[0];
                var cancel = row_button ("Cancel", "Cancel print job " + id);
                cancel.clicked.connect (() => run.begin ({ "cancel", id }, "Cancelled " + id + "."));
                jobs.append (device_row ("document-print-symbolic", id, t.substring (id.length).strip (), new Gtk.Widget[] { cancel }));
            }
            if (jobs.get_first_child () == null) device_note (jobs, "Nothing is waiting to print.");
            status.label = message;
        } catch (Error error) { status.label = "Could not read the printers or print queue. Check that CUPS is running."; }
    }

    private Gtk.Widget printer_row (string name, string state, bool preferred) {
        // "is idle.  enabled since …": the state, without CUPS's date
        string detail = state.strip ();
        if (detail.has_prefix ("is ")) detail = detail.substring (3);
        int dot = detail.index_of (".");
        if (dot > 0) detail = detail.substring (0, dot);
        if (detail != "") detail = detail.substring (0, 1).up () + detail.substring (1);
        if (preferred) detail = "Default · " + detail;
        Gtk.Widget[] actions = {};
        if (!preferred && Environment.find_program_in_path ("lpoptions") != null) {
            var make = row_button ("Make default", "Make " + name + " the default printer");
            make.clicked.connect (() => run.begin ({ "lpoptions", "-d", name }, name + " is the default printer now."));
            actions += make;
        }
        var test = row_button ("Test page", "Print a test page on " + name);
        test.clicked.connect (() => {
            string? page = null;
            foreach (var candidate in TEST_PAGES) if (FileUtils.test (candidate, FileTest.EXISTS)) { page = candidate; break; }
            if (page == null) { status.label = "CUPS's test page isn't installed."; return; }
            run.begin ({ "lp", "-d", name, page }, "Test page sent to " + name + ".");
        });
        actions += test;
        return device_row ("printer-symbolic", name, detail, actions);
    }

    private async void run (string[] argv, string done) {
        if (sample) return;
        var program = Environment.find_program_in_path (argv[0]);
        if (program == null) { status.label = argv[0] + " isn't installed."; return; }
        string[] args = { program };
        for (int i = 1; i < argv.length; i++) args += argv[i];
        string message = done;
        sensitive = false;
        try { yield settings_command (args, 20); }
        catch (Error error) { message = "That didn’t work: " + error.message; }
        sensitive = true;
        yield load (message);
    }

    private async void add_printer () {
        if (sample) return;
        var tool = Environment.find_program_in_path ("system-config-printer");
        if (tool != null) {
            try { new Subprocess.newv ({ tool }, SubprocessFlags.NONE); return; }
            catch (Error error) { }
        }
        Utility.open_link (get_root () as Gtk.Window, "http://localhost:631/admin",
                           (e) => { status.label = "Install system-config-printer, or open http://localhost:631 in a browser."; });
    }
}
