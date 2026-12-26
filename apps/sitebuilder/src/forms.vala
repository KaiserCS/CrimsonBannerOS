// SPDX-License-Identifier: GPL-3.0-or-later
// The forms beside the page: one for a part, made from what its kind asks for, one for the page and one for the whole site. Everything
// that can be done by pressing the page can be done here from the keyboard, and with a screen reader.
namespace SiteBuilder {

public class Form : Gtk.Box {
    private unowned Desk desk;
    /// How each field is given other words than were typed in it, by "entry/key".
    private HashTable<string, Put> puts = new HashTable<string, Put> (str_hash, str_equal);
    private HashTable<string, Gtk.Widget> boxes = new HashTable<string, Gtk.Widget> (str_hash, str_equal);
    private bool filling = false;
    private delegate void Say (string s);
    private class Put : Object { public Say say; public Put (owned Say say) { this.say = (owned) say; } }
    public delegate void Act ();

    public signal void move_part (int by);
    public signal void remove_part ();
    public signal void remove_page ();

    public Form (Desk desk) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.desk = desk;
        margin_start = margin_end = 16;
        margin_top = margin_bottom = 16;
    }

    private void clear () {
        puts.remove_all ();
        boxes.remove_all ();
        Gtk.Widget? c;
        while ((c = get_first_child ()) != null) remove (c);
    }

    /// Words typed on the page, put in the form too.
    public void typed (int entry, string key, string text) {
        var p = puts["%d/%s".printf (entry, key)];
        if (p == null) return;
        filling = true;
        p.say (text);
        filling = false;
    }
    /// Goes to a field: "" is the first one of the entry.
    public void go (int entry, string key, bool focus) {
        var w = boxes["%d/%s".printf (entry, key)];
        if (w == null) return;
        // (it has no place yet while the form is being made)
        Idle.add (() => {
            if (w.get_root () == null) return Source.REMOVE;
            if (focus) w.child_focus (Gtk.DirectionType.TAB_FORWARD);
            else {
                var port = get_ancestor (typeof (Gtk.Viewport)) as Gtk.Viewport;
                if (port != null) port.scroll_to (w, null);
            }
            return Source.REMOVE;
        });
    }

    // ── the pieces ──

    public static Gtk.Button small (string icon, string tip, owned Act act) {
        var b = new Gtk.Button.from_icon_name (icon);
        b.add_css_class ("flat");
        b.valign = Gtk.Align.CENTER;
        b.tooltip_text = tip;
        b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
        b.clicked.connect (() => act ());
        return b;
    }

    private Gtk.Widget keep (string where, Gtk.Widget w) { boxes[where] = w; return w; }
    private static Gtk.Box named (string name, Gtk.Widget w, Gtk.Widget? target = null) {
        var l = new Gtk.Label (name);
        l.xalign = 0;
        l.wrap = true;
        l.mnemonic_widget = target ?? w;
        (target ?? w).update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        b.append (l);
        b.append (w);
        return b;
    }

    private Gtk.Widget line (string name, string text, string where, owned Say say) {
        var e = new Gtk.Entry ();
        e.text = text;
        e.changed.connect (() => { if (!filling) { desk.before (where); say (e.text); desk.changed (); } });
        puts[where] = new Put ((s) => { if (e.text != s) e.text = s; });
        return keep (where, named (name, e));
    }

