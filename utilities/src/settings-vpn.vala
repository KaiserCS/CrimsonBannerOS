// SPDX-License-Identifier: GPL-3.0-or-later
// Settings → VPN: the VPNs this computer knows, connecting to them and how each one behaves, and adding one from its
// file or, for WireGuard, by hand. vpnservice.vala does it through NetworkManager.

private Gtk.Box vpn_field (string title, Gtk.Widget entry, string detail = "") {
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    var name = new Gtk.Label (title);
    name.xalign = 0;
    box.append (name);
    entry.update_property (Gtk.AccessibleProperty.LABEL, title, -1);
    box.append (entry);
    if (detail != "") {
        var line = Crimson.muted (detail);
        line.xalign = 0;
        line.wrap = true;
        line.add_css_class ("caption");
        box.append (line);
        entry.update_property (Gtk.AccessibleProperty.DESCRIPTION, detail, -1);
    }
    return box;
}

private class VpnControls : Gtk.Box {
    private Gtk.Box rows = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Label status = Utility.status_line ();
    private bool sample;
    private bool busy;
    private string shown = "";                             // what the rows were built from
    private string opened = "";                            // the VPN whose settings are open
    private GenericSet<string> refused = new GenericSet<string> (str_hash, str_equal);   // kept passwords that failed
    public Vpn.Service service { get; private set; default = new Vpn.Service (); }

    public VpnControls (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.sample = sample;
        append (rows);
        append (status);
        if (sample) {
            opened = "1";
            show_all (examples ());
            return;
        }
        service.changed.connect (() => {
            if (!busy) load.begin (null);      // what this page does itself ends with reading them again
        });
        map.connect (() => { service.watch.begin (); load.begin (null); });
        unmap.connect (() => service.stop ());
    }

    private static Vpn.Connection[] examples () {
        var office = new Vpn.Connection ();
        office.uuid = "1"; office.name = "Committee VPN"; office.kind = Vpn.Kind.WIREGUARD; office.state = "activated";
        office.server = "vpn.example.org:51820"; office.all_traffic = true; office.dns = "10.9.0.1";
        var archive = new Vpn.Connection ();
        archive.uuid = "2"; archive.name = "Archive"; archive.kind = Vpn.Kind.OPENVPN; archive.server = "archive.example.org:1194";
        archive.wants_password = true; archive.user = "comrade";
        return { office, archive };
    }

    /// Reads the VPNs again; message: a line for the person, or null to leave the one there.
    public async void load (string? message, string open = "") {
        if (open != "") opened = open;
        if (message != null) status.label = message;
        if (sample) return;
        if (service.nmcli == null) { status.label = "Install NetworkManager to manage VPNs here."; return; }
        try { show_all (yield service.list ()); }
        catch (Error error) {
            shown = "";
            clear_rows (rows);
            status.label = "Could not read the VPNs. Check that NetworkManager is running.";
        }
    }

    private void show_all (Vpn.Connection[] vpns) {
        // an unchanged list stays as it is, with whatever is being typed in it
        var now = new StringBuilder ("list");
        foreach (var v in vpns)
            now.append_printf ("\n%s|%s|%s|%s|%s|%d%d%d%d%d", v.uuid, v.name, v.about (), v.dns, v.user, (int) v.automatic,
                (int) v.all_traffic, (int) v.remembers, (int) v.remembers_key, (int) refused.contains (v.uuid));
        if (now.str == shown) return;
        shown = now.str;
        clear_rows (rows);
        foreach (var v in vpns) add_row (v);
        if (vpns.length == 0) device_note (rows, "No VPNs yet. Add the file your VPN's provider or administrator gave you.");
    }

    // One thing at a time: the page waits, then reads the VPNs again and says what came of it.
    private bool start (string doing) {
        if (sample || busy) return false;
        busy = true;
        rows.sensitive = false;
        status.label = doing;
        return true;
    }

    private async void finish (string message) {
        shown = "";
        yield load (message);
        rows.sensitive = true;
        busy = false;
    }

