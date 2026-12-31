// SPDX-License-Identifier: GPL-3.0-or-later
// Power profiles are controlled by the system's power-profiles-daemon.
private class PowerProfiles : Gtk.Box {
    private const string[] SERVICES = { "org.freedesktop.UPower.PowerProfiles", "net.hadess.PowerProfiles" };
    private const string[] PATHS = { "/org/freedesktop/UPower/PowerProfiles", "/net/hadess/PowerProfiles" };
    private const string[] PROFILE_IDS = { "power-saver", "balanced", "performance" };
    private const string[] PROFILE_LABELS = { "Power saver", "Balanced", "Performance" };
    private Gtk.Box profile = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Label status = Utility.status_line ();
    private string[] available = {};
    private DBusConnection? bus;
    private int endpoint = -1;
    private bool sample;
    private bool loading = true;

    public PowerProfiles (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.sample = sample;
        append (profile);
        append (status);

        profile.sensitive = false;
        if (sample) {
            show_profiles (PROFILE_IDS, "balanced");
        } else {
            status.label = "Reading power modes…";
            connect_service.begin ();
        }
    }

    private async Variant read_properties (int service) throws Error {
        var reply = yield bus.call (SERVICES[service], PATHS[service], "org.freedesktop.DBus.Properties",
            "GetAll", new Variant ("(s)", SERVICES[service]), new VariantType ("(a{sv})"),
            DBusCallFlags.NONE, 3000);
        return reply.get_child_value (0);
    }

    private async void connect_service () {
        try {
            bus = yield Bus.get (BusType.SYSTEM);
            for (int i = 0; i < SERVICES.length; i++) {
                try {
                    var state = yield read_properties (i);
                    if (state.lookup_value ("Profiles", new VariantType ("aa{sv}")) == null) continue;
                    endpoint = i;
                    show_state (state);
                    return;
                } catch (Error error) {
                    // The legacy service name is still used by some installed versions.
                }
            }
        } catch (Error error) {
            // The system bus is unavailable.
        }
        status.label = "Power modes are unavailable. Check that the power profiles service is running.";
    }

    private void show_state (Variant state) {
        var profiles = state.lookup_value ("Profiles", new VariantType ("aa{sv}"));
        var mode = state.lookup_value ("ActiveProfile", VariantType.STRING);
        string[] ids = {};
        if (profiles != null) {
            var iter = profiles.iterator ();
            Variant? entry;
            while ((entry = iter.next_value ()) != null) {
                var id = entry.lookup_value ("Profile", VariantType.STRING);
                if (id != null) ids += id.get_string ();
            }
        }
        show_profiles (ids, mode != null ? mode.get_string () : "");
    }

    private void show_profiles (string[] ids, string current) {
        loading = true;
        string[] names = {};
        available = {};
        for (int i = 0; i < PROFILE_IDS.length; i++) {
            if (!(PROFILE_IDS[i] in ids)) continue;
            available += PROFILE_IDS[i];
            names += PROFILE_LABELS[i];
        }
        clear_rows (profile);
        if (available.length > 0)
            profile.append (settings_tray ("Power mode", names, available, current, (id) => { if (!loading && !sample) change.begin (id); }));
        profile.sensitive = available.length > 0;
        status.label = available.length > 0
            ? "Power saver uses less energy. Performance prioritises speed."
            : "There are no power modes available on this computer.";
        loading = false;
    }

    private async void change (string id) {
        loading = true;
        profile.sensitive = false;
        bool applied = false;
        try {
            yield bus.call (SERVICES[endpoint], PATHS[endpoint], "org.freedesktop.DBus.Properties", "Set",
                new Variant ("(ssv)", SERVICES[endpoint], "ActiveProfile", new Variant.string (id)),
                null, DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, 15000);
            applied = true;
        } catch (Error error) {
            // Reread the actual selection, including when the system refuses the request.
        }
        try {
            var state = yield read_properties (endpoint);
            show_state (state);
            var active = state.lookup_value ("ActiveProfile", VariantType.STRING);
            if (!applied || active == null || active.get_string () != id)
                status.label = "Could not change the power mode. Check that this mode is available and try again.";
        } catch (Error error) {
            status.label = "Could not read the power mode. Refresh settings and try again.";
        }
    }
}

// UPower exposes the internal keyboard light in discrete hardware steps.
private class KeyboardLight : Gtk.Box {
    private const string SERVICE = "org.freedesktop.UPower";
    private const string PATH = "/org/freedesktop/UPower/KbdBacklight";
    private const string IFACE = "org.freedesktop.UPower.KbdBacklight";
    private DBusConnection? bus;
    private Gtk.Label status = Utility.status_line ();
    private Gtk.Scale slider;
    private int maximum;
    private bool updating;
    private uint pending;

    public KeyboardLight (bool sample, bool laptop) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 8);
        append (Crimson.kicker ("Keyboard backlight"));
        var box = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        append (box);
        box.append (status);
        if (sample) show_level (4, 2);
        else {
            visible = false;
            probe.begin (laptop);
        }
    }

    private async int read_level (string method) throws Error {
        var result = yield bus.call (SERVICE, PATH, IFACE, method, null, new VariantType ("(i)"),
                                     DBusCallFlags.NONE, 2000);
        return result.get_child_value (0).get_int32 ();
    }

    private async void probe (bool laptop) {
        try {
            bus = yield Bus.get (BusType.SYSTEM);
            int limit = yield read_level ("GetMaxBrightness");
            int level = yield read_level ("GetBrightness");
            if (limit > 0 && level >= 0 && level <= limit) {
                show_level (limit, level);
                return;
            }
        } catch (Error e) {}
        status.label = "UPower didn’t report an adjustable keyboard light.";
        visible = laptop;
    }

    private void show_level (int limit, int level) {
        maximum = limit;
        slider = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, limit, 1);
        slider.set_round_digits (0);
        slider.update_property (Gtk.AccessibleProperty.LABEL, "Keyboard backlight", -1);
        ((Gtk.Box) status.get_parent ()).append (slider);
        slider.set_value (level);
        describe (level);
        visible = true;
        slider.value_changed.connect (() => {
            int next = (int) slider.get_value ();
            describe (next);
            if (bus == null || updating) return;
            if (pending != 0) Source.remove (pending);
            pending = Timeout.add (150, () => {
                pending = 0;
                change.begin (next);
                return Source.REMOVE;
            });
        });
    }

    private void describe (int level) {
        status.label = level == 0 ? "Off" : "%.0f%%".printf (100.0 * level / maximum);
    }

    private async void change (int level) {
        slider.sensitive = false;
        try {
            yield bus.call (SERVICE, PATH, IFACE, "SetBrightness", new Variant ("(i)", level),
                            null, DBusCallFlags.NONE, 2000);
        } catch (Error e) {
            try {
                int actual = yield read_level ("GetBrightness");
                updating = true;
                slider.set_value (actual);
                updating = false;
            } catch (Error ignored) {}
            status.label = "Could not change the keyboard backlight.";
        }
        slider.sensitive = true;
    }
}