    /// Several lines, with keys for bold, a list and a link.
    private Gtk.Widget words (Field f, Values v, string where) {
        var t = new Gtk.TextView ();
        t.buffer.text = v[f.key];
        t.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        t.accepts_tab = false;
        t.left_margin = t.right_margin = t.top_margin = t.bottom_margin = 8;
        t.buffer.enable_undo = false;           // (one undo, the window's)
        t.buffer.changed.connect (() => { if (!filling) { desk.before (where); v[f.key] = t.buffer.text; desk.changed (); } });
        puts[where] = new Put ((s) => { if (t.buffer.text != s) t.buffer.text = s; });
        var s = new Gtk.ScrolledWindow ();
        s.hscrollbar_policy = Gtk.PolicyType.NEVER;
        s.min_content_height = 96;
        s.max_content_height = 260;
        s.propagate_natural_height = true;
        s.add_css_class ("words-field");
        s.child = t;
        var keys = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        keys.append (small ("format-text-bold-symbolic", "Bold", () => {
            Gtk.TextIter a, b;
            bool some = t.buffer.get_selection_bounds (out a, out b);
            var inside = some ? t.buffer.get_text (a, b, false).strip () : "";
            put_in (t, "**" + (inside != "" ? inside : "bold") + "**");
        }));
        keys.append (small ("view-list-symbolic", "List", () => {
            // each chosen line becomes a line of a list
            Gtk.TextIter a, b;
            t.buffer.get_selection_bounds (out a, out b);
            var from = a.get_line ();
            var to = b.get_line ();
            t.buffer.begin_user_action ();
            for (int n = to; n >= from; n--) { t.buffer.get_iter_at_line (out a, n); t.buffer.insert (ref a, "- ", -1); }
            t.buffer.end_user_action ();
            t.grab_focus ();
        }));
        var link = new Gtk.MenuButton ();
        link.icon_name = "insert-link-symbolic";
        link.tooltip_text = "Link";
        link.has_frame = false;
        link.update_property (Gtk.AccessibleProperty.LABEL, "Link", -1);
        var chooser = new LinkChooser (desk);
        chooser.chosen.connect ((to) => {
            Gtk.TextIter a, b;
            var inside = t.buffer.get_selection_bounds (out a, out b) ? t.buffer.get_text (a, b, false).strip () : "";
            var p = desk.site.page (to);
            if (inside == "") inside = p != null ? (p.front ? "Homepage" : p.title) : to.has_prefix ("files/") ? to.substring (6) : to;
            put_in (t, "[%s](%s)".printf (inside.replace ("[", "").replace ("]", "").replace ("\n", " "), to));
        });
        link.popover = chooser;
        keys.append (link);
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        b.append (s);
        b.append (keys);
        return keep (where, named (f.label, b, t));
    }
    private static void put_in (Gtk.TextView t, string text) {
        t.buffer.begin_user_action ();
        t.buffer.delete_selection (false, true);
        t.buffer.insert_at_cursor (text, -1);
        t.buffer.end_user_action ();
        t.grab_focus ();
    }

    /// What somebody may write for a day: 14 January 2027, 14/1/2027 as this computer has it, or 2027-01-14. "" when it isn't one.
    public static string a_day (string text) {
        Date d;
        if (Writer.day (text.strip (), out d)) return text.strip ();
        // as it's shown here, whatever language the computer speaks
        MatchInfo m;
        try {
            if (new Regex ("^(\\d{1,2})\\.? ([a-z]{3,9})\\.?,? (\\d{4})$", RegexCompileFlags.CASELESS).match (text.strip (), 0, out m))
                for (int i = 1; i <= 12; i++) {
                    var iso = "%s-%02d-%02d".printf (m.fetch (3), i, int.parse (m.fetch (1)));
                    var named = Date ();
                    named.set_dmy (1, i, 2000);
                    if (Writer.month (named).down ().has_prefix (m.fetch (2).down ())) return Writer.day (iso, out d) ? iso : "";
                }
        } catch (RegexError e) { }
        // or as people here write one; without a year GLib takes this one
        if (!Regex.match_simple ("\\d.*\\W.*\\w|\\w.*\\W.*\\d", text)) return "";
        var g = Date ();
        g.set_parse (text);
        return g.valid () ? "%04d-%02d-%02d".printf (g.get_year (), g.get_month (), g.get_day ()) : "";
    }

