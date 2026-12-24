// SPDX-License-Identifier: GPL-3.0-or-later
// The Account page: who signs in, with the tile they'll have on the login screen filling in as they type.
namespace Installer {

public class AccountPage : Gtk.Box {
    private Plan plan;
    private bool laptop;
    private Gtk.Label dome;
    private Gtk.Label tile_name;
    private Gtk.Label tile_where;
    private Gtk.Entry name_entry;
    private Gtk.Entry user_entry;
    private Gtk.PasswordEntry password_entry;
    private Gtk.PasswordEntry again_entry;
    private Gtk.Entry host_entry;
    private Gtk.LevelBar strength;
    private Gtk.Label note;
    private Gtk.CheckButton autologin;
    private Gtk.CheckButton separate;
    private Gtk.PasswordEntry root_password;
    private Gtk.PasswordEntry root_again;
    private bool user_typed = false;
    private bool host_typed = false;
    private bool filling = false;
    private bool touched = false;

    public signal void changed ();

    public AccountPage (Plan plan, bool laptop) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        this.plan = plan;
        this.laptop = laptop;
        var p = Parts.page ();
        p.append (Parts.heading ("Your account", "You'll sign in with it, install updates and change system settings."));

        var tile = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
        tile.add_css_class ("panel");
        tile.add_css_class ("tile");
        dome = new Gtk.Label ("");
        dome.add_css_class ("deck-dome");
        dome.add_css_class ("person");
        dome.accessible_role = Gtk.AccessibleRole.PRESENTATION;
        dome.valign = Gtk.Align.CENTER;
        tile.append (dome);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.valign = Gtk.Align.CENTER;
        var where = Crimson.kicker ("On the login screen");
        where.wrap = false;
        words.append (where);
        tile_name = Parts.text ("", "h2");
        tile_name.wrap = false;
        tile_name.ellipsize = Pango.EllipsizeMode.END;
        words.append (tile_name);
        tile_where = Parts.text ("", "note");
        tile_where.wrap = false;
        tile_where.ellipsize = Pango.EllipsizeMode.END;
        words.append (tile_where);
        tile.append (words);
        p.append (tile);

        var g = Parts.two_columns ();
        name_entry = Parts.entry ();
        user_entry = Parts.entry ();
        password_entry = Parts.password ();
        again_entry = Parts.password ();
        host_entry = Parts.entry ();
        user_entry.tooltip_text = "Lower case, for signing in and your home folder";
        host_entry.tooltip_text = "How it shows on your network and in Messenger";
        g.attach (Parts.labelled ("Your name", name_entry), 0, 0);
        g.attach (Parts.labelled ("User name, in lower case", user_entry), 1, 0);
        g.attach (Parts.labelled ("Password", password_entry), 0, 1);
        g.attach (Parts.labelled ("Password again", again_entry), 1, 1);

        var meter = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        strength = new Gtk.LevelBar.for_interval (0, 4);
        strength.mode = Gtk.LevelBarMode.CONTINUOUS;
        strength.add_css_class ("strength");
        strength.width_request = 120;
        strength.valign = Gtk.Align.CENTER;
        strength.remove_offset_value (Gtk.LEVEL_BAR_OFFSET_LOW);
        strength.remove_offset_value (Gtk.LEVEL_BAR_OFFSET_HIGH);
        strength.remove_offset_value (Gtk.LEVEL_BAR_OFFSET_FULL);
        strength.update_property (Gtk.AccessibleProperty.LABEL, "Password strength", -1);
        meter.append (strength);
        note = Parts.text ("", "note", 90);
        note.valign = Gtk.Align.CENTER;
        meter.append (note);
        g.attach (meter, 0, 2, 2, 1);

        g.attach (Parts.labelled ("This computer's name", host_entry), 0, 3);
        var ticks = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        ticks.valign = Gtk.Align.END;
        autologin = new Gtk.CheckButton.with_label ("Sign in by itself when it starts");
        autologin.add_css_class ("tick");
        autologin.toggled.connect (() => plan.autologin = autologin.active);
        ticks.append (autologin);
        separate = new Gtk.CheckButton.with_label ("Use a separate password for root");
        separate.add_css_class ("tick");
        ticks.append (separate);
        g.attach (ticks, 1, 3);

