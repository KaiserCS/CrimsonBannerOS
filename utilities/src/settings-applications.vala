// SPDX-License-Identifier: GPL-3.0-or-later
private Variant applications_call (DBusConnection? bus, string method, Variant? args, string type) throws Error {
    if (bus == null) throw new IOError.NOT_CONNECTED ("The desktop is unavailable.");
    return bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell",
        method, args, new VariantType (type), DBusCallFlags.NO_AUTO_START, 3000);
}

private class InstalledPrograms : Object {
    public string[] names = {};
    public string[] ids = {};

    public InstalledPrograms (DBusConnection? bus, bool sample) throws Error {
        if (sample) {
            ids = { "/usr/share/applications/crimson-notes.desktop", "/usr/share/applications/crimson-image-viewer.desktop" };
            names = { "Notes", "Image Viewer" };
            return;
        }
        var rows = applications_call (bus, "InstalledApps", null, "(a(ss))").get_child_value (0).iterator ();
        string id, name;
        while (rows.next ("(ss)", out id, out name)) {
            ids += id;
            names += name;
        }
    }
}

private Gtk.Box settings_labelled_row (string title, Gtk.Widget control, string tooltip = "") {
    var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
    var text = new Gtk.Label (title);
    text.xalign = 0;
    text.wrap = true;
    text.hexpand = true;
    row.append (text);
    row.append (control);
    if (tooltip != "") row.tooltip_text = tooltip;
    return row;
}

private class DefaultAppControls : Gtk.Box {
    private DBusConnection? bus;
    private bool sample;
    private Gtk.Label status = Utility.status_line ();
    private Gtk.CheckButton other_programs = new Gtk.CheckButton.with_label ("Also change the default for other programs");

    public DefaultAppControls (DBusConnection? bus, bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.bus = bus;
        this.sample = sample;
        try {
            var installed = new InstalledPrograms (bus, sample);
            if (sample) {
                add_kind (installed, "web", "Web browser", "Crimson Online", "redstar");
                add_kind (installed, "documents", "Documents", "Writer", "redstar");
                add_kind (installed, "pdf", "PDF documents", "Crimson Online", "system");
            } else {
                var rows = applications_call (bus, "DefaultAppKinds", null, "(a(ssss))").get_child_value (0).iterator ();
                string id, name, native_app, current;
                while (rows.next ("(ssss)", out id, out name, out native_app, out current))
                    add_kind (installed, id, name, native_app, current);
            }
            append (other_programs);
            var note = Crimson.muted ("The checkbox applies when you choose an installed program. Terminal programs open in Terminal.");
            note.xalign = 0;
            append (note);
        } catch (Error error) {
            status.label = "Could not read the default apps. Refresh settings and try again.";
        }
        append (status);
    }

    private void add_kind (InstalledPrograms installed, string id, string title, string native_app, string current) {
        string[] names = { native_app + " (built in)", "The system’s default" };
        string[] ids = { "redstar", "system" };
        for (int i = 0; i < installed.ids.length; i++) {
            names += installed.names[i];
            ids += installed.ids[i];
        }
        uint saved = Gtk.INVALID_LIST_POSITION;
        for (int i = 0; i < ids.length; i++)
            if (ids[i] == current) saved = (uint) i;
        if (saved == Gtk.INVALID_LIST_POSITION) {
            saved = (uint) ids.length;
            names += Path.get_basename (current) + " (unavailable)";
            ids += current;
        }

        var pick = new Gtk.DropDown.from_strings (names);
        pick.set_size_request (240, -1);
        pick.enable_search = true;
        pick.selected = saved;
        pick.update_property (Gtk.AccessibleProperty.LABEL, title, -1);
        bool updating = false;
        pick.notify["selected"].connect (() => {
            if (updating || pick.selected >= ids.length) return;
            try {
                if (!sample) applications_call (bus, "SetDefaultApp",
                    new Variant ("(ssb)", id, ids[pick.selected], other_programs.active), "()");
                saved = pick.selected;
                status.label = "";
            } catch (Error error) {
                updating = true;
                pick.selected = saved;
                updating = false;
                status.label = "Could not change the default app. Refresh settings and try again.";
            }
        });
        append (settings_labelled_row (title, pick));
    }
}