    private Gtk.Widget date (Field f, Values v, string where) {
        var e = new Gtk.Entry ();
        e.hexpand = true;
        e.placeholder_text = "14 January 2027";
        var note = Crimson.muted ("");
        note.add_css_class ("caption");
        Date d;
        if (Writer.day (v[f.key], out d)) { e.text = Writer.long_day (d); note.label = Writer.weekday (d); }
        note.visible = note.label != "";
        e.changed.connect (() => {
            var iso = a_day (e.text);
            Date got;
            note.label = Writer.day (iso, out got) ? "%s %s".printf (Writer.weekday (got), Writer.long_day (got)) : e.text.strip () == "" ? "" : "Write a day such as 14 January 2027";
            note.visible = note.label != "";
            e.update_property (Gtk.AccessibleProperty.DESCRIPTION, note.label, -1);
            if (v[f.key] == iso) return;
            desk.before (where);
            v[f.key] = iso;
            desk.changed ();
        });
        var open = new Gtk.MenuButton ();
        open.icon_name = "x-office-calendar-symbolic";
        open.tooltip_text = "Choose on a calendar";
        open.update_property (Gtk.AccessibleProperty.LABEL, "Choose on a calendar", -1);
        var pop = new Gtk.Popover ();
        var cal = new Gtk.Calendar ();
        pop.child = cal;
        open.popover = pop;
        pop.show.connect (() => { Date n; if (Writer.day (v[f.key], out n)) cal.select_day (new DateTime.local (n.get_year (), n.get_month (), n.get_day (), 12, 0, 0)); });
        cal.day_selected.connect (() => {
            var t = cal.get_date ();
            var iso = t.format ("%Y-%m-%d");
            var n = Date ();
            if (iso != v[f.key] && Writer.day (iso, out n)) e.text = Writer.long_day (n);
        });
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        row.append (e);
        row.append (open);
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        b.append (row);
        b.append (note);
        return keep (where, named (f.label, b, e));
    }

    private Gtk.Widget link (Field f, Values v, string where) {
        var k = new Gtk.MenuButton ();
        var l = new Gtk.Label (opens (desk.site, v[f.key]));
        l.ellipsize = Pango.EllipsizeMode.MIDDLE;
        l.xalign = 0;
        l.hexpand = true;
        k.child = l;
        k.hexpand = true;
        k.always_show_arrow = true;
        var chooser = new LinkChooser (desk);
        chooser.chosen.connect ((to) => { desk.before (); v[f.key] = to; desk.changed (true); });
        k.popover = chooser;
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        row.append (k);
        if (v[f.key] != "") row.append (small ("edit-clear-symbolic", "Take the link away", () => { desk.before (); v[f.key] = ""; desk.changed (true); }));
        var b = named (f.label, row, k);
        k.update_property (Gtk.AccessibleProperty.LABEL, "%s: %s".printf (f.label, l.label), -1);
        return keep (where, b);
    }

    private Gtk.Widget check (Field f, Values v, string where) {
        var c = new Gtk.CheckButton.with_label (f.label);
        c.active = v[f.key] != "";
        c.toggled.connect (() => { desk.before (); v[f.key] = c.active ? "yes" : ""; desk.changed (); });
        return keep (where, c);
    }

    private Gtk.Widget picture (Field f, Values v, string where) {
        var k = Crimson.pill (v[f.key] == "" ? "Choose a Picture…" : "Choose Another…");
        k.halign = Gtk.Align.START;
        k.clicked.connect (() => choose_picture.begin (v));
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        b.append (k);
        var note = Crimson.muted ("Where and when a photo was taken is left out of the copy that goes in the site.");
        note.add_css_class ("caption");
        b.append (note);
        return keep (where, b);
    }
    private async void choose_picture (Values v) {
        var d = new Gtk.FileDialog ();
        d.title = "Choose a Picture";
        var kind = new Gtk.FileFilter ();
        kind.name = "Pictures";
        kind.add_pixbuf_formats ();
        var kinds = new GLib.ListStore (typeof (Gtk.FileFilter));
        kinds.append (kind);
        d.filters = kinds;
        string? path;
        try { path = (yield d.open (desk, null)).get_path (); } catch (Error e) { return; }     // cancelled
        if (path == null) { yield Crimson.tell (desk, "That picture isn't on this computer", "Copy it here first, then choose the copy."); return; }
        try { use_picture (v, path); } catch (Error e) { yield Crimson.tell (desk, "The picture wasn't added", e.message + "."); }
    }
    public void use_picture (Values v, string path) throws Error {
        string size;
        var to = Picture.add (desk.site, desk.folder, path, out size);
        desk.before ();
        v["picture"] = to;
        v["size"] = size;
        v["alt"] = "";                      // (the last one's words don't say what this one shows)
        desk.changed (true);
    }

