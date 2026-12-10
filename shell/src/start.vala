// SPDX-License-Identifier: GPL-3.0-or-later
// Start (DESKTOP-PLAN.md, D2): search first. Typing finds programs, sums and files at once (session/search.vala);
// before anything is typed it shows the pinned apps and one list of every program, under the job it does (Office,
// Media, Internet, Games, Utilities, System), ours among them, known by their icons.
namespace Shell {

public class StartMenu : Gtk.Box {
    private unowned Desk desk;
    private Desktop.Callback close;
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Stack pages = new Gtk.Stack ();
    private Gtk.FlowBox pinned = new Gtk.FlowBox ();
    private Gtk.ListBox every = new Gtk.ListBox ();
    private Gtk.ListBox results = new Gtk.ListBox ();
    private Session.Hit[] hits = {};

    public const string[] GROUPS = { "Office", "Media", "Internet", "Games", "Utilities", "System" };

    public StartMenu (Desk desk, owned Desktop.Callback close) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 10);
        this.desk = desk;
        this.close = (owned) close;
        add_css_class ("start-body");
        set_size_request (560, 600);

        search.placeholder_text = "Search programs, files and sums";
        search.search_changed.connect (find);
        search.activate.connect (() => { if (hits.length > 0) open_hit (hits[0]); });
        search.stop_search.connect (() => this.close ());
        append (search);

        // before typing: the pins, then every program by what it's for
        var home = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        home.append (Crimson.kicker ("Pinned"));
        pinned.max_children_per_line = 6;
        pinned.min_children_per_line = 6;
        pinned.selection_mode = Gtk.SelectionMode.NONE;
        pinned.homogeneous = true;
        pinned.row_spacing = 4;
        pinned.column_spacing = 4;
        home.append (pinned);
        home.append (Crimson.kicker ("All programs"));
        every.selection_mode = Gtk.SelectionMode.NONE;
        every.add_css_class ("start-list");
        every.set_header_func ((row, before) => {
            var g = row.get_data<string> ("group");
            var b = before != null ? before.get_data<string> ("group") : null;
            if (g != b) {
                var h = new Gtk.Label (g);
                h.xalign = 0;
                h.add_css_class ("group-head");
                row.set_header (h);
            } else row.set_header (null);
        });
        every.row_activated.connect ((row) => { open_app (row.get_data<string> ("id")); });
        var scroll = new Gtk.ScrolledWindow ();
        scroll.vexpand = true;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = every;
        home.append (scroll);
        home.vexpand = true;
        pages.add_named (home, "home");

        results.selection_mode = Gtk.SelectionMode.BROWSE;
        results.add_css_class ("start-list");
        results.row_activated.connect ((row) => {
            int i = row.get_index ();
            if (i >= 0 && i < hits.length) open_hit (hits[i]);
        });
        var rscroll = new Gtk.ScrolledWindow ();
        rscroll.vexpand = true;
        rscroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        rscroll.child = results;
        pages.add_named (rscroll, "results");
        pages.vexpand = true;
        append (pages);

        // the foot: who's signed in, and the power menu
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        foot.add_css_class ("start-foot");
        var who = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        who.append (new Gtk.Image.from_icon_name ("avatar-default-symbolic"));
        var name = Environment.get_real_name ();
        who.append (new Gtk.Label (name != null && name != "" && name != "Unknown" ? name : Environment.get_user_name ()));
        who.hexpand = true;
        foot.append (who);
        var settings = new Gtk.Button.from_icon_name ("emblem-system-symbolic");
        settings.tooltip_text = "Settings";
        settings.add_css_class ("flat");
        settings.clicked.connect (() => { this.close (); desk.open_app ("settings"); });
        foot.append (settings);
        var power = new Gtk.Button.from_icon_name ("system-shutdown-symbolic");
        power.tooltip_text = "Power";
        power.add_css_class ("flat");
        power.clicked.connect (() => { this.close (); desk.panel ("power"); });
        foot.append (power);
        append (foot);

