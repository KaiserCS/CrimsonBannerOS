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
    var b = Crimson.pill (label);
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

// Why Wi-Fi didn't do what was asked, in plain words.
private string wifi_failure (Error e, string name = "") {
    if (e is Crimson.Core.WifiError.UNAVAILABLE) return "NetworkManager isn’t running. Install or start it to manage networks here.";
    if (e is Crimson.Core.WifiError.NO_ADAPTER) return "This computer has no Wi-Fi adapter.";
    if (e is Crimson.Core.WifiError.REFUSED) return "That needs an administrator’s password.";
    if (name == "") return "That didn’t work: " + e.message;
    if (e is Crimson.Core.WifiError.PASSWORD) return "%s didn’t accept the password. Check it and try again.".printf (name);
    if (e is Crimson.Core.WifiError.OUT_OF_RANGE) return "%s isn’t in range.".printf (name);
    if (e is Crimson.Core.WifiError.TIMED_OUT) return "%s didn’t answer. Move closer and try again.".printf (name);
    return "Couldn’t connect to %s. %s".printf (name, e.message);
}

private const string PASSWORD_RULE = "A Wi-Fi password has 8 to 63 characters.";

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
    private Gtk.Button scan = Crimson.pill ("Scan for networks");
    private bool busy = true;
    private bool sample;
    private DBusConnection? bus;
    private Crimson.Core.Wifi system = new Crimson.Core.Wifi ();

    public NetworkControls (DBusConnection? bus, bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.bus = bus;
        this.sample = sample;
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
            var locked = Crimson.Core.WifiSecurity.PASSWORD;
            networks.append (network_row (new Crimson.Core.WifiNetwork () { name = "Office Wi-Fi", connected = true, strength = 80,
                security = locked, protection = "WPA2", saved = new Crimson.Core.SavedConnection () }));
            networks.append (network_row (new Crimson.Core.WifiNetwork () { name = "Library", strength = 64, security = locked, protection = "WPA2 WPA3" }));
            networks.append (network_row (new Crimson.Core.WifiNetwork () { name = "Guest Wi-Fi", strength = 41 }));
            device_note (interfaces, "wlan0 (Wireless)  ·  Connected\nIPv4 192.168.1.24  ·  MAC 3c:52:82:0a:11:7e");
            return;
        }
        wifi.notify["active"].connect (() => {
            if (!busy) change_radio.begin (false, wifi.active);
        });
        airplane.notify["active"].connect (() => {
            if (!busy) change_radio.begin (true, !airplane.active);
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

    private async void load (bool rescan = false, string message = "") {
        busy = true;
        wifi.sensitive = false;
        airplane.sensitive = false;
        scan.sensitive = false;
        read_interfaces.begin ();
        bool have_radio = false;
        try {
            bool on, off;
            yield system.radios (out on, out off);
            wifi.active = on;
            airplane.active = off;
            have_radio = true;
            if (on) {
                status.label = rescan ? "Scanning for Wi-Fi networks…" : "Reading nearby networks…";
                var found = yield system.networks (rescan);
                clear_rows (networks);
                foreach (var network in found) networks.append (network_row (network));
                status.label = found.length == 0 ? "No nearby Wi-Fi networks found." : "";
            } else {
                clear_rows (networks);
                status.label = "Wi-Fi is off.";
            }
        } catch (Error error) {
            clear_rows (networks);
            status.label = wifi_failure (error);
        }
        if (message != "") status.label = message;
        wifi.sensitive = have_radio;
        airplane.sensitive = have_radio;
        scan.sensitive = have_radio && wifi.active;
        busy = false;
    }

    // One network: its strength, its name, whether it's locked or known, and the one thing to do with it.
    private Gtk.Widget network_row (Crimson.Core.WifiNetwork network) {
        string ssid = network.name;
        int level = network.strength;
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
        if (network.connected) facts += "Connected";
        else if (network.saved != null) facts += "Saved";
        facts += network.protection == "" ? "Open" : network.protection.replace (" ", ", ");
        var detail = Crimson.muted (string.joinv (" · ", facts));
        detail.xalign = 0;
        detail.add_css_class ("caption");
        names.append (detail);
        row.append (names);
        if (network.security != Crimson.Core.WifiSecurity.OPEN) {
            var padlock = new Gtk.Image.from_icon_name ("changes-prevent-symbolic");
            padlock.tooltip_text = "Needs a password";
            row.append (padlock);
        }
        if (network.saved != null && !network.connected) {
            var forget = new Gtk.Button.from_icon_name ("user-trash-symbolic");
            forget.add_css_class ("flat");
            forget.valign = Gtk.Align.CENTER;
            forget.tooltip_text = "Forget this network";
            forget.update_property (Gtk.AccessibleProperty.LABEL, "Forget " + ssid, -1);
            forget.clicked.connect (() => forget_network.begin (network));
            row.append (forget);
        }
        if (network.connected) {
            var off = Crimson.pill ("Disconnect");
            off.valign = Gtk.Align.CENTER;
            off.sensitive = network.saved != null;
            off.clicked.connect (() => act.begin (Action.DISCONNECT, network));
            row.append (off);
        } else if (network.saved != null || network.security == Crimson.Core.WifiSecurity.OPEN) {
            var on = Crimson.pill ("Connect");
            on.valign = Gtk.Align.CENTER;
            on.clicked.connect (() => act.begin (network.saved != null ? Action.CONNECT : Action.JOIN, network));
            row.append (on);
        } else if (network.security != Crimson.Core.WifiSecurity.PASSWORD) {
            // a user name, certificates and more, or WEP's old keys: NetworkManager's own editor asks for them
            var on = Crimson.pill ("Set up…");
            on.valign = Gtk.Align.CENTER;
            on.clicked.connect (() => {
                var editor = Environment.find_program_in_path ("nm-connection-editor");
                if (editor == null) {
                    status.label = ssid + " needs more than a password. Install nm-connection-editor to set it up.";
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
            on.add_css_class ("pill");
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
            var go = Crimson.pill ("Connect");
            go.add_css_class ("accent");
            go.halign = Gtk.Align.END;
            ask.append (go);
            pop.child = ask;
            on.popover = pop;
            go.clicked.connect (() => submit_password (pop, password, network));
            password.activate.connect (() => submit_password (pop, password, network));
            row.append (on);
        }
        return row;
    }

    private void submit_password (Gtk.Popover pop, Gtk.PasswordEntry password, Crimson.Core.WifiNetwork network) {
        pop.popdown ();
        if (Crimson.Core.Wifi.password_fits (password.text)) act.begin (Action.JOIN, network, password.text);
        else status.label = PASSWORD_RULE;
        password.text = "";
    }

    private async void forget_network (Crimson.Core.WifiNetwork network) {
        if (sample || !(yield ask_to_forget (this, network.name))) return;
        yield act (Action.FORGET, network);
    }

    private enum Action { JOIN, CONNECT, DISCONNECT, FORGET }

    private async void act (Action action, Crimson.Core.WifiNetwork network, string password = "") {
        if (sample || busy) return;
        busy = true;
        status.label = action == Action.JOIN || action == Action.CONNECT ? "Connecting to %s…".printf (network.name) : "Working…";
        string message = "";
        try {
            switch (action) {
            case Action.JOIN: yield system.join (network, password); message = "Connected to %s."; break;
            case Action.CONNECT: yield system.connect_to (network.saved); message = "Connected to %s."; break;
            case Action.DISCONNECT: yield system.disconnect_from (network.saved); message = "Disconnected from %s."; break;
            case Action.FORGET: yield system.forget (network.saved); message = "Forgot %s."; break;
            }
            message = message.replace ("%s", network.name);
        } catch (Error error) {
            message = action == Action.CONNECT && (error is Crimson.Core.WifiError.PASSWORD)
                ? "%s didn’t accept the saved password. Forget it, then connect again.".printf (network.name)
                : wifi_failure (error, action == Action.JOIN || action == Action.CONNECT ? network.name : "");
        }
        yield load (false, message);
    }

    private async void change_radio (bool all, bool on) {
        busy = true;
        wifi.sensitive = false;
        airplane.sensitive = false;
        scan.sensitive = false;
        string failure = "";
        try { if (all) yield system.set_airplane (!on); else yield system.set_wifi (on); }
        catch (Error error) { failure = wifi_failure (error); }
        yield load (false, failure);
    }
}

// Connections the system keeps: Wi-Fi it has joined and wired profiles. Joining a hidden network happens here too;
// VPNs have a page of their own (settings-vpn.vala).
private class SavedConnections : Gtk.Box {
    private Gtk.Box rows = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Label status = Utility.status_line ();
    private Crimson.Core.Wifi system = new Crimson.Core.Wifi ();
    private bool sample;

    public SavedConnections (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.sample = sample;
        append (rows);
        append (status);
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.append (hidden_button ());
        var editor = Environment.find_program_in_path ("nm-connection-editor");
        if (editor != null) {
            var more = Crimson.pill ("Every detail…");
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
            rows.append (device_row ("network-wired-symbolic", "Wired connection 1", "Wired", new Gtk.Widget[] { row_icon_button ("user-trash-symbolic", "Forget") }));
            return;
        }
        load.begin ();
    }

    private async void load (string message = "") {
        try {
            var found = yield system.saved ();
            clear_rows (rows);
            foreach (var one in found) rows.append (connection_row (one));
            if (found.length == 0) device_note (rows, "No saved connections yet.");
            status.label = message;
        } catch (Error error) {
            clear_rows (rows);
            status.label = wifi_failure (error);
        }
    }

    private Gtk.Widget connection_row (Crimson.Core.SavedConnection one) {
        string icon = "network-wired-symbolic", label = "Other";
        switch (one.kind) {
        case Crimson.Core.ConnectionKind.WIFI: icon = "network-wireless-symbolic"; label = "Wi-Fi"; break;
        case Crimson.Core.ConnectionKind.WIRED: label = "Wired"; break;
        case Crimson.Core.ConnectionKind.MOBILE: label = "Mobile"; break;
        }
        var forget = row_icon_button ("user-trash-symbolic", "Forget " + one.name);
        forget.clicked.connect (() => forget_connection.begin (one));
        return device_row (icon, one.name, label + (one.active ? " · In use" : ""), { forget });
    }

    private async void forget_connection (Crimson.Core.SavedConnection one) {
        if (sample || !(yield ask_to_forget (this, one.name))) return;
        string message = "Forgot " + one.name + ".";
        sensitive = false;
        try { yield system.forget (one); }
        catch (Error error) { message = wifi_failure (error); }
        sensitive = true;
        yield load (message);
    }

    private Gtk.MenuButton hidden_button () {
        var button = new Gtk.MenuButton ();
        button.add_css_class ("pill");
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
        var go = Crimson.pill ("Join");
        go.add_css_class ("accent");
        go.halign = Gtk.Align.END;
        box.append (go);
        pop.child = box;
        button.popover = pop;
        go.clicked.connect (() => {
            string name = ssid.text.strip (), secret = password.text;
            if (name == "") { status.label = "Write the network's name."; return; }
            if (secret != "" && !Crimson.Core.Wifi.password_fits (secret)) { status.label = PASSWORD_RULE; return; }
            pop.popdown ();
            password.text = "";
            join_hidden.begin (name, secret);
        });
        return button;
    }

    private async void join_hidden (string ssid, string password) {
        if (sample) return;
        sensitive = false;
        status.label = "Joining %s…".printf (ssid);
        string message = "Connected to %s.".printf (ssid);
        try { yield system.join_hidden (ssid, password); }
        catch (Error error) { message = wifi_failure (error, ssid); }
        sensitive = true;
        yield load (message);
    }
}

private class BluetoothControls : Gtk.Box {
    private Gtk.Box devices = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Label status = Utility.status_line ();
    private Gtk.Switch power = new Gtk.Switch ();
    private Gtk.Button scan = Crimson.pill ("Search for devices");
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
        var add = Crimson.pill ("Add a printer…");
        add.tooltip_text = "Printer setup (system-config-printer), or CUPS's own page in the browser";
        add.clicked.connect (() => add_printer.begin ());
        actions.append (add);
        var again = Crimson.pill ("Refresh");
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