    /// A film, a recording or a film's captions.
    private Gtk.Widget media (Field f, Values v, string where) {
        bool captions = f.ask == Ask.CAPTIONS, film = f.ask == Ask.VIDEO, some = v[f.key] != "";
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        if (captions) { var l = new Gtk.Label (f.label); l.xalign = 0; l.wrap = true; b.append (l); }
        var ask = film ? "Choose a Video…" : "Choose a Recording…";
        if (captions) ask = "Choose a File…";
        if (some) ask = "Choose Another…";
        var k = Crimson.pill (ask);
        k.halign = Gtk.Align.START;
        k.clicked.connect (() => choose_media.begin (f, v));
        k.update_property (Gtk.AccessibleProperty.LABEL, "%s: %s".printf (f.label, k.label), -1);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        row.append (k);
        if (some && captions) row.append (small ("edit-clear-symbolic", "Take the captions away", () => { desk.before (); v[f.key] = ""; desk.changed (true); }));
        b.append (row);
        var now = "";
        if (some && captions) now = "Added. ";
        else if (some && v["length"] != "") now = "It lasts %s. ".printf (Recording.lasts (int.parse (v["length"])));
        var note = Crimson.muted (now + (captions ? "A .srt or .vtt file, which subtitle programs and many video services make." : "The copy that goes in the site is smaller, and leaves out where and when it was made."));
        note.add_css_class ("caption");
        b.append (note);
        return keep (where, b);
    }
    private async void choose_media (Field f, Values v) {
        bool captions = f.ask == Ask.CAPTIONS, film = f.ask == Ask.VIDEO;
        var d = new Gtk.FileDialog ();
        d.title = film ? "Choose a Video" : "Choose a Recording";
        if (captions) d.title = "Choose Captions";
        var kind = new Gtk.FileFilter ();
        kind.name = film ? "Videos" : "Recordings";
        if (captions) { kind.name = "Captions (.srt, .vtt)"; kind.add_suffix ("srt"); kind.add_suffix ("vtt"); }
        else { kind.add_mime_type (film ? "video/*" : "audio/*"); if (!film) kind.add_mime_type ("application/ogg"); }
        var kinds = new GLib.ListStore (typeof (Gtk.FileFilter));
        kinds.append (kind);
        d.filters = kinds;
        string? path;
        try { path = (yield d.open (desk, null)).get_path (); } catch (Error e) { return; }     // cancelled
        if (path == null) { yield Crimson.tell (desk, "That file isn't on this computer", "Copy it here first, then choose the copy."); return; }
        var what = film ? "The video wasn't" : "The recording wasn't";
        if (captions) what = "The captions weren't";
        try { if (captions) use_captions (v, path); else yield use_recording (v, path, film); }
        catch (IOError.CANCELLED e) { }
        catch (Error e) { yield Crimson.tell (desk, "%s added".printf (what), e.message + "."); }
    }
    public async void use_recording (Values v, string path, bool film) throws Error {
        var made = new Recording (path, film);
        // (the window over this one keeps the site as it is until it's done)
        var wait = new BringWindow (desk, made);
        wait.present ();
        var to = "";
        try { to = yield made.add (desk.site, desk.folder); } finally { wait.destroy (); }
        desk.before ();
        v["file"] = to;
        v["size"] = made.size;
        v["length"] = made.seconds.to_string ();
        // (what was said and shown in the last one isn't in this one)
        foreach (var k in new string[] { "alt", "captions", "words", "plain" }) v[k] = "";
        desk.changed (true);
    }
    public void use_captions (Values v, string path) throws Error {
        string said;
        var to = Captions.add (desk.site, desk.folder, path, out said);
        desk.before ();
        v["captions"] = to;
        // they're the words too, to be put right by hand
        if (v["words"].strip () == "") v["words"] = said;
        desk.changed (true);
    }

