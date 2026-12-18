// SPDX-License-Identifier: GPL-3.0-or-later
// Studio: the office suite's front door. Start a new document, spreadsheet or presentation, open a file, or carry on
// with a recent one. Writer, Sheets and Slides are native programs. Studio asks the
// shell to launch them and for recent documents; without the shell it reads that list from its settings.
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.Studio", args, (app, sample) => new StudioWindow (app, sample));
}

class StudioWindow : Gtk.ApplicationWindow {
    private bool sample;
    private Gtk.ListBox recent = new Gtk.ListBox ();
    private Gtk.Stack recent_stack = new Gtk.Stack ();
    private Gtk.Button clear;
    private Gtk.Label status = status_line ();
    private string[] shown = {};

    public StudioWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Studio");
        this.sample = sample;
        set_default_size (860, 600);
        add_css_class ("deck-look");
        studio_css ();
        var b = body ();
        Gtk.Box actions;
        b.append (header ("studio", "Studio", out actions));
        var intro = Crimson.muted ("Writer, Sheets and Slides: documents, spreadsheets and presentations.");
        intro.xalign = 0;
        intro.margin_top = -8;
        intro.margin_bottom = 16;
        b.append (intro);

        var cards = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        cards.homogeneous = true;
        cards.append (card ("writer", "New document", "Writer"));
        cards.append (card ("sheets", "New spreadsheet", "Sheets"));
        cards.append (card ("slides", "New presentation", "Slides"));
        b.append (cards);

        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        row.margin_top = 22;
        row.margin_bottom = 8;
        var k = Crimson.kicker ("Recent");
        k.hexpand = true;
        k.valign = Gtk.Align.CENTER;
        row.append (k);
        clear = Crimson.pill ("Clear the list");
        clear.add_css_class ("flat");
        clear.clicked.connect (() => clear_recent.begin ());
        row.append (clear);
        var open = Crimson.pill ("Open a file…", true);
        open.clicked.connect (() => open_file_dialog.begin ());
        row.append (open);
        b.append (row);