    private void add_row (Vpn.Connection v) {
        Gtk.Widget[] actions = {};
        var gear = new Gtk.ToggleButton ();
        gear.icon_name = "emblem-system-symbolic";
        gear.add_css_class ("flat");
        gear.tooltip_text = "Settings for " + v.name;
        gear.update_property (Gtk.AccessibleProperty.LABEL, gear.tooltip_text, -1);
        actions += gear;
        var forget = row_icon_button ("user-trash-symbolic", "Forget " + v.name);
        forget.clicked.connect (() => forget_vpn.begin (v));
        actions += forget;
        actions += connect_key (v);
        rows.append (device_row ("network-vpn-symbolic", v.name, v.about (), actions));

        var details = new Gtk.Revealer ();
        details.child = options (v);
        details.reveal_child = gear.active = opened == v.uuid;
        gear.update_state (Gtk.AccessibleState.EXPANDED, gear.active, -1);
        gear.toggled.connect (() => {
            if (gear.active) opened = v.uuid;
            else if (opened == v.uuid) opened = "";
            details.reveal_child = gear.active;
            gear.update_state (Gtk.AccessibleState.EXPANDED, gear.active, -1);
        });
        rows.append (details);
    }

    private Gtk.Widget connect_key (Vpn.Connection v) {
        if (v.on || v.state == "activating") {
            var off = row_button (v.on ? "Disconnect" : "Stop", (v.on ? "Disconnect " : "Stop connecting ") + v.name);
            off.clicked.connect (() => disconnect_vpn.begin (v));
            return off;
        }
        bool key_locked = v.key_file != "" && locked (v.key_file);
        bool ask = (v.wants_password && !v.remembers) || (key_locked && !v.remembers_key) || refused.contains (v.uuid);
        if (!ask) {
            var on = row_button ("Connect", "Connect " + v.name);
            on.clicked.connect (() => connect_vpn.begin (v));
            return on;
        }
        return sign_in_key (v, key_locked);
    }

    private async void connect_vpn (Vpn.Connection v) {
        if (!start ("Connecting to %s…".printf (v.name))) return;
        string message = "Connected to %s.".printf (v.name);
        try { yield service.connect_to (v.uuid); }
        catch (Error error) {
            message = Vpn.failure (error.message, v.name);
            if (v.wants_password || v.key_file != "") refused.add (v.uuid);      // the next try asks again
        }
        yield finish (message);
    }

    private async void sign_in (Vpn.Connection v, string user, string password, string key_password, bool remember) {
        if (!start ("Connecting to %s…".printf (v.name))) return;
        string message = "Connected to %s.".printf (v.name);
        try {
            yield service.connect_with (v, user, password, key_password, remember);
            refused.remove (v.uuid);
        } catch (Error error) { message = Vpn.failure (error.message, v.name); }
        yield finish (message);
    }

    private async void disconnect_vpn (Vpn.Connection v) {
        if (!start ("Disconnecting…")) return;
        string message = "Disconnected from %s.".printf (v.name);
        try { yield service.disconnect_from (v.uuid); }
        catch (Error error) { message = Vpn.failure (error.message, v.name); }
        yield finish (message);
    }

    private async void forget_vpn (Vpn.Connection v) {
        if (sample || busy || !(yield ask_to_forget (this, v.name)) || !start ("Forgetting…")) return;
        string message = "Forgot %s.".printf (v.name);
        try { yield service.forget (v.uuid); }
        catch (Error error) { message = Vpn.failure (error.message, v.name); }
        yield finish (message);
    }

    private async void set_automatic (Vpn.Connection v, bool on) {
        if (!start ("Saving…")) return;
        string message = "";
        try { yield service.set_automatic (v.uuid, on); }
        catch (Error error) { message = Vpn.failure (error.message, v.name); }
        yield finish (message);
    }

    private async void set_all_traffic (Vpn.Connection v, bool all) {
        if (!start ("Saving…")) return;
        string message = saved (v);
        try { yield service.set_all_traffic (v.uuid, all); }
        catch (Error error) { message = Vpn.failure (error.message, v.name); }
        yield finish (message);
    }

    private async void set_dns (Vpn.Connection v, string servers) {
        string v4, v6;
        if (!Vpn.split_dns (servers, out v4, out v6)) { status.label = "DNS servers are addresses, such as 10.0.0.1."; return; }
        if (!start ("Saving…")) return;
        string message = saved (v);
        try { yield service.set_dns (v.uuid, servers); }
        catch (Error error) { message = Vpn.failure (error.message, v.name); }
        yield finish (message);
    }

