// SPDX-License-Identifier: GPL-3.0-or-later
private class KeyboardControls : Gtk.Box {
    private DBusConnection? bus;
    private bool sample;
    private Variant? catalog;
    private string[] selected = {};
    private Gtk.DropDown layouts = new Gtk.DropDown (null, null);
    private Gtk.DropDown variants = new Gtk.DropDown (null, null);
    private Gtk.Button add = new Gtk.Button.with_label ("Add");
    private Gtk.Button login = new Gtk.Button.with_label ("Use these layouts at the login screen");
    private Gtk.Box active = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
    private Gtk.Label status = Utility.status_line ();

    public KeyboardControls (DBusConnection? bus, bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.bus = bus;
        this.sample = sample;
        append (active);
        layouts.enable_search = true;
        layouts.hexpand = true;
        layouts.update_property (Gtk.AccessibleProperty.LABEL, "Keyboard layout", -1);
        variants.hexpand = true;
        variants.update_property (Gtk.AccessibleProperty.LABEL, "Layout variant", -1);
        variants.sensitive = false;
        add.sensitive = false;
        var pick = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        pick.append (layouts);
        pick.append (variants);
        pick.append (add);
        append (pick);
        login.halign = Gtk.Align.START;
        append (login);
        append (status);
        layouts.notify["selected"].connect (update_variants);
        add.clicked.connect (add_layout);
        login.clicked.connect (() => copy_login.begin ());

        var options = new Gtk.StringList (null);
        options.append ("Choose a layout");
        try {
            if (sample) {
                catalog = Variant.parse (new VariantType ("a(ssa(ss))"),
                    "[('us', 'English (US)', []), ('de', 'German', [('nodeadkeys', 'German (no dead keys)')])]");
                selected = { "us" };
            } else if (bus != null) {
                var reply = bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell",
                    "KeyboardLayouts", null, new VariantType ("(a(ssa(ss))as)"), DBusCallFlags.NO_AUTO_START, 3000);
                catalog = reply.get_child_value (0);
                selected = reply.get_child_value (1).dup_strv ();
            }
            if (catalog != null) {
                var iterator = catalog.iterator ();
                Variant? layout;
                while ((layout = iterator.next_value ()) != null)
                    options.append (layout.get_child_value (1).get_string ());
            }
            if (options.get_n_items () == 1) status.label = "Could not find installed keyboard layouts.";
        } catch (Error error) {
            status.label = "Could not read keyboard layouts. Refresh settings and try again.";
        }
        layouts.model = options;
        layouts.sensitive = options.get_n_items () > 1;
        fill_active ();
    }

    private Variant? chosen () {
        if (catalog == null || layouts.selected == 0 || layouts.selected > catalog.n_children ()) return null;
        return catalog.get_child_value (layouts.selected - 1);
    }

    private void update_variants () {
        var current = chosen ();
        var names = new Gtk.StringList (null);
        if (current != null) {
            names.append ("Standard");
            var options = current.get_child_value (2).iterator ();
            string id, name;
            while (options.next ("(ss)", out id, out name)) names.append (name);
        }
        variants.model = names;
        variants.selected = current != null ? 0 : Gtk.INVALID_LIST_POSITION;
        variants.sensitive = current != null;
        add.sensitive = current != null;
    }

    private void add_layout () {
        var current = chosen ();
        if (current == null) return;
        var id = current.get_child_value (0).get_string ();
        var options = current.get_child_value (2);
        if (variants.selected > 0 && variants.selected <= options.n_children ())
            id += ":" + options.get_child_value (variants.selected - 1).get_child_value (0).get_string ();
        if (id in selected) { status.label = "This layout is already in the list."; return; }
        string[] values = selected;
        values += id;
        save (values);
    }

    private string display_name (string id) {
        if (catalog == null) return id;
        var parts = id.split (":", 2);
        var iterator = catalog.iterator ();
        Variant? current;
        while ((current = iterator.next_value ()) != null) {
            if (current.get_child_value (0).get_string () != parts[0]) continue;
            if (parts.length == 1) return current.get_child_value (1).get_string ();
            var options = current.get_child_value (2).iterator ();
            string code, name;
            while (options.next ("(ss)", out code, out name)) if (code == parts[1]) return name;
        }
        return id;
    }

    private void fill_active () {
        while (active.get_first_child () != null) active.remove (active.get_first_child ());
        for (int i = 0; i < selected.length; i++) {
            int index = i;
            var title = display_name (selected[i]);
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            var up = new Gtk.Button.with_label ("Move up");
            up.sensitive = i > 0;
            up.update_property (Gtk.AccessibleProperty.LABEL, "Move up " + title, -1);
            up.clicked.connect (() => {
                string[] values = selected;
                var item = values[index];
                values[index] = values[index - 1];
                values[index - 1] = item;
                save (values);
            });
            var remove = new Gtk.Button.with_label ("Remove");
            remove.update_property (Gtk.AccessibleProperty.LABEL, "Remove " + title, -1);
            remove.clicked.connect (() => {
                string[] values = {};
                for (int k = 0; k < selected.length; k++) if (k != index) values += selected[k];
                save (values);
            });
            row.append (up);
            row.append (remove);
            active.append (settings_labelled_row (title, row));
        }
        if (selected.length == 0) {
            var empty = Crimson.muted ("The system’s keyboard layout is in use.");
            empty.xalign = 0;
            active.append (empty);
        }
        login.sensitive = selected.length > 0 && (sample || bus != null);
    }

    private void save (string[] values) {
        try {
            if (!sample && bus != null) bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell",
                "SetKeyboardLayouts", new Variant.tuple ({ new Variant.strv (values) }), null, DBusCallFlags.NO_AUTO_START, 3000);
            selected = values;
            fill_active ();
            status.label = "";
        } catch (Error error) {
            status.label = "Could not change the keyboard layouts. Refresh settings and try again.";
        }
    }

    private async void copy_login () {
        if (sample || bus == null) return;
        login.sensitive = false;
        try {
            yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell",
                "SetLoginKeyboard", null, null, DBusCallFlags.NO_AUTO_START, 125000);
            status.label = "The login screen and new sessions use these layouts.";
        } catch (Error error) {
            status.label = "Could not change the login keyboard. Check that you can change system settings and try again.";
        }
        login.sensitive = selected.length > 0;
    }
}

