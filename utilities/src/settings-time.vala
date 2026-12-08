// SPDX-License-Identifier: GPL-3.0-or-later
private class DateTimeControls : Gtk.Box {
    private Gtk.DropDown zone = new Gtk.DropDown (null, null);
    private Gtk.Switch network_time = new Gtk.Switch ();
    private Gtk.Label status = Utility.status_line ();
    private string[] zones = {};
    private string? timedatectl;
    private bool loading = true;
    private bool sample;

    public DateTimeControls (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.sample = sample;
        timedatectl = Environment.find_program_in_path ("timedatectl");
        zone.enable_search = true;
        zone.set_size_request (240, -1);
        zone.update_property (Gtk.AccessibleProperty.LABEL, "Time zone", -1);
        append (row ("Time zone", zone));
        network_time.valign = Gtk.Align.CENTER;
        network_time.update_property (Gtk.AccessibleProperty.LABEL, "Set the time automatically", -1);
        append (row ("Set the time automatically", network_time));
        append (status);

        zone.notify["selected"].connect (() => {
            if (!loading && !sample && zone.selected < zones.length)
                change.begin ("set-timezone", zones[zone.selected]);
        });
        network_time.notify["active"].connect (() => {
            if (!loading && !sample) change.begin ("set-ntp", network_time.active ? "true" : "false");
        });
        if (sample) {
            zones = { "America/New_York", "Europe/London", "Etc/UTC" };
            show_state ("Etc/UTC", true, true, true);
        } else {
            sensitive_controls (false, false);
            if (timedatectl != null) load.begin ();
            else status.label = "Install systemd's timedatectl to manage the time zone and network time.";
        }
    }

    private Gtk.Box row (string label, Gtk.Widget control) {
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var text = new Gtk.Label (label);
        text.xalign = 0;
        text.hexpand = true;
        text.wrap = true;
        box.append (text);
        box.append (control);
        return box;
    }

    private void sensitive_controls (bool has_zones, bool can_sync) {
        zone.sensitive = has_zones;
        network_time.sensitive = can_sync;
    }

    private async void load (string failure = "") {
        try {
            var data = yield settings_command ({ timedatectl, "show", "--property=Timezone,CanNTP,NTP,NTPSynchronized" });
            string current = "";
            bool can_sync = false, enabled = false, synchronized = false;
            foreach (string line in data.split ("\n")) {
                if (line.has_prefix ("Timezone=")) current = line.substring ("Timezone=".length).strip ();
                if (line == "CanNTP=yes") can_sync = true;
                if (line == "NTP=yes") enabled = true;
                if (line == "NTPSynchronized=yes") synchronized = true;
            }
            if (current == "") throw new IOError.INVALID_DATA ("The system did not report a time zone.");
            if (zones.length == 0) {
                try {
                    var available = yield settings_command ({ timedatectl, "list-timezones" });
                    foreach (string line in available.split ("\n")) {
                        var name = line.strip ();
                        if (name != "") zones += name;
                    }
                } catch (Error error) {
                    if (failure == "") failure = "Could not list time zones. Refresh to try again.";
                }
            }
            show_state (current, can_sync, enabled, synchronized);
            if (failure != "") status.label = failure;
        } catch (Error error) {
            sensitive_controls (false, false);
            status.label = "Could not read the system clock. Check that the time service is running, then refresh.";
        }
    }

    private void show_state (string current, bool can_sync, bool enabled, bool synchronized) {
        var model = new Gtk.StringList (null);
        uint selected = Gtk.INVALID_LIST_POSITION;
        for (int i = 0; i < zones.length; i++) {
            model.append (zones[i]);
            if (zones[i] == current) selected = (uint) i;
        }
        zone.model = model;
        zone.selected = selected;
        network_time.active = enabled;
        sensitive_controls (zones.length > 0, can_sync);
        loading = false;

        string when = "";
        try {
            var tz = new TimeZone.identifier (current);
            when = new DateTime.now (tz).format ("%A %e %B, %H:%M");
        } catch (Error error) {
            // The system's time zone may be missing from the local database.
        }
        var sync = enabled ? (synchronized ? "Time is set from the network." : "Waiting for network time.")
            : (can_sync ? "Network time is off." : "Network time is unavailable.");
        status.label = when == "" ? sync : "%s (%s). %s".printf (when, current, sync);
    }

    private async void change (string action, string value) {
        loading = true;
        sensitive_controls (false, false);
        status.label = "Applying clock setting…";
        string failure = "";
        try {
            yield settings_command ({ timedatectl, action, value }, 120);
        } catch (Error error) {
            failure = "Could not change the clock setting. " + error.message;
        }
        yield load (failure);
    }
}
