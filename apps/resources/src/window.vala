// SPDX-License-Identifier: GPL-3.0-or-later
// Resources' window: a sidebar of places (as Council's and Planner's) and a page for each. Step 1 of
// RESOURCES-PLAN.md: Stock (and an item's own page), Record, History (the ledger), Places and items, and opening or
// starting a council's file. Nothing here is totalled by handler (PRINCIPLES.md, 12).
namespace Resources {

public class ResourcesWindow : Gtk.ApplicationWindow {
    private Store store;
    private Crimson.Core.RecentDocuments preferences;
    private bool persist;
    private string page = "stock";
    private string selected = "";
    private string message = "";
    private bool message_bad;

    private Gtk.Box nav = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Box nav_foot = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Label council_name = new Gtk.Label ("");
    private Exchange.SaveWarning save_warning = new Exchange.SaveWarning ("crimson-resources");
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
    // the request a receipt is recorded against ("" for none), and the item an "Ask for more" starts from
    private string rec_request = "";
    private string req_item = "";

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

    public ResourcesWindow (Gtk.Application app, Store store, bool persist, Crimson.Core.RecentDocuments preferences) {
        Object (application: app, title: "Resources");
        this.store = store;
        this.persist = persist;
        this.preferences = preferences;
        set_default_size (1240, 860);
        Crimson.glass_window (this);   // DESIGN.md, "Glass"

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
        save_warning.retry.connect (() => { save (); });
        save_warning.copy_requested.connect (() => {
            try {
                store.save_copy (folder ());
                preferences.remember_document (store.path);
                save_warning.recovery.finished ();
                save_warning.visible = false;
                say ("Saved a separate copy. Further edits will go to the copy.");
                refresh ();
            } catch (Error e) { save_warning.failed (e); }
        });
        save_warning.review_requested.connect (() => {
            save_warning.resolve.begin (this, (out destination, out edits) => {
                destination = store.path;
                edits = store.to_json ();
                return store.working;
            }, (text) => {
                var record = Store.from_json (text);
                return "%s · %u items · %u movements · %u requests".printf (
                    record.council, record.items.length, record.movements.length, record.requests.length);
            });
        });
        save_warning.replaced.connect ((backup) => {
            say ("Saved your edits. The previous file is beside it as " + backup);
            refresh ();
        });
        foot.append (save_warning);
        close_request.connect (() => { save_warning.recovery.leave (); return false; });
        side.append (foot);

        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.hexpand = true;
        scroll.vexpand = true;
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        Crimson.on_glass (side);
        root.append (side);
        root.append (Crimson.deck_sheet (scroll, "beside"));
        child = root;

        // Ctrl+R: record something, from anywhere
        var keys = new Gtk.ShortcutController ();
        keys.scope = Gtk.ShortcutScope.GLOBAL;
        keys.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string ("<Control>r"),
            new Gtk.CallbackAction (() => { show_page ("record"); return true; })));
        add_controller (keys);

