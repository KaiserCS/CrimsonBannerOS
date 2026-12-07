// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

private class SettingsWindow : Gtk.ApplicationWindow {
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Box preferences = Crimson.panel ();
    private Gtk.Box pages = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    private Gtk.Label status = status_line ();
    private Gtk.Button retry = new Gtk.Button.with_label ("Try again");
    private DBusConnection? bus;
    private bool sample;
    private bool busy;
    private string[] directory = {};
    private HashTable<string, string> values = new HashTable<string, string> (str_hash, str_equal);

    public SettingsWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "System Settings", default_width: 620, default_height: 660);
        this.sample = sample;
        var root = body ();
        Gtk.Box actions;
        root.append (header ("settings", "System settings", out actions));
        search.placeholder_text = "Find a settings page";
        search.search_changed.connect (show_pages);
        root.append (search);

        var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        content.margin_top = 14;
        content.append (preferences);
        content.append (pages);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
        scroll.vexpand = true;
        scroll.child = content;
        root.append (scroll);
        root.append (status);
        retry.halign = Gtk.Align.START;
        retry.clicked.connect (() => refresh.begin ());
        root.append (retry);
        set_child (root);
        notify["is-active"].connect (() => { if (is_active && !busy) refresh.begin (); });
        refresh.begin ();
    }

    private async Variant request (string method, Variant? args, string result_type) throws Error {
        return yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell",
                               method, args, new VariantType (result_type), DBusCallFlags.NO_AUTO_START, 3000);
    }

    private static void clear_box (Gtk.Box box) {
        Gtk.Widget? child;
        while ((child = box.get_first_child ()) != null) box.remove (child);
    }

    private async void refresh () {
        if (busy) return;
        busy = true;
        preferences.sensitive = pages.sensitive = false;
        retry.visible = false;
        status.label = "Reading settings…";
        try {
            string[] accent_entries;
            if (sample) {
                accent_entries = { "Crimson\t#C8102E", "Green\t#107C10" };
                values.insert ("Accent", Crimson.Theme.DEFAULT_ACCENT);
                values.insert ("UiScale", "1");
                values.insert ("Theme", "Dark");
                values.insert ("Sounds", "true");
                values.insert ("ReduceMotion", "false");
                directory = { "Appearance\ttheme accent colour", "Accessibility\ttext motion",
                              "Displays\tmonitor resolution", "Sound\taudio volume", "Wi-Fi & Network\tinternet" };
            } else {
                bus = yield Bus.get (BusType.SESSION);
                var settings = yield request ("GetSettings", null, "(a{ss})");
                var entries = yield request ("SettingsPages", null, "(as)");
                var accents = yield request ("Accents", null, "(as)");
                accent_entries = accents.get_child_value (0).dup_strv ();
                var iter = settings.get_child_value (0).iterator ();
                string key, value;
                values.remove_all ();
                while (iter.next ("{ss}", out key, out value)) values.insert (key, value);
                directory = entries.get_child_value (0).dup_strv ();
            }
            clear_box (preferences);
            preferences.append (Crimson.kicker ("Desktop preferences"));
            string[] themes = {"Light", "Dark", "System"};
            add_choice ("Theme", "Theme", themes, themes);
            string[] names = {};
            string[] colours = {};
            foreach (var entry in accent_entries) {
                var parts = entry.split ("\t", 2);
                if (parts.length != 2) continue;
                names += parts[0];
                colours += parts[1];
            }
            add_choice ("Accent", "Accent colour", names, colours);
            add_choice ("UiScale", "Text and controls", {"100%", "125%", "150%", "175%", "200%"},
                        {"1", "1.25", "1.5", "1.75", "2"});
            add_toggle ("HighContrast", "Use high contrast");
            add_toggle ("ReduceMotion", "Reduce motion on the desktop");
            add_toggle ("Sounds", "Play system sounds");
            preferences.sensitive = pages.sensitive = true;
            apply_accessibility ();
            if (!sample) Crimson.Theme.apply_mode (values.lookup ("Theme") == "Light" ? Crimson.Mode.LIGHT : Crimson.Mode.DARK,
                                                   values.lookup ("Accent") ?? Crimson.Theme.DEFAULT_ACCENT);
            status.label = "";
            show_pages ();
        } catch (Error e) {
            status.label = "Couldn’t read settings. Check that the Crimson Banner desktop is running.";
            retry.visible = true;
            preferences.visible = false;
            clear_box (pages);
            directory = {};
        }
        busy = false;
    }

    private void apply_accessibility () {
        Gtk.Settings.get_default ().gtk_enable_animations = values.lookup ("ReduceMotion") != "true";
        if (values.lookup ("HighContrast") == "true") add_css_class ("high-contrast");
        else remove_css_class ("high-contrast");
    }

    private void add_choice (string key, string label, string[] names, string[] options) {
        var dropdown = choice (names, 150);
        dropdown.selected = Gtk.INVALID_LIST_POSITION;
        for (int i = 0; i < options.length; i++)
            if (options[i].ascii_casecmp (values.lookup (key) ?? "") == 0) dropdown.selected = i;
        dropdown.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        string[] choices = options.copy ();
        dropdown.notify["selected"].connect (() => {
            if (dropdown.selected < choices.length) change.begin (key, choices[dropdown.selected]);
        });
        preferences.append (form_row (label, dropdown));
    }

    private void add_toggle (string key, string label) {
        var check = new Gtk.CheckButton.with_label (label);
        check.active = values.lookup (key) == "true";
        check.toggled.connect (() => change.begin (key, check.active ? "true" : "false"));
        preferences.append (check);
    }

    private async void change (string key, string value) {
        if (busy) return;
        busy = true;
        preferences.sensitive = false;
        try {
            if (!sample) yield request ("SetSetting", new Variant ("(ss)", key, value), "()");
            values.insert (key, value);
            if (key == "Theme" || key == "Accent")
                Crimson.Theme.apply_mode (values.lookup ("Theme") == "Light" ? Crimson.Mode.LIGHT : Crimson.Mode.DARK,
                                          values.lookup ("Accent") ?? Crimson.Theme.DEFAULT_ACCENT);
            apply_accessibility ();
            status.label = key == "UiScale" ? "The new size takes effect the next time you sign in." : "";
            preferences.sensitive = true;
        } catch (Error e) {
            busy = false;
            yield refresh ();
            status.label = "Couldn’t save the change. Check the desktop connection and try again.";
            return;
        }
        busy = false;
    }

    private void show_pages () {
        clear_box (pages);
        string query = search.text.strip ().casefold ();
        preferences.visible = query == "" && preferences.sensitive;
        if (directory.length == 0) return;
        pages.append (Crimson.kicker ("Settings pages"));
        int matches = 0;
        foreach (string entry in directory) {
            if (!entry.casefold ().contains (query)) continue;
            string page = entry.split ("\t", 2)[0];
            var button = Crimson.nav (page);
            button.clicked.connect (() => open_page.begin (page));
            pages.append (button);
            matches++;
        }
        if (matches == 0) pages.append (Crimson.muted ("No settings pages match your search."));
    }

    private async void open_page (string page) {
        if (sample) return;
        try { yield request ("OpenSettingsPage", new Variant ("(s)", page), "()"); }
        catch (Error e) { status.label = "Couldn’t open %s. Check the desktop connection and try again.".printf (page); }
    }
}
}

int main (string[] args) {
    return Utility.run ("org.redstaros.Settings", args, (app, sample) => new Utility.SettingsWindow (app, sample));
}