        root_password = Parts.password ();
        root_again = Parts.password ();
        var one = Parts.labelled ("Root password", root_password), two = Parts.labelled ("Root password again", root_again);
        one.visible = two.visible = false;
        g.attach (one, 0, 4);
        g.attach (two, 1, 4);
        p.append (g);
        append (Parts.scrolled (p));
        get_first_child ().vexpand = true;

        separate.toggled.connect (() => {
            one.visible = two.visible = plan.separate_root = separate.active;
            if (!separate.active) { root_password.text = ""; root_again.text = ""; }
            check ();
        });
        root_password.changed.connect (() => { plan.root_password = root_password.text; check (); });
        root_again.changed.connect (() => { plan.root_again = root_again.text; check (); });
        name_entry.changed.connect (() => {
            plan.full_name = name_entry.text.replace ("\n", " ");
            if (!user_typed) set_quietly (user_entry, Plan.suggest_user (plan.full_name));
            check ();
        });
        user_entry.changed.connect (() => {
            if (!filling) user_typed = user_entry.text != "";
            plan.user = user_entry.text;
            if (!host_typed) set_quietly (host_entry, Plan.suggest_hostname (plan.user, laptop));
            check ();
        });
        password_entry.changed.connect (() => { plan.password = password_entry.text; check (); });
        again_entry.changed.connect (() => { plan.password_again = again_entry.text; check (); });
        host_entry.changed.connect (() => {
            if (!filling) host_typed = host_entry.text != "";
            plan.hostname = host_entry.text;
            check ();
        });
        foreach (var e in new Gtk.Entry[] { name_entry, user_entry, host_entry }) e.activates_default = true;
        foreach (var e in new Gtk.PasswordEntry[] { password_entry, again_entry, root_password, root_again }) e.activates_default = true;
        check ();
        touched = false;
        check_words ();
    }

    private void set_quietly (Gtk.Editable e, string value) {
        bool before = filling;
        filling = true;
        e.text = value;
        filling = before;
    }

    private void check () {
        if (!filling) touched = true;
        check_words ();
        changed ();
    }

    /// Next was pressed with something missing: say what.
    public void insist () { touched = true; check_words (); }

    private void check_words () {
        var name = plan.full_name.strip ();
        dome.label = name == "" ? "" : name.get_char (0).toupper ().to_string ();
        tile_name.label = name == "" ? "Your name" : name;
        if (plan.user == "") tile_where.label = "Fills in as you type";
        else tile_where.label = plan.hostname == "" ? plan.user : plan.user + " on " + plan.hostname;

        var s = Plan.strength (plan.password);
        strength.value = s;
        strength.remove_css_class ("weak");
        if (s <= 1) strength.add_css_class ("weak");
        string? problem = name == "" ? "Type your name." : null;
        problem = problem ?? plan.user_problem () ?? plan.password_problem () ?? plan.hostname_problem ();
        bool both = plan.password != "" && plan.password_again != "" && plan.password != plan.password_again;
        if (problem != null && both) problem = "The two passwords don't match.";
        note.remove_css_class ("bad");
        note.remove_css_class ("good");
        if (problem == null) {
            note.label = Plan.strength_text (s) + " The two match.";
            note.add_css_class ("good");
            return;
        }
        bool started = plan.password != "" && plan.password_problem () == null;
        if (started) note.label = Plan.strength_text (s) + " " + problem;
        else note.label = touched ? problem : "Longer is stronger.";
        if (touched) note.add_css_class ("bad");
    }

    /// Fills the fields as a person would, for a test plan and the samples.
    public void fill (string full_name, string? user, string password, string? host, bool signs_in, string? root) {
        name_entry.text = full_name;
        if (user != null) user_entry.text = user;
        password_entry.text = password;
        again_entry.text = password;
        if (root != null) {
            separate.active = true;
            root_password.text = root;
            root_again.text = root;
        }
        if (host != null) host_entry.text = host;
        autologin.active = signs_in;
    }
}

}