    private Gtk.Widget? field (Field f, Values v, int entry) {
        var where = "%d/%s".printf (entry, f.key);
        switch (f.ask) {
        case Ask.LINE: return line (f.label, v[f.key], where, (s) => { v[f.key] = s; });
        case Ask.TEXT: return words (f, v, where);
        case Ask.DATE: return date (f, v, where);
        case Ask.LINK: return link (f, v, where);
        case Ask.CHECK: return check (f, v, where);
        case Ask.PICTURE: return picture (f, v, where);
        case Ask.SOUND: case Ask.VIDEO: case Ask.CAPTIONS: return media (f, v, where);
        default: return null;
        }
    }

    private Gtk.Widget choice (string name, string[] names, int at, owned ChoiceMade made) {
        var d = new Gtk.DropDown.from_strings (names);
        d.selected = at;
        var b = named (name, d);
        d.update_property (Gtk.AccessibleProperty.LABEL, "%s: %s".printf (name, names[at]), -1);
        d.notify["selected"].connect (() => { d.update_property (Gtk.AccessibleProperty.LABEL, "%s: %s".printf (name, names[d.selected]), -1); made ((int) d.selected); });
        return b;
    }
    private delegate void ChoiceMade (int n);

    private static Gtk.Label heading (string text) {
        var l = new Gtk.Label (text);
        l.add_css_class ("h2");
        l.xalign = 0;
        l.hexpand = true;
        l.wrap = true;
        l.accessible_role = Gtk.AccessibleRole.HEADING;
        return l;
    }

    // ── a part ──

    public void show_part (Part p, int at, int of) {
        clear ();
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        top.append (heading (p.kind.name));
        var up = small ("go-up-symbolic", "Move this part up (Alt+Up)", () => move_part (-1));
        up.sensitive = at > 0;
        var down = small ("go-down-symbolic", "Move this part down (Alt+Down)", () => move_part (1));
        down.sensitive = at < of - 1;
        foreach (var k in new Gtk.Button[] { up, down, small ("user-trash-symbolic", "Remove this part", () => remove_part ()) }) top.append (k);
        append (top);
        append (Crimson.muted (p.kind.about + "."));
        foreach (var f in p.kind.fields) { var w = field (f, p.values, -1); if (w != null) append (w); }
        for (int e = 0; e < p.entries.length; e++) append (entry (p, e));
        if (p.kind.entry != "") {
            var more = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            var low = p.kind.entry.down ();
            var add = Crimson.pill ("Add a %s".printf (low));
            add.clicked.connect (() => {
                desk.before ();
                // news goes on top, everything else at the end
                int to = p.kind.id == "notices" ? 0 : p.entries.length;
                p.entries.insert (to, new Values ());
                desk.changed (true);
                go (to, p.kind.entry_fields[0].key, true);
            });
            more.append (add);
            if (p.kind.id == "dates" && p.entries.length > 1) {
                var sort = Crimson.pill ("Put in order");
                sort.tooltip_text = "Earliest first";
                sort.clicked.connect (() => { desk.before (); p.entries.sort_with_data ((a, b) => strcmp (a["date"] == "" ? "9999" : a["date"], b["date"] == "" ? "9999" : b["date"])); desk.changed (true); });
                more.append (sort);
            }
            append (more);
        }
        int place = p.place == "left" ? 1 : p.place == "right" ? 2 : 0;
        append (choice ("Where it stands", { "Across the page", "In the left column", "In the right column" }, place, (n) => { desk.before (); p.place = n == 1 ? "left" : n == 2 ? "right" : ""; desk.changed (); }));
    }

    private Gtk.Widget entry (Part p, int e) {
        var box = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        var name = "%s %d".printf (p.kind.entry, e + 1);
        var k = Crimson.kicker (name);
        k.hexpand = true;
        top.append (k);
        var up = small ("go-up-symbolic", "Move %s up".printf (name.down ()), () => shift (p, e, -1));
        up.sensitive = e > 0;
        var down = small ("go-down-symbolic", "Move %s down".printf (name.down ()), () => shift (p, e, 1));
        down.sensitive = e < p.entries.length - 1;
        var off = small ("user-trash-symbolic", "Remove %s".printf (name.down ()), () => { desk.before (); p.entries.remove_index (e); desk.changed (true); });
        foreach (var b in new Gtk.Button[] { up, down, off }) top.append (b);
        box.append (top);
        box.accessible_role = Gtk.AccessibleRole.GROUP;
        box.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        foreach (var f in p.kind.entry_fields) { var w = field (f, p.entries[e], e); if (w != null) box.append (w); }
        boxes["%d/".printf (e)] = box;
        return box;
    }
    private void shift (Part p, int e, int by) {
        desk.before ();
        var v = p.entries[e];
        p.entries.remove_index (e);
        p.entries.insert (e + by, v);
        desk.changed (true);
        go (e + by, "", true);
    }

