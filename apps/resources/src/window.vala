// SPDX-License-Identifier: GPL-3.0-or-later
// Resources' window: a sidebar of places (as Council's and Planner's) and a page for each. Step 1 of
// RESOURCES-PLAN.md: Stock (and an item's own page), Record, History (the ledger), Places and items, and opening or
// starting a council's file. Nothing here is totalled by handler (PRINCIPLES.md, 12).
namespace Resources {

public class ResourcesWindow : Gtk.ApplicationWindow {
    private Store store;
    private bool persist;
    private string page = "stock";
    private string selected = "";
    private string message = "";
    private bool message_bad;

    private Gtk.Box nav = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Box nav_foot = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Label council_name = new Gtk.Label ("");
    private Gtk.Label file_line = new Gtk.Label ("");
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();

    // the Record form, kept between movements so the next one starts where the last left off
    private string rec_kind = "received";
    private string rec_item = "";
    private string rec_from = "";
    private string rec_to = "";
    private string rec_workplace = "";
    private string rec_handler = "";
    private string rec_date = "";
    private bool rec_more = true;

    // Stock's and History's filters
    private string stock_search = "";
    private int stock_kind = 0;
    private int stock_place = 0;
    private int hist_item = 0;
    private int hist_place = 0;
    private int hist_period = 0;
    private string undo_open = "";

    // the stocktake under way: which stage, the places chosen, the sheet with what's typed in it
    private string count_stage = "choose";
    private GenericArray<string> count_places = new GenericArray<string> ();
    private GenericArray<CountLine> count_lines = new GenericArray<CountLine> ();
    private GenericArray<string> count_text = new GenericArray<string> ();
    private bool count_show_recorded = false;
    private string count_handler = "";

    public static string folder () {
        var docs = Environment.get_user_special_dir (UserDirectory.DOCUMENTS) ?? Path.build_filename (Environment.get_home_dir (), "Documents");
        return Path.build_filename (docs, "Resources");
    }

    public static void remember (string path) {
        var dir = Path.build_filename (Environment.get_user_config_dir (), "crimson-resources");
        DirUtils.create_with_parents (dir, 0700);
        try { FileUtils.set_contents (Path.build_filename (dir, "last"), path); } catch (Error e) { }
    }

    public ResourcesWindow (Gtk.Application app, Store store, bool persist) {
        Object (application: app, title: "Resources");
        this.store = store;
        this.persist = persist;
        set_default_size (1240, 860);

        var side = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        side.width_request = 230;
        side.margin_start = 14;
        side.margin_top = 16;
        side.margin_end = 6;
        side.margin_bottom = 14;
        var k = Crimson.kicker ("Resources", true);
        k.margin_start = 10;
        side.append (k);
        council_name.add_css_class ("h2");
        council_name.xalign = 0;
        council_name.wrap = true;
        council_name.max_width_chars = 18;
        council_name.width_chars = 18;
        council_name.margin_start = 10;
        council_name.margin_bottom = 14;
        side.append (council_name);
        side.append (nav);
        var spacer = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        spacer.vexpand = true;
        side.append (spacer);
        nav_foot.margin_bottom = 12;
        side.append (nav_foot);
        var foot = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        foot.margin_start = 10;
        foot.margin_end = 6;
        var open_b = Crimson.pill ("Open or new…");
        open_b.halign = Gtk.Align.START;
        open_b.clicked.connect (() => show_page ("councils"));
        foot.append (open_b);
        file_line.add_css_class ("caption");
        file_line.xalign = 0;
        file_line.wrap = true;
        file_line.wrap_mode = Pango.WrapMode.CHAR;
        file_line.max_width_chars = 24;
        foot.append (file_line);
        side.append (foot);

        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.hexpand = true;
        scroll.vexpand = true;
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        root.append (side);
        root.append (scroll);
        child = root;

        // Ctrl+R: record something, from anywhere
        var keys = new Gtk.ShortcutController ();
        keys.scope = Gtk.ShortcutScope.GLOBAL;
        keys.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string ("<Control>r"),
            new Gtk.CallbackAction (() => { show_page ("record"); return true; })));
        add_controller (keys);

