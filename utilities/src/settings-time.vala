// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

// systemd-timedated applies changes through the system's existing polkit policy.
internal class TimeControls : Gtk.Box {
    private Gtk.Box fields = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private Gtk.Label note = status_line ();
    private DBusConnection? bus;
    private const string DEST = "org.freedesktop.timedate1";
    private const string PATH = "/org/freedesktop/timedate1";

    public TimeControls () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 8);
        append (fields);
        append (note);
        var retry = Crimson.pill ("Refresh");
        retry.halign = Gtk.Align.START;
        retry.clicked.connect (() => load_settings.begin ());
        append (retry);
        load_settings.begin ();
    }

    private async void load_settings () {
        sensitive = false;
        Gtk.Widget? child;
        while ((child = fields.get_first_child ()) != null) fields.remove (child);
        try {
            bus = yield Bus.get (BusType.SYSTEM);
            var props = yield bus.call (DEST, PATH, "org.freedesktop.DBus.Properties", "GetAll",
                new Variant ("(s)", DEST), new VariantType ("(a{sv})"), DBusCallFlags.NONE, 4000);
            var info = new VariantDict (props.get_child_value (0));
            string zone = "";
            bool ntp = false, synced = false, can_sync = false;
            info.lookup ("Timezone", "s", out zone);
            info.lookup ("NTP", "b", out ntp);
            info.lookup ("CanNTP", "b", out can_sync);
            info.lookup ("NTPSynchronized", "b", out synced);
            var zones = yield bus.call (DEST, PATH, DEST, "ListTimezones", null, new VariantType ("(as)"),
                                        DBusCallFlags.NONE, 4000);
            var names = zones.get_child_value (0).dup_strv ();
            var picker = choice (names);
            picker.enable_search = true;
            picker.update_property (Gtk.AccessibleProperty.LABEL, "Time zone", -1);
            picker.selected = Gtk.INVALID_LIST_POSITION;
            for (int i = 0; i < names.length; i++) if (names[i] == zone) picker.selected = i;
            fields.append (settings_labelled_row ("Time zone", picker));
            picker.notify["selected"].connect (() => {
                if (picker.selected < names.length)
                    apply_change.begin ("SetTimezone", new Variant ("(sb)", names[picker.selected], true));
            });
            var automatic = new Gtk.Switch ();
            automatic.update_property (Gtk.AccessibleProperty.LABEL, "Set the time automatically", -1);
            automatic.active = ntp;
            automatic.sensitive = can_sync;
            automatic.notify["active"].connect (() => apply_change.begin ("SetNTP", new Variant ("(bb)", automatic.active, true)));
            fields.append (settings_labelled_row ("Set the time automatically", automatic, "From time servers on the internet."));
            note.label = Panels.long_date (new DateTime.now_local ()) + ", " + new DateTime.now_local ().format ("%-l:%M %p") + " · " + zone;
            if (ntp) note.label += synced ? " · Synchronized" : " · Waiting for network time";
        } catch (Error e) {
            note.label = "Time zone and network time require the system time service. " + e.message;
        }
        sensitive = true;
    }

    private async void apply_change (string method, Variant parameters) {
        sensitive = false;
        string? failure = null;
        try {
            yield bus.call (DEST, PATH, DEST, method, parameters, new VariantType ("()"),
                            DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, -1);
        } catch (Error e) { failure = e.message; }
        yield load_settings ();
        if (failure != null) note.label = "Couldn’t apply the change. " + failure;
    }
}
}