    private async void forget_password (Vpn.Connection v) {
        if (!start ("Saving…")) return;
        string message = "Forgot the password for %s.".printf (v.name);
        try { yield service.forget_password (v); }
        catch (Error error) { message = Vpn.failure (error.message, v.name); }
        yield finish (message);
    }

    private static string saved (Vpn.Connection v) {
        return v.on ? "Saved. Disconnect and connect again to use it." : "Saved.";
    }

    // How one VPN behaves, under its row.
    private Gtk.Widget options (Vpn.Connection v) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.margin_start = 26;       // under the name, clear of the icon
        box.margin_end = 4;
        box.margin_top = 6;
        box.margin_bottom = 10;
        if (v.kind == Vpn.Kind.WIREGUARD) {
            var automatic = new Gtk.Switch ();
            automatic.active = v.automatic;
            automatic.update_property (Gtk.AccessibleProperty.LABEL, "Connect automatically", -1);
            automatic.notify["active"].connect (() => set_automatic.begin (v, automatic.active));
            box.append (settings_labelled_row ("Connect automatically", automatic, "Whenever this computer has a network."));
        }
        if (v.offers_all) {
            var all = new Gtk.Switch ();
            all.active = v.all_traffic;
            all.update_property (Gtk.AccessibleProperty.LABEL, "Send all internet traffic through it", -1);
            all.notify["active"].connect (() => set_all_traffic.begin (v, all.active));
            box.append (settings_labelled_row ("Send all internet traffic through it", all,
                "Off, only the VPN's own network goes through it. If the VPN drops, traffic goes out the usual way."));
        } else device_note (box, "Only the networks this VPN names go through it.");
        var servers = new Gtk.Entry ();
        servers.text = v.dns;
        servers.placeholder_text = "The VPN's own";
        servers.width_chars = 22;
        servers.update_property (Gtk.AccessibleProperty.LABEL, "DNS servers", -1);
        var keep = row_button ("Save", "Save the DNS servers");
        keep.sensitive = false;
        servers.changed.connect (() => { keep.sensitive = servers.text.strip () != v.dns; });
        servers.activate.connect (() => { if (keep.sensitive) set_dns.begin (v, servers.text); });
        keep.clicked.connect (() => set_dns.begin (v, servers.text));
        var dns = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        dns.append (servers);
        dns.append (keep);
        box.append (settings_labelled_row ("DNS servers", dns, "Their addresses, with commas between."));
        if (v.wants_password && v.remembers) {
            var drop = row_button ("Forget password", "Forget the password for " + v.name);
            drop.clicked.connect (() => forget_password.begin (v));
            box.append (settings_labelled_row (v.user == "" ? "Password" : "Password for " + v.user, drop, "Kept by NetworkManager."));
        }
        return box;
    }

    // A key file with a password of its own. A .p12 doesn't say, so it's asked about.
    private static bool locked (string path) {
        if (path.has_suffix (".p12") || path.has_suffix (".pfx")) return true;
        try {
            string text;
            FileUtils.get_contents (path, out text);
            return text.contains ("ENCRYPTED");
        } catch (FileError error) { return false; }
    }

    private Gtk.Widget sign_in_key (Vpn.Connection v, bool key_locked) {
        var on = new Gtk.MenuButton ();
        on.add_css_class ("pill");
        on.label = "Connect";
        on.always_show_arrow = false;
        on.update_property (Gtk.AccessibleProperty.LABEL, "Connect " + v.name, -1);
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        box.margin_start = box.margin_end = box.margin_top = box.margin_bottom = 10;
        var user = new Gtk.Entry ();
        user.text = v.user;
        user.width_chars = 26;
        var password = new Gtk.PasswordEntry ();
        password.show_peek_icon = true;
        if (v.wants_password) {
            box.append (vpn_field ("User name", user));
            box.append (vpn_field ("Password", password));
        }
        var key_password = new Gtk.PasswordEntry ();
        key_password.show_peek_icon = true;
        if (key_locked) box.append (vpn_field ("Your key's password", key_password));
        var remember = new Gtk.CheckButton.with_label ("Remember on this computer");
        box.append (remember);
        var go = Crimson.pill ("Connect");
        go.add_css_class ("accent");
        go.halign = Gtk.Align.END;
        box.append (go);
        pop.child = box;
        on.popover = pop;
        go.clicked.connect (() => {
            if (v.wants_password && user.text.strip () == "") { user.grab_focus (); return; }
            if (v.wants_password && password.text == "") { password.grab_focus (); return; }
            string secret = password.text, key_secret = key_password.text;
            password.text = key_password.text = "";
            pop.popdown ();
            sign_in.begin (v, v.wants_password ? user.text.strip () : v.user, secret, key_secret, remember.active);
        });
        user.activate.connect (() => password.grab_focus ());
        password.activate.connect (() => { if (key_locked) key_password.grab_focus (); else go.clicked (); });
        key_password.activate.connect (() => go.clicked ());
        return on;
    }
}