    // ── a page ──

    public void show_page (Page p, int parts) {
        clear ();
        if (p.front) {
            append (heading ("Homepage"));
            append (Crimson.muted ("The page the site opens on. Its title is the site's name."));
        } else {
            append (heading ("This page"));
            append (line ("Title of the page", p.title, "-1/page-title", (s) => { p.title = s; }));
            var c = new Gtk.CheckButton.with_label ("Show it in the banner's menu");
            c.active = p.in_menu;
            c.toggled.connect (() => { desk.before (); p.in_menu = c.active; desk.changed (); });
            append (c);
            append (Crimson.muted ("Links to it stay right when you change its title."));
            var off = Crimson.pill ("Remove this page");
            off.halign = Gtk.Align.START;
            off.clicked.connect (() => remove_page ());
            append (off);
        }
        append (Crimson.muted (parts == 0 ? "The page is empty. Choose Add a part to begin." : "Press any words on the page to change them there, or choose a part from the list to fill it in here."));
    }

    // ── the whole site ──

    public signal void coloured ();

    public void show_site () {
        clear ();
        var s = desk.site;
        append (heading ("Name and colours"));
        append (line ("Name of the site", s.name, "site/name", (t) => { desk.site.name = t; }));
        append (line ("What it's about", s.about, "site/about", (t) => { desk.site.about = t; }));
        var star = new Gtk.CheckButton.with_label ("A star on the banner");
        star.active = s.star;
        star.toggled.connect (() => { desk.before (); desk.site.star = star.active; desk.changed (); });
        append (star);
        append (swatches ("Colour of the banner", s.cloth, (c) => { desk.site.cloth = c; }));
        append (swatches ("Colour of buttons and links", s.accent, (c) => { desk.site.accent = c; }));
        append (Crimson.muted ("White words show clearly on every one of these. The pages follow each reader's light or dark setting by themselves."));
    }

    private Gtk.Widget swatches (string name, string now, owned Say say) {
        var flow = new Gtk.Grid ();
        flow.column_spacing = flow.row_spacing = 6;
        flow.accessible_role = Gtk.AccessibleRole.RADIO_GROUP;
        Gtk.CheckButton? first = null;
        for (int i = 0; i < Site.COLOURS.length[0]; i++) {
            var colour = Site.COLOURS[i, 1];
            var c = new Gtk.CheckButton ();
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            var dot = new Gtk.DrawingArea ();
            dot.content_width = dot.content_height = 18;
            dot.valign = Gtk.Align.CENTER;
            dot.set_draw_func ((a, cr, w, h) => {
                Gdk.RGBA q = { };
                q.parse (colour);
                Gdk.cairo_set_source_rgba (cr, q);
                cr.arc (w / 2.0, h / 2.0, w / 2.0 - 1, 0, 2 * Math.PI);
                cr.fill_preserve ();
                cr.set_source_rgba (0.5, 0.5, 0.5, 1);
                cr.set_line_width (1);
                cr.stroke ();
            });
            row.append (dot);
            row.append (new Gtk.Label (Site.COLOURS[i, 0]));
            c.child = row;
            c.update_property (Gtk.AccessibleProperty.LABEL, Site.COLOURS[i, 0], -1);
            if (first == null) first = c; else c.group = first;
            c.active = colour == now;
            c.toggled.connect (() => { if (c.active) { desk.before (); say (colour); desk.changed (); coloured (); } });
            flow.attach (c, i % 2, i / 2);
        }
        return named (name, flow);
    }
}

}