        show_page (store.items.length == 0 && store.places.length == 0 ? "setup" : "overview");
    }

    private const string[] PLACES = { "overview", "Overview", "stock", "Stock", "record", "Record", "equipment", "Equipment", "requests", "Requests", "periods", "Periods" };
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
        if (id == "equipment" && sel.length > 0) { eq_open = sel; eq_parts_reset (); }
        build_nav ();
        Gtk.Widget content;
        switch (id) {
        case "item": content = item_page (); break;
        case "stock": content = stock_page (); break;
        case "count": content = count_page (); break;
        case "equipment": content = equipment_page (); break;
        case "record": content = record_page (); break;
        case "history": content = history_page (); break;
        case "setup": content = setup_page (); break;
        case "councils": content = councils_page (); break;
        case "periods": content = periods_page (); break;
        case "requests": content = requests_page (); break;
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

    private bool save () {
        if (!persist) return true;
        try {
            store.save (save_warning.recovery);
            save_warning.visible = false;
            return true;
        } catch (Error e) {
            save_warning.failed (e);
            return false;
        }
    }

    private delegate void Act () throws Error;

    /// An action that changes the file: done, saved, the page shown again; a refusal said plainly.
    private bool act (Act a, string done = "") {
        message = "";
        bool ok = true;
        try {
            a ();
            ok = save ();
            if (ok && done.length > 0) say (done);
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
        if (message.length > 90) {
            // a longer message (a closing, a plan followed) reads as a sentence in a panel, not a squeezed pill
            var p = Crimson.panel (Gtk.Orientation.HORIZONTAL, 12);
            if (message_bad) {
                var b = Crimson.badge ("Not done", true);
                b.valign = Gtk.Align.START;
                p.append (b);
            }
            var l = plain (message);
            l.hexpand = true;
            p.append (l);
            col.append (p);
            message = "";
        } else if (message.length > 0) {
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
        for (int i = 0; i < store.movements.length; i++) if (cur > 0 && store.period_of (store.movements[i].date) == cur) this_period++;
        string moves_label = "Movements";
        if (cur > 0) moves_label = "Movements, period %d".printf (cur);
        col.append (Crimson.lcd ({ "Kinds of things", "Short", "More than needed", "Upkeep due", moves_label },
                                 { "%d".printf (items.length), "%d".printf (shorts), "%d".printf (surplus),
                                   "%d".printf (upkeep_due (store, now).length), "%d".printf (cur > 0 ? this_period : store.movements.length) }));

        var p = Crimson.panel ();
        p.append (Crimson.kicker ("Needs attention"));
        for (int i = 0; i < needs.length; i++) {
            var a = needs[i];
            var r = row (12);
            string word = attention_word (a.kind);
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
                var more = flat ("Ask for more…");
                more.clicked.connect (() => { req_item = item_id; show_page ("requests"); });
                r.append (more);
                break;
            case "request":
                var got = flat ("Record what came in");
                got.clicked.connect (() => receive_against (item_id));
                r.append (got);
                break;
            case "ask":
                var send = flat ("See requests");
                send.clicked.connect (() => show_page ("requests"));
                r.append (send);
                break;
            case "count":
                var count = flat ("Count the stock…");
                count.clicked.connect (() => start_count ());
                r.append (count);
                break;
            case "upkeep":
                var up = flat ("Record upkeep…");
                up.clicked.connect (() => show_page ("equipment", "upkeep:" + item_id));
                r.append (up);
                break;
            case "out":
            case "repair":
                var cond = flat ("Back in service…");
                cond.clicked.connect (() => show_page ("equipment", "cond:" + item_id));
                r.append (cond);
                break;
            case "capacity":
                var cap = flat ("State the capacity…");
                cap.clicked.connect (() => show_page ("equipment", "capacity"));
                r.append (cap);
                break;
            case "close":
                var close = flat ("Close period %s…".printf (item_id));
                close.clicked.connect (() => { per_shown = int.parse (item_id); show_page ("periods"); });
                r.append (close);
                break;
            case "quota":
                var q = flat ("See the quotas");
                q.clicked.connect (() => show_page ("periods"));
                r.append (q);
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


    private static string attention_word (string kind) {
        switch (kind) {
        case "short": return "Short";
        case "count": return "Count due";
        case "chain": return "Changed";
        case "out": return "Out of service";
        case "repair": return "Needs repair";
        case "upkeep": return "Upkeep due";
        case "capacity": return "Capacity";
        case "close": return "Ready to close";
        case "quota": return "Quota";
        case "request": return "Still to come";
        case "ask": return "Not sent";
        default: return "More than needed";
        }
    }

    // ── Equipment ──

    // which machine's form is open ("upkeep:E3", "cond:E3", "log:E3", "counter:E3", or "capacity"), and an upkeep's parts
    private string eq_open = "";
    // what was just done to a machine, said beside it (its form is often far down the page from the page's message)
    private string eq_said_on = "";
    private string eq_said = "";
    private GenericArray<string> part_item = new GenericArray<string> ();
    private GenericArray<string> part_qty = new GenericArray<string> ();
    private GenericArray<string> part_from = new GenericArray<string> ();

    private void eq_parts_reset () {
        part_item = new GenericArray<string> ();
        part_qty = new GenericArray<string> ();
        part_from = new GenericArray<string> ();
    }

    private void open_form (string key) {
        eq_open = eq_open == key ? "" : key;
        eq_parts_reset ();
        refresh ();
    }

    /// For the pictures CI draws: Spinning frame 2's upkeep being recorded, with a part.
    public void sample_upkeep () {
        string id = "";
        for (int i = 0; i < store.machines.length; i++) if (store.machines[i].name == "Spinning frame 2") id = store.machines[i].id;
        show_page ("equipment", "upkeep:" + id);
        for (int i = 0; i < store.items.length; i++)
            if (store.items[i].name == "Lubricating oil") {
                part_item.add (store.items[i].id);
                part_qty.add ("2");
                part_from.add (store.places.length > 0 ? store.places[0].id : "");
            }
        refresh ();
        scroll_to (0.62);
    }

    private Gtk.Widget equipment_page () {
        var now = today ();
        var ms = active_machines (store);
        int out_n = 0, repair_n = 0;
        for (int i = 0; i < ms.length; i++) {
            if (ms[i].condition == "out") out_n++;
            else if (ms[i].condition == "repair") repair_n++;
        }
        var due = upkeep_due (store, now);
        string headline;
        if (ms.length == 0) headline = "No equipment yet";
        else if (due.length == 1) headline = "Upkeep is due on 1 machine";
        else if (due.length > 1) headline = "Upkeep is due on %d machines".printf (due.length);
        else if (out_n == 1) headline = "1 machine is out of service";
        else if (out_n > 1) headline = "%d machines are out of service".printf (out_n);
        else headline = "Everything is working";
        var places = new GenericArray<string> ();
        for (int i = 0; i < ms.length; i++) {
            bool seen = false;
            for (int k = 0; k < places.length; k++) if (places[k] == ms[i].place) seen = true;
            if (!seen) places.add (ms[i].place);
        }
        var about = new StringBuilder ();
        if (ms.length > 0) {
            about.append (ms.length == 1 ? "1 machine" : "%d machines".printf (ms.length));
            about.append (places.length == 1 ? " at 1 place." : " at %d places.".printf (places.length));
            if (out_n > 0) about.append (out_n == 1 ? " 1 is out of service" : " %d are out of service".printf (out_n));
            if (out_n > 0 && repair_n > 0) about.append (" and");
            if (repair_n > 0) about.append (repair_n == 1 ? " 1 needs repair" : " %d need repair".printf (repair_n));
            if (out_n > 0 || repair_n > 0) about.append (".");
            about.append (" Upkeep is due on a machine, not on a person.");
        } else {
            about.append ("The machines the workplaces make things with: what each makes, its condition, and its upkeep. Capacity for Planner is worked out from them as a guide.");
        }
        var col = page_box ("Equipment", headline, about.str);

        string accent_for = due.length > 0 ? due[0].id : "";
        for (int p = 0; p < places.length; p++) {
            var panel = Crimson.panel ();
            panel.append (Crimson.kicker (store.place_name (places[p])));
            for (int i = 0; i < ms.length; i++)
                if (ms[i].place == places[p]) panel.append (machine_block (ms[i], now, ms[i].id == accent_for));
            col.append (panel);
        }

        col.append (capacity_panel (now));
        col.append (add_machine_panel ());
        if (eq_open == "capacity") scroll_to (0.75);
        return col;
    }

    private Gtk.Widget machine_block (Machine m, string now, bool accent) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        box.margin_bottom = 6;
        var top = row (12);
        var name = plain (m.name, true);
        name.wrap = false;
        top.append (name);
        if (m.kind.length > 0) {
            var k = caption (m.kind);
            k.wrap = false;
            top.append (k);
        }
        if (m.condition != "working") {
            string word = condition_words (m.condition);
            if (m.since.length > 0) word += " since " + day_text (m.since, now);
            top.append (Crimson.badge (word));
        }
        var u = upkeep (m, now);
        if (u.due) top.append (Crimson.badge ("Upkeep due"));
        var sp = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        sp.hexpand = true;
        top.append (sp);
        var up = accent ? Crimson.pill ("Record upkeep…", true) : flat ("Record upkeep…");
        up.valign = Gtk.Align.CENTER;
        up.clicked.connect (() => open_form ("upkeep:" + m.id));
        top.append (up);
        var cond = flat (m.condition == "working" ? "Report a fault…" : "Condition…");
        cond.clicked.connect (() => open_form ("cond:" + m.id));
        top.append (cond);
        if (m.has_counter ()) {
            var ctr = flat ("Counter…");
            ctr.clicked.connect (() => open_form ("counter:" + m.id));
            top.append (ctr);
        }
        var lg = flat ("Log");
        lg.clicked.connect (() => open_form ("log:" + m.id));
        top.append (lg);
        box.append (top);

        var what = new StringBuilder ();
        if (m.makes.length > 0) {
            var it = store.item (m.makes);
            what.append ("Makes %s: %s a period at full use".printf (it != null ? it.name : "?", amount (m.makes, m.output)));
            double share = upkeep_share (m);
            if (share > 0) what.append (", about %s after upkeep".printf (quantity_text (Math.rint (m.output * (1 - share)))));
            if (m.condition == "out") what.append (". Out of service, it makes none");
            what.append (". ");
        }
        string up_text = u.text.substring (0, 1).up () + u.text.substring (1);
        what.append (up_text + ".");
        if (m.has_counter ()) what.append (" Counter: %s hours.".printf (quantity_text (m.hours)));
        var line = caption (what.str);
        line.add_css_class ("muted");
        box.append (line);

        if (eq_said_on == m.id && eq_said.length > 0) {
            var said = new Gtk.Label (eq_said);
            said.add_css_class ("status");
            said.halign = Gtk.Align.START;
            said.wrap = true;
            box.append (said);
            eq_said_on = "";
        }
        if (eq_open == "upkeep:" + m.id) box.append (upkeep_form (m));
        else if (eq_open == "cond:" + m.id) box.append (condition_form (m));
        else if (eq_open == "counter:" + m.id) box.append (counter_form (m));
        else if (eq_open == "log:" + m.id) box.append (log_view (m, now));
        return box;
    }

    private Gtk.Box form_box () {
        var f = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        f.add_css_class ("card");
        f.margin_top = 4;
        f.margin_start = 12;
        return f;
    }

    private Gtk.Widget upkeep_form (Machine m) {
        var f = form_box ();
        f.margin_top = 6;
        var r1 = row (14);
        r1.valign = Gtk.Align.START;
        var what = entry ("e.g. bearings changed, oil topped up", "", 360);
        r1.append (field ("What was done", what));
        var date = entry ("2026-12-15", today (), 130);
        r1.append (field ("Date", date));
        Gtk.Entry? hours = null;
        if (m.has_counter ()) {
            hours = entry ("Hours", quantity_text (m.hours).replace (",", ""), 120);
            r1.append (field ("Counter now", hours));
        }
        f.append (r1);

        // parts used: each a `used` movement for the machine's workplace
        f.append (Crimson.kicker ("Parts used"));
        var items = store.active_items ();
        var places = store.active_places ();
        string[] item_labels = {};
        for (int i = 0; i < items.length; i++) item_labels += "%s (%s)".printf (items[i].name, items[i].unit);
        string[] place_labels = {};
        for (int i = 0; i < places.length; i++) place_labels += places[i].name;
        var drops_item = new GenericArray<Gtk.DropDown> ();
        var drops_from = new GenericArray<Gtk.DropDown> ();
        var qtys = new GenericArray<Gtk.Entry> ();
        for (int k = 0; k < part_item.length; k++) {
            var pr = row (10);
            int isel = 0, psel = 0;
            for (int i = 0; i < items.length; i++) if (items[i].id == part_item[k]) isel = i;
            for (int i = 0; i < places.length; i++) if (places[i].id == part_from[k]) psel = i;
            var di = drop (item_labels, isel, true);
            di.width_request = 260;
            var q = entry ("How much", part_qty[k], 110);
            var df = drop (place_labels, psel);
            int index = k;
            di.notify["selected"].connect (() => { part_item[index] = items[(int) di.selected].id; });
            df.notify["selected"].connect (() => { part_from[index] = places[(int) df.selected].id; });
            q.changed.connect (() => { part_qty[index] = q.text; });
            pr.append (di);
            pr.append (q);
            pr.append (caption ("from"));
            pr.append (df);
            var rm = flat ("Remove");
            rm.clicked.connect (() => { part_item.remove_index (index); part_qty.remove_index (index); part_from.remove_index (index); refresh (); });
            pr.append (rm);
            f.append (pr);
            drops_item.add (di);
            drops_from.add (df);
            qtys.add (q);
        }
        var add_part = flat ("Add a part");
        add_part.halign = Gtk.Align.START;
        add_part.clicked.connect (() => {
            // the first spare part, from the first store that holds it
            string first = items.length > 0 ? items[0].id : "";
            for (int i = 0; i < items.length; i++) if (items[i].kind == "part") { first = items[i].id; break; }
            string from = places.length > 0 ? places[0].id : "";
            var held = store.where (first);
            if (held.length > 0) from = held[0].id;
            part_item.add (first);
            part_qty.add ("");
            part_from.add (from);
            refresh ();
        });
        f.append (add_part);

        Gtk.CheckButton? fixed = null;
        if (m.condition != "working") {
            fixed = new Gtk.CheckButton.with_label ("It's working again");
            fixed.active = true;
            f.append (fixed);
        }
        var go_row = row (10);
        var go = Crimson.pill ("Record the upkeep");
        go.clicked.connect (() => {
            var parts = new GenericArray<PartUse> ();
            for (int k = 0; k < part_item.length; k++) {
                double q;
                if (!parse_quantity (part_qty[k], out q)) {
                    say ("Type how much %s was used, as a number.".printf (store.item_name (part_item[k])), true);
                    refresh ();
                    return;
                }
                parts.add (new PartUse (part_item[k], q, part_from[k]));
            }
            double h = -1;
            if (hours != null && hours.text.strip ().length > 0 && !parse_quantity (hours.text, out h)) {
                say ("Type the counter's reading as a number of hours.", true);
                refresh ();
                return;
            }
            bool back = fixed != null && fixed.active;
            var done_text = "Upkeep recorded%s.".printf (parts.length > 0 ? ", and the parts used are in the ledger" : "");
            if (act (() => { record_upkeep (store, m, date.text.strip (), what.text, parts, h, rec_handler, back); })) {
                eq_open = "";
                eq_parts_reset ();
                eq_said_on = m.id;
                eq_said = done_text;
                refresh ();
            }
        });
        what.activate.connect (() => go.clicked ());
        go_row.append (go);
        var cancel = flat ("Cancel");
        cancel.clicked.connect (() => open_form (""));
        go_row.append (cancel);
        f.append (go_row);
        Idle.add (() => { what.grab_focus (); return Source.REMOVE; });
        return f;
    }

    private Gtk.Widget condition_form (Machine m) {
        var f = form_box ();
        var r = row (14);
        r.valign = Gtk.Align.START;
        int sel = 0;
        for (int i = 0; i < CONDITIONS.length; i++) if (CONDITIONS[i] == m.condition) sel = i;
        if (sel == 0) sel = 1;          // a working machine: a fault is what's being reported
        else sel = 0;                   // one that isn't: back in service is the likely change
        var cond = drop ({ condition_words ("working"), condition_words ("repair"), condition_words ("out") }, sel);
        r.append (field ("Now", cond));
        var date = entry ("2026-12-15", today (), 130);
        r.append (field ("Since", date));
        var note = entry ("What's wrong (or what put it right)", "", 360);
        r.append (field ("Note", note));
        f.append (r);
        if (m.makes.length > 0 && m.condition != "out") {
            var it = store.item (m.makes);
            f.append (caption ("Out of service, it makes none: about %s %s of %s a period less.".printf (
                quantity_text (Math.rint (machine_capacity (m))), it != null ? it.unit : "", it != null ? it.name : "")));
        }
        var go_row = row (10);
        var go = Crimson.pill ("Save");
        go.clicked.connect (() => {
            var c = CONDITIONS[cond.selected];
            var done_text = "Now: %s.".printf (condition_words (c).down ());
            if (act (() => { set_condition (store, m, c, date.text.strip (), note.text); })) {
                eq_open = "";
                eq_said_on = m.id;
                eq_said = done_text;
                refresh ();
            }
        });
        note.activate.connect (() => go.clicked ());
        go_row.append (go);
        var cancel = flat ("Cancel");
        cancel.clicked.connect (() => open_form (""));
        go_row.append (cancel);
        f.append (go_row);
        return f;
    }

    private Gtk.Widget counter_form (Machine m) {
        var f = form_box ();
        var r = row (10);
        var h = entry ("Hours", "", 130);
        r.append (field ("Counter now", h));
        var date = entry ("2026-12-15", today (), 130);
        r.append (field ("Read on", date));
        var go = Crimson.pill ("Record the reading");
        go.valign = Gtk.Align.END;
        go.clicked.connect (() => {
            double v;
            if (!parse_quantity (h.text, out v)) { say ("Type the reading as a number of hours.", true); refresh (); return; }
            if (act (() => { record_reading (store, m, v, date.text.strip ()); })) {
                eq_open = "";
                eq_said_on = m.id;
                eq_said = "Reading recorded.";
                refresh ();
            }
        });
        h.activate.connect (() => go.clicked ());
        r.append (go);
        f.append (r);
        f.append (caption ("Last reading %s hours; upkeep every %s hours of running.".printf (quantity_text (m.hours), quantity_text (m.every_hours))));
        Idle.add (() => { h.grab_focus (); return Source.REMOVE; });
        return f;
    }

    private Gtk.Widget log_view (Machine m, string now) {
        var f = form_box ();
        if (m.log.length == 0) f.append (Crimson.muted ("Nothing in its log yet."));
        for (int i = m.log.length - 1; i >= 0; i--) {
            var e = m.log[i];
            var r = row (12);
            var d = caption (day_text (e.date, now));
            d.width_request = 92;
            r.append (d);
            string kind;
            switch (e.kind) {
            case "upkeep": kind = "Upkeep"; break;
            case "fault": kind = "Needs repair"; break;
            case "out": kind = "Out of service"; break;
            case "back": kind = "Back in service"; break;
            default: kind = "Counter"; break;
            }
            r.append (Crimson.badge (kind));
            var text = new StringBuilder (e.what);
            if (e.hours >= 0) text.append (" (%s hours)".printf (quantity_text (e.hours)));
            for (int k = 0; k < e.parts.length; k++) {
                var mv = store.movement (e.parts[k]);
                if (mv != null) text.append ("%s%s %s".printf (k == 0 ? ". Parts: " : ", ", quantity_text (mv.quantity), store.item_name (mv.item)));
            }
            var l = plain (text.str);
            l.hexpand = true;
            r.append (l);
            f.append (r);
        }
        return f;
    }

    private Gtk.Widget capacity_panel (string now) {
        int cur = store.current_period (now);
        var p = Crimson.panel ();
        p.append (Crimson.kicker (cur > 0 ? "Capacity for Planner, period %d".printf (cur) : "Capacity for Planner"));
        p.append (Crimson.muted ("What the council states it can make in a period, product by product. The equipment's figure is the guide: the working machines' output less their upkeep. Many limits aren't machines, so a figure far from it needs its reason. A statement holds for the periods after it until another is made."));
        var products = capacity_products (store);
        if (products.length == 0) {
            p.append (caption ("Nothing here is linked to Planner's products and made by a machine yet. Link an item to its product in Places and items, then add the machine that makes it."));
            return p;
        }
        var grid = new Gtk.Grid ();
        grid.column_spacing = 18;
        grid.row_spacing = 8;
        string[] heads = { "Product", "Stated", "The equipment", "State from now", "Reason" };
        for (int c = 0; c < heads.length; c++) grid.attach (Crimson.kicker (heads[c]), c, 0);
        for (int i = 0; i < products.length; i++) {
            var prod = products[i];
            var unit = product_unit (store, prod);
            var st = stated (store, prod, cur > 0 ? cur : int.MAX);
            double can = equipment_capacity (store, prod);
            grid.attach (plain (product_name (store, prod)), 0, i + 1);
            var sl = plain (st != null ? "%s %s".printf (quantity_text (st.amount), unit) : "—");
            sl.wrap = false;
            if (st != null && st.reason.length > 0) sl.tooltip_text = st.reason;
            grid.attach (sl, 1, i + 1);
            var ms = machines_for (store, prod);
            int working = 0;
            for (int k = 0; k < ms.length; k++) if (ms[k].condition != "out") working++;
            var guide = new StringBuilder ("%s %s".printf (quantity_text (Math.rint (can)), unit));
            if (working < ms.length) guide.append (", %d of %d machines working".printf (working, ms.length));
            var gbox = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            gbox.valign = Gtk.Align.CENTER;
            var gl = caption (guide.str);
            gbox.append (gl);
            if (st != null && st.amount > can * 1.001 && ms.length > 0) gbox.append (Crimson.badge ("Above the equipment"));
            grid.attach (gbox, 2, i + 1);
            var amount_e = entry ("Amount", st != null ? quantity_text (st.amount).replace (",", "") : "", 110);
            grid.attach (amount_e, 3, i + 1);
            var reason = entry ("Why, if it differs", st != null ? st.reason : "", 240);
            grid.attach (reason, 4, i + 1);
            var go = flat ("State it");
            go.clicked.connect (() => {
                double v;
                if (!parse_quantity (amount_e.text, out v)) { say ("Type the capacity as a number.", true); refresh (); return; }
                act (() => { state_capacity (store, prod, cur > 0 ? cur : 1, v, reason.text); },
                     "Stated: %s %s of %s a period%s.".printf (quantity_text (v), unit, product_name (store, prod),
                                                               cur > 0 ? ", from period %d".printf (cur) : ""));
            });
            amount_e.activate.connect (() => go.clicked ());
            reason.activate.connect (() => go.clicked ());
            grid.attach (go, 5, i + 1);
        }
        p.append (grid);
        return p;
    }

    private Gtk.Widget add_machine_panel () {
        var p = Crimson.panel ();
        p.append (Crimson.kicker ("Add a machine"));
        var places = store.active_places ();
        var items = store.active_items ();
        if (places.length == 0) {
            p.append (Crimson.muted ("Add the workplaces first, in Places and items."));
            return p;
        }
        var r1 = row (12);
        r1.valign = Gtk.Align.START;
        var name = entry ("e.g. Lathe 3", "", 180);
        r1.append (field ("Name", name));
        var kind = entry ("e.g. Lathe", "", 140);
        r1.append (field ("Kind", kind));
        string[] place_labels = {};
        int psel = 0;
        for (int i = 0; i < places.length; i++) {
            place_labels += places[i].name;
            if (psel == 0 && places[i].kind == "workplace") psel = i;
        }
        var place = drop (place_labels, psel);
        r1.append (field ("Kept at", place));
        string[] item_labels = { "Nothing counted" };
        for (int i = 0; i < items.length; i++) item_labels += items[i].name;
        var makes = drop (item_labels, 0, true);
        r1.append (field ("Makes", makes));
        var output = entry ("At full use", "", 110);
        r1.append (field ("A period", output));
        p.append (r1);
        var r2 = row (12);
        r2.valign = Gtk.Align.START;
        var every = entry ("e.g. 60", "", 90);
        r2.append (field ("Upkeep every", every));
        var per = drop ({ "days", "hours of running" });
        r2.append (field ("Of", per));
        var takes = entry ("Days", "", 90);
        r2.append (field ("Each takes", takes));
        var counter = entry ("Hours now", "", 110);
        r2.append (field ("Its counter", counter));
        var go = Crimson.pill ("Add machine");
        go.valign = Gtk.Align.END;
        go.clicked.connect (() => act (() => {
            double out_v = 0, every_v = 0, takes_v = 0, hours_v = -1;
            if (output.text.strip ().length > 0 && !parse_quantity (output.text, out out_v)) throw new StoreError.REFUSED ("Type how much it makes as a number.");
            if (every.text.strip ().length > 0 && !parse_quantity (every.text, out every_v)) throw new StoreError.REFUSED ("Type how often its upkeep is as a number.");
            if (takes.text.strip ().length > 0 && !parse_quantity (takes.text, out takes_v)) throw new StoreError.REFUSED ("Type how many days an upkeep takes.");
            if (counter.text.strip ().length > 0 && !parse_quantity (counter.text, out hours_v)) throw new StoreError.REFUSED ("Type the counter's reading as a number.");
            string item_id = makes.selected > 0 ? items[(int) makes.selected - 1].id : "";
            bool by_hours = per.selected == 1;
            add_machine (store, name.text, places[(int) place.selected].id, kind.text, item_id, out_v,
                         by_hours ? 0 : (int) Math.rint (every_v), by_hours ? every_v : 0, takes_v, hours_v);
        }, "Added."));
        name.activate.connect (() => go.clicked ());
        r2.append (go);
        p.append (r2);
        return p;
    }

    // ── Periods ──

    // the period shown, the closing being confirmed, and what was said about the last closing
    private int per_shown = 0;
    private bool per_confirm = false;
    private string per_handler = "";

    /// Where a closed period's files are written for the planners.
    public static string outbox () { return Path.build_filename (folder (), "To Planner"); }

    /// The example's closing, as CI draws it: period 5 being closed, or closed.
    public void sample_close (bool done) {
        per_shown = 5;
        if (done) {
            try {
                var c = close_period (store, 5, "Logistics team");
                if (persist) {
                    if (save ()) send_files (c);
                    show_page ("periods");
                    return;
                }
                say ("Period 5 is closed in this example. Nothing is written or signed, as the example isn't saved.");
            } catch (StoreError e) { say (e.message, true); }
        } else per_confirm = true;
        show_page ("periods");
    }

    private Gtk.Widget periods_page () {
        var now = today ();
        int cur = store.current_period (now);
        int ready = next_to_close (store, now);
        if (per_shown == 0 || store.period (per_shown) == null) {
            per_shown = ready > 0 ? ready : cur;
            if (per_shown == 0 && store.periods.length > 0) per_shown = store.periods[0].number;
        }
        string headline;
        if (store.periods.length == 0) headline = "No period calendar yet";
        else if (ready > 0) headline = "Period %d is ready to close".printf (ready);
        else if (cur > 0) headline = "Period %d · %s".printf (cur, period_status (store, cur, now).replace ("Open · ", ""));
        else headline = "Periods";
        var col = page_box ("Periods", headline,
            "When a period is over, it's closed: what was made, handed out, held and lost, what the council can make, and the requests Council agreed, are written as files for Planner and signed with your key. Nothing more can be recorded in a closed period.");

        // the plan file this council follows
        var plan = Crimson.panel ();
        plan.append (Crimson.kicker ("The plan"));
        if (store.plan_products.length == 0)
            plan.append (Crimson.muted ("Follow the planners' plan file to take its products and its period calendar, so this council's periods are the same weeks as everyone's."));
        else {
            var line = new StringBuilder ("Following the plan %s".printf (Path.get_basename (store.plan_file)));
            if (store.region.length > 0) line.append (" (%s)".printf (store.region));
            line.append (": %d products".printf (store.plan_products.length));
            if (store.periods.length > 0)
                line.append (", periods of %d days from %s".printf (period_days (store, store.periods[0].number), day_text (store.periods[0].start, now)));
            plan.append (plain (line.str + "."));
        }
        var follow = Crimson.pill (store.plan_products.length == 0 ? "Follow a plan file…" : "Follow the plan file again…");
        follow.halign = Gtk.Align.START;
        follow.clicked.connect (() => choose_plan ());
        var history = Crimson.pill ("Import history");
        history.clicked.connect (() => Exchange.show_history.begin (this, store.imports));
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.append (follow);
        actions.append (history);
        plan.append (actions);
        col.append (plan);

        if (store.periods.length == 0) return col;

        // every period, with where it stands
        var list = Crimson.panel ();
        list.append (Crimson.kicker ("Periods"));
        var grid = new Gtk.Grid ();
        grid.column_spacing = 28;
        grid.row_spacing = 2;
        int gr = 0;
        for (int i = 0; i < store.periods.length; i++) {
            var p = store.periods[i];
            if (p.start > now && p.number > cur + 1) continue;
            var name = plain ("Period %d".printf (p.number), p.number == per_shown);
            name.wrap = false;
            name.valign = Gtk.Align.CENTER;
            grid.attach (name, 0, gr);
            var dates = caption ("%s – %s".printf (day_text (p.start, now), day_text (p.end, now)));
            dates.wrap = false;
            dates.valign = Gtk.Align.CENTER;
            grid.attach (dates, 1, gr);
            var status = caption (period_status (store, p.number, now));
            status.wrap = false;
            status.hexpand = true;
            status.valign = Gtk.Align.CENTER;
            grid.attach (status, 2, gr);
            var see = flat (p.number == per_shown ? "Shown below" : "Show");
            see.sensitive = p.number != per_shown;
            int n = p.number;
            see.clicked.connect (() => { per_shown = n; per_confirm = false; refresh (); });
            grid.attach (see, 3, gr);
            gr++;
        }
        list.append (grid);
        col.append (list);

        col.append (period_panel (per_shown, now));
        col.append (quotas_panel (now));
        return col;
    }

    private Gtk.Widget period_panel (int n, string now) {
        var box = Crimson.panel ();
        var c = store.closing (n);
        box.append (Crimson.kicker (c != null ? "Period %d, as sent to Planner".printf (n) : "Period %d, for Planner".printf (n)));
        // the report: as it was sent, or as it stands
        string report = c != null ? c.report : report_csv (store, n);
        var grid = new Gtk.Grid ();
        grid.column_spacing = 22;
        grid.row_spacing = 6;
        string[] heads = { "Product", "Made", "Handed out", report.has_prefix (REPORT_HEADER + ",physical,reserved") ? "Available" : "Held at the end", "Lost", "Can make" };
        for (int k = 0; k < heads.length; k++) grid.attach (Crimson.kicker (heads[k]), k, 0);
        var caps = new HashTable<string, string> (str_hash, str_equal);
        var cap_lines = (c != null ? c.capacity : capacity_csv (store, n)).split ("\n");
        for (int i = 1; i < cap_lines.length; i++) {
            var f = csv_split (cap_lines[i]);
            if (f.length >= 5) caps.insert (f[2], f[3] + (f[4] == "equipment" ? " (equipment)" : ""));
        }
        var lines = report.split ("\n");
        int rown = 1;
        for (int i = 1; i < lines.length; i++) {
            var f = csv_split (lines[i]);
            if (f.length < 7) continue;
            var pp = plan_product (store, f[2]);
            string unit = pp != null ? pp.unit : product_unit (store, f[2]);
            grid.attach (plain (pp != null ? pp.name : product_name (store, f[2])), 0, rown);
            for (int k = 3; k <= 6; k++) {
                double v = 0;
                double.try_parse (f[k], out v);
                var l = plain (k == 6 && v == 0 ? "—" : "%s %s".printf (quantity_text (v), unit));
                if (k == 5 && f.length >= 9)
                    l.label += "\n%s physical\n%s reserved".printf (f[7], f[8]);
                l.wrap = false;
                l.xalign = 1;
                grid.attach (l, k - 2, rown);
            }
            var cap = caps.get (f[2]);
            string cap_text = "—";
            if (cap != null) {
                var parts = cap.split (" ", 2);
                double v = 0;
                double.try_parse (parts[0], out v);
                cap_text = "%s %s%s".printf (quantity_text (v), unit, parts.length > 1 ? " " + parts[1] : "");
            }
            var cl = caption (cap_text);
            cl.wrap = false;
            grid.attach (cl, 5, rown);
            rown++;
        }
        if (rown == 1) box.append (caption ("No item counts towards a Planner product yet. Link items to the plan's products in Places and items."));
        else box.append (grid);
        box.append (caption ("Made and handed out are the period's movements; held is the stock on its last day; lost is what was spoilt, broken or missing. What workplaces used to make things isn't sent: Planner's input table already holds it. Can make is the capacity stated, or else what the working equipment can make."));
        var needs = needs_words (store, c != null ? c.needs : needs_csv (store, n));
        if (needs.length > 0) {
            box.append (plain ("Requests Council agreed, for Planner to plan for:"));
            for (int i = 0; i < needs.length; i++) box.append (plain ("• " + needs[i]));
            box.append (caption ("Delivered is what came in against the request by the period's end; cancelled is what Council no longer agrees to. Planner keeps a request to the amount and period it was first sent with."));
        }

        if (c != null) {
            var said = new StringBuilder ("Closed %s by %s".printf (day_text (c.date, now), c.handler));
            if (c.signer.length > 0) said.append (", signed by the key ending %s".printf (c.signer.substring (c.signer.length - 8)));
            else if (c.folder.length > 0) said.append (", not signed");
            said.append (".");
            if (c.folder.length > 0) said.append (" The files are in %s.".printf (c.folder));
            box.append (plain (said.str));
            if (persist) {
                var again = Crimson.pill (c.signer.length > 0 ? "Write the files again" : "Write and sign the files again");
                again.halign = Gtk.Align.START;
                again.clicked.connect (() => send_files (c));
                box.append (again);
            }
            return box;
        }

        // what stands in the way, and what's worth knowing
        var checks = period_checks (store, n, now);
        bool blocked = false;
        for (int i = 0; i < checks.length; i++) {
            var r = row (10);
            var b = Crimson.badge (checks[i].blocks ? "Before closing" : "Worth knowing");
            b.width_request = 120;
            r.append (b);
            var t = plain (checks[i].text);
            t.hexpand = true;
            r.append (t);
            box.append (r);
            blocked |= checks[i].blocks;
        }
        if (blocked) return box;

        if (!per_confirm) {
            var close = Crimson.pill ("Close period %d…".printf (n), true);
            close.halign = Gtk.Align.START;
            close.clicked.connect (() => { per_confirm = true; refresh (); });
            box.append (close);
            return box;
        }
        var confirm = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        confirm.append (plain (persist
            ? "Closing fixes period %d's figures as they are above, and writes its report, capacity and any agreed requests to %s, signed with your OpenPGP key if you have one. Nothing more can be recorded in period %d: what turns up later is recorded with its own date and a note.".printf (n, outbox (), n)
            : "Closing fixes period %d's figures as they are above. This is the example, so nothing is written or signed.".printf (n)));
        var r2 = row (12);
        string[] hs = store.handlers.data;
        int hsel = 0;
        for (int i = 0; i < hs.length; i++) if (hs[i] == per_handler) hsel = i;
        var who = drop (hs, hsel);
        r2.append (field ("Closed by", who));
        var go = Crimson.pill ("Close period %d".printf (n), true);
        go.valign = Gtk.Align.END;
        var no = flat ("Not yet");
        no.valign = Gtk.Align.END;
        no.clicked.connect (() => { per_confirm = false; refresh (); });
        go.clicked.connect (() => {
            per_handler = hs[(int) who.selected];
            Closing? done = null;
            string words = persist ? "" : "Period %d is closed in this example. Nothing is written or signed, as the example isn't saved.".printf (n);
            if (act (() => { done = close_period (store, n, per_handler); }, words)) {
                per_confirm = false;
                if (persist && done != null) send_files (done);
            }
        });
        r2.append (go);
        r2.append (no);
        confirm.append (r2);
        box.append (confirm);
        return box;
    }

    /// Writes a closed period's files and signs them, saying what happened either way.
    private void send_files (Closing c) {
        string[] paths;
        try { paths = write_period_files (store, c, outbox ()); }
        catch (Error e) { say ("Period %d is closed, but its files couldn't be written: %s".printf (c.period, e.message), true); refresh (); return; }
        if (!save ()) return;
        // the paths go as strings: an array passed to an async method isn't kept for it
        sign_files.begin (c, paths[0], paths[1], paths.length > 2 ? paths[2] : "", (o, r) => { sign_files.end (r); refresh (); });
    }

    private async void sign_files (Closing c, string report_path, string capacity_path, string needs_path) {
        string signer = "";
        string[] paths = { report_path, capacity_path };
        if (needs_path.length > 0) paths += needs_path;
        try {
            for (int i = 0; i < paths.length; i++) {
                string text;
                FileUtils.get_contents (paths[i], out text);
                var sig = yield Exchange.Signed.sign (text);
                FileUtils.set_contents (paths[i] + ".asc", sig);
                if (i == 0) signer = yield Exchange.Signed.verify (text, sig);       // whose key it was
            }
        } catch (Error e) {
            var why = e.message.has_suffix (".") ? e.message : e.message + ".";
            say ("Period %d is closed and its files are in %s, but they aren't signed. %s Planner will show them as unsigned; Write and sign the files again tries once more.".printf (c.period, c.folder, why), true);
            return;
        }
        c.signer = signer;
        if (!save ()) return;
        say ("Period %d is closed. Its %s in %s, signed by the key ending %s: send %s, with their .asc signatures, to the planners.".printf (
            c.period, needs_path.length > 0 ? "report, capacity and needs are" : "report and capacity are", c.folder,
            signer.substring (signer.length - 8), needs_path.length > 0 ? "all three files" : "both files"));
    }

    private Gtk.Widget quotas_panel (string now) {
        var box = Crimson.panel ();
        int qp = latest_quota_period (store);
        box.append (Crimson.kicker (qp > 0 ? "Planner's quotas, period %d".printf (qp) : "Planner's quotas"));
        var take = Crimson.pill ("Take in a quota file…");
        take.halign = Gtk.Align.START;
        take.clicked.connect (() => choose_quotas ());
        if (qp == 0) {
            box.append (Crimson.muted ("When the councils have decided the quotas, Planner writes them as a file for each council. Take Ashford's in to see them against what it can make and what it holds.".replace ("Ashford", store.council)));
            box.append (take);
            return box;
        }
        var qs = quotas_for (store, qp);
        var grid = new Gtk.Grid ();
        grid.column_spacing = 22;
        grid.row_spacing = 6;
        string[] heads = { "Product", "Quota", "Can make", "Held now", "" };
        for (int k = 0; k < heads.length; k++) grid.attach (Crimson.kicker (heads[k]), k, 0);
        for (int i = 0; i < qs.length; i++) {
            var q = qs[i];
            var unit = q.unit.length > 0 ? q.unit : product_unit (store, q.product);
            grid.attach (plain (q.name), 0, i + 1);
            var a = plain ("%s %s".printf (quantity_text (q.amount), unit));
            a.wrap = false;
            a.xalign = 1;
            grid.attach (a, 1, i + 1);
            double can = capacity_for (store, q.product, qp);
            var cl = plain (can < 0 ? "—" : "%s %s".printf (quantity_text (Math.rint (can)), unit));
            cl.wrap = false;
            cl.xalign = 1;
            grid.attach (cl, 2, i + 1);
            var hl = caption ("%s %s".printf (quantity_text (held (store, q.product)), unit));
            hl.wrap = false;
            hl.xalign = 1;
            grid.attach (hl, 3, i + 1);
            if (can >= 0 && q.amount > can * 1.001) {
                var b = Crimson.badge ("Above capacity");
                b.halign = Gtk.Align.START;
                grid.attach (b, 4, i + 1);
            }
        }
        box.append (grid);
        box.append (caption ("From %s. A quota above what the council can make is for the council to raise with the planners: in its meeting, through Council.".printf (qs.length > 0 ? qs[0].source : "Planner")));
        box.append (take);
        return box;
    }

    private void choose_plan () { choose_import ("Choose the plan file", "Planner plan files", "*.json"); }
    private void choose_quotas () { choose_import ("Choose Planner's quota file", "Quota files (CSV)", "*.csv"); }
    private void choose_decision () { choose_import ("Choose Council's decision", "Council decisions", "*.decision"); }

    private void choose_import (string title, string description, string pattern) {
        var d = new Gtk.FileDialog ();
        d.title = title;
        var filter = new Gtk.FileFilter ();
        filter.name = description;
        filter.add_pattern (pattern);
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (filter);
        d.filters = filters;
        d.open.begin (this, null, (o, res) => {
            try {
                var path = d.open.end (res).get_path ();
                if (path == null) throw new IOError.NOT_SUPPORTED ("Choose a local file to review.");
                review_file.begin (path, pattern);
            } catch (Gtk.DialogError.DISMISSED e) { /* cancelled */ }
            catch (Error e) { say (e.message, true); refresh (); }
        });
    }

    private async void review_file (string path, string pattern) {
        try {
            var active = store;
            ImportPreview preview;
            if (pattern == "*.decision") preview = yield ImportPreview.decision (active, path);
            else {
                var file = yield Exchange.ImportFile.load (path);
                if (pattern == "*.json") preview = new ImportPreview.plan (active, file);
                else preview = new ImportPreview.quotas (active, file);
            }
            if (store != active) throw new IOError.BUSY ("The council file changed. Review this file again.");
            if (yield Exchange.review_import (this, preview, persist ? store.path : null)) {
                store = preview.accept (store, persist);
                if (persist) { save_warning.recovery.finished (); save_warning.visible = false; }
                say ("Applied changes from %s. %s".printf (preview.source, preview.summary ()));
                refresh ();
            }
        } catch (Error e) {
            yield Exchange.review (this, "Import failed", Path.get_basename (path), e.message);
        }
    }

    // ── Requests ──

    /// Where a request's signed record is written for the council's Council.
    public static string to_council () { return Path.build_filename (folder (), "To Council"); }

    /// For the pictures CI draws: a receipt being recorded against the example's agreed request.
    public void sample_receipt () {
        var waiting = requests_to_receive (store);
        if (waiting.length > 0) receive_against (waiting[0].number); else show_page ("requests");
    }

    private void receive_against (string number) {
        var rq = find_request (store, number);
        if (rq == null) return;
        rec_kind = "received"; rec_item = rq.item; rec_request = number;
        show_page ("record");
    }

    private Gtk.Widget requests_page () {
        var now = today ();
        var col = page_box ("Requests", "Asking Council for more",
            "A request goes to %s's Council, signed, and is decided there as its adopted rules say. Its decision comes back signed and is kept with the request. An agreement changes no stock: what comes in is recorded against the request, and what's still to come is worked out from that.".printf (store.council));
        var items = store.active_items ();
        if (items.length == 0) { col.append (Crimson.muted ("Add the things you keep first (Places and items).")); return col; }

        var ask = Crimson.panel ();
        ask.append (Crimson.kicker ("Ask for more"));
        var first = row (14);
        first.valign = Gtk.Align.START;
        string[] labels = {};
        int sel = 0;
        for (int i = 0; i < items.length; i++) {
            labels += "%s (%s)".printf (items[i].name, items[i].unit);
            if (items[i].id == req_item) sel = i;
        }
        var item_drop = drop (labels, sel, true);
        item_drop.width_request = 280;
        first.append (field ("What", item_drop));
        var qty = entry ("How much", "", 120);
        first.append (field ("Amount", qty));
        var by = entry ("2027-01-15", "", 130);
        first.append (field ("Needed by", by));
        var workplaces = store.active_places ("workplace");
        string[] for_labels = { "—" };
        for (int i = 0; i < workplaces.length; i++) for_labels += workplaces[i].name;
        var for_drop = drop (for_labels, 0);
        first.append (field ("For", for_drop));
        ask.append (first);
        var reason = entry ("What it's for, and why now", "", 560);
        ask.append (field ("Why", reason));
        ask.append (caption ("The reason goes to Council as written: say what it's for, not who asked."));
        var go = Crimson.pill ("Ask", true);
        go.halign = Gtk.Align.START;
        go.clicked.connect (() => {
            double q;
            if (!parse_quantity (qty.text, out q)) { say ("Type how much, as a number: 40, 2,100 or 12.5.", true); refresh (); return; }
            var it = items[(int) item_drop.selected];
            var wp = for_drop.selected > 0 ? workplaces[(int) for_drop.selected - 1].id : "";
            Request? r = null;
            req_item = it.id;
            if (act (() => { r = ask_for (store, it.id, q, by.text.strip (), wp, reason.text); }))
                { say ("%s is written down. Send it to Council when it's ready: it's signed with your OpenPGP key.".printf (r.number)); refresh (); }
        });
        ask.append (go);
        col.append (ask);

        var list = Crimson.panel ();
        list.append (Crimson.kicker (store.requests.length == 1 ? "1 request" : "%d requests".printf (store.requests.length)));
        if (store.requests.length == 0) list.append (Crimson.muted ("No requests yet. When something is short, ask for more here, or from the Overview."));
        var grid = new Gtk.Grid ();
        grid.column_spacing = 18;
        grid.row_spacing = 8;
        string[] heads = { "Request", "What", "For", "Needed by", "Where it stands", "" };
        for (int k = 0; k < heads.length; k++) grid.attach (Crimson.kicker (heads[k]), k, 0);
        int row_at = 1;
        for (int i = store.requests.length - 1; i >= 0; i--, row_at++) {
            var r = store.requests[i];
            var st = request_state (store, r);
            grid.attach (plain (r.number, true), 0, row_at);
            var what = plain ("%s %s of %s".printf (quantity_text (r.quantity), unit_of (r.item), store.item_name (r.item)));
            what.max_width_chars = 30;
            grid.attach (what, 1, row_at);
            grid.attach (caption (r.workplace.length > 0 ? store.place_name (r.workplace) : "—"), 2, row_at);
            grid.attach (caption (r.needed_by.length > 0 ? day_text (r.needed_by, now) : "—"), 3, row_at);
            var stands = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            // if/else, not nested ?: (an owned string mixed with literals is freed too early)
            string word;
            if (st == "asked") word = "Not sent";
            else if (st == "sent") word = "With Council";
            else word = st.substring (0, 1).up () + st.substring (1);
            var badge = Crimson.badge (word, st == "refused" || st == "asked");
            badge.halign = Gtk.Align.START;
            stands.append (badge);
            var words = caption (request_words (store, r, now));
            words.max_width_chars = 40;
            stands.append (words);
            if (r.decision.length > 0)
                stands.append (caption ("%s, %s, %s".printf (r.motion, r.how == "vote" ? "by vote" : r.how == "authority" ? "by the named authority" : "withdrawn", day_text (r.decided_on, now))));
            grid.attach (stands, 4, row_at);
            var acts = row (6);
            var number = r.number;
            if (st == "asked" || st == "sent") {
                var send = flat (st == "asked" ? "Send to Council…" : "Sign again…");
                send.clicked.connect (() => send_request.begin (number, (o, res) => { send_request.end (res); refresh (); }));
                acts.append (send);
            }
            if (st == "asked") {
                var w = flat ("Withdraw");
                w.clicked.connect (() => act (() => { withdraw_request (store, find_request (store, number)); }, "%s is withdrawn. It wasn't sent.".printf (number)));
                acts.append (w);
            }
            if (st == "agreed") {
                var got = flat ("Record what came in");
                got.clicked.connect (() => receive_against (number));
                acts.append (got);
            }
            grid.attach (acts, 5, row_at);
        }
        if (store.requests.length > 0) list.append (grid);
        var take = Crimson.pill ("Take in Council's decision…");
        take.halign = Gtk.Align.START;
        take.clicked.connect (() => choose_decision ());
        list.append (take);
        col.append (list);

        var keys = Crimson.panel ();
        keys.append (Crimson.kicker ("The council's keys"));
        if (store.council_keys.length == 0)
            keys.append (Crimson.muted ("Any valid signature is taken in, and its key shown. Add the fingerprint of the key Council signs its decisions with, checked with its secretary, to take in only those."));
        for (int i = 0; i < store.council_keys.length; i++) {
            var kr = row (10);
            var k = plain (Exchange.Signed.spaced (store.council_keys[i]));
            k.selectable = true;
            kr.append (k);
            var fpr = store.council_keys[i];
            var rm = flat ("Remove");
            rm.clicked.connect (() => act (() => { for (int j = 0; j < store.council_keys.length; j++) if (store.council_keys[j] == fpr) { store.council_keys.remove_index (j); break; } }));
            kr.append (rm);
            keys.append (kr);
        }
        var kr2 = row (10);
        var key = entry ("Fingerprint (40 hex digits)", "", 420);
        kr2.append (key);
        var add = flat ("Add the key");
        add.clicked.connect (() => {
            var f = key.text.replace (" ", "").up ();
            if (!Regex.match_simple ("^[0-9A-F]{40}([0-9A-F]{24})?$", f)) { say ("A fingerprint is 40 hex digits (64 for a new key), as gpg shows it.", true); refresh (); return; }
            act (() => { store.council_keys.add (f); }, "The council's key is added: decisions signed by other keys are refused.");
        });
        kr2.append (add);
        keys.append (kr2);
        col.append (keys);
        return col;
    }

    /// Signs a request and writes it for Council (To Council/R-2026-001.request); an unsigned request isn't sent.
    private async void send_request (string number) {
        var r = find_request (store, number);
        if (r == null) return;
        try {
            var x = request_record (store, r);
            int answer = yield Crimson.ask (this, "Send %s to Council?".printf (r.number),
                x.resolution () + "\n\nIt's signed with your default OpenPGP key and written to %s, to send to %s's Council. Anyone with the file can read it.".printf (to_council (), store.council),
                { "Cancel", "Sign and write" }, 0, 1, false);
            if (answer != 1) return;
            var data = yield x.sign ();
            DirUtils.create_with_parents (to_council (), 0755);
            var path = Path.build_filename (to_council (), r.number + ".request");
            FileUtils.set_contents (path, data);
            act (() => { request_sent (store, r, x); }, "%s is signed and written to %s: send it to the Council's secretary.".printf (r.number, path));
        } catch (Error e) {
            var why = e.message.has_suffix (".") ? e.message : e.message + ".";
            say ("%s wasn't sent: %s Council takes in only signed requests.".printf (number, why), true);
        }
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
        for (int i = 0; i < store.movements.length; i++) if (cur > 0 && store.period_of (store.movements[i].date) == cur) this_period++;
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
            var shown = amount (it.id, have);
            if (store.commitments.total (it.id, at) > 0)
                shown += "\n" + amount (it.id, store.available (it.id, at)) + " available";
            var q = plain (shown);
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

        var commitments = new CommitmentPanel (store, it);
        commitments.recorded.connect (() => { save (); refresh (); });
        col.append (commitments);
        foreach (var line in store.movements) {
            if (line.item != it.id || line.kind != "sent") continue;
            var batch = store.shipment (line.number);
            if (batch == null) continue;
            col.append (plain ("Dispatch #%d · %s to %s · %s %s sent · %s accepted · %s in transit".printf (
                line.number, line.date, store.place_name (batch.destination ()), quantity_text (line.quantity),
                it.unit, quantity_text (batch.accepted), quantity_text (batch.remaining ()))));
        }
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
            var history = stock_history (store, it, now);
            per.append (Crimson.muted (reserve_forecast (store, it, history, now)));
            if (history.length > 0) {
                int shortages = 0, surpluses = 0, observed = 0;
                var trends = new Gtk.Grid ();
                trends.column_spacing = 18;
                trends.row_spacing = 5;
                string[] titles = { "Period", "Available", "Target", "Net count change", "Standing" };
                for (int j = 0; j < titles.length; j++) trends.attach (Crimson.kicker (titles[j]), j, 0);
                for (int j = history.length - 1; j >= 0; j--) {
                    var h = history[j];
                    if (!h.known) continue;
                    observed++;
                    if (h.shortfall) shortages++;
                    if (h.surplus) surpluses++;
                    string[] values = { h.period.to_string (), quantity_text (h.available), quantity_text (h.target),
                        quantity_text (h.adjustment), h.shortfall ? "Short" : h.surplus ? "Surplus" : h.target > 0 ? "Enough" : "No target" };
                    for (int k = 0; k < values.length; k++) trends.attach (plain (values[k]), k, observed);
                }
                if (observed > 0) {
                    per.append (plain ("Across %d past periods with records · %d short · %d surplus".printf (observed, shortages, surpluses)));
                    var detail = new Gtk.Expander ("Review stock trends (%s)".printf (it.unit));
                    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
                    box.append (Crimson.muted ("Period-end stock excludes quantities set aside. Today’s floor or cover target applies, whichever is higher. Cover uses average use over up to three periods ending in that row. Count changes include reversals. Open records can change."));
                    box.append (trends);
                    detail.child = box;
                    per.append (detail);
                }
            }
            var grid = new Gtk.Grid ();
            grid.column_spacing = 28;
            grid.row_spacing = 4;
            string[] heads = { "Period", "Came in", "Made", "Used", "Handed out", "Sent or lost", "Stock at its end" };
            for (int c = 0; c < heads.length; c++) grid.attach (Crimson.kicker (heads[c]), c, 0);
            int cur = store.period_of (now);
            for (int i = 0; i < store.periods.length; i++) {
                var p = store.periods[i];
                if (p.start > now) break;
                string[] cells = {
                    "%d%s".printf (p.number, p.number == cur ? " (now)" : ""),
                    quantity_text (store.total (it.id, "received", p.number)),
                    quantity_text (store.total (it.id, "made", p.number)),
                    quantity_text (store.total (it.id, "used", p.number)),
                    quantity_text (store.total (it.id, "handed-out", p.number)),
                    quantity_text (store.total (it.id, "sent", p.number) + store.total (it.id, "lost", p.number)),
                    quantity_text (store.on_hand (it.id, "", p.number == cur ? now : p.end))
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
        // a receipt against an agreed request: what's still to come is worked out from these
        var to_receive = requests_to_receive (store);
        Gtk.DropDown? req_drop = null;
        if (rec_kind == "received" && to_receive.length > 0) {
            string[] req_labels = { "—" };
            int req_sel = 0;
            for (int i = 0; i < to_receive.length; i++) {
                var rq = to_receive[i];
                req_labels += "%s · %s, %s %s to come".printf (rq.number, store.item_name (rq.item), quantity_text (outstanding (store, rq)), unit_of (rq.item));
                if (rq.number == rec_request) req_sel = i + 1;
            }
            req_drop = drop (req_labels, req_sel);
            second.append (field ("Against request", req_drop));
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
        var dispatch = entry ("Number", "", 110);
        var delivery = entry ("Unique delivery reference", "", 190);
        var destinations = new string[0];
        destinations += "Ordinary external shipment";
        foreach (var place in places) destinations += place.name;
        var destination = drop (destinations, 0);
        if (rec_kind == "sent") {
            destination.update_property (Gtk.AccessibleProperty.LABEL, "Shipment destination", -1);
            destination.notify["selected"].connect (() => { purpose.sensitive = destination.selected == 0; });
            form.append (field ("Track in transit to a local destination", destination));
        }
        if (rec_kind == "received") {
            var tracking = row (14);
            dispatch.width_request = 215;
            dispatch.update_property (Gtk.AccessibleProperty.LABEL, "Local dispatch number", -1);
            delivery.update_property (Gtk.AccessibleProperty.LABEL, "Delivery reference", -1);
            tracking.append (field ("Local dispatch number", dispatch));
            tracking.append (field ("Delivery reference", delivery));
            form.append (tracking);
        }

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
            rec_request = "";
            if (req_drop != null && req_drop.selected > 0) {
                var rq = to_receive[(int) req_drop.selected - 1];
                if (rq.item != e.item) { say ("%s is for %s: choose that item, or no request.".printf (rq.number, store.item_name (rq.item)), true); refresh (); return; }
                e.purpose = rq.number;
            }
            if (e.purpose.strip ().has_prefix ("@dispatch:") || e.purpose.strip ().has_prefix ("@receipt:")) {
                say ("Use the tracking fields for a local shipment.", true); return;
            }
            if (rec_kind == "sent" && destination.selected > 0)
                e.purpose = "@dispatch:" + places[(int) destination.selected - 1].id;
            if (rec_kind == "received" && (dispatch.text.strip () != "" || delivery.text.strip () != "")) {
                if (e.purpose != "") { say ("Choose a local dispatch or an external request.", true); return; }
                e.purpose = "@receipt:" + dispatch.text.strip () + ":" + delivery.text.strip ();
            }
            e.note = note.text;
            e.handler = store.handlers[(int) handler.selected];
            rec_handler = e.handler;
            rec_item = e.item;
            rec_date = e.date == today () ? "" : e.date;
            Movement? m = null;
            if (act (() => { m = store.record (e); }) && m != null) { say ("Recorded: %s.".printf (store.describe (m))); refresh (); }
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
            if (per > 0 && store.period_of (m.date) != per) continue;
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
            b.clicked.connect (() => act (() => {
                foreach (var item in store.items)
                    if (!p.away && store.commitments.total (item.id, p.id) > 0)
                        throw new StoreError.REFUSED ("Release the stock set aside here before putting this place away.");
                if (!p.away) foreach (var line in store.movements) {
                    var batch = store.shipment (line.number);
                    if (batch != null && batch.destination () == p.id && batch.remaining () > 1e-9)
                        throw new StoreError.REFUSED ("Receive outstanding shipments before archiving this place.");
                }
                p.away = !p.away;
            }));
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
            b.clicked.connect (() => act (() => {
                if (!it.away && store.commitments.total (it.id) > 0)
                    throw new StoreError.REFUSED ("Release this item's commitments before putting it away.");
                if (!it.away) foreach (var line in store.movements) {
                    if (line.item != it.id) continue;
                    var batch = store.shipment (line.number);
                    if (batch != null && batch.remaining () > 1e-9)
                        throw new StoreError.REFUSED ("Receive outstanding shipments before archiving this item.");
                }
                it.away = !it.away;
            }));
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
            preferences.enabled = true;
            if (save ()) {
                preferences.remember_document (fresh.path);
                say ("Started. Add the places you keep things, then the things you keep.");
            }
            show_page ("setup");
        });
        name.activate.connect (() => create.clicked ());
        r.append (create);
        p.append (r);
        col.append (p);

        Exchange.append_recent (col, preferences, persist ? store.path : null, open_document);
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
                b.clicked.connect (() => open_document (path));
                list.append (b);
            }
        } catch (Error e) { }
        if (n == 0) list.append (Crimson.muted ("None yet."));
        col.append (list);
        return col;
    }

    private void open_document (string path) {
        try {
            store = Store.load (path);
            save_warning.recovery.leave ();
            save_warning.visible = false;
            persist = true;
            preferences.enabled = true;
            preferences.remember_document (path);
            selected = "";
            show_page ("stock");
        } catch (Error e) { say (Crimson.Core.DocumentAction.OPEN.report (e), true); refresh (); }
    }
}

}