// Adding a VPN: from the file its provider or administrator gave, or WireGuard's settings written by hand.
private class VpnAdding : Gtk.Box {
    private VpnControls vpns;
    private bool sample;
    private Gtk.Label status = Utility.status_line ();
    private Gtk.ToggleButton by_hand = new Gtk.ToggleButton.with_label ("WireGuard by hand…");
    private Gtk.Button from_file = Crimson.pill ("From a file…");
    private Gtk.Box form = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private Gtk.Entry name_entry = new Gtk.Entry ();
    private Gtk.Entry endpoint = new Gtk.Entry ();
    private Gtk.Entry server_key = new Gtk.Entry ();
    private Gtk.Entry address = new Gtk.Entry ();
    private Gtk.Entry dns = new Gtk.Entry ();
    private Gtk.Entry allowed = new Gtk.Entry ();
    private Gtk.PasswordEntry private_key = new Gtk.PasswordEntry ();
    private Gtk.PasswordEntry shared_key = new Gtk.PasswordEntry ();
    private Gtk.Label public_key = new Gtk.Label ("");

    public VpnAdding (VpnControls vpns, bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.vpns = vpns;
        this.sample = sample;
        device_note (this, "A WireGuard (.conf) or OpenVPN (.ovpn) file has everything in it.");
        var keys = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        from_file.clicked.connect (() => add_file.begin ());
        keys.append (from_file);
        by_hand.add_css_class ("pill");
        keys.append (by_hand);
        var editor = Environment.find_program_in_path ("nm-connection-editor");
        if (editor != null) {
            var more = Crimson.pill ("Other kinds…");
            more.tooltip_text = "NetworkManager's connection editor, for the kinds of VPN it has plugins for";
            more.clicked.connect (() => {
                try { new Subprocess.newv ({ editor }, SubprocessFlags.NONE); }
                catch (Error error) { status.label = "Couldn’t open the connection editor."; }
            });
            keys.append (more);
        }
        append (keys);
        build_form ();
        var reveal = new Gtk.Revealer ();
        reveal.child = form;
        append (reveal);
        append (status);             // under the form: beside its Add key, where the person is
        by_hand.toggled.connect (() => {
            reveal.reveal_child = by_hand.active;
            by_hand.update_state (Gtk.AccessibleState.EXPANDED, by_hand.active, -1);
            if (by_hand.active) name_entry.grab_focus ();
        });
        by_hand.update_state (Gtk.AccessibleState.EXPANDED, false, -1);
    }