        show_page (store.items.length == 0 && store.places.length == 0 ? "setup" : "overview");
    }

    private const string[] PLACES = { "overview", "Overview", "stock", "Stock", "record", "Record" };
    private const string[] FOOT = { "setup", "Places and items", "history", "History" };

    private void build_nav () {
        fill_nav (nav, PLACES);
        fill_nav (nav_foot, FOOT);
        council_name.label = store.council;
        file_line.label = persist ? store.path : (store.path.length == 0 && store.movements.length > 0
            ? "An example: nothing is saved" : "Not saved yet: start or open a council");
    }

    private void fill_nav (Gtk.Box box, string[] list) {
        Gtk.Widget? c;
        while ((c = box.get_first_child ()) != null) box.remove (c);
        for (int i = 0; i < list.length; i += 2) {
            var id = list[i];
            var b = Crimson.nav (list[i + 1]);
            if (page == id || ((page == "item" || page == "count") && id == "stock")) b.add_css_class ("on");
            b.clicked.connect (() => { selected = ""; show_page (id); });
            box.append (b);
        }
    }

    // owned: the page is often shown again by its own name (refresh)
    public void show_page (owned string id, owned string sel = "") {
        page = id;
        if (sel.length > 0) selected = sel;
        build_nav ();
        Gtk.Widget content;
        switch (id) {
        case "item": content = item_page (); break;
        case "stock": content = stock_page (); break;
        case "count": content = count_page (); break;
        case "record": content = record_page (); break;
        case "history": content = history_page (); break;
        case "setup": content = setup_page (); break;
        case "councils": content = councils_page (); break;
        default: page = "overview"; content = overview_page (); break;
        }
        scroll.child = content;
    }

    public void scroll_to (double share) {
        Timeout.add (600, () => {
            var a = scroll.vadjustment;
            a.value = (a.upper - a.page_size) * share;
            return Source.REMOVE;
        });
    }

    private void refresh () {
        var v = scroll.vadjustment.value;
        show_page (page);
        Idle.add (() => { scroll.vadjustment.value = v; return Source.REMOVE; });
    }

    private void save () {
        if (!persist) return;
        try { store.save (); } catch (Error e) { say ("Couldn't save: " + e.message, true); }
    }

    private delegate void Act () throws Error;

    /// An action that changes the file: done, saved, the page shown again; a refusal said plainly.
    private bool act (Act a, string done = "") {
        message = "";
        bool ok = true;
        try {
            a ();
            save ();
            if (done.length > 0) say (done);
        } catch (Error e) {
            say (e.message, true);
            ok = false;
        }
        refresh ();
        return ok;
    }

    private void say (string text, bool bad = false) {
        message = text;
        message_bad = bad;
    }

    // ── parts ──

    private Gtk.Box page_box (string kicker, string title, string? about) {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        col.margin_start = 22;
        col.margin_top = 18;
        col.margin_end = 28;
        col.margin_bottom = 40;
        col.append (Crimson.kicker (kicker, true));
        col.append (Crimson.display (title));
        if (about != null) col.append (Crimson.muted (about));
        if (message.length > 0) {
            var l = new Gtk.Label (message);
            l.wrap = true;
            l.xalign = 0;
            l.add_css_class (message_bad ? "badge" : "status");
            if (message_bad) l.add_css_class ("accent");
            l.halign = Gtk.Align.START;
            col.append (l);
            message = "";
        }
        return col;
    }

    private static Gtk.Label plain (string text, bool strong = false) {
        var l = new Gtk.Label (text);
        l.wrap = true;
        l.xalign = 0;
        l.max_width_chars = 90;
        if (strong) l.add_css_class ("h2");
        return l;
    }

    private static Gtk.Label caption (string text) {
        var l = new Gtk.Label (text);
        l.add_css_class ("caption");
        l.xalign = 0;
        l.wrap = true;
        return l;
    }

    private static Gtk.Box row (int spacing = 10) {
        var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, spacing);
        r.valign = Gtk.Align.CENTER;
        return r;
    }

    private static Gtk.Entry entry (string placeholder, string text = "", int width = 220) {
        var e = new Gtk.Entry ();
        e.placeholder_text = placeholder;
        e.text = text;
        e.width_request = width;
        return e;
    }

    private static Gtk.DropDown drop (string[] labels, int selected = 0, bool search = false) {
        var d = new Gtk.DropDown.from_strings (labels);
        if (selected >= 0 && selected < labels.length) d.selected = selected;
        if (search) {
            d.enable_search = true;
            d.expression = new Gtk.PropertyExpression (typeof (Gtk.StringObject), null, "string");
            d.search_match_mode = Gtk.StringFilterMatchMode.SUBSTRING;
        }
        return d;
    }

    /// A labelled field of a form: the label above, the field below.
    private static Gtk.Box field (string label, Gtk.Widget w) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        b.append (Crimson.kicker (label));
        b.append (w);
        return b;
    }

    private static void clear (Gtk.Box b) {
        Gtk.Widget? c;
        while ((c = b.get_first_child ()) != null) b.remove (c);
    }

    private string unit_of (string item_id) { var it = store.item (item_id); return it != null ? it.unit : ""; }

    private string amount (string item_id, double q) { return "%s %s".printf (quantity_text (q), unit_of (item_id)); }

    /// One line of the ledger: number, day, what happened, who handled it, the note; and, when wanted, "Put right…".
    private Gtk.Widget movement_line (Movement m, bool offer_fix) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        var line = row (12);
        var n = caption ("%d".printf (m.number));
        n.width_request = 38;
        n.xalign = 1;
        line.append (n);
        var d = caption (day_text (m.date));
        d.width_request = 92;
        line.append (d);
        var what = plain (store.describe (m));
        what.hexpand = true;
        line.append (what);
        var fixed = store.reversal_of (m.number);
        if (fixed != null) line.append (Crimson.badge ("Put right by %d".printf (fixed.number)));
        if (m.reverses > 0) line.append (Crimson.badge ("Correction"));
        var h = caption (m.handler);
        h.wrap = false;
        h.xalign = 1;
        line.append (h);
        if (offer_fix && fixed == null && m.reverses == 0) {
            var b = new Gtk.Button.with_label ("Put right…");
            b.add_css_class ("flat");
            var key = "%d".printf (m.number);
            b.clicked.connect (() => { undo_open = undo_open == key ? "" : key; refresh (); });
            line.append (b);
        }
        box.append (line);
        if (m.note.length > 0) {
            var note = caption (m.note);
            note.margin_start = 38 + 92 + 24;
            note.add_css_class ("muted");
            box.append (note);
        }
        if (offer_fix && undo_open == "%d".printf (m.number)) {
            var fix = row (8);
            fix.margin_start = 38 + 92 + 24;
            var why = entry ("Why: e.g. it was iron ore, not steel", "", 360);
            fix.append (why);
            var go = Crimson.pill ("Record the correction");
            int number = m.number;
            go.clicked.connect (() => {
                if (act (() => { store.reverse (number, why.text, rec_handler); }, "Put right. The original stays in the history with its correction."))
                    undo_open = "";
            });
            why.activate.connect (() => go.clicked ());
            fix.append (go);
            fix.append (caption ("A new movement goes the other way. Nothing is deleted."));
            box.append (fix);
            Idle.add (() => { why.grab_focus (); return Source.REMOVE; });
        }
        return box;
    }


    // ── Overview ──

    private Gtk.Widget overview_page () {
        var now = today ();
        var items = store.active_items ();
        if (items.length == 0) return stock_page ();
        var needs = attention (store, now);
        string headline;
        if (needs.length == 0) headline = "Nothing needs attention";
        else if (needs.length == 1) headline = "1 thing needs attention";
        else headline = "%d things need attention".printf (needs.length);
        var col = page_box ("Overview", headline, summary (store, now));
        col.append (plain (period_line (store, now)));

        int shorts = 0, surplus = 0;
        for (int i = 0; i < items.length; i++) {
            var st = store.standing (items[i], now);
            if (st == Standing.SHORT) shorts++;
            else if (st == Standing.SURPLUS) surplus++;
        }
        int cur = store.current_period (now);
        int this_period = 0;
        for (int i = 0; i < store.movements.length; i++) if (cur > 0 && store.movements[i].period == cur) this_period++;
        col.append (Crimson.lcd ({ "Kinds of things", "Short", "More than needed", cur > 0 ? "Movements, period %d".printf (cur) : "Movements" },
                                 { "%d".printf (items.length), "%d".printf (shorts), "%d".printf (surplus),
                                   "%d".printf (cur > 0 ? this_period : store.movements.length) }));

        var p = Crimson.panel ();
        p.append (Crimson.kicker ("Needs attention"));
        for (int i = 0; i < needs.length; i++) {
            var a = needs[i];
            var r = row (12);
            string word = a.kind == "short" ? "Short" : a.kind == "count" ? "Count due" : a.kind == "chain" ? "Changed" : "More than needed";
            var badge = Crimson.badge (word);
            badge.width_request = 132;
            r.append (badge);
            var text = plain (a.text);
            text.hexpand = true;
            r.append (text);
            string item_id = a.item;
            switch (a.kind) {
            case "short":
                var see = flat ("See it");
                see.clicked.connect (() => show_page ("item", item_id));
                r.append (see);
                var came = flat ("Record what came in");
                came.clicked.connect (() => { rec_kind = "received"; rec_item = item_id; show_page ("record"); });
                r.append (came);
                break;
            case "count":
                var count = flat ("Count the stock…");
                count.clicked.connect (() => start_count ());
                r.append (count);
                break;
            case "chain":
                var hist = flat ("See the history");
                hist.clicked.connect (() => show_page ("history"));
                r.append (hist);
                break;
            default:
                var see = flat ("See it");
                see.clicked.connect (() => show_page ("item", item_id));
                r.append (see);
                break;
            }
            p.append (r);
        }
        if (needs.length == 0) {
            var last = last_count (store);
            p.append (Crimson.muted (last != null ? "Nothing needs attention. Stock was counted %s.".printf (ago_words (last.date, now))
                                                  : "Nothing needs attention."));
        }
        col.append (p);

        var lately = Crimson.panel ();
        lately.append (Crimson.kicker ("Recorded lately"));
        for (int i = store.movements.length - 1; i >= 0 && i >= store.movements.length - 5; i--)
            lately.append (movement_line (store.movements[i], false));
        if (store.movements.length == 0) lately.append (Crimson.muted ("Nothing recorded yet. Record what you hold to begin: each thing as it came in."));
        col.append (lately);

        var actions = row (10);
        var rec = Crimson.pill ("Record", true);
        rec.tooltip_text = "Record something coming in or going out (Ctrl+R)";
        rec.clicked.connect (() => show_page ("record"));
        actions.append (rec);
        var count = Crimson.pill ("Count the stock…");
        count.clicked.connect (() => start_count ());
        actions.append (count);
        col.append (actions);
        return col;
    }

    private static Gtk.Button flat (string label) {
        var b = new Gtk.Button.with_label (label);
        b.add_css_class ("flat");
        b.valign = Gtk.Align.CENTER;
        return b;
    }

    // ── Stocktake ──

    /// Starts a stocktake: the places to count, chosen as the stores holding anything.
    public void start_count () {
        count_stage = "choose";
        count_places = new GenericArray<string> ();
        var places = places_to_count (store);
        for (int i = 0; i < places.length; i++) if (places[i].kind != "workplace") count_places.add (places[i].id);
        count_lines = new GenericArray<CountLine> ();
        count_text = new GenericArray<string> ();
        show_page ("count");
    }

    private void make_sheet () {
        count_lines = count_sheet (store, count_places);
        count_text = new GenericArray<string> ();
        for (int i = 0; i < count_lines.length; i++) count_text.add ("");
        count_stage = "sheet";
    }

    /// For the pictures CI draws: a sheet made (1), or counted with two differences and on to checking them (2).
    public void sample_count (int stage) {
        start_count ();
        make_sheet ();
        if (stage >= 2) {
            for (int i = 0; i < count_lines.length; i++) {
                var l = count_lines[i];
                double found = l.expected;
                if (store.item_name (l.item) == "Lubricating oil") found = l.expected - 15;
                if (store.item_name (l.item) == "Spare bearings") found = l.expected + 2;
                count_text[i] = quantity_text (found);
                l.counted = found;
            }
            count_lines[0].counted = -1;
            count_text[0] = "";
            count_stage = "check";
        }
        show_page ("count");
    }

    private bool in_count (string place_id) {
        for (int i = 0; i < count_places.length; i++) if (count_places[i] == place_id) return true;
        return false;
    }

    private Gtk.Widget count_page () {
        if (count_stage == "sheet") return count_sheet_page ();
        if (count_stage == "check") return count_check_page ();
        var now = today ();
        var col = page_box ("Stocktake", "Count the stores",
            "Choose the places to count. The sheet lists what's kept at each, place by place, in the order you'd walk it. Differences are recorded with their reasons, and stock then matches what was found.");
        var p = Crimson.panel ();
        p.append (Crimson.kicker ("Places to count"));
        var offered = places_to_count (store);
        for (int i = 0; i < offered.length; i++) {
            var pl = offered[i];
            var r = row (12);
            var c = new Gtk.CheckButton.with_label (pl.name);
            c.active = in_count (pl.id);
            c.width_request = 260;
            string id = pl.id;
            c.toggled.connect (() => {
                if (c.active && !in_count (id)) count_places.add (id);
                else if (!c.active) for (int k = 0; k < count_places.length; k++) if (count_places[k] == id) { count_places.remove_index (k); break; }
            });
            r.append (c);
            r.append (Crimson.badge (place_kind_words (pl.kind)));
            var last = last_count (store, pl.id);
            r.append (caption (last != null ? "Last counted %s".printf (ago_words (last.date, now)) : "Not counted yet"));
            p.append (r);
        }
        if (offered.length == 0) p.append (Crimson.muted ("Nothing is kept anywhere yet: record what came in first."));
        col.append (p);
        var actions = row (10);
        var go = Crimson.pill ("Make the count sheet", true);
        go.clicked.connect (() => {
            if (count_places.length == 0) { say ("Choose at least one place to count.", true); refresh (); return; }
            make_sheet ();
            show_page ("count");
        });
        actions.append (go);
        var cancel = Crimson.pill ("Cancel");
        cancel.clicked.connect (() => show_page ("stock"));
        actions.append (cancel);
        col.append (actions);
        return col;
    }

    private Gtk.Widget count_sheet_page () {
        var col = page_box ("Stocktake", "Count sheet",
            "Type what you find. A line left empty isn't counted. What's recorded is hidden unless you show it, so the count isn't steered by it.");
        var opts = row (16);
        var show = new Gtk.CheckButton.with_label ("Show what's recorded");
        show.active = count_show_recorded;
        show.toggled.connect (() => { count_show_recorded = show.active; refresh (); });
        opts.append (show);
        var print_b = Crimson.pill ("Save the sheet to print");
        print_b.clicked.connect (() => {
            var path = Path.build_filename (folder (), "%s-count-%s.csv".printf (file_stem (store.council), today ()));
            try {
                DirUtils.create_with_parents (folder (), 0755);
                FileUtils.set_contents (path, count_sheet_csv (store, count_lines, count_show_recorded));
                say ("Saved as %s: open it in Spreadsheet to print it.".printf (path));
            } catch (Error e) { say ("Couldn't save the sheet: " + e.message, true); }
            refresh ();
        });
        opts.append (print_b);
        col.append (opts);

        var entries = new GenericArray<Gtk.Entry> ();
        string place = "";
        Gtk.Grid? grid = null;
        int r = 0;
        for (int i = 0; i < count_lines.length; i++) {
            var l = count_lines[i];
            if (l.place != place) {
                place = l.place;
                var panel = Crimson.panel ();
                panel.append (Crimson.kicker (store.place_name (place)));
                grid = new Gtk.Grid ();
                grid.column_spacing = 24;
                grid.row_spacing = 6;
                panel.append (grid);
                col.append (panel);
                r = 0;
            }
            var name = plain (store.item_name (l.item));
            name.width_request = 260;
            grid.attach (name, 0, r);
            int c = 1;
            if (count_show_recorded) {
                var rec = caption ("recorded %s".printf (amount (l.item, l.expected)));
                rec.width_request = 200;
                grid.attach (rec, c++, r);
            }
            var e = entry ("Counted", count_text[i], 130);
            e.input_purpose = Gtk.InputPurpose.NUMBER;
            int index = i;
            e.changed.connect (() => {
                count_text[index] = e.text;
                double v = -1;
                if (e.text.strip ().length == 0 || !parse_quantity (e.text, out v) || v < 0) v = -1;
                count_lines[index].counted = v;
            });
            grid.attach (e, c++, r);
            grid.attach (caption (unit_of (l.item)), c, r);
            entries.add (e);
            r++;
        }
        // Enter goes down the sheet, as a pen would
        for (int i = 0; i < entries.length; i++) {
            int next = i + 1;
            if (next < entries.length) entries[i].activate.connect (() => entries[next].grab_focus ());
        }
        if (count_lines.length == 0) col.append (Crimson.muted ("Nothing has been kept at these places."));
        col.append (caption ("Something found that isn't on the sheet: record it with Counted it, on the Record page."));

        var actions = row (10);
        var check_b = Crimson.pill ("Check the counts", true);
        check_b.clicked.connect (() => {
            for (int i = 0; i < count_lines.length; i++) {
                double v = 0;
                if (count_text[i].strip ().length > 0 && !(parse_quantity (count_text[i], out v) && v >= 0)) {
                    say ("%s at %s: type the count as a number, like 40 or 2,100.".printf (store.item_name (count_lines[i].item), store.place_name (count_lines[i].place)), true);
                    refresh ();
                    return;
                }
            }
            int counted = 0;
            for (int i = 0; i < count_lines.length; i++) if (count_lines[i].is_counted ()) counted++;
            if (counted == 0) { say ("Type at least one count. Lines left empty aren't counted.", true); refresh (); return; }
            count_stage = "check";
            show_page ("count");
        });
        if (entries.length > 0) entries[entries.length - 1].activate.connect (() => check_b.clicked ());
        actions.append (check_b);
        var back = Crimson.pill ("Change the places");
        back.clicked.connect (() => { count_stage = "choose"; show_page ("count"); });
        actions.append (back);
        col.append (actions);
        if (entries.length > 0) Idle.add (() => { entries[0].grab_focus (); return Source.REMOVE; });
        return col;
    }

    private Gtk.Widget count_check_page () {
        int counted = 0, differing = 0;
        for (int i = 0; i < count_lines.length; i++) {
            if (count_lines[i].is_counted ()) counted++;
            if (count_lines[i].differs ()) differing++;
        }
        string title;
        if (differing == 0) title = "Everything matches";
        else if (differing == 1) title = "1 difference";
        else title = "%d differences".printf (differing);
        var about = new StringBuilder ("%d of %d lines counted".printf (counted, count_lines.length));
        about.append (differing == 0 ? "; each matches what's recorded." : ". Say why each differs: it's recorded with the difference, and stock then matches the count.");
        var col = page_box ("Stocktake", title, about.str);

        var reasons = new GenericArray<Gtk.Entry> ();
        if (differing > 0) {
            var p = Crimson.panel ();
            var grid = new Gtk.Grid ();
            grid.column_spacing = 20;
            grid.row_spacing = 8;
            string[] heads = { "Item", "Where", "Recorded", "Counted", "Difference", "Why" };
            for (int c = 0; c < heads.length; c++) grid.attach (Crimson.kicker (heads[c]), c, 0);
            int r = 1;
            for (int i = 0; i < count_lines.length; i++) {
                var l = count_lines[i];
                if (!l.differs ()) continue;
                grid.attach (plain (store.item_name (l.item)), 0, r);
                grid.attach (caption (store.place_name (l.place)), 1, r);
                grid.attach (plain (amount (l.item, l.expected)), 2, r);
                grid.attach (plain (amount (l.item, l.counted)), 3, r);
                var d = l.difference ();
                grid.attach (Crimson.badge ("%s %s".printf (amount (l.item, Math.fabs (d)), d > 0 ? "more" : "less")), 4, r);
                var why = entry (d > 0 ? "e.g. found behind the racks" : "e.g. spoilt, miscounted before", l.reason, 300);
                var line = l;
                why.changed.connect (() => { line.reason = why.text; });
                grid.attach (why, 5, r);
                reasons.add (why);
                r++;
            }
            p.append (grid);
            col.append (p);
        }

        var who = row (10);
        var by = caption ("Counted by");
        by.wrap = false;
        who.append (by);
        string[] handler_labels = {};
        int h_sel = 0;
        for (int i = 0; i < store.handlers.length; i++) {
            handler_labels += store.handlers[i];
            if (store.handlers[i] == count_handler) h_sel = i;
        }
        var handler = drop (handler_labels, h_sel);
        who.append (handler);
        col.append (who);

        var actions = row (10);
        string go_label = "Record the count";
        if (differing == 1) go_label = "Record the difference";
        else if (differing > 1) go_label = "Record %d differences".printf (differing);
        var go = Crimson.pill (go_label, true);
        go.clicked.connect (() => {
            count_handler = store.handlers[(int) handler.selected];
            Stocktake? t = null;
            if (act (() => { t = record_count (store, count_lines, count_handler); }) && t != null) {
                if (t.differences == 0) say ("Counted: %d lines, all as recorded.".printf (t.lines));
                else say ("Counted: %d lines; %d %s recorded, and stock now matches the count.".printf (
                    t.lines, t.differences, t.differences == 1 ? "difference" : "differences"));
                count_stage = "choose";
                count_lines = new GenericArray<CountLine> ();
                show_page ("overview");
            }
        });
        for (int i = 0; i < reasons.length; i++) {
            int next = i + 1;
            if (next < reasons.length) reasons[i].activate.connect (() => reasons[next].grab_focus ());
            else reasons[i].activate.connect (() => go.clicked ());
        }
        actions.append (go);
        var back = Crimson.pill ("Back to the sheet");
        back.clicked.connect (() => { count_stage = "sheet"; show_page ("count"); });
        actions.append (back);
        col.append (actions);
        if (reasons.length > 0) Idle.add (() => { reasons[0].grab_focus (); return Source.REMOVE; });
        return col;
    }

    // ── Stock ──

    private Gtk.Widget stock_page () {
        var now = today ();
        var items = store.active_items ();
        int shorts = 0, surplus = 0;
        for (int i = 0; i < items.length; i++) {
            var st = store.standing (items[i], now);
            if (st == Standing.SHORT) shorts++;
            else if (st == Standing.SURPLUS) surplus++;
        }
        int cur = store.current_period (now);
        // (if and else, not nested ?: : Vala mixes owned and unowned strings in those)
        string headline;
        if (items.length == 0) headline = "Nothing kept yet";
        else if (shorts == 1) headline = "1 thing is running short";
        else if (shorts > 1) headline = "%d things are running short".printf (shorts);
        else headline = "Everything has enough";
        var about = new StringBuilder ("%s holds %d kinds of things.".printf (store.council, items.length));
        if (shorts > 0) about.append (" %d %s short".printf (shorts, shorts == 1 ? "is" : "are"));
        if (shorts > 0 && surplus > 0) about.append (" and");
        if (surplus == 1) about.append (" 1 is more than it needs");
        else if (surplus > 1) about.append (" %d are more than they need".printf (surplus));
        if (shorts > 0 || surplus > 0) about.append (".");
        if (cur > 0) about.append (" Period %d is under way.".printf (cur));
        var col = page_box ("Stock", headline, about.str);

        if (items.length == 0) {
            var empty = Crimson.empty_state ("folder-symbolic", "Nothing kept yet",
                "Add the places you keep things, then the things you keep. Stock comes from what you record coming in and going out.");
            var go = Crimson.pill ("Add places and items", true);
            go.halign = Gtk.Align.CENTER;
            go.clicked.connect (() => show_page ("setup"));
            empty.append (go);
            col.append (empty);
            return col;
        }

        int this_period = 0;
        for (int i = 0; i < store.movements.length; i++) if (store.movements[i].period == cur && cur > 0) this_period++;
        var top = row (24);
        top.append (Crimson.lcd ({ "Kinds of things", "Short", "More than needed", cur > 0 ? "Movements, period %d".printf (cur) : "Movements" },
                                 { "%d".printf (items.length), "%d".printf (shorts), "%d".printf (surplus),
                                   "%d".printf (cur > 0 ? this_period : store.movements.length) }));
        var sp = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        sp.hexpand = true;
        top.append (sp);
        var count = Crimson.pill ("Count the stock…");
        count.valign = Gtk.Align.CENTER;
        count.clicked.connect (() => start_count ());
        top.append (count);
        var rec = Crimson.pill ("Record", true);
        rec.valign = Gtk.Align.CENTER;
        rec.tooltip_text = "Record something coming in or going out (Ctrl+R)";
        rec.clicked.connect (() => show_page ("record"));
        top.append (rec);
        col.append (top);

        // filters: words, kind, place
        var filters = row (10);
        var search = new Gtk.SearchEntry ();
        search.placeholder_text = "Find an item";
        search.text = stock_search;
        search.width_request = 260;
        filters.append (search);
        string[] kinds = { "All kinds" };
        foreach (var k in ITEM_KINDS) kinds += item_kind_words (k);
        var kind_drop = drop (kinds, stock_kind);
        filters.append (kind_drop);
        var places = store.active_places ();
        string[] where_labels = { "Everywhere" };
        for (int i = 0; i < places.length; i++) where_labels += places[i].name;
        var place_drop = drop (where_labels, stock_place);
        filters.append (place_drop);
        col.append (filters);

        var table = Crimson.panel ();
        col.append (table);
        fill_stock (table, items, places, now);
        search.search_changed.connect (() => { stock_search = search.text; fill_stock (table, items, places, now); });
        kind_drop.notify["selected"].connect (() => { stock_kind = (int) kind_drop.selected; fill_stock (table, items, places, now); });
        place_drop.notify["selected"].connect (() => { stock_place = (int) place_drop.selected; fill_stock (table, items, places, now); });
        col.append (caption ("Lasts: the stock now, at the rate it was used and handed out over the last three periods. "
            + "Short: below its floor, or lasting less than it should hold. More than needed: over three times what it should hold."));
        return col;
    }

    private void fill_stock (Gtk.Box table, GenericArray<Item> items, GenericArray<Place> places, string now) {
        clear (table);
        var grid = new Gtk.Grid ();
        grid.column_spacing = 24;
        grid.row_spacing = 6;
        string[] heads = { "Item", "On hand", "Lasts", "Where", "" };
        for (int c = 0; c < heads.length; c++) grid.attach (Crimson.kicker (heads[c]), c, 0);
        string at = stock_place > 0 && stock_place <= places.length ? places[stock_place - 1].id : "";
        string want = stock_search.strip ().casefold ();
        int r = 1;
        for (int i = 0; i < items.length; i++) {
            var it = items[i];
            if (want.length > 0 && !it.name.casefold ().contains (want)) continue;
            if (stock_kind > 0 && it.kind != ITEM_KINDS[stock_kind - 1]) continue;
            double have = store.on_hand (it.id, at);
            if (at.length > 0 && have <= 0) continue;
            var name = new Gtk.Button.with_label (it.name);
            name.add_css_class ("flat");
            name.halign = Gtk.Align.START;
            ((Gtk.Label) name.child).xalign = 0;
            string id = it.id;
            name.clicked.connect (() => show_page ("item", id));
            grid.attach (name, 0, r);
            var q = plain (amount (it.id, have));
            q.wrap = false;
            q.xalign = 1;
            q.halign = Gtk.Align.END;
            grid.attach (q, 1, r);
            grid.attach (plain (lasts_text (store.lasts (it.id, now))), 2, r);
            var held = store.where (it.id);
            string where = "";
            for (int k = 0; k < held.length && k < 2; k++) where += (k > 0 ? ", " : "") + held[k].name;
            if (held.length > 2) where += " and %d more".printf (held.length - 2);
            var w = caption (where.length > 0 ? where : "none held");
            grid.attach (w, 3, r);
            var st = store.standing (it, now);
            if (st != Standing.ENOUGH) grid.attach (Crimson.badge (standing_words (st)), 4, r);
            r++;
        }
        table.append (grid);
        if (r == 1) table.append (Crimson.muted ("Nothing matches. Clear the search or choose another place."));
    }

    // ── an item ──

    private Gtk.Widget item_page () {
        var it = store.item (selected);
        if (it == null) { page = "stock"; return stock_page (); }
        var now = today ();
        string linked = it.product.length > 0 ? "Counts towards Planner's %s.".printf (it.product) : "Not in the plan.";
        var col = page_box ("Stock · " + item_kind_words (it.kind), it.name,
                            "%s Counted in %s.%s".printf (linked, it.unit, it.notes.length > 0 ? " " + it.notes : ""));
        var top = row (24);
        double rate = store.use_rate (it.id, now);
        string hold = it.cover > 0 ? "%s periods".printf (quantity_text (it.cover)) : "—";
        top.append (Crimson.lcd ({ "On hand (%s)".printf (it.unit), "Used a period", "Should hold", "Floor" },
                                 { quantity_text (store.on_hand (it.id)), rate < 0 ? "—" : quantity_text (Math.rint (rate)), hold,
                                   it.floor > 0 ? quantity_text (it.floor) : "—" }));
        var sp = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        sp.hexpand = true;
        top.append (sp);
        var back = Crimson.pill ("All stock");
        back.valign = Gtk.Align.CENTER;
        back.clicked.connect (() => { selected = ""; show_page ("stock"); });
        top.append (back);
        var rec = Crimson.pill ("Record for this", true);
        rec.valign = Gtk.Align.CENTER;
        rec.clicked.connect (() => { rec_item = it.id; show_page ("record"); });
        top.append (rec);
        col.append (top);
        var st = store.standing (it, now);
        col.append (plain ("Lasts %s.%s".printf (lasts_text (store.lasts (it.id, now)),
            st == Standing.SHORT ? " It's short." : st == Standing.SURPLUS ? " That's more than it needs." : "")));

        var by_place = Crimson.panel ();
        by_place.append (Crimson.kicker ("Where it is"));
        var held = store.where (it.id);
        for (int i = 0; i < held.length; i++) {
            var r = row (12);
            var n = plain (held[i].name);
            n.width_request = 240;
            r.append (n);
            r.append (plain (amount (it.id, store.on_hand (it.id, held[i].id))));
            by_place.append (r);
        }
        if (held.length == 0) by_place.append (Crimson.muted ("None held anywhere."));
        col.append (by_place);

        if (store.periods.length > 0) {
            var per = Crimson.panel ();
            per.append (Crimson.kicker ("By period"));
            var grid = new Gtk.Grid ();
            grid.column_spacing = 28;
            grid.row_spacing = 4;
            string[] heads = { "Period", "Came in", "Made", "Used", "Handed out", "Sent or lost", "Stock at its end" };
            for (int c = 0; c < heads.length; c++) grid.attach (Crimson.kicker (heads[c]), c, 0);
            int cur = store.current_period (now);
            for (int i = 0; i < store.periods.length; i++) {
                var p = store.periods[i];
                if (p.number > cur && cur > 0) break;
                string[] cells = {
                    "%d%s".printf (p.number, p.number == cur ? " (now)" : ""),
                    quantity_text (store.total (it.id, "received", p.number)),
                    quantity_text (store.total (it.id, "made", p.number)),
                    quantity_text (store.total (it.id, "used", p.number)),
                    quantity_text (store.total (it.id, "handed-out", p.number)),
                    quantity_text (store.total (it.id, "sent", p.number) + store.total (it.id, "lost", p.number)),
                    quantity_text (store.on_hand (it.id, "", p.number == cur ? "" : p.end))
                };
                for (int c = 0; c < cells.length; c++) {
                    var l = plain (cells[c]);
                    if (c > 0) { l.xalign = 1; l.halign = Gtk.Align.END; }
                    grid.attach (l, c, i + 1);
                }
            }
            per.append (grid);
            col.append (per);
        }

        var moves = Crimson.panel ();
        moves.append (Crimson.kicker ("Its movements, newest first"));
        int shown = 0;
        for (int i = store.movements.length - 1; i >= 0 && shown < 60; i--) {
            if (store.movements[i].item != it.id) continue;
            moves.append (movement_line (store.movements[i], false));
            shown++;
        }
        if (shown == 0) moves.append (Crimson.muted ("Nothing recorded for it yet."));
        col.append (moves);
        return col;
    }

    // ── Record ──

    private Gtk.Widget record_page () {
        var col = page_box ("Record", "What happened?", null);
        var items = store.active_items ();
        var places = store.active_places ();
        if (items.length == 0 || places.length == 0) {
            col.append (Crimson.muted ("Movements are recorded against the things you keep and the places you keep them. Add them first."));
            var go = Crimson.pill ("Add places and items", true);
            go.halign = Gtk.Align.START;
            go.clicked.connect (() => show_page ("setup"));
            col.append (go);
            return col;
        }

        // what happened, in a storekeeper's words
        var kinds = new Gtk.FlowBox ();
        kinds.selection_mode = Gtk.SelectionMode.NONE;
        kinds.max_children_per_line = 4;
        kinds.min_children_per_line = 2;
        kinds.column_spacing = 8;
        kinds.row_spacing = 8;
        kinds.homogeneous = true;
        Gtk.ToggleButton? group = null;
        foreach (var k in KINDS) {
            var b = new Gtk.ToggleButton.with_label (kind_words (k));
            b.add_css_class ("pill");
            if (group != null) b.group = group; else group = b;
            b.active = k == rec_kind;
            if (b.active) b.add_css_class ("on");
            string kind = k;
            b.toggled.connect (() => { if (b.active && rec_kind != kind) { rec_kind = kind; refresh (); } });
            kinds.append (b);
        }
        col.append (kinds);
        col.append (Crimson.muted (kind_hint (rec_kind)));

        var form = Crimson.panel ();
        var first = row (14);
        first.valign = Gtk.Align.START;
        string[] item_labels = {};
        int item_sel = 0;
        for (int i = 0; i < items.length; i++) {
            item_labels += "%s (%s)".printf (items[i].name, items[i].unit);
            if (items[i].id == rec_item) item_sel = i;
        }
        var item_drop = drop (item_labels, item_sel, true);
        item_drop.width_request = 300;
        first.append (field ("Item", item_drop));
        var qty = entry ("How much", "", 140);
        var unit = caption (items[item_sel].unit);
        var qty_row = row (8);
        qty_row.append (qty);
        qty_row.append (unit);
        first.append (field ("Amount", qty_row));
        var date = entry ("2026-12-15", rec_date.length > 0 ? rec_date : today (), 140);
        first.append (field ("Date", date));
        form.append (first);

        // where: taken from, put into (counted: where, and which way)
        string[] place_labels = {};
        for (int i = 0; i < places.length; i++) place_labels += "%s · %s".printf (places[i].name, place_kind_words (places[i].kind));
        var second = row (14);
        second.valign = Gtk.Align.START;
        Gtk.DropDown? from_drop = null, to_drop = null, found = null;
        if (rec_kind == "counted") {
            to_drop = drop (place_labels, index_of_place (places, rec_to.length > 0 ? rec_to : rec_from), true);
            second.append (field ("Counted at", to_drop));
            found = drop ({ "More than recorded", "Less than recorded" }, rec_more ? 0 : 1);
            second.append (field ("Found", found));
        } else {
            if (kind_takes (rec_kind)) {
                from_drop = drop (place_labels, index_of_place (places, rec_from), true);
                second.append (field (rec_kind == "moved" ? "From" : "Taken from", from_drop));
            }
            if (kind_adds (rec_kind)) {
                int sel = index_of_place (places, rec_to);
                if (rec_kind == "moved" && rec_to.length == 0 && places.length > 1 && sel == index_of_place (places, rec_from)) sel = (sel + 1) % places.length;
                to_drop = drop (place_labels, sel, true);
                second.append (field (rec_kind == "moved" ? "To" : "Put into", to_drop));
            }
        }
        // for which workplace (or what, in words)
        var workplaces = store.active_places ("workplace");
        var canteens = store.active_places ("canteen");
        for (int i = 0; i < canteens.length; i++) workplaces.add (canteens[i]);
        string[] for_labels = { "—" };
        int for_sel = 0;
        for (int i = 0; i < workplaces.length; i++) {
            for_labels += workplaces[i].name;
            if (workplaces[i].id == rec_workplace) for_sel = i + 1;
        }
        Gtk.DropDown? for_drop = null;
        if (rec_kind == "used" || rec_kind == "handed-out" || rec_kind == "made") {
            for_drop = drop (for_labels, for_sel);
            second.append (field (rec_kind == "made" ? "Made by" : rec_kind == "used" ? "Used by" : "Through", for_drop));
        }
        form.append (second);

        var third = row (14);
        third.valign = Gtk.Align.START;
        var purpose = entry (rec_kind == "sent" ? "Which council" : rec_kind == "handed-out" ? "e.g. the district's shops" : "What for (if no workplace says)", "", 260);
        if (rec_kind == "sent" || rec_kind == "handed-out" || rec_kind == "used")
            third.append (field (rec_kind == "sent" ? "Sent to" : "For", purpose));
        var note = entry (rec_kind == "lost" ? "Why: spoilt, broken, missing…" : rec_kind == "counted" ? "What the count found" : "A note (optional)",
                          "", 320);
        third.append (field (rec_kind == "lost" ? "Why" : "Note", note));
        string[] handler_labels = {};
        int h_sel = 0;
        for (int i = 0; i < store.handlers.length; i++) {
            handler_labels += store.handlers[i];
            if (store.handlers[i] == rec_handler) h_sel = i;
        }
        var handler = drop (handler_labels, h_sel);
        third.append (field ("Handled by", handler));
        form.append (third);

        var go_row = row (12);
        var go = Crimson.pill ("Record", true);
        go_row.append (go);
        var hint = caption ("Enter records it and clears the amount for the next one. Ctrl+R comes here from any page.");
        hint.wrap = false;
        go_row.append (hint);
        form.append (go_row);
        col.append (form);

        item_drop.notify["selected"].connect (() => {
            var i = (int) item_drop.selected;
            if (i >= 0 && i < items.length) { rec_item = items[i].id; unit.label = items[i].unit; }
        });

        go.clicked.connect (() => {
            double q;
            if (!parse_quantity (qty.text, out q)) { say ("Type how much, as a number: 40, 2,100 or 12.5.", true); refresh (); return; }
            var e = new Entry ();
            e.kind = rec_kind;
            var i = (int) item_drop.selected;
            e.item = i >= 0 && i < items.length ? items[i].id : "";
            e.quantity = q;
            e.date = date.text.strip ();
            if (rec_kind == "counted") {
                var at = places[(int) to_drop.selected].id;
                rec_more = found.selected == 0;
                if (rec_more) e.to = at; else e.from = at;
                rec_to = at;
            } else {
                if (from_drop != null) e.from = rec_from = places[(int) from_drop.selected].id;
                if (to_drop != null) e.to = rec_to = places[(int) to_drop.selected].id;
            }
            if (for_drop != null && for_drop.selected > 0) e.workplace = workplaces[(int) for_drop.selected - 1].id;
            rec_workplace = e.workplace;
            e.purpose = purpose.text;
            e.note = note.text;
            e.handler = store.handlers[(int) handler.selected];
            rec_handler = e.handler;
            rec_item = e.item;
            rec_date = e.date == today () ? "" : e.date;
            Movement? m = null;
            act (() => { m = store.record (e); }, "");
            if (m != null) { say ("Recorded: %s.".printf (store.describe (m))); refresh (); }
        });
        qty.activate.connect (() => go.clicked ());
        note.activate.connect (() => go.clicked ());
        purpose.activate.connect (() => go.clicked ());
        Idle.add (() => { qty.grab_focus (); return Source.REMOVE; });

        var recent = Crimson.panel ();
        recent.append (Crimson.kicker ("Recorded lately"));
        int shown = 0;
        for (int i = store.movements.length - 1; i >= 0 && shown < 10; i--, shown++) {
            var m = store.movements[i];
            var line = row (10);
            line.append (movement_line (m, false));
            line.get_first_child ().hexpand = true;
            if (store.reversal_of (m.number) == null && m.reverses == 0) {
                var undo = new Gtk.Button.with_label ("Undo");
                undo.add_css_class ("flat");
                undo.valign = Gtk.Align.START;
                undo.tooltip_text = "Records a correction going the other way; the original stays in the history";
                int number = m.number;
                undo.clicked.connect (() => act (() => { store.reverse (number, "Undone: recorded by mistake", rec_handler); },
                                                 "Undone. A correction was recorded; both stay in the history."));
                line.append (undo);
            }
            recent.append (line);
        }
        if (shown == 0) recent.append (Crimson.muted ("Nothing recorded yet."));
        col.append (recent);
        return col;
    }

    private static int index_of_place (GenericArray<Place> places, string id) {
        for (int i = 0; i < places.length; i++) if (places[i].id == id) return i;
        return 0;
    }

    // ── History ──

    private Gtk.Widget history_page () {
        int broken = store.broken_at ();
        var col = page_box ("History", "The ledger", broken == 0
            ? "Every movement, in order. Each is sealed to the one before it (SHA-256), so one changed or removed later shows. %d movements: the chain holds.".printf (store.movements.length)
            : "The chain is broken at movement %d: it was changed or removed after it was recorded. Keep this file as it is and compare it with a backup.".printf (broken));
        if (broken > 0) col.append (Crimson.badge ("Changed after it was recorded", true));

        var items = store.active_items ();
        var places = store.active_places ();
        string[] item_labels = { "Every item" };
        for (int i = 0; i < items.length; i++) item_labels += items[i].name;
        string[] place_labels = { "Every place" };
        for (int i = 0; i < places.length; i++) place_labels += places[i].name;
        string[] period_labels = { "Every period" };
        for (int i = 0; i < store.periods.length; i++)
            period_labels += "Period %d (%s to %s)".printf (store.periods[i].number, day_text (store.periods[i].start), day_text (store.periods[i].end));
        var filters = row (10);
        var item_drop = drop (item_labels, hist_item, true);
        var place_drop = drop (place_labels, hist_place);
        var period_drop = drop (period_labels, hist_period);
        filters.append (item_drop);
        filters.append (place_drop);
        if (store.periods.length > 0) filters.append (period_drop);
        col.append (filters);

        var list = Crimson.panel ();
        col.append (list);
        fill_history (list, items, places);
        item_drop.notify["selected"].connect (() => { hist_item = (int) item_drop.selected; fill_history (list, items, places); });
        place_drop.notify["selected"].connect (() => { hist_place = (int) place_drop.selected; fill_history (list, items, places); });
        period_drop.notify["selected"].connect (() => { hist_period = (int) period_drop.selected; fill_history (list, items, places); });
        col.append (caption ("A mistake is put right by a correction going the other way, with the reason; nothing is changed or deleted. "
            + "Movements are found by item, place and period, never added up by who handled them."));
        return col;
    }

    private void fill_history (Gtk.Box list, GenericArray<Item> items, GenericArray<Place> places) {
        clear (list);
        string it = hist_item > 0 && hist_item <= items.length ? items[hist_item - 1].id : "";
        string pl = hist_place > 0 && hist_place <= places.length ? places[hist_place - 1].id : "";
        int per = hist_period > 0 && hist_period <= store.periods.length ? store.periods[hist_period - 1].number : 0;
        int shown = 0, matching = 0;
        for (int i = store.movements.length - 1; i >= 0; i--) {
            var m = store.movements[i];
            if (it.length > 0 && m.item != it) continue;
            if (pl.length > 0 && m.from != pl && m.to != pl && m.workplace != pl) continue;
            if (per > 0 && m.period != per) continue;
            matching++;
            if (shown < 300) { list.append (movement_line (m, persist || store.path.length == 0)); shown++; }
        }
        if (matching == 0) list.append (Crimson.muted (store.movements.length == 0 ? "Nothing recorded yet." : "Nothing matches these."));
        else if (matching > shown) list.append (caption ("The newest 300 of %d. Choose an item, place or period to see the rest.".printf (matching)));
    }

    // ── Places and items ──

    private Gtk.Widget setup_page () {
        var col = page_box ("Setup", "Places and items", store.items.length == 0
            ? "Add the places you keep things, then the things you keep. Planner's products can be linked by their ids, so a period's figures reach Planner without retyping."
            : "Where things are kept, what's kept, and who handles logistics. Nothing is deleted: a thing or place no longer used is put away, and its history keeps its meaning.");

        // the council, as Planner knows it
        var who = Crimson.panel ();
        who.append (Crimson.kicker ("The council"));
        var wr = row (14);
        var name = entry ("Its name, as Planner knows it", store.council, 260);
        var region = entry ("Its region", store.region, 220);
        wr.append (field ("Name", name));
        wr.append (field ("Region", region));
        var keep = Crimson.pill ("Save");
        keep.valign = Gtk.Align.END;
        keep.clicked.connect (() => act (() => {
            if (name.text.strip ().length == 0) throw new StoreError.REFUSED ("The council needs its name, as Planner knows it.");
            store.council = name.text.strip ();
            store.region = region.text.strip ();
        }, "Saved."));
        name.activate.connect (() => keep.clicked ());
        region.activate.connect (() => keep.clicked ());
        wr.append (keep);
        who.append (wr);
        col.append (who);

        // places
        var pl = Crimson.panel ();
        pl.append (Crimson.kicker ("Places"));
        for (int i = 0; i < store.places.length; i++) {
            var p = store.places[i];
            var r = row (12);
            var n = plain (p.name);
            n.width_request = 240;
            if (p.away) n.add_css_class ("muted");
            r.append (n);
            r.append (Crimson.badge (place_kind_words (p.kind)));
            var sp = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            sp.hexpand = true;
            r.append (sp);
            var b = new Gtk.Button.with_label (p.away ? "Bring back" : "Put away");
            b.add_css_class ("flat");
            b.clicked.connect (() => act (() => { p.away = !p.away; }));
            r.append (b);
            pl.append (r);
        }
        if (store.places.length == 0) pl.append (Crimson.muted ("No places yet: a store, a warehouse, each workplace, a canteen."));
        var add_p = row (10);
        var p_name = entry ("A place, e.g. Main store", "", 260);
        add_p.append (p_name);
        string[] pk = {};
        foreach (var k in PLACE_KINDS) pk += place_kind_words (k);
        var p_kind = drop (pk);
        add_p.append (p_kind);
        var p_go = Crimson.pill ("Add place");
        p_go.clicked.connect (() => act (() => { store.add_place (p_name.text, PLACE_KINDS[p_kind.selected]); }, "Added."));
        p_name.activate.connect (() => p_go.clicked ());
        add_p.append (p_go);
        pl.append (add_p);
        col.append (pl);

        // items
        var its = Crimson.panel ();
        its.append (Crimson.kicker ("Items"));
        var grid = new Gtk.Grid ();
        grid.column_spacing = 22;
        grid.row_spacing = 6;
        string[] heads = { "Item", "Counted in", "Kind", "Planner product", "Hold", "Floor", "" };
        for (int c = 0; c < heads.length; c++) grid.attach (Crimson.kicker (heads[c]), c, 0);
        for (int i = 0; i < store.items.length; i++) {
            var it = store.items[i];
            var n = plain (it.name);
            if (it.away) n.add_css_class ("muted");
            grid.attach (n, 0, i + 1);
            grid.attach (caption (it.unit), 1, i + 1);
            grid.attach (caption (item_kind_words (it.kind)), 2, i + 1);
            grid.attach (caption (it.product.length > 0 ? it.product : "—"), 3, i + 1);
            grid.attach (caption (it.cover > 0 ? "%s periods".printf (quantity_text (it.cover)) : "—"), 4, i + 1);
            grid.attach (caption (it.floor > 0 ? quantity_text (it.floor) : "—"), 5, i + 1);
            var b = new Gtk.Button.with_label (it.away ? "Bring back" : "Put away");
            b.add_css_class ("flat");
            b.clicked.connect (() => act (() => { it.away = !it.away; }));
            grid.attach (b, 6, i + 1);
        }
        if (store.items.length > 0) its.append (grid);
        else its.append (Crimson.muted ("No items yet: the raw materials, finished goods, spare parts and consumables you keep."));
        var add_i = row (10);
        add_i.valign = Gtk.Align.END;
        var i_name = entry ("e.g. Diesel", "", 200);
        var i_unit = entry ("l, t, units…", "", 100);
        string[] ik = {};
        foreach (var k in ITEM_KINDS) ik += item_kind_words (k);
        var i_kind = drop (ik);
        var i_product = entry ("Its id in Planner, if any", "", 180);
        var i_cover = entry ("Periods", "", 90);
        var i_floor = entry ("Below this, short", "", 140);
        add_i.append (field ("Item", i_name));
        add_i.append (field ("Counted in", i_unit));
        add_i.append (field ("Kind", i_kind));
        add_i.append (field ("Planner product", i_product));
        add_i.append (field ("Hold", i_cover));
        add_i.append (field ("Floor", i_floor));
        var i_go = Crimson.pill ("Add item", true);
        i_go.valign = Gtk.Align.END;
        i_go.clicked.connect (() => act (() => {
            double cover = 0, floor = 0;
            if (i_cover.text.strip ().length > 0 && !parse_quantity (i_cover.text, out cover))
                throw new StoreError.REFUSED ("Hold is a number of periods, like 0.5 or 2.");
            if (i_floor.text.strip ().length > 0 && !parse_quantity (i_floor.text, out floor))
                throw new StoreError.REFUSED ("The floor is an amount, like 3,000.");
            store.add_item (i_name.text, i_unit.text, ITEM_KINDS[i_kind.selected], i_product.text, cover, floor);
        }, "Added."));
        i_name.activate.connect (() => i_go.clicked ());
        i_unit.activate.connect (() => i_go.clicked ());
        its.append (add_i);
        its.append (caption ("Hold: how many periods of use to keep (Planner's stock cover, for its products). Floor: below this it's short, whatever the use."));
        col.append (its);

        // handlers
        var hs = Crimson.panel ();
        hs.append (Crimson.kicker ("Who handles logistics"));
        hs.append (Crimson.muted ("As the organisation names them: its logistics team, a store, or the organisation itself. Each movement names one. Nothing is ever added up by handler."));
        var hr = new Gtk.FlowBox ();
        hr.selection_mode = Gtk.SelectionMode.NONE;
        hr.max_children_per_line = 6;
        for (int i = 0; i < store.handlers.length; i++) hr.append (Crimson.badge (store.handlers[i]));
        hs.append (hr);
        var add_h = row (10);
        var h_name = entry ("e.g. Logistics team", "", 260);
        add_h.append (h_name);
        var h_go = Crimson.pill ("Add");
        h_go.clicked.connect (() => act (() => { store.add_handler (h_name.text); }, "Added."));
        h_name.activate.connect (() => h_go.clicked ());
        add_h.append (h_go);
        hs.append (add_h);
        col.append (hs);

        // periods
        var ps = Crimson.panel ();
        ps.append (Crimson.kicker ("Periods"));
        if (store.periods.length > 0) {
            var first = store.periods[0];
            var last = store.periods[store.periods.length - 1];
            ps.append (plain ("%d periods, from %s to %s.".printf (store.periods.length, day_text (first.start), day_text (last.end))));
            ps.append (caption ("Periods follow Planner's calendar, so every council's period is the same weeks."));
        } else if (store.movements.length > 0) {
            ps.append (Crimson.muted ("No calendar: movements are kept by their dates. Periods come from Planner's plan file, which will carry the calendar."));
        } else {
            ps.append (Crimson.muted ("Periods come from Planner's plan file, so every council's period 5 is the same weeks. Until Planner's file carries its calendar, set the same one Planner uses here, before the first movement."));
            var cr = row (10);
            var first_day = entry ("First day, 2026-07-01", "", 200);
            var days = entry ("Days in each", "30", 120);
            var count = entry ("How many", "12", 100);
            cr.append (first_day);
            cr.append (days);
            cr.append (count);
            var set = Crimson.pill ("Set the calendar");
            set.clicked.connect (() => act (() => {
                store.set_calendar (first_day.text.strip (), int.parse (days.text), int.parse (count.text));
            }, "Set."));
            cr.append (set);
            ps.append (cr);
        }
        col.append (ps);
        return col;
    }

    // ── open or start a council ──

    private Gtk.Widget councils_page () {
        var col = page_box ("Councils", "Open or start one", "Each council's resources are one file in %s, in an open JSON format: its places, items and every movement.".printf (folder ()));
        var p = Crimson.panel ();
        p.append (Crimson.kicker ("A new council"));
        var r = row ();
        var name = entry ("Its name, as Planner knows it, e.g. Ashford", "", 320);
        r.append (name);
        var region = entry ("Its region", "", 200);
        r.append (region);
        var create = Crimson.pill ("Start it", true);
        create.clicked.connect (() => {
            var n = name.text.strip ();
            if (n.length == 0) { say ("Give it its name first, as Planner knows it.", true); refresh (); return; }
            var fresh = new Store (n);
            fresh.region = region.text.strip ();
            fresh.path = Path.build_filename (folder (), file_stem (n) + ".resources.json");
            if (FileUtils.test (fresh.path, FileTest.EXISTS)) { say ("There's already a file for %s here. Open it below.".printf (n), true); refresh (); return; }
            store = fresh;
            persist = true;
            save ();
            remember (fresh.path);
            say ("Started. Add the places you keep things, then the things you keep.");
            show_page ("setup");
        });
        name.activate.connect (() => create.clicked ());
        r.append (create);
        p.append (r);
        col.append (p);

        var list = Crimson.panel ();
        list.append (Crimson.kicker ("In %s".printf (folder ())));
        int n = 0;
        try {
            var d = Dir.open (folder ());
            string? f;
            while ((f = d.read_name ()) != null) {
                if (!f.has_suffix (".resources.json")) continue;
                n++;
                var path = Path.build_filename (folder (), f);
                var b = Crimson.nav (f.replace (".resources.json", ""));
                b.clicked.connect (() => {
                    try {
                        store = Store.load (path);
                        persist = true;
                        remember (path);
                        selected = "";
                        show_page ("stock");
                    } catch (Error e) { say ("Couldn't open it: " + e.message, true); refresh (); }
                });
                list.append (b);
            }
        } catch (Error e) { }
        if (n == 0) list.append (Crimson.muted ("None yet."));
        col.append (list);
        return col;
    }
}

}