        recent.selection_mode = Gtk.SelectionMode.SINGLE;
        recent.add_css_class ("studio-recent");
        recent.row_activated.connect ((r) => open_recent (shown[r.get_index ()]));
        var scroll = new Gtk.ScrolledWindow ();
        scroll.child = recent;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        var frame = Crimson.panel ();
        frame.add_css_class ("studio-well");
        frame.append (scroll);
        scroll.vexpand = true;
        var empty = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        empty.valign = Gtk.Align.CENTER;
        empty.halign = Gtk.Align.CENTER;
        var et = new Gtk.Label ("Nothing yet");
        et.add_css_class ("heading");
        empty.append (et);
        var eb = Crimson.muted ("Documents, spreadsheets and presentations you open show here.");
        empty.append (eb);
        recent_stack.add_named (frame, "list");
        recent_stack.add_named (empty, "empty");
        recent_stack.vexpand = true;
        b.append (recent_stack);
        b.append (status);
        child = b;
        notify["is-active"].connect (() => { if (is_active) refresh (); });
        refresh ();
    }

    private static bool css_added;

    private static void studio_css () {
        if (css_added) return;
        css_added = true;
        var css = new Gtk.CssProvider ();
        css.load_from_string ("""
            /* Studio on the deck (DESIGN.md, "Deck keys"): the three new-file cards as large raised keys that press in, the
               recent files in a sunk well with the chosen one pressed in with an accent edge */
            button.launchcard { border: none; border-radius: 14px; padding: 14px 16px; background-color: mix(@backdrop_top, @fg, 0.04);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.03) 55%, rgba(0, 0, 0, 0.10));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 3px rgba(0, 0, 0, 0.32), 0 5px 10px rgba(0, 0, 0, 0.25); }
            button.launchcard:hover { background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.22), rgba(255, 255, 255, 0.07) 55%, rgba(0, 0, 0, 0.06));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px alpha(@accent, 0.70), 0 3px rgba(0, 0, 0, 0.32), 0 5px 10px rgba(0, 0, 0, 0.25); }
            button.launchcard:active { background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.14), rgba(0, 0, 0, 0.04));
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.40), 0 0 0 1px rgba(0, 0, 0, 0.38); transform: translateY(2px); }
            .studio-well { border: none; border-radius: 14px; background-color: alpha(@fg, 0.035);
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.07); }
            .studio-recent { background-color: transparent; }
            .studio-recent row { border-radius: 10px; padding: 6px 8px; margin: 2px 4px; }
            .studio-recent row:selected { color: @fg; background-color: mix(@backdrop_top, @fg, 0.04);
                background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.18), rgba(0, 0, 0, 0.05));
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), inset 0 0 0 1px alpha(@accent, 0.70); }
            .k-writer { color: #4F86E8; } .k-sheets { color: #2FA56A; } .k-slides { color: #D9613A; }
            .high-contrast button.launchcard, .high-contrast .studio-well, .high-contrast .studio-recent row:selected {
                background-image: none; box-shadow: none; border: 1px solid white; transform: none; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
    }

    private Gtk.Button card (string app, string title, string name) {
        var b = new Gtk.Button ();
        b.add_css_class ("launchcard");
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        var pic = new Gtk.Picture.for_paintable (picture (app));
        pic.set_size_request (44, 44);
        pic.can_shrink = true;
        pic.content_fit = Gtk.ContentFit.CONTAIN;
        row.append (pic);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.valign = Gtk.Align.CENTER;
        var t = new Gtk.Label (title);
        t.add_css_class ("heading");
        t.xalign = 0;
        words.append (t);
        var n = Crimson.muted (name);
        n.add_css_class ("caption");
        n.xalign = 0;
        words.append (n);
        row.append (words);
        b.child = row;
        b.tooltip_text = "%s in %s".printf (title, name);
        b.clicked.connect (() => {
            if (sample) return;
            if (shell_open_app (app)) return;
            if (app == "slides" || app == "sheets") {
                var program = Environment.find_program_in_path ("crimson-" + app);
                if (program != null) {
                    try { new Subprocess.newv ({program}, SubprocessFlags.NONE); return; }
                    catch (Error e) { status.label = e.message; return; }
                }
            }
            status.label = "%s is unavailable.".printf (name);
        });
        return b;
    }

    // ── the recent documents ──

    private string[] recent_documents () {
        if (sample) return {
            "/home/ana/Documents/Committee/Minutes 26 November.docx", "/home/ana/Documents/Committee/Budget 2027.xlsx",
            "/home/ana/Documents/Talks/The housing campaign.rsslides", "/home/ana/Documents/Letters/To the council.docx",
            "/home/ana/Documents/Committee/Members.csv", "/home/ana/Notes/Reading list.md"
        };
        try {
            var bus = Bus.get_sync (BusType.SESSION);
            var r = bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "RecentDocuments",
                                   null, new VariantType ("(as)"), DBusCallFlags.NO_AUTO_START, 3000);
            return r.get_child_value (0).dup_strv ();
        } catch (Error e) {
            var cfg = Environment.get_user_config_dir ();
            return recent_from_settings (Path.build_filename (cfg, "redstaros", "settings.json"),
                                         Path.build_filename (cfg, "redstar-writer", "recent.json"), 40);
        }
    }

    private void refresh () {
        shown = recent_documents ();
        var c = recent.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); recent.remove (c); c = n; }
        int i = 0;
        foreach (var path in shown) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            var app = office_app (path);
            var icon = new Gtk.Image.from_icon_name (app == "sheets" ? "x-office-spreadsheet-symbolic"
                                                     : app == "slides" ? "x-office-presentation-symbolic" : "x-office-document-symbolic");
            icon.pixel_size = 20;
            icon.add_css_class ("k-" + app);
            row.append (icon);
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            words.hexpand = true;
            var name = new Gtk.Label (Path.get_basename (path));
            name.xalign = 0;
            name.ellipsize = Pango.EllipsizeMode.MIDDLE;
            words.append (name);
            var folder = Crimson.muted (Path.get_dirname (path).replace (Environment.get_home_dir (), "~"));
            folder.add_css_class ("caption");
            folder.xalign = 0;
            folder.ellipsize = Pango.EllipsizeMode.START;
            words.append (folder);
            row.append (words);
            var when = Crimson.muted (describe (path, i));
            when.valign = Gtk.Align.CENTER;
            row.append (when);
            recent.append (row);
            i++;
        }
        recent_stack.visible_child_name = shown.length > 0 ? "list" : "empty";
        clear.visible = shown.length > 0;
    }

    private string describe (string path, int i) {
        string date;
        if (sample) {
            string[] fake = { "Today", "Yesterday", "Thu 26 Nov", "24 Nov", "19 Nov", "2 Nov" };
            date = fake[i % fake.length];
        } else {
            try {
                var info = File.new_for_path (path).query_info ("time::modified", FileQueryInfoFlags.NONE);
                var t = info.get_modification_date_time ();
                date = t != null ? t.to_local ().format ("%-d %b %Y") : "";
            } catch (Error e) { date = ""; }
        }
        return date == "" ? office_kind (path) : "%s, %s".printf (office_kind (path), date);
    }

    private void open_recent (string path) {
        if (sample) return;
        if (!FileUtils.test (path, FileTest.EXISTS)) { status.label = "“%s” isn't there any more.".printf (Path.get_basename (path)); refresh (); return; }
        open_file (this, path);
        shell_call ("AddRecentDocument", new Variant ("(s)", path));
    }

    private async void clear_recent () {
        int a = yield Crimson.ask (this, "Clear the list of recent documents?", "The documents themselves stay where they are.",
                                   { "Cancel", "Clear the list" });
        if (a != 1 || sample) return;
        if (!shell_call ("ClearRecentDocuments", new Variant ("()"))) {
            status.label = "The list is kept by the desktop, which isn't running.";
            return;
        }
        Timeout.add (300, () => { refresh (); return GLib.Source.REMOVE; });
    }

    private async void open_file_dialog () {
        var d = new Gtk.FileDialog ();
        d.title = "Open a document, spreadsheet or presentation";
        var f = new Gtk.FileFilter ();
        f.name = "Documents, spreadsheets and presentations";
        foreach (var e in OFFICE_EXTENSIONS) f.add_suffix (e.substring (1));
        var all = new Gtk.FileFilter ();
        all.name = "All files";
        all.add_pattern ("*");
        var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
        filters.append (f);
        filters.append (all);
        d.filters = filters;
        d.default_filter = f;
        try {
            var file = yield d.open (this, null);
            if (file == null || file.get_path () == null) return;
            open_file (this, file.get_path ());
            shell_call ("AddRecentDocument", new Variant ("(s)", file.get_path ()));
            Timeout.add (300, () => { refresh (); return GLib.Source.REMOVE; });
        } catch (Error e) { }
    }
}
