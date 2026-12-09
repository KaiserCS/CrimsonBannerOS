// SPDX-License-Identifier: GPL-3.0-or-later
// Crimson Online's data: clearing it, the choices it keeps per site, and copying another browser's bookmarks and
// history. Its files are the desktop's (BrowserData), so these go through it.

private class BrowserDataControls : Gtk.Box {
    private DBusConnection? bus;
    private bool sample;
    private Gtk.Label status = Utility.status_line ();
    private Gtk.Box sites = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Box sources = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);

    public BrowserDataControls (DBusConnection? bus, bool sample, Gtk.Box clear_card, Gtk.Box sites_card, Gtk.Box import_card) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        this.bus = bus;
        this.sample = sample;
        build_clear (clear_card);
        sites_card.append (sites);
        var import_note = Crimson.muted ("Copies bookmarks and history from Firefox, Chrome, Chromium, Brave, Edge, Vivaldi or Opera on this computer. Nothing is duplicated or removed.");
        import_note.xalign = 0;
        import_note.wrap = true;
        import_card.append (import_note);
        import_card.append (sources);
        append (status);
        if (sample) {
            sites.append (device_row ("camera-web-symbolic", "meet.example.org", "Camera · Allowed", new Gtk.Widget[] { row_button ("Forget", "Forget") }));
            sites.append (device_row ("zoom-in-symbolic", "marxists.org", "Zoom 125%", new Gtk.Widget[] { row_button ("Reset", "Reset") }));
            sources.append (device_row ("web-browser-symbolic", "Firefox", "default-release", new Gtk.Widget[] { row_button ("Import", "Import") }));
            return;
        }
        load.begin ();
    }

    private async Variant shell (string method, Variant? args, string reply, int timeout = 10000) throws Error {
        if (bus == null) throw new IOError.NOT_CONNECTED ("the desktop isn't running");
        return yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", method, args,
                               new VariantType (reply), DBusCallFlags.NO_AUTO_START, timeout);
    }

    private void build_clear (Gtk.Box card) {
        var range = new Gtk.DropDown.from_strings ({ "The last hour", "The last day", "The last week", "All time" });
        range.selected = 3;
        card.append (settings_labelled_row ("History from", range));
        var history = new Gtk.CheckButton.with_label ("Browsing history");
        history.active = true;
        var cookies = new Gtk.CheckButton.with_label ("Cookies and other site data (signs you out of sites)");
        var cache = new Gtk.CheckButton.with_label ("Cached pictures and files");
        cache.active = true;
        var site = new Gtk.CheckButton.with_label ("Permissions and zoom chosen for sites");
        foreach (var check in new Gtk.CheckButton[] { history, cookies, cache, site }) card.append (check);
        var clear = new Gtk.Button.with_label ("Clear data");
        clear.halign = Gtk.Align.START;
        clear.add_css_class ("destructive-action");
        clear.clicked.connect (() => {
            string[] kinds = {};
            if (history.active) kinds += "history";
            if (cookies.active) kinds += "cookies";
            if (cache.active) kinds += "cache";
            if (site.active) kinds += "sites";
            if (kinds.length == 0) { status.label = "Choose what to clear."; return; }
            clear_data.begin (kinds, (int) range.selected);
        });
        card.append (clear);
    }

    private async void clear_data (string[] kinds, int range) {
        if (sample) return;
        try {
            var reply = yield shell ("ClearBrowserData", new Variant.tuple ({ new Variant.strv (kinds), new Variant.int32 (range) }), "(s)", 30000);
            status.label = reply.get_child_value (0).get_string ();
        } catch (Error error) {
            DBusError.strip_remote_error (error);
            status.label = "Nothing was cleared: " + error.message;
        }
        yield load ();
    }

    private static string permission_name (string kind) {
        switch (kind) {
        case "camera": return "Camera";
        case "microphone": return "Microphone";
        case "geolocation": case "location": return "Location";
        case "notifications": return "Notifications";
        default: return kind;
        }
    }

    private async void load () {
        clear_rows (sites);
        clear_rows (sources);
        try {
            var data = yield shell ("BrowserSiteData", null, "(as)");
            foreach (var line in data.get_child_value (0).dup_strv ()) {
                var f = line.split ("\t");
                if (f.length != 3) continue;
                string key = f[1];
                if (f[0] == "permission") {
                    var pair = key.split ("|", 2);
                    var forget = row_button ("Forget", "Forget this choice for " + pair[0]);
                    forget.clicked.connect (() => forget_site.begin ("permission", key));
                    sites.append (device_row ("security-medium-symbolic", pair[0],
                        "%s · %s".printf (permission_name (pair.length > 1 ? pair[1] : ""), f[2] == "true" ? "Allowed" : "Blocked"),
                        new Gtk.Widget[] { forget }));
                } else {
                    var reset = row_button ("Reset", "Reset the zoom for " + key);
                    reset.clicked.connect (() => forget_site.begin ("zoom", key));
                    sites.append (device_row ("zoom-in-symbolic", key, "Zoom %s%%".printf (f[2]), new Gtk.Widget[] { reset }));
                }
            }
            if (sites.get_first_child () == null) device_note (sites, "No site has a permission or zoom of its own.");
            var found = yield shell ("BrowserSources", null, "(as)");
            foreach (var line in found.get_child_value (0).dup_strv ()) {
                var f = line.split ("\t");
                if (f.length != 3) continue;
                string name = f[0], dir = f[2];
                var copy_button = row_button ("Import", "Import bookmarks and history from " + name);
                copy_button.clicked.connect (() => import_from.begin (name, dir));
                sources.append (device_row ("web-browser-symbolic", name, Path.get_basename (dir), new Gtk.Widget[] { copy_button }));
            }
            if (sources.get_first_child () == null) device_note (sources, "No other browsers were found on this computer.");
        } catch (Error error) {
            DBusError.strip_remote_error (error);
            status.label = "Crimson Online's data can be changed while the Crimson Banner desktop is running.";
        }
    }

    private async void forget_site (string kind, string key) {
        try { yield shell ("ForgetBrowserSite", new Variant ("(ss)", kind, key), "()"); }
        catch (Error error) { DBusError.strip_remote_error (error); status.label = "That didn’t change: " + error.message; }
        yield load ();
    }

    private async void import_from (string name, string dir) {
        sensitive = false;
        status.label = "Importing from %s…".printf (name);
        try {
            var reply = yield shell ("ImportBrowser", new Variant ("(sbb)", dir, true, true), "(iis)", 120000);
            int marks = reply.get_child_value (0).get_int32 (), visits = reply.get_child_value (1).get_int32 ();
            string note = reply.get_child_value (2).get_string ();
            status.label = "%s: %d new bookmarks, %d history entries.%s".printf (name, marks, visits, note != "" ? " " + note : "");
        } catch (Error error) {
            DBusError.strip_remote_error (error);
            status.label = "Couldn’t import from %s: %s".printf (name, error.message);
        }
        sensitive = true;
    }
}
