// SPDX-License-Identifier: GPL-3.0-or-later

private void clear_rows (Gtk.Box rows) {
    while (rows.get_first_child () != null) rows.remove (rows.get_first_child ());
}

private void device_note (Gtk.Box rows, string detail) {
    var text = Crimson.muted (detail);
    text.xalign = 0;
    rows.append (text);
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

private class NetworkControls : Gtk.Box {
    private Gtk.Box networks = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Box interfaces = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Label status = Utility.status_line ();
    private Gtk.Switch wifi = new Gtk.Switch ();
    private Gtk.Switch airplane = new Gtk.Switch ();
    private Gtk.Button scan = new Gtk.Button.with_label ("Scan for networks");
    private bool busy = true;
    private DBusConnection? bus;
    private string? nmcli;

    public NetworkControls (DBusConnection? bus, bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.bus = bus;
        nmcli = Environment.find_program_in_path ("nmcli");
        append (device_switch ("Wi-Fi", wifi));
        append (device_switch ("Airplane mode", airplane));
        scan.halign = Gtk.Align.START;
        append (scan);
        append (status);
        append (networks);
        append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        append (interfaces);
        wifi.sensitive = false;
        airplane.sensitive = false;
        scan.sensitive = false;
        if (sample) {
            wifi.active = true;
            device_note (networks, "Office Wi-Fi  ·  Connected  ·  Signal 80%  ·  WPA2");
            device_note (networks, "Guest Wi-Fi  ·  Signal 60%  ·  Open");
            device_note (interfaces, "wlan0 (Wireless)  ·  Connected");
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
                clear_rows (networks);
                var seen = new GenericSet<string> (str_hash, str_equal);
                foreach (string line in found.split ("\n")) {
                    var fields = nmcli_fields (line);
                    if (fields.length != 4 || fields[1] == "" || !seen.add (fields[1])) continue;
                    device_note (networks, "%s%s  ·  Signal %s%%  ·  %s".printf (fields[1], fields[0] == "*" ? "  ·  Connected" : "",
                        fields[2], fields[3] == "--" || fields[3] == "" ? "Open" : fields[3]));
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

private class BluetoothControls : Gtk.Box {
    private Gtk.Box devices = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Label status = Utility.status_line ();
    private Gtk.Switch power = new Gtk.Switch ();
    private Gtk.Button scan = new Gtk.Button.with_label ("Search for devices");
    private string? bluetooth;
    private bool busy = true;

    public BluetoothControls (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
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
            device_note (devices, "Wireless keyboard  ·  Connected");
            device_note (devices, "Headphones  ·  Paired");
            return;
        }
        power.notify["active"].connect (() => {
            if (!busy) run_action.begin ({ "power", power.active ? "on" : "off" });
        });
        scan.clicked.connect (() => run_action.begin ({ "--timeout", "10", "scan", "on" }, true));
        load.begin ();
    }

    private async string command (string[] parts) throws Error {
        string[] args = { bluetooth };
        foreach (var part in parts) args += part;
        return yield settings_command (args, 20);
    }

    private async void load (string failure = "") {
        busy = true;
        clear_rows (devices);
        if (bluetooth == null) { status.label = "Install BlueZ to manage Bluetooth here."; return; }
        var adapter = false;
        try {
            var state = yield command ({ "show" });
            adapter = state.contains ("Controller");
            power.active = state.contains ("Powered: yes");
            if (adapter) {
                var found = yield command ({ "devices" });
                foreach (var raw in found.split ("\n")) {
                    var parts = raw.strip ().split (" ", 3);
                    if (parts.length != 3 || parts[0] != "Device" || parts[1].length != 17) continue;
                    device_note (devices, parts[2]);
                }
                status.label = devices.get_first_child () == null ? "No devices found." : "";
            } else status.label = "No Bluetooth adapter was found.";
        } catch (Error error) { status.label = "Could not read Bluetooth devices. Check that BlueZ is running."; }
        if (failure != "") status.label = failure;
        power.sensitive = adapter;
        scan.sensitive = adapter && power.active;
        busy = false;
    }

    private async void run_action (string[] parts, bool scanning = false) {
        busy = true;
        power.sensitive = false;
        scan.sensitive = false;
        if (scanning) status.label = "Searching for devices for 10 seconds…";
        string failure = "";
        try { yield command (parts); }
        catch (Error error) { failure = scanning ? "Could not scan for devices." : "Could not change Bluetooth power."; }
        yield load (failure);
    }
}

private class PrinterControls : Gtk.Box {
    private Gtk.Box printers = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Box jobs = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Label status = Utility.status_line ();
    private string? lpstat;

    public PrinterControls (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        lpstat = Environment.find_program_in_path ("lpstat");
        append (status);
        append (printers);
        var queue_title = new Gtk.Label ("Print queue");
        queue_title.add_css_class ("h2");
        queue_title.xalign = 0;
        append (queue_title);
        append (jobs);
        if (sample) {
            device_note (printers, "Office printer  ·  Default  ·  Idle");
            device_note (jobs, "No print jobs.");
        } else load.begin ();
    }

    private async void load () {
        clear_rows (printers);
        clear_rows (jobs);
        if (lpstat == null) { status.label = "Install CUPS to view printers and print jobs here."; return; }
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
                add_printer (words[1], words[2], preferred == words[1]);
            }
            if (printers.get_first_child () == null) device_note (printers, "No printers are set up.");
            var queued = yield settings_command ({ lpstat, "-o" });
            foreach (var line in queued.split ("\n")) if (line.strip () != "") device_note (jobs, line.strip ());
            if (jobs.get_first_child () == null) device_note (jobs, "No print jobs.");
            status.label = "";
        } catch (Error error) { status.label = "Could not read the printers or print queue. Check that CUPS is running."; }
    }

    private void add_printer (string name, string detail, bool preferred) {
        string summary = "%s%s\n%s".printf (name, preferred ? "  ·  Default" : "", detail);
        var tool = Environment.find_program_in_path ("lpoptions");
        if (preferred || tool == null) { device_note (printers, summary); return; }
        var button = new Gtk.Button.with_label ("Make default");
        button.valign = Gtk.Align.CENTER;
        button.update_property (Gtk.AccessibleProperty.LABEL, "Make " + name + " the default printer", -1);
        button.clicked.connect (() => set_default.begin (tool, name));
        printers.append (settings_labelled_row (summary, button));
    }

    private async void set_default (string tool, string printer) {
        printers.sensitive = false;
        try {
            yield settings_command ({ tool, "-d", printer });
            yield load ();
        } catch (Error error) { status.label = "Could not change the default printer."; }
        printers.sensitive = true;
    }
}