private class StartupControls : Gtk.Box {
    private DBusConnection? bus;
    private bool sample;
    private Gtk.Box entries = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Label status = Utility.status_line ();

    public StartupControls (DBusConnection? bus, bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.bus = bus;
        this.sample = sample;
        append (entries);
        load_entries ();
        try {
            var installed = new InstalledPrograms (bus, sample);
            string[] names = { "Choose an installed program" };
            foreach (var name in installed.names) names += name;
            var pick = new Gtk.DropDown.from_strings (names);
            pick.enable_search = true;
            pick.hexpand = true;
            pick.update_property (Gtk.AccessibleProperty.LABEL, "Installed program", -1);
            var add = new Gtk.Button.with_label ("Add");
            add.sensitive = false;
            pick.notify["selected"].connect (() => add.sensitive = pick.selected > 0 && pick.selected <= installed.ids.length);
            add.clicked.connect (() => {
                if (pick.selected > 0 && pick.selected <= installed.ids.length && change ("add", installed.ids[pick.selected - 1]))
                    pick.selected = 0;
            });
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            row.append (pick);
            row.append (add);
            append (settings_labelled_row ("Add a program", row));
        } catch (Error error) {
            status.label = "Could not list installed programs. Refresh settings and try again.";
        }
        append (status);
    }

    private void load_entries () {
        while (entries.get_first_child () != null) entries.remove (entries.get_first_child ());
        if (sample) {
            add_entry ("notes.desktop", "Notes", "", true, true, true);
            return;
        }
        try {
            var rows = applications_call (bus, "StartupEntries", null, "(a(sssbbb))").get_child_value (0).iterator ();
            string id, title, comment;
            bool enabled, can_toggle, user_entry;
            while (rows.next ("(sssbbb)", out id, out title, out comment, out enabled, out can_toggle, out user_entry))
                add_entry (id, title, comment, enabled, can_toggle, user_entry);
            if (entries.get_first_child () == null) {
                var empty = Crimson.muted ("Nothing starts at sign-in.");
                empty.xalign = 0;
                entries.append (empty);
            }
        } catch (Error error) {
            status.label = "Could not read startup programs. Refresh settings and try again.";
        }
    }

    private void add_entry (string id, string title, string comment, bool enabled, bool can_toggle, bool user_entry) {
        var toggle = new Gtk.Switch ();
        toggle.valign = Gtk.Align.CENTER;
        toggle.active = enabled;
        toggle.sensitive = can_toggle;
        toggle.update_property (Gtk.AccessibleProperty.LABEL, title, -1);
        bool updating = false;
        toggle.notify["active"].connect (() => {
            if (updating || change (toggle.active ? "enable" : "disable", id)) return;
            updating = true;
            toggle.active = !toggle.active;
            updating = false;
        });
        var controls = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        controls.append (toggle);
        if (user_entry) {
            var remove = new Gtk.Button.with_label ("Remove");
            remove.update_property (Gtk.AccessibleProperty.LABEL, "Remove " + title, -1);
            remove.clicked.connect (() => change ("remove", id));
            controls.append (remove);
        }
        entries.append (settings_labelled_row (can_toggle ? title : title + " (only on other desktops)", controls, comment));
    }

    private bool change (string operation, string id) {
        if (sample) return true;
        try {
            applications_call (bus, "SetStartupEntry", new Variant ("(ss)", operation, id), "()");
            status.label = "";
            load_entries ();
            return true;
        } catch (Error error) {
            status.label = "Could not change the startup program. Refresh settings and try again.";
            return false;
        }
    }
}
