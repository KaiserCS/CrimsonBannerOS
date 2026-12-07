// SPDX-License-Identifier: GPL-3.0-or-later
// First native Settings slice. The shell remains the authority for persisted settings.
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.Settings", args,
        (app, sample) => new SettingsWindow (app, sample));
}

class SettingsWindow : Gtk.ApplicationWindow {
    private bool sample;
    private bool busy = false;
    private bool state_known = false;
    private string page = "Appearance";
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Box navigation = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    private Gtk.Label heading = new Gtk.Label ("");
    private string[] sections = {"Appearance", "Accessibility", "Sound"};
    private string[] keywords = {"theme dark light system color colour", "high contrast reduce motion animation scale size text", "system sounds audio"};
    private Gtk.Box controls = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private Gtk.Label status = new Gtk.Label ("");
    private HashTable<string, string> values = new HashTable<string, string> (str_hash, str_equal);

    public SettingsWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "System Settings");
        this.sample = sample;
        set_default_size (780, 560);
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        root.margin_start = root.margin_end = root.margin_top = root.margin_bottom = 24;
        var title = new Gtk.Label ("System Settings");
        title.xalign = 0;
        title.add_css_class ("display");
        root.append (title);
        var refresh = new Gtk.Button.with_label ("Refresh settings");
        refresh.halign = Gtk.Align.START;
        refresh.clicked.connect (() => reload.begin ());
        root.append (refresh);
        status.xalign = 0;
        status.wrap = true;
        root.append (status);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.vexpand = true;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = controls;
        var layout = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 18);
        var sidebar = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        sidebar.width_request = 180;
        search.placeholder_text = "Search settings";
        search.search_changed.connect (() => filter_navigation ());
        sidebar.append (search);
        sidebar.append (navigation);
        layout.append (sidebar);
        layout.append (new Gtk.Separator (Gtk.Orientation.VERTICAL));
        var detail = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        heading.xalign = 0;
        heading.add_css_class ("title");
        detail.append (heading);
        scroll.hexpand = true;
        detail.append (scroll);
        detail.hexpand = true;
        layout.append (detail);
        layout.vexpand = true;
        root.append (layout);
        filter_navigation ();
        child = root;
        if (sample) {
            values.insert ("Theme", "Dark");
            values.insert ("Accent", Crimson.Theme.DEFAULT_ACCENT);
            values.insert ("UiScale", "1");
            values.insert ("HighContrast", "false");
            values.insert ("ReduceMotion", "false");
            values.insert ("Sounds", "true");
            state_known = true;
            render ();
            status.label = "Preview — changes are not saved.";
        } else reload.begin ();
    }

    private void filter_navigation () {
        Gtk.Widget? old;
        while ((old = navigation.get_first_child ()) != null) navigation.remove (old);
        string query = search.text.strip ().casefold ();
        int matches = 0;
        for (int i = 0; i < sections.length; i++) {
            string section = sections[i];
            if (query != "" && !(section + " " + keywords[i]).casefold ().contains (query)) continue;
            var button = Crimson.nav (section);
            if (section == page) button.add_css_class ("on");
            button.clicked.connect (() => {
                page = section;
                filter_navigation ();
                render ();
            });
            navigation.append (button);
            matches++;
        }
        if (matches == 0) {
            var empty = new Gtk.Label ("No matching settings");
            empty.wrap = true;
            navigation.append (empty);
        }
    }

    private async void read_settings () throws Error {
        var bus = yield Bus.get (BusType.SESSION);
        var reply = yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell",
            "org.redstaros.Shell", "GetSettings", null, new VariantType ("(a{ss})"),
            DBusCallFlags.NO_AUTO_START, 3000);
        var next = new HashTable<string, string> (str_hash, str_equal);
        var iter = reply.get_child_value (0).iterator ();
        string key, value;
        while (iter.next ("{ss}", out key, out value)) next.insert (key, value);
        values = next;
    }

    private async void reload () {
        if (busy || sample) return;
        busy = true;
        state_known = false;
        controls.sensitive = false;
        try {
            yield read_settings ();
            state_known = true;
            render ();
            status.label = "";
            controls.sensitive = true;
        } catch (Error e) {
            status.label = "Could not read settings. Refresh to try again.";
        }
        busy = false;
    }

    private async void change (string key, string value) {
        if (busy || !state_known) return;
        if (sample) {
            values.insert (key, value);
            if (key == "Theme" || key == "Accent") Crimson.Theme.apply_mode (values.lookup ("Theme") == "Light" ? Crimson.Mode.LIGHT : Crimson.Mode.DARK, values.lookup ("Accent") ?? Crimson.Theme.DEFAULT_ACCENT);
            render ();
            return;
        }
        busy = true;
        controls.sensitive = false;
        status.label = "Applying change…";
        bool verified = false;
        try {
            var bus = yield Bus.get (BusType.SESSION);
            yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell",
                "org.redstaros.Shell", "SetSetting", new Variant ("(ss)", key, value),
                null, DBusCallFlags.NO_AUTO_START, 3000);
            yield read_settings ();
            verified = true;
            if (key == "Theme" || key == "Accent") {
                Crimson.Theme.apply_mode (values.lookup ("Theme") == "Light" ? Crimson.Mode.LIGHT : Crimson.Mode.DARK,
                    values.lookup ("Accent") ?? Crimson.Theme.DEFAULT_ACCENT);
            }
            status.label = values.lookup (key) == value ? "Change confirmed by the shell." :
                "The shell did not accept the requested value.";
        } catch (Error e) {
            status.label = "Could not confirm the change. Refresh before trying again.";
        }
        state_known = verified;
        render ();
        controls.sensitive = verified;
        busy = false;
    }

    private void render () {
        Gtk.Widget? child;
        while ((child = controls.get_first_child ()) != null) controls.remove (child);
        heading.label = page;
        controls.sensitive = state_known && !busy;
        if (page == "Appearance") {
        var theme = values.lookup ("Theme");
        if (theme != null) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            row.add_css_class ("panel");
            var label = new Gtk.Label ("Theme");
            label.xalign = 0; label.hexpand = true;
            row.append (label);
            var choices = new Gtk.DropDown.from_strings ({"Dark", "Light", "System"});
            choices.selected = theme == "Dark" ? 0 : theme == "Light" ? 1 : theme == "System" ? 2 : Gtk.INVALID_LIST_POSITION;
            choices.update_property (Gtk.AccessibleProperty.LABEL, "Theme", -1);
            choices.notify["selected"].connect (() => {
                if (choices.selected < 3) {
                    string[] names = {"Dark", "Light", "System"};
                    change.begin ("Theme", names[choices.selected]);
                }
            });
            row.append (choices);
            controls.append (row);
        }
            add_choice ("Accent colour", "Accent", {"Crimson", "Blue", "Green", "Orange", "Purple", "Teal", "Gray"},
                {"#C8102E", "#0078D4", "#107C10", "#D83B01", "#744DA9", "#00828A", "#5D5A58"});
        } else if (page == "Accessibility") {
            add_choice ("Interface scale", "UiScale", {"100%", "125%", "150%", "175%", "200%"}, {"1", "1.25", "1.5", "1.75", "2"});
            add_toggle ("High contrast", "HighContrast");
            add_toggle ("Reduce motion", "ReduceMotion");
        } else if (page == "Sound") {
            add_toggle ("System sounds", "Sounds");
        }
        if (controls.get_first_child () == null) {
            var unavailable = new Gtk.Label ("No settings available for this section. Refresh to try again.");
            unavailable.wrap = true;
            unavailable.xalign = 0;
            controls.append (unavailable);
        }
    }

    private void add_choice (string name, string key, string[] labels, string[] options) {
        var current = values.lookup (key);
        if (current == null) return;
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        row.add_css_class ("panel");
        var label = new Gtk.Label (name);
        label.xalign = 0; label.hexpand = true; label.wrap = true;
        row.append (label);
        var choice = new Gtk.DropDown.from_strings (labels);
        choice.selected = Gtk.INVALID_LIST_POSITION;
        for (int i = 0; i < options.length; i++) {
            if (options[i] == current) choice.selected = i;
        }
        choice.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        choice.notify["selected"].connect (() => {
            if (choice.selected < options.length) change.begin (key, options[choice.selected]);
        });
        row.append (choice);
        controls.append (row);
    }

    private void add_toggle (string name, string key) {
        var value = values.lookup (key);
        if (value != "true" && value != "false") return;
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        row.add_css_class ("panel");
        var label = new Gtk.Label (name);
        label.xalign = 0; label.hexpand = true; label.wrap = true;
        row.append (label);
        var toggle = new Gtk.Switch ();
        toggle.valign = Gtk.Align.CENTER;
        toggle.active = value == "true";
        toggle.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        toggle.notify["active"].connect (() => change.begin (key, toggle.active ? "true" : "false"));
        row.append (toggle);
        controls.append (row);
    }
}