    private void build_form () {
        form.margin_start = form.margin_end = form.margin_bottom = 4;      // the revealer cuts off a focus ring outside it
        name_entry.placeholder_text = "Committee VPN";
        form.append (vpn_field ("Name", name_entry));
        endpoint.placeholder_text = "vpn.example.org:51820";
        form.append (vpn_field ("Server and port", endpoint));
        form.append (vpn_field ("Server's public key", server_key));
        address.placeholder_text = "10.0.0.2/24";
        form.append (vpn_field ("This computer's address in the VPN", address));
        private_key.show_peek_icon = true;
        private_key.hexpand = true;
        var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        line.append (private_key);
        var make = Crimson.pill ("Make a new key");
        make.clicked.connect (() => { private_key.text = Base64.encode (Utility.new_x25519_secret ()); });
        line.append (make);
        form.append (vpn_field ("This computer's private key", line));
        private_key.update_property (Gtk.AccessibleProperty.LABEL, "This computer's private key", -1);
        public_key.xalign = 0;
        public_key.wrap = true;
        public_key.wrap_mode = Pango.WrapMode.CHAR;
        public_key.selectable = true;
        public_key.hexpand = true;
        var copy = Crimson.pill ("Copy");
        copy.valign = Gtk.Align.CENTER;
        copy.clicked.connect (() => { get_clipboard ().set_text (public_key.label); status.label = "Public key copied."; });
        var ours = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        ours.append (public_key);
        ours.append (copy);
        var given = vpn_field ("This computer's public key", ours, "The server's administrator needs this one. It isn't secret.");
        given.visible = false;
        form.append (given);
        private_key.changed.connect (() => {
            var text = private_key.text.strip ();
            given.visible = Vpn.valid_key (text);
            if (given.visible) public_key.label = Base64.encode (Utility.x25519_public (Base64.decode (text)));
        });
        shared_key.show_peek_icon = true;
        form.append (vpn_field ("Shared key", shared_key, "Only if you were given one."));
        dns.placeholder_text = "10.0.0.1";
        form.append (vpn_field ("DNS servers for the VPN", dns, "Leave empty to go on using your network's."));
        allowed.text = new Vpn.WireGuard ().allowed;
        form.append (vpn_field ("Networks that go through it", allowed, "0.0.0.0/0, ::/0 is everything."));
        var ends = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        ends.halign = Gtk.Align.END;
        var add = Crimson.pill ("Add");
        add.add_css_class ("accent");
        add.clicked.connect (() => add_written.begin ());
        ends.append (add);
        var cancel = Crimson.pill ("Cancel");
        cancel.clicked.connect (() => { empty_form (); status.label = ""; });
        ends.append (cancel);
        form.append (ends);
    }

    private void empty_form () {
        foreach (var e in new Gtk.Editable[] { name_entry, endpoint, server_key, address, dns, private_key, shared_key }) e.text = "";
        allowed.text = new Vpn.WireGuard ().allowed;
        by_hand.active = false;
    }

    private void wait (bool waiting) {
        from_file.sensitive = by_hand.sensitive = form.sensitive = !waiting;
        if (waiting) status.label = "Adding…";
    }

    private async void add_written () {
        var name = name_entry.text.strip ();
        if (name == "") { status.label = "Give the VPN a name."; name_entry.grab_focus (); return; }
        var w = new Vpn.WireGuard ();
        w.private_key = private_key.text.strip ();
        w.address = address.text.strip ();
        w.dns = dns.text.strip ();
        w.server_key = server_key.text.strip ();
        w.shared_key = shared_key.text.strip ();
        w.endpoint = endpoint.text.strip ();
        w.allowed = allowed.text.strip ();
        var problem = w.problem ();
        if (problem != "") { status.label = problem; return; }
        if (sample) return;
        wait (true);
        try {
            var uuid = yield vpns.service.add_wireguard (name, w.text ());
            empty_form ();
            yield added (uuid, name, Vpn.file_notes (w.text ()));
        } catch (Error error) { status.label = Vpn.failure (error.message, name); }
        wait (false);
    }

    private async void add_file () {
        if (sample) return;
        var chooser = new Gtk.FileDialog ();
        chooser.title = "Choose the VPN's file";
        var types = new Gtk.FileFilter ();
        types.name = "VPN files (.conf, .ovpn)";
        types.add_pattern ("*.conf");
        types.add_pattern ("*.ovpn");
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (types);
        chooser.filters = filters;
        File file;
        try { file = yield chooser.open (get_root () as Gtk.Window, null); }
        catch (Error error) {
            if (!(error is Gtk.DialogError.DISMISSED || error is Gtk.DialogError.CANCELLED)) status.label = "Couldn’t open the file chooser.";
            return;
        }
        wait (true);
        try {
            string notes, name;
            var uuid = yield vpns.service.add_file (file, out name, out notes);
            yield added (uuid, name, notes);
        } catch (Error error) { status.label = Vpn.failure (error.message, "the VPN"); }
        wait (false);
    }

    private async void added (string uuid, string name, string notes) {
        status.label = ("Added %s. ".printf (name) + notes).strip ();
        yield vpns.load ("", uuid);
    }
}
