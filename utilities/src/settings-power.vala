// SPDX-License-Identifier: GPL-3.0-or-later
// Power profiles are controlled by the system's power-profiles-daemon.
private class PowerProfiles : Gtk.Box {
    private const string[] SERVICES = { "org.freedesktop.UPower.PowerProfiles", "net.hadess.PowerProfiles" };
    private const string[] PATHS = { "/org/freedesktop/UPower/PowerProfiles", "/net/hadess/PowerProfiles" };
    private const string[] PROFILE_IDS = { "power-saver", "balanced", "performance" };
    private const string[] PROFILE_LABELS = { "Power saver", "Balanced", "Performance" };
    private Gtk.DropDown profile = new Gtk.DropDown (null, null);
    private Gtk.Label status = Utility.status_line ();
    private string[] available = {};
    private DBusConnection? bus;
    private int endpoint = -1;
    private bool sample;
    private bool loading = true;

    public PowerProfiles (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.sample = sample;
        profile.halign = Gtk.Align.START;
        profile.set_size_request (160, -1);
        profile.update_property (Gtk.AccessibleProperty.LABEL, "Power mode", -1);
        append (profile);
        append (status);

        profile.sensitive = false;
        profile.notify["selected"].connect (() => {
            if (loading || sample || profile.selected >= available.length) return;
            change.begin (available[profile.selected]);
        });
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
        var names = new Gtk.StringList (null);
        available = {};
        uint selected = Gtk.INVALID_LIST_POSITION;
        for (int i = 0; i < PROFILE_IDS.length; i++) {
            if (!(PROFILE_IDS[i] in ids)) continue;
            if (PROFILE_IDS[i] == current) selected = (uint) available.length;
            available += PROFILE_IDS[i];
            names.append (PROFILE_LABELS[i]);
        }
        profile.model = names;
        profile.selected = selected;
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