        fill ();
        desk.apps.changed.connect (fill);
    }

    /// Start was opened: a clean search, the keyboard in it.
    public void opened () {
        fill ();
        search.text = "";
        pages.visible_child_name = "home";
        search.grab_focus ();
    }

    private void fill () {
        Gtk.Widget? c;
        while ((c = pinned.get_first_child ()) != null) pinned.remove (c);
        foreach (var id in desk.settings.start_pins) {
            var app = desk.apps.find (id);
            if (app == null) continue;
            var b = new Gtk.Button ();
            b.add_css_class ("flat");
            b.add_css_class ("pin");
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            box.append (Icons.image (app.icon, 32));
            var l = new Gtk.Label (app.name);
            l.ellipsize = Pango.EllipsizeMode.END;
            l.max_width_chars = 9;
            l.add_css_class ("small");
            box.append (l);
            b.child = box;
            b.tooltip_text = app.name;
            var a = app;
            b.clicked.connect (() => { close (); Session.Apps.launch (a); });
            pinned.append (b);
        }

        while ((c = every.get_first_child ()) != null) every.remove (c);
        var apps = desk.apps.all ();
        foreach (var g in GROUPS)
            foreach (var app in apps) {
                if (Session.Apps.group_of (app.categories) != g) continue;
                var row = new Gtk.ListBoxRow ();
                var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
                box.append (Icons.image (app.icon, 24));
                var l = new Gtk.Label (app.name);
                l.xalign = 0;
                l.ellipsize = Pango.EllipsizeMode.END;
                box.append (l);
                row.child = box;
                row.set_data<string> ("id", app.id);
                row.set_data<string> ("group", g);
                every.append (row);
            }
    }

    private void find () {
        var q = search.text.strip ();
        Gtk.Widget? c;
        while ((c = results.get_first_child ()) != null) results.remove (c);
        if (q == "") { hits = {}; pages.visible_child_name = "home"; return; }
        Session.Hit[] found = {};
        string answer;
        if (Session.Search.calculate (q, out answer)) found += new Session.Hit ("calc", "= " + answer, "Sum · press Enter to copy the answer", answer);
        foreach (var h in Session.Search.apps (desk.apps.all (), q)) found += h;
        foreach (var h in desk.files.find (q)) found += h;
        hits = found;
        foreach (var h in hits) {
            var row = new Gtk.ListBoxRow ();
            var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            Gtk.Image icon;
            if (h.kind == "app") { var app = desk.apps.find (h.target); icon = Icons.image (app != null ? app.icon : null, 24); }
            else if (h.kind == "calc") { icon = new Gtk.Image.from_icon_name ("accessories-calculator-symbolic"); icon.pixel_size = 24; }
            else if (h.kind == "folder") { icon = new Gtk.Image.from_icon_name ("folder"); icon.pixel_size = 24; }
            else {
                bool uncertain;
                var type = ContentType.guess (h.target, null, out uncertain);
                icon = new Gtk.Image.from_gicon (ContentType.get_icon (type));
                icon.pixel_size = 24;
            }
            box.append (icon);
            var text = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            var t = new Gtk.Label (h.title);
            t.xalign = 0;
            t.ellipsize = Pango.EllipsizeMode.END;
            text.append (t);
            var s = new Gtk.Label (h.subtitle);
            s.xalign = 0;
            s.ellipsize = Pango.EllipsizeMode.MIDDLE;
            s.add_css_class ("dim");
            s.add_css_class ("small");
            text.append (s);
            box.append (text);
            row.child = box;
            results.append (row);
        }
        if (hits.length == 0) {
            var none = new Gtk.Label ("Nothing found for “%s”".printf (q));
            none.add_css_class ("dim");
            none.margin_top = 24;
            results.append (none);
        } else results.select_row (results.get_row_at_index (0));
        pages.visible_child_name = "results";
    }

    private void open_app (string id) {
        close ();
        desk.open_app (id);
    }

    private void open_hit (Session.Hit h) {
        close ();
        switch (h.kind) {
            case "app": desk.open_app (h.target); break;
            case "calc": get_clipboard ().set_text (h.target); break;
            default: desk.open_path (h.target); break;
        }
    }
}

}