private class LanguageControls : Gtk.Box {
    private Gtk.DropDown language = new Gtk.DropDown (null, null);
    private Gtk.Label status = Utility.status_line ();
    private string[] languages = {};
    private string? localectl;
    private bool loading = true;
    private bool sample;

    public LanguageControls (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.sample = sample;
        localectl = Environment.find_program_in_path ("localectl");
        language.enable_search = true;
        language.set_size_request (220, -1);
        language.sensitive = false;
        language.update_property (Gtk.AccessibleProperty.LABEL, "System language", -1);
        append (settings_labelled_row ("System language", language));
        append (status);
        language.notify["selected"].connect (() => {
            if (!sample && !loading && language.selected < languages.length) set_language.begin (languages[language.selected]);
        });
        if (sample) {
            languages = { "en_US.UTF-8", "de_DE.UTF-8" };
            show_current ("en_US.UTF-8");
        } else if (localectl != null) load.begin ();
        else status.label = "Install systemd's localectl to change the system language here.";
    }

    private void show_current (string current) {
        language.model = new Gtk.StringList (languages);
        uint selected = Gtk.INVALID_LIST_POSITION;
        for (int i = 0; i < languages.length; i++) if (languages[i] == current) selected = (uint) i;
        language.selected = selected;
        language.sensitive = languages.length > 0;
        status.label = languages.length > 0 ? "The system language and formats change at the next sign-in."
            : "No system languages are generated. Check the locale settings for this computer.";
        loading = false;
    }

    private async void load (string failure = "") {
        try {
            var state = yield settings_command ({ localectl, "status" });
            string current = "";
            foreach (var line in state.split ("\n")) {
                int offset = line.index_of ("LANG=");
                if (offset >= 0) { current = line.substring (offset + 5).strip (); break; }
            }
            if (languages.length == 0) {
                var options = yield settings_command ({ localectl, "list-locales" });
                foreach (var line in options.split ("\n")) if (line.strip () != "") languages += line.strip ();
            }
            show_current (current);
            if (failure != "") status.label = failure;
        } catch (Error error) {
            status.label = "Could not read system languages. Refresh settings and try again.";
        }
    }

    private async void set_language (string name) {
        loading = true;
        language.sensitive = false;
        status.label = "Applying language setting…";
        string failure = "";
        try { yield settings_command ({ localectl, "set-locale", "LANG=" + name }, 120); }
        catch (Error error) { failure = "Could not change the system language. " + error.message; }
        yield load (failure);
    }
}
