// SPDX-License-Identifier: GPL-3.0-or-later
// Planner's window: a sidebar of pages and the page beside it, on Crimson Banner's GTK theme. The plan is saved to its
// file after every change (Documents/Plans).
//   Overview   the plan, the three steps (logging, sorting, execution) and how each stands
//   Economy    products, what each takes of the others, the labour each takes, and the plan's settings
//   Councils   regions and their local councils, with what each can make
//   Reports    councils' reports taken in (CSV), each recorded in the ledger
//   Plan       the period's proposals, and the councils' decisions on them
//   Quotas     the enacted quotas, down to every council, and their files
//   Ledger     the verification ledger, checked
// The simple view (simple.vala) puts the same plan in plain words for anyone, and is what Planner opens with until
// someone chooses the advanced one.
namespace Planner {

using Ui;

public class PlannerWindow : Gtk.ApplicationWindow {
    internal Plan plan;
    internal string? path;
    internal string page = "overview";
    internal int period;
    internal bool simple = true;
    internal bool autosave;
    internal string decided_by = "";
    internal int votes_for;
    internal int votes_against;
    private PlanResult? result_;
    /// Why a product's decision wasn't recorded, shown beside it (not only at the top of a page scrolled out of view).
    internal HashTable<string, string> refused = new HashTable<string, string> (str_hash, str_equal);
    private string message = "";
    private bool message_bad;

    private Gtk.Box nav = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Box view_switch = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
    private Exchange.SaveWarning save_warning = new Exchange.SaveWarning ();
    private Gtk.Label file_line = new Gtk.Label ("");
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private SimplePages simple_pages;
    private PeriodPages period_pages;

    public static string plans_folder () {
        var docs = Environment.get_user_special_dir (UserDirectory.DOCUMENTS) ?? Path.build_filename (Environment.get_home_dir (), "Documents");
        return Path.build_filename (docs, "Plans");
    }

    public static string inbox_folder () { return Path.build_filename (plans_folder (), "Reports"); }

    /// file: a plan to open (otherwise the newest in Plans, or the example). save false: the example, nothing written.
    public PlannerWindow (Gtk.Application app, string? file, bool save = true) {
        Object (application: app, title: "Planner");
        set_default_size (1240, 820);
        Crimson.glass_window (this);   // DESIGN.md, "Glass"
        autosave = save;
        simple_pages = new SimplePages (this);
        period_pages = new PeriodPages (this);
        plan = new Plan ();
        if (!save) { plan = Example.small_economy (); path = null; }
        else if (file != null && FileUtils.test (file, FileTest.EXISTS)) open_file (file, true);
        else {
            var recent = latest_plan ();
            if (recent != null) open_file (recent, true);
            else { plan = Example.small_economy (); path = path_for (plan); save_plan (); }
        }
        period = plan.latest_period ();
        simple = !save || load_simple ();
        remember_council ();

        var side = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        side.width_request = 216;
        side.margin_start = 14; side.margin_top = 16; side.margin_end = 6; side.margin_bottom = 14;
        var brand = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        brand.margin_start = 10;
        brand.margin_bottom = 18;
        brand.append (Crimson.kicker ("CRIMSON BANNER OS", true));
        var name = new Gtk.Label ("Planner");
        name.add_css_class ("display");
        name.xalign = 0;
        brand.append (name);
        side.append (brand);
        side.append (nav);
        var spacer = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        spacer.vexpand = true;
        side.append (spacer);
        var foot = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        foot.margin_start = 10;
        foot.margin_end = 4;
        foot.append (Crimson.kicker ("VIEW"));
        foot.append (view_switch);
        foot.append (Crimson.kicker ("ADVISES · COUNCILS DECIDE"));
        file_line.add_css_class ("caption");
        file_line.add_css_class ("muted");
        file_line.xalign = 0;
        file_line.wrap = true;
        file_line.max_width_chars = 26;
        foot.append (file_line);
        save_warning.retry.connect (() => { save_plan (); });
        foot.append (save_warning);
        side.append (foot);

        // pages fit the window's width; only wide tables scroll sideways, each in its own panel
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.hexpand = true;
        scroll.vexpand = true;
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        Crimson.on_glass (side);
        root.append (side);
        root.append (Crimson.deck_sheet (scroll, "beside"));
        child = root;

        // a plan or councils' reports dropped on the window are opened or taken in
        var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY);
        drop.drop.connect ((value, x, y) => {
            var list = (Gdk.FileList) value.get_boxed ();
            bool csv = false;
            foreach (var f in list.get_files ()) {
                var p = f.get_path ();
                if (p == null || p.down ().has_suffix (".asc")) continue;      // a signature goes with its file
                import_file (p);
                csv |= p.down ().has_suffix (".csv");
            }
            show_page (simple ? "simple" : csv ? "reports" : "overview");
            return true;
        });
        ((Gtk.Widget) this).add_controller (drop);

        build_nav ();
        show_page (simple ? "simple" : "overview");
        // closing the window stops a model the copilot asked
        close_request.connect (() => { if (copilot != null) copilot.stop (); return false; });
    }

    // ── pages ──

    private const string[] SIMPLE_PAGES = { "simple", "This period", "howto", "How it works" };
    private const string[] ADVANCED_PAGES = { "overview", "Overview", "economy", "Economy", "councils", "Councils",
                                              "reports", "Reports", "needs", "Needs", "plan", "Plan", "copilot", "Copilot", "quotas", "Quotas",
                                              "results", "Results", "ledger", "Ledger" };

    internal void build_nav () {
        Gtk.Widget? c;
        while ((c = nav.get_first_child ()) != null) nav.remove (c);
        unowned string[] pages = simple ? SIMPLE_PAGES : ADVANCED_PAGES;
        for (int i = 0; i < pages.length; i += 2) {
            var id = pages[i];
            var b = Crimson.nav (pages[i + 1]);
            b.set_data<string> ("page", id);
            b.clicked.connect (() => show_page (id));
            nav.append (b);
        }
        while ((c = view_switch.get_first_child ()) != null) view_switch.remove (c);
        var s = Crimson.pill_choice ("Simple", simple);
        var a = Crimson.pill_choice ("Advanced", !simple);
        s.clicked.connect (() => { if (!simple) set_view (true); });
        a.clicked.connect (() => { if (simple) set_view (false); });
        view_switch.append (s);
        view_switch.append (a);
    }

    // owned: the page is often shown again by its own name (refresh), and assigning it would free what was passed
    public void show_page (owned string id) {
        page = id;
        for (var c = nav.get_first_child (); c != null; c = c.get_next_sibling ()) {
            if (c.get_data<string> ("page") == id) c.add_css_class ("on"); else c.remove_css_class ("on");
        }
        file_line.label = path == null ? "Not saved" : Path.get_basename (path);
        Gtk.Widget content;
        switch (id) {
        case "economy": content = economy_page (); break;
        case "councils": content = councils_page (); break;
        case "reports": content = reports_page (); break;
        case "plan": content = plan_page (); break;
        case "quotas": content = quotas_page (); break;
        case "ledger": content = ledger_page (); break;
        case "copilot": content = copilot_page (); break;
        case "needs": content = period_pages.needs_page (); break;
        case "results": content = period_pages.results_page (); break;
        case "simple": content = simple_pages.this_period (); break;
        case "howto": content = simple_pages.how_it_works (); break;
        default: content = overview_page (); break;
        }
        scroll.child = content;
        close_stale_explanation ();
        if (copilot != null) copilot.plan_changed ();
    }

    /// The copilot's page keeps its answers and drafts while the window is open (copilot-page.vala).
    internal CopilotPanel? copilot = null;

    private Gtk.Widget copilot_page () {
        var col = page_box ("COPILOT", "Copilot",
            "A model on this computer reads this period's figures, answers your questions about them and drafts changes to the plan's own settings for you to check. It changes nothing until you apply a change, and it never changes what the councils state, their reports, their decisions or the ledger. The councils decide.");
        if (copilot == null) copilot = new CopilotPanel (this);
        var parent = copilot.get_parent ();
        if (parent != null) ((Gtk.Box) parent).remove (copilot);
        col.append (copilot);
        return col;
    }

    /// Scrolled down a share of the page, for the pictures CI draws (as Council and Resources do).
    public void scroll_to (double share) {
        Timeout.add (600, () => {
            var a = scroll.vadjustment;
            a.value = (a.upper - a.page_size) * share;
            return Source.REMOVE;
        });
    }

    internal void refresh () {
        var v = scroll.vadjustment.value;
        show_page (page);
        Idle.add (() => { scroll.vadjustment.value = v; return Source.REMOVE; });
    }

    /// "How was this calculated?" open now (one at a time), and the figures it explains: it closes when they change,
    /// as it would otherwise explain figures that no longer stand.
    internal ExplainWindow? explaining = null;
    private PlanResult? explained = null;

    internal ExplainWindow explain (ProductResult p) {
        if (explaining != null) explaining.close ();
        var r = result ();
        var w = new ExplainWindow (this, r, Explain.product (plan, r, p));
        explaining = w;
        explained = r;
        // a model on this computer, through Models, can put the same figures in its own words (a pilot)
        var local = new LocalExplainPanel (plan, w.explanation);
        w.extra.append (local);
        w.close_request.connect (() => {
            local.stop ();
            if (explaining == w) { explaining = null; explained = null; }
            return false;
        });
        w.present ();
        return w;
    }

    private void close_stale_explanation () {
        if (explaining != null && (explained != result_ || explaining.explanation.period != period)) explaining.close ();
    }

    /// The button that opens it, named for its product.
    internal Gtk.Button how_button (ProductResult p, string text = "How was this calculated?") {
        var b = flat (text);
        b.halign = Gtk.Align.START;
        b.tooltip_text = "How %s's proposal was worked out".printf (p.product.name);
        b.update_property (Gtk.AccessibleProperty.LABEL, "How %s's proposal was calculated".printf (p.product.name), -1);
        string id = p.product.id;
        b.clicked.connect (() => {
            var now = result ().find (id);
            if (now != null) explain (now);
        });
        return b;
    }

    internal PlanResult result () {
        if (result_ == null || result_.period != period) result_ = Engine.run (plan, period);
        return result_;
    }

    /// After any change: the figures are worked out again, and the plan saved.
    internal void changed (bool rebuild = false) {
        result_ = null;
        close_stale_explanation ();
        if (copilot != null) copilot.plan_changed ();
        save_plan ();
        if (rebuild) refresh ();
    }

    internal void say (string text, bool bad = false) { message = text; message_bad = bad; }

    internal Gtk.Box page_box (string kicker, string title, string about) {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
        col.margin_start = 22; col.margin_top = 18; col.margin_end = 28; col.margin_bottom = 32;
        var head = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        head.append (Crimson.kicker (kicker, true));
        head.append (Crimson.display (title));
        var m = Crimson.muted (about);
        m.max_width_chars = 110;
        head.append (m);
        col.append (head);
        if (message.length > 0) {
            var t = plain (message, true);
            if (message_bad) t.add_css_class ("error");
            col.append (in_panel (t));
            message = "";
        }
        return col;
    }

    internal static Gtk.Label muted (string text) {
        var l = Crimson.muted (text);
        l.wrap = true;
        l.xalign = 0;
        l.max_width_chars = 110;
        return l;
    }

    // ── Overview ──
    private Gtk.Widget overview_page () {
        var col = page_box ("ECONOMIC PLANNING ALGORITHM · ADVISORY", plan.name,
            "Planner proposes quotas from what the councils report: it advises, and councils decide. Every figure can be traced back to the reports it came from, and nothing leaves this computer.");
        var r = result ();
        var recount = new GenericArray<string> ();
        for (int i = 0; i < r.flags.length; i++) if (!Engine.contains (recount, r.flags[i].council)) recount.add (r.flags[i].council);
        int all = plan.councils ().length;
        col.append (Crimson.lcd ({ "PERIOD", "PRODUCTS", "COUNCILS", "RECOUNTS" },
            { "%02d".printf (period), "%02d".printf (plan.products.length), "%02d".printf (all), "%02d".printf (recount.length) }));

        var ledger = Ledger.verify (plan);
        int rapid = 0, low = 0, decided = 0;
        for (int i = 0; i < r.products.length; i++) {
            if (r.products[i].sig == StockSignal.RAPID || r.products[i].sig == StockSignal.NO_STOCK) rapid++;
            if (r.products[i].sig == StockSignal.LOW) low++;
        }
        for (int i = 0; i < plan.products.length; i++) {
            var d = Decisions.find (plan, period, plan.products[i].id);
            if (d != null && d.status != DecisionStatus.PROPOSED) decided++;
        }
        var steps = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        steps.homogeneous = true;
        steps.append (overview_step ("1 · LOGGING", "%d of %d councils reported".printf (r.councils_reporting.length, all),
            (r.councils_missing.length > 0 ? "Still to report: " + join (r.councils_missing) + ". " : "") + (ledger.ok ? "The ledger checks out." : ledger.summary ()),
            "Reports", "reports"));
        steps.append (overview_step ("2 · SORTING", r.productive ? "%d running short, %d overstocked".printf (rapid, low) : "The economy can't be solved",
            r.productive ? "Turnover against its target is each product's shadow price; demand is smoothed with the periods before." : (r.problem ?? ""),
            "Economy", "economy"));
        steps.append (overview_step ("3 · EXECUTION", "%d of %d quotas decided".printf (decided, plan.products.length),
            r.fits ? "Capacity and labour meet the whole need." : "Held back by " + join (r.limits) + ".",
            "Plan", "plan"));
        col.append (steps);

        // plans on this computer
        var files = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        files.append (Crimson.kicker ("PLANS"));
        files.append (labelled ("This plan's name", text (plan.name, (v) => { plan.name = v; changed (); }, 360)));
        var actions = row ();
        var fresh = Crimson.pill ("New plan");
        fresh.clicked.connect (() => new_plan (true));
        var example = Crimson.pill ("Open the example");
        example.clicked.connect (() => new_plan (false));
        actions.append (fresh);
        actions.append (example);
        files.append (actions);
        var list = plan_files ();
        for (int i = 0; i < list.length; i++) {
            var f = list[i];
            var line = row (12);
            var l = new Gtk.Label ("%s   ·   %s".printf (Path.get_basename (f), modified (f)));
            l.xalign = 0;
            l.hexpand = true;
            line.append (l);
            var open = Crimson.pill (f == path ? "Open now" : "Open");
            open.sensitive = f != path;
            open.clicked.connect (() => { open_file (f); period = plan.latest_period (); show_page ("overview"); });
            line.append (open);
            files.append (line);
        }
        files.append (muted ("Plans are kept in %s. Drop a plan file or a council's report (CSV) on this window to open or take it in.".printf (plans_folder ())));
        col.append (files);
        return col;
    }

    private Gtk.Widget overview_step (string kicker, string title, string body, string action, string target) {
        var s = Crimson.panel (Gtk.Orientation.VERTICAL, 6);
        s.append (Crimson.kicker (kicker, true));
        var t = plain (title, true);
        s.append (t);
        s.append (muted (body));
        var b = Crimson.pill (action);
        b.halign = Gtk.Align.START;
        b.margin_top = 6;
        b.clicked.connect (() => show_page (target));
        s.append (b);
        return s;
    }

    /// Takes a decision back so it can be decided again, unless its period is closed.
    internal void take_back (QuotaDecision d) {
        var refused = Decisions.remove (plan, d);
        if (refused != null) { say (refused, true); refresh (); return; }
        changed (true);
    }

    internal static string join (GenericArray<string> list, string and = ", ") {
        var sb = new StringBuilder ();
        for (int i = 0; i < list.length; i++) { if (i > 0) sb.append (and); sb.append (list[i]); }
        return sb.str;
    }

    // ── Economy ──
    private Gtk.Widget economy_page () {
        var col = page_box ("ECONOMY · THE STRUCTURE OF PRODUCTION", "What is made, and from what",
            "Each product's labour, the stock the shops should hold, and what making one unit of it uses up of every other product. These are the input–output table Planner works from.");
        int n = plan.products.length;

        var prod = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        prod.append (Crimson.kicker ("PRODUCTS"));
        var g = table ("Product,Unit,Labour (hours per unit),Stock to hold (periods of demand),");
        for (int i = 0; i < n; i++) {
            var p = plan.products[i];
            int idx = i;
            var remove = flat ("Remove");
            remove.clicked.connect (() => { plan.remove_product (idx); changed (true); });
            cells (g, i + 1, {
                text (p.name, (v) => { p.name = v; changed (); }, 200),
                text (p.unit, (v) => { p.unit = v; changed (); }, 150),
                number (p.labour, (v) => { p.labour = v ?? 0; changed (); }),
                number (p.stock_cover, (v) => { p.stock_cover = double.max (v ?? 0.5, 0.01); changed (); }),
                remove });
        }
        prod.append (wide (g));
        var add = row ();
        var nn = new Gtk.Entry ();
        nn.placeholder_text = "A new product";
        nn.width_request = 200;
        var nu = new Gtk.Entry ();
        nu.placeholder_text = "Its unit";
        nu.width_request = 150;
        var ab = Crimson.pill ("Add");
        ab.clicked.connect (() => {
            if (nn.text.strip () == "") return;
            plan.add_product (nn.text.strip (), nu.text.strip () == "" ? "units" : nu.text.strip (), 0);
            changed (true);
        });
        add.append (nn); add.append (nu); add.append (ab);
        prod.append (add);
        col.append (prod);

        if (n > 0) {
            var inputs = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
            inputs.append (Crimson.kicker ("WHAT EACH TAKES OF THE OTHERS"));
            inputs.append (muted ("Down a column: what making one unit of that product uses up of each product on the left. Machinery taking 1.5 t of steel per unit, say, is 1.5 in the steel row, machinery column."));
            var heads = new StringBuilder ("Uses up ↓   to make one →");
            for (int j = 0; j < n; j++) heads.append (",%s (%s)".printf (plan.products[j].name.replace (",", " "), plan.products[j].unit.replace (",", " ")));
            var m = table (heads.str);
            for (int i = 0; i < n; i++) {
                m.attach (cell ("%s (%s)".printf (plan.products[i].name, plan.products[i].unit), false, true), 0, i + 1);
                for (int j = 0; j < n; j++) {
                    int ii = i, jj = j;
                    m.attach (number (plan.a (i, j), (v) => { plan.set_a (ii, jj, v ?? 0); changed (); }, 96), j + 1, i + 1);
                }
            }
            inputs.append (wide (m));
            var r = result ();
            string summary = r.problem ?? "";
            if (r.productive) {
                summary = "The economy is productive.";
                if (r.spectral_radius.is_nan ()) summary += " The eigenvalue estimate did not converge.";
                else summary += " The input table's largest eigenvalue is about %s.".printf (Engine.fixed (r.spectral_radius, 3));
            }
            inputs.append (muted (summary));
            col.append (inputs);
        }

        var s = plan.settings;
        var set = Crimson.panel (Gtk.Orientation.VERTICAL, 10);
        set.append (Crimson.kicker ("HOW THE PLAN IS WORKED OUT"));
        var sg = new Gtk.Grid ();
        sg.column_spacing = 14;
        sg.row_spacing = 8;
        int sr = 0;
        string[] labels = { "Smoothing", "Turnover band", "Correction", "Major shift", "Quorum", "Recount at", "Labour available" };
        string[] about = {
            "How much a new period counts against the ones before (1: only the newest; lower: steadier).",
            "% either side of a product's target turnover still counted as normal.",
            "Periods over which stock that's short or over is made up.",
            "% change from the last quota enacted above which councils need a quorum.",
            "Councils' votes in favour a major shift needs.",
            "Robust deviations from a council's history, or its peers, at which its report is flagged.",
            "Hours of work there are in a period (empty: not known, no limit)." };
        Gtk.Entry[] boxes = {
            number (s.smoothing, (v) => { s.smoothing = (v ?? 0.5).clamp (0.01, 1); changed (); }),
            number (s.turnover_band * 100, (v) => { s.turnover_band = ((v ?? 25) / 100).clamp (0, 5); changed (); }),
            number (s.correction_periods, (v) => { s.correction_periods = double.max (v ?? 2, 1); changed (); }),
            number (s.major_shift * 100, (v) => { s.major_shift = double.max ((v ?? 10) / 100, 0); changed (); }),
            number (s.quorum, (v) => { s.quorum = (int) double.max (Math.round (v ?? 3), 1); changed (); }),
            number (s.anomaly_threshold, (v) => { s.anomaly_threshold = double.max (v ?? 3.5, 1); changed (); }),
            number (s.labour_available, (v) => { s.labour_available = v; changed (); }, 120, true) };
        for (int k = 0; k < labels.length; k++) {
            var l = cell (labels[k], false, true);
            var a = muted (about[k]);
            sg.attach (l, 0, sr);
            sg.attach (boxes[k], 1, sr);
            sg.attach (a, 2, sr);
            sr++;
        }
        set.append (sg);
        col.append (set);

        // the period calendar and the keys whose signed files are taken in: Resources follows the first, and the
        // second says who may speak for a council
        var cal = Crimson.panel (Gtk.Orientation.VERTICAL, 10);
        cal.append (Crimson.kicker ("PERIODS AND SIGNED FILES"));
        var cg = new Gtk.Grid ();
        cg.column_spacing = 14;
        cg.row_spacing = 8;
        var start = text (plan.calendar.start, (v) => {
            if (!is_iso_day (v)) { say ("Write the first day as a date, like 2026-07-01.", true); refresh (); return; }
            plan.calendar.start = v; changed (true);
        }, 120);
        start.placeholder_text = "2026-07-01";
        start.valign = Gtk.Align.CENTER;
        cg.attach (cell ("Period 1 begins", false, true), 0, 0);
        cg.attach (start, 1, 0);
        cg.attach (muted ("The first day of period 1. Every council's period N is then the same weeks, and Resources closes its periods on them."), 2, 0);
        cg.attach (cell ("Days in a period", false, true), 0, 1);
        var days = number (plan.calendar.days, (v) => { plan.calendar.days = (int) double.max (Math.round (v ?? 30), 1); changed (true); });
        days.valign = Gtk.Align.CENTER;
        cg.attach (days, 1, 1);
        var now_p = plan.calendar.period_of (new DateTime.now_local ().format ("%Y-%m-%d"));
        cg.attach (muted (plan.calendar.is_set () && now_p > 0
            ? "Today is in period %d, %s to %s.".printf (now_p, plan.calendar.period_start (now_p), plan.calendar.period_end (now_p))
            : "Without a first day, periods are just numbers."), 2, 1);
        var keys = new Gtk.Entry ();
        var ks = new StringBuilder ();
        for (int i = 0; i < s.trusted_keys.length; i++) { if (i > 0) ks.append (", "); ks.append (s.trusted_keys[i]); }
        keys.text = ks.str;
        keys.width_request = 320;
        keys.placeholder_text = "Any signer";
        keys.valign = Gtk.Align.CENTER;
        Then save_keys = () => {
            var list = new GenericArray<string> ();
            foreach (var k in keys.text.split (",")) {
                var f = k.replace (" ", "").up ();
                if (f.length > 0) list.add (f);
            }
            for (int i = 0; i < list.length; i++)
                if (!Regex.match_simple ("^([A-F0-9]{40}|[A-F0-9]{64})$", list[i])) {
                    say ("%s isn't a full key fingerprint: it has 40 or 64 letters and digits (gpg --fingerprint shows it).".printf (list[i]), true);
                    refresh (); return;
                }
            s.trusted_keys = list;
            changed ();
        };
        keys.activate.connect (() => save_keys ());
        var kf = new Gtk.EventControllerFocus ();
        kf.leave.connect (() => save_keys ());
        keys.add_controller (kf);
        cg.attach (cell ("Trusted keys", false, true), 0, 2);
        cg.attach (keys, 1, 2);
        cg.attach (muted ("Fingerprints of the keys that sign councils' reports and capacity, separated by commas. Empty: any signed or unsigned file is taken in, and each shows who signed it, if anyone."), 2, 2);
        cal.append (cg);
        col.append (cal);
        return col;
    }

    private static bool is_iso_day (string v) {
        if (!Regex.match_simple ("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", v)) return false;
        var d = new DateTime.utc (int.parse (v.substring (0, 4)), int.parse (v.substring (5, 2)), int.parse (v.substring (8, 2)), 0, 0, 0);
        return d != null && d.format ("%Y-%m-%d") == v;
    }

    // ── Councils ──
    private Gtk.Widget councils_page () {
        var col = page_box ("COUNCILS · WHO REPORTS, WHO MAKES", "Regions and local councils",
            "Each local council reports what its shops and workplaces did, and receives its share of the quotas, in proportion to what its workplaces can make. Leave a capacity empty if it isn't known.");
        for (int ri = 0; ri < plan.regions.length; ri++) {
            var region = plan.regions[ri];
            var box = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
            var head = row (12);
            var rname = text (region.name, (v) => { region.name = v; changed (); }, 280);
            rname.hexpand = false;
            head.append (rname);
            var gap = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            gap.hexpand = true;
            head.append (gap);
            var remove_r = flat ("Remove region");
            remove_r.clicked.connect (() => { plan.regions.remove (region); changed (true); });
            head.append (remove_r);
            box.append (head);
            var heads = new StringBuilder ("Council");
            for (int j = 0; j < plan.products.length; j++) heads.append (",%s (%s)".printf (plan.products[j].name.replace (",", " "), plan.products[j].unit.replace (",", " ")));
            heads.append (",");
            var g = table (heads.str);
            for (int ci = 0; ci < region.councils.length; ci++) {
                var c = region.councils[ci];
                g.attach (text (c.name, (v) => rename_council (c, v), 170), 0, ci + 1);
                for (int j = 0; j < plan.products.length; j++) {
                    var id = plan.products[j].id;
                    g.attach (number (c.has (id) ? (double?) c.cap (id) : null, (v) => {
                        if (v != null) c.capacity.insert (id, v);
                        else {
                            c.capacity.remove (id);
                            c.capacity_period.remove (id);
                        }
                        changed ();
                    }, 96, true), j + 1, ci + 1);
                }
                var remove = flat ("Remove");
                remove.clicked.connect (() => { region.councils.remove (c); changed (true); });
                g.attach (remove, plan.products.length + 1, ci + 1);
            }
            box.append (wide (g));
            var add = row ();
            var nn = new Gtk.Entry ();
            nn.placeholder_text = "A new local council";
            nn.width_request = 220;
            var ab = Crimson.pill ("Add council");
            ab.clicked.connect (() => {
                var name = nn.text.strip ();
                if (name.length == 0) return;
                if (plan.council_named (name, true) != null) { say ("There's already a council called %s.".printf (name), true); refresh (); return; }
                var c = new Council ();
                c.name = name;
                region.councils.add (c);
                changed (true);
            });
            add.append (nn); add.append (ab);
            box.append (add);
            box.append (Crimson.kicker ("CAPACITY: HOW MUCH EACH CAN MAKE IN A PERIOD"));
            col.append (box);
        }
        var add_r = row ();
        var rn = new Gtk.Entry ();
        rn.placeholder_text = "A new region";
        rn.width_request = 240;
        var rb = Crimson.pill ("Add region", true);
        rb.clicked.connect (() => {
            if (rn.text.strip () == "") return;
            var r = new Region ();
            r.name = rn.text.strip ();
            plan.regions.add (r);
            changed (true);
        });
        add_r.append (rn); add_r.append (rb);
        col.append (add_r);
        return col;
    }

    private void rename_council (Council c, string name) {
        if (name == c.name) return;
        var other = plan.council_named (name, true);
        if (other != null && other != c) return;
        for (int i = 0; i < plan.reports.length; i++)
            if (plan.reports[i].council == c.name && Closings.is_closed (plan, plan.reports[i].period)) {
                say ("%s has reports in closed periods, which keep the name they were closed with. Add a council under the new name instead.".printf (c.name), true);
                refresh ();
                return;
            }
        // reports keep their council: they're renamed with it, and the ledger records them again
        var reports = new GenericArray<Report> ();
        for (int i = plan.reports.length - 1; i >= 0; i--)
            if (plan.reports[i].council == c.name) { reports.insert (0, plan.reports[i]); plan.reports.remove_index (i); }
        for (int i = 0; i < reports.length; i++) { reports[i].council = name; Ledger.record (plan, reports[i]); }
        c.name = name;
        changed ();
    }

    // ── Reports ──
    private Gtk.Widget reports_page () {
        var col = page_box ("1 · COMPUTATIONAL LOGGING", "Councils' reports",
            "Each council reports, per product, what was made, what people took out of stock (sold or handed out) and what's left. Every report is recorded in the ledger as it's taken in.");
        var imp = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        imp.append (Crimson.kicker ("TAKE IN REPORTS"));
        imp.append (muted ("A CSV file, one line per council, period and product: %s, and lost if any was lost, spoilt or broken. One file can hold many councils, as a region's does. A capacity file (%s) from Resources sets what councils can make. A signature beside a file (the same name with .asc) is checked. Drop files on this window, choose them, or put them in %s and take them in from the list below.".printf (PlanCsv.REPORT_HEADER, PlanCsv.CAPACITY_HEADER, inbox_folder ())));
        var r1 = row ();
        var choose = Crimson.pill ("Choose report files…", true);
        choose.clicked.connect (() => choose_reports ());
        var blank = Crimson.pill ("Write a blank report form");
        blank.clicked.connect (() => { write_form (); refresh (); });
        r1.append (choose); r1.append (blank);
        imp.append (r1);
        try {
            var dir = Dir.open (inbox_folder ());
            var found = new GenericArray<string> ();
            string? f;
            while ((f = dir.read_name ()) != null) if (f.down ().has_suffix (".csv")) found.add (f);
            found.sort (strcmp);
            for (int i = 0; i < found.length; i++) {
                var file = Path.build_filename (inbox_folder (), found[i]);
                var line = row (12);
                var l = new Gtk.Label (found[i]);
                l.xalign = 0;
                l.hexpand = true;
                line.append (l);
                var b = Crimson.pill ("Take in");
                b.clicked.connect (() => { import_file (file); refresh (); });
                line.append (b);
                imp.append (line);
            }
        } catch (Error e) { }
        col.append (imp);

        var ledger = Ledger.verify (plan);
        var periods = plan.periods ();
        int latest = plan.latest_period ();
        int all = plan.councils ().length;
        foreach (var p in periods) {
            var box = Crimson.panel (Gtk.Orientation.VERTICAL, 6);
            var reports = new GenericArray<Report> ();
            for (int i = 0; i < plan.reports.length; i++) if (plan.reports[i].period == p) reports.add (plan.reports[i]);
            reports.sort ((a, b) => strcmp (a.council, b.council));
            box.append (Crimson.kicker ("PERIOD %d · %d OF %d COUNCILS".printf (p, reports.length, all), p == latest));
            var heads = new StringBuilder ("Council,Taken in,From,Ledger");
            for (int j = 0; j < plan.products.length; j++) heads.append (",%s used up".printf (plan.products[j].name.replace (",", " ")));
            var g = table (heads.str);
            for (int i = 0; i < reports.length; i++) {
                var rep = reports[i];
                bool altered = ledger.is_altered (rep.council, rep.period) || ledger.is_unrecorded (rep.council, rep.period);
                g.attach (cell (rep.council, false, true), 0, i + 1);
                g.attach (cell (local_date (rep.imported)), 1, i + 1);
                g.attach (cell (rep.source), 2, i + 1);
                var badge = Crimson.badge (altered ? "CHANGED" : "RECORDED", altered);
                badge.halign = Gtk.Align.START;
                g.attach (badge, 3, i + 1);
                for (int j = 0; j < plan.products.length; j++) {
                    var l = rep.line (plan.products[j].id);
                    g.attach (cell (l != null ? Engine.fmt (l.depleted) : "–", true), 4 + j, i + 1);
                }
            }
            box.append (wide (g));
            col.append (box);
        }
        return col;
    }

    /// Takes in a file: a plan opens, a CSV is read as councils' reports and recorded, or as their capacity. A
    /// signature beside it (FILE.asc) is checked first, and the plan's trusted keys decide whether it's taken in.
    internal void import_file (string file) {
        if (!FileUtils.test (file, FileTest.EXISTS)) { say ("There's no file %s.".printf (file), true); return; }
        if (file.down ().has_suffix (".json")) { open_file (file); period = plan.latest_period (); return; }
        if (file.down ().has_suffix (".decision")) { take_decision.begin (file, (o, r) => { take_decision.end (r); refresh (); }); return; }
        string target = file.down ().has_suffix (".asc") ? file.substring (0, file.length - 4) : file;
        import_checked.begin (target, (o, r) => { import_checked.end (r); refresh (); });
    }

    private async void import_checked (string file) {
        var name = Path.get_basename (file);
        string text;
        try { FileUtils.get_contents (file, out text); }
        catch (Error e) { say ("%s couldn't be read: %s".printf (name, e.message), true); return; }
        string signer = "";
        var sig_path = file + ".asc";
        if (FileUtils.test (sig_path, FileTest.EXISTS)) {
            try {
                string sig;
                FileUtils.get_contents (sig_path, out sig);
                signer = yield Exchange.Signed.verify (text, sig);
            } catch (Error e) {
                say ("%s wasn't taken in: %s".printf (name, e.message), true);
                return;
            }
        }
        if (plan.settings.trusted_keys.length > 0 && (signer == "" || !Exchange.Signed.trusted (signer, plan.settings.trusted_keys))) {
            say (signer == ""
                ? "%s wasn't taken in: it isn't signed, and this plan only takes files signed by its trusted keys (Economy).".printf (name)
                : "%s wasn't taken in: it's signed by %s, which isn't one of this plan's trusted keys (Economy).".printf (name, Exchange.Signed.spaced (signer)), true);
            return;
        }
        var from = signer == "" ? name + " · unsigned" : "%s · signed by …%s".printf (name, signer.substring (signer.length - 8));
        var first = text.replace ("\r", "").split ("\n");
        string head = "";
        foreach (var l in first) if (l.strip () != "" && !l.chug ().has_prefix ("#")) { head = l.down (); break; }
        if (head.contains ("request") && head.contains ("amount")) {
            var preview = Needs.read (plan, text, from);
            if (preview.changes > 0 && autosave) {
                var more = new StringBuilder (preview.summary () + ".");
                for (int i = 0; i < preview.problems.length && i < 4; i++) more.append ("\n\n" + preview.problems[i]);
                if (preview.problems.length > 4) more.append ("\n\n…and %d more.".printf (preview.problems.length - 4));
                int answer = yield Crimson.ask (this, "Take in %s?".printf (name), more.str, { "Cancel", "Take them in" }, 0, 1, false);
                if (answer != 1) return;
            }
            int n = Needs.apply (plan, preview);
            if (n > 0) changed ();
            var took = "From %s: %s".printf (from, preview.summary ());
            if (preview.problems.length == 0) say (took + ".");
            else say (took + ". " + preview.problems[0], true);
            return;
        }
        if (head.contains ("capacity") && !head.contains ("depleted")) {
            var cap = PlanCsv.read_capacity (plan, text);
            int n = PlanCsv.apply_capacity (plan, cap);
            if (n > 0) changed ();
            var took = "Set %d capacit%s from %s".printf (n, n == 1 ? "y" : "ies", from);
            if (cap.problems.length == 0) say (took + ".");
            else say (took + ", and left out %d line%s: %s".printf (cap.problems.length, cap.problems.length == 1 ? "" : "s", cap.problems[0]), true);
            return;
        }
        {
            var res = PlanCsv.read_reports (plan, text, from);
            int newest = period;
            for (int i = 0; i < res.reports.length; i++) { Ledger.record (plan, res.reports[i]); newest = int.max (newest, res.reports[i].period); }
            if (res.reports.length > 0) { period = newest; changed (); }
            var took = "Took in %d report%s from %s".printf (res.reports.length, res.reports.length == 1 ? "" : "s", from);
            if (res.problems.length == 0) say (took + ".");
            else {
                var some = new StringBuilder ();
                for (int i = 0; i < res.problems.length && i < 5; i++) { if (i > 0) some.append (" "); some.append (res.problems[i]); }
                say (took + ", and left out %d line%s: %s%s".printf (res.problems.length, res.problems.length == 1 ? "" : "s", some.str, res.problems.length > 5 ? " …" : ""), true);
            }
        }
    }

    /// Takes in a council's signed decision on a proposal this plan exported. It's checked (signature, this plan,
    /// the exact proposal, trusted key, not seen before) and shown before it's kept; it changes no quota: the
    /// planners record the decision, with the councils' answers beside the proposal.
    private async void take_decision (string file) {
        var name = Path.get_basename (file);
        try {
            string text;
            FileUtils.get_contents (file, out text);
            var d = yield Exchange.Decision.verify (text);
            if (d.answers == Exchange.Decision.PLANNER && d.recipient == plan.name) {
                int answer = yield Crimson.ask (this, "Take in this decision?",
                    d.summary () + "\n\nSigned by " + Exchange.Signed.spaced (d.signer) + ". It's kept beside the proposal; no quota changes until it's recorded in Plan.",
                    { "Cancel", "Take it in" }, 0, 1, false);
                if (answer != 1) return;
            }
            var a = Decisions.take_answer (plan, d, d.signer);
            period = a.period;
            changed ();
            say ("Took in %s's decision on period %d, %s: %s.".printf (a.council, a.period, d.name, a.outcome));
        } catch (Error e) {
            say ("%s wasn't taken in: %s".printf (name, e.message), true);
        }
    }

    internal void write_form () {
        DirUtils.create_with_parents (inbox_folder (), 0755);
        int next = plan.latest_period () + 1;
        var file = Path.build_filename (inbox_folder (), "report-form-period-%d.csv".printf (next));
        var sb = new StringBuilder (PlanCsv.REPORT_HEADER);
        sb.append_c ('\n');
        var all = plan.councils ();
        for (int c = 0; c < all.length; c++)
            for (int p = 0; p < plan.products.length; p++) sb.append ("%s,%d,%s,,,\n".printf (all[c].name, next, plan.products[p].id));
        try {
            FileUtils.set_contents (file, sb.str);
            say ("Wrote %s: a line for every council and product, to be filled in and taken in.".printf (file));
        } catch (Error e) { say ("The form couldn't be written: " + e.message, true); }
    }

    internal void choose_reports () {
        var d = new Gtk.FileDialog ();
        d.title = "Choose the councils' reports";
        var filter = new Gtk.FileFilter ();
        filter.name = "Council reports, capacity (CSV) and decisions";
        filter.add_pattern ("*.csv");
        filter.add_pattern ("*.decision");
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (filter);
        d.filters = filters;
        d.open_multiple.begin (this, null, (o, res) => {
            try {
                var files = d.open_multiple.end (res);
                for (uint i = 0; i < files.get_n_items (); i++) {
                    var f = (File) files.get_item (i);
                    if (f.get_path () != null) import_file (f.get_path ());
                }
            } catch (Error e) { /* cancelled */ }
        });
    }

    // ── Plan ──
    private Gtk.Widget plan_page () {
        var col = page_box ("2 · SORTING  ·  3 · EXECUTION", "Period %d: the proposals".printf (period),
            "Demand comes from what people took out of stock, smoothed with the periods before and corrected toward the stock each product should hold. Each sector's output then has to cover that demand and every other sector's inputs. These are proposals: a council ratifies, amends or rejects each one.");
        col.append (period_picker ());
        var r = result ();
        if (!r.productive || r.products.length == 0) { col.append (in_panel (muted (r.problem ?? "Nothing to work out yet."))); return col; }

        col.append (Crimson.lcd ({ "LABOUR NEEDED · K H", "AVAILABLE", "PROPOSED", "RECOUNTS" },
            { kh (r.labour_required), r.labour_available != null ? kh ((double) r.labour_available) : "--", kh (r.labour_proposed), "%02d".printf (r.flags.length) }));
        if (!r.fits)
            col.append (in_panel (muted ("The whole need can't be met: " + join (r.limits) + " holds it back. The proposals are the most of it that fits; the difference shows as a shortfall below.")));
        if (!r.ledger_intact)
            col.append (in_panel (muted ("The ledger doesn't check out (Ledger): some reports may have been changed. Recount before deciding.")));

        var dec = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        var closed = Closings.refused (plan, period);
        if (closed != null) {
            dec.append (Crimson.kicker ("PERIOD %d IS CLOSED".printf (period)));
            dec.append (muted (closed + " Its decisions are as it was closed with."));
            col.append (dec);
        }
        else {
            dec.append (Crimson.kicker ("THE COUNCIL DECIDING", true));
            dec.append (who_decides (true));
            dec.append (muted ("Ratify, amend or reject each proposal below. Major shifts need %d votes in favour, and more for than against.".printf (plan.settings.quorum)));
            var all = Crimson.pill ("Ratify every proposal that isn't a major shift");
            all.halign = Gtk.Align.START;
            all.clicked.connect (() => ratify_small ("Ratified %d proposal%s.", "Say which council decides first."));
            dec.append (all);
            col.append (dec);
        }

        var box = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        box.append (Crimson.kicker ("PER PRODUCT"));
        var g = table ("Product,Signal,Need,Proposed,Change,Decision,Turnover (target),Expected demand,Final demand,Capacity used,Labour per unit (h)");
        for (int i = 0; i < r.products.length; i++) {
            var p = r.products[i];
            int row_ = i + 1;
            var named = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            named.valign = Gtk.Align.CENTER;
            named.append (cell ("%s\n%s".printf (p.product.name, p.product.unit), false, true));
            named.append (how_button (p, "How?"));
            g.attach (named, 0, row_);
            var sig = Crimson.badge (signal_word (p.sig), p.sig == StockSignal.RAPID || p.sig == StockSignal.NO_STOCK);
            sig.halign = Gtk.Align.START;
            sig.valign = Gtk.Align.CENTER;
            g.attach (sig, 1, row_);
            g.attach (cell (Engine.fmt (p.gross_output), true), 2, row_);
            bool short_ = r.limited (p) && p.gross_output - p.proposed > p.gross_output * 1e-6;
            g.attach (cell (Engine.fmt (p.proposed) + (short_ ? "\nshort " + Engine.fmt (p.gross_output - p.proposed) : ""), true, true), 3, row_);
            g.attach (cell ((p.change != null ? Engine.signed_percent ((double) p.change) : "first") + (p.major ? "\nMAJOR" : ""), true), 4, row_);
            g.attach (decision_cell (p), 5, row_);
            g.attach (cell ("%s  (%s)".printf (Engine.fmt (p.turnover), Engine.fmt (p.target_turnover)), true), 6, row_);
            var exp_text = Engine.fmt (p.expected_demand);
            if (p.expected_losses > 0) exp_text += "\n+ %s lost".printf (Engine.fmt (p.expected_losses));
            g.attach (cell (exp_text, true), 7, row_);
            g.attach (cell (Engine.fmt (p.final_demand), true), 8, row_);
            g.attach (capacity_bar (p), 9, row_);
            g.attach (cell (Engine.fmt (p.labour_value), true), 10, row_);
        }
        box.append (wide (g));
        box.append (muted ("Need: what has to be made to meet final demand and every other sector's inputs. Labour per unit counts the labour in its inputs too. A major shift, or a first quota, needs a quorum of votes."));
        col.append (box);

        if (r.flags.length > 0 || r.councils_missing.length > 0) {
            var flags = Crimson.panel (Gtk.Orientation.VERTICAL, 6);
            flags.append (Crimson.kicker ("RECOUNTS · FIGURES THAT STAND OUT", true));
            for (int i = 0; i < r.flags.length; i++) flags.append (plain ("%s: %s.".printf (r.flags[i].council, r.flags[i].why)));
            if (r.councils_missing.length > 0)
                flags.append (muted ("Not reported this period: " + join (r.councils_missing) + ". The plan is worked out without them."));
            flags.append (muted ("A flagged council's report should be counted again, region by region and council by council, before quotas that depend on it are decided."));
            col.append (flags);
        }
        return col;
    }

    private static string kh (double h) { return Engine.fixed (h / 1000, h >= 100000 ? 0 : 1); }

    internal static string signal_word (StockSignal s) {
        switch (s) {
        case StockSignal.RAPID: return "RUNNING SHORT";
        case StockSignal.NO_STOCK: return "NO STOCK";
        case StockSignal.LOW: return "OVERSTOCKED";
        default: return "NORMAL";
        }
    }

    private Gtk.Widget capacity_bar (ProductResult p) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        b.width_request = 110;
        b.valign = Gtk.Align.CENTER;
        double? use = p.capacity != null && (double) p.capacity > 0 ? (double?) (p.proposed / (double) p.capacity) : null;
        var bar = new Gtk.LevelBar.for_interval (0, 1);
        bar.value = use != null ? double.min ((double) use, 1) : 0;
        b.append (bar);
        var l = new Gtk.Label (use != null ? Engine.percent ((double) use) : "not known");
        l.add_css_class ("caption");
        l.add_css_class ("muted");
        l.xalign = 0;
        b.append (l);
        return b;
    }

    /// Which council decides, and its votes (the votes only where a major shift is waiting, unless always).
    internal Gtk.Widget who_decides (bool always_votes) {
        // a plain row: a FlowBox here was allocated a narrower width than it was measured for, wrapped into three
        // lines in one line's height, and drew the vote boxes over the text below
        var line = row (12);
        line.halign = Gtk.Align.START;
        var by = new Gtk.Entry ();
        by.text = decided_by;
        by.placeholder_text = "e.g. Northern Regional Council";
        by.width_request = 300;
        by.changed.connect (() => { decided_by = by.text.strip (); });
        line.append (labelled (simple ? "Which council is deciding" : "Council", by));
        bool waiting = always_votes;
        var r = result ();
        for (int i = 0; i < r.products.length; i++)
            if (r.products[i].major && Decisions.find (plan, period, r.products[i].product.id) == null) waiting = true;
        if (waiting) {
            line.append (labelled ("Votes for", votes (votes_for, (v) => { votes_for = v; })));
            line.append (labelled ("Against", votes (votes_against, (v) => { votes_against = v; })));
        }
        return line;
    }

    internal delegate void SetVotes (int v);

    /// A number of votes, counted as it's typed.
    private static Gtk.Entry votes (int value, owned SetVotes set) {
        var e = new Gtk.Entry ();
        e.text = value.to_string ();
        e.width_request = 70;
        e.xalign = 1;
        e.input_purpose = Gtk.InputPurpose.DIGITS;
        e.changed.connect (() => {
            int v = 0;
            if (int.try_parse (e.text.strip (), out v) && v >= 0) set (v);
            else if (e.text.strip () == "") set (0);
        });
        return e;
    }

    internal void ratify_small (string done, string who_first) {
        if (decided_by.strip () == "") { say (who_first, true); refresh (); return; }
        var r = result ();
        int n = 0;
        for (int i = 0; i < r.products.length; i++) {
            var p = r.products[i];
            if (p.major || Decisions.find (plan, period, p.product.id) != null) continue;
            if (Decisions.decide (plan, period, p, DecisionStatus.RATIFIED, null, decided_by, votes_for, votes_against) == null) n++;
        }
        if (n > 0) changed ();
        say (done.printf (n, n == 1 ? "" : "s"));
        refresh ();
    }

    internal void decide (ProductResult p, DecisionStatus st, double? value) {
        var err = Decisions.decide (plan, period, p, st, value, decided_by, votes_for, votes_against);
        if (err != null) refused.insert (p.product.id, err);
        else { refused.remove (p.product.id); changed (); }
        refresh ();
    }

    /// Why the last try at deciding a product was refused, in red, said once.
    internal void show_refusal (Gtk.Box box, string product_id) {
        var why = refused.get (product_id);
        if (why == null) return;
        var l = new Gtk.Label (why);
        l.wrap = true;
        l.xalign = 0;
        l.max_width_chars = 60;
        l.add_css_class ("error");
        box.append (l);
        refused.remove (product_id);
    }

    /// The council named in the latest decision, so it needn't be typed again each time.
    private void remember_council () {
        QuotaDecision? last = null;
        for (int i = 0; i < plan.decisions.length; i++)
            if (last == null || time_of (plan.decisions[i].when) > time_of (last.when)) last = plan.decisions[i];
        if (last != null && decided_by == "") decided_by = last.decided_by;
    }

    private async void export_proposal (string product) {
        try {
            var q = Decisions.proposal (plan, period, product);
            int answer = yield Crimson.ask (this, "Sign this proposal for Council?",
                q.resolution () + "\n\nUses your default GnuPG signing key. Anyone with the file can read it.",
                { "Cancel", "Sign proposal" }, 0, 1, true);
            if (answer != 1) return;
            var dialog = new Gtk.FileDialog ();
            dialog.title = "Save a signed proposal";
            dialog.initial_name = "period-%d-%s.quota".printf (period, q.reference ().substring (0, 12));
            var file = yield dialog.save (this, null);
            var data = yield q.sign ();
            var stream = yield file.create_async (FileCreateFlags.PRIVATE, Priority.DEFAULT, null);
            size_t written;
            yield stream.write_all_async (data.data, Priority.DEFAULT, null, out written);
            yield stream.close_async ();
            Decisions.exported (plan, q);
            changed ();
        } catch (IOError.EXISTS e) {
            yield Crimson.tell (this, "Choose a new name", "A signed proposal cannot replace an existing file.");
        } catch (Error e) {
            if (!(e is Gtk.DialogError.DISMISSED)) yield Crimson.tell (this, "Couldn't export the proposal", e.message);
        }
    }

    private Gtk.Widget decision_cell (ProductResult p) {
        var s = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        s.width_request = 210;
        s.valign = Gtk.Align.CENTER;
        var d = Decisions.find (plan, period, p.product.id);
        if (d != null) {
            var b = Crimson.badge (d.status.word ().up (), d.status != DecisionStatus.REJECTED);
            b.halign = Gtk.Align.START;
            s.append (b);
            var l = new Gtk.Label ((d.value != null ? Engine.fmt ((double) d.value) + " " + p.product.unit : "no quota") + " · " + d.decided_by);
            l.add_css_class ("caption");
            l.wrap = true;
            l.xalign = 0;
            s.append (l);
            if (Closings.is_closed (plan, period)) return s;
            var again = flat ("Decide again");
            again.halign = Gtk.Align.START;
            again.clicked.connect (() => { take_back (d); });
            s.append (again);
            return s;
        }
        if (Closings.is_closed (plan, period)) {
            var l = new Gtk.Label ("Not decided; the period is closed, so the last enacted quota stands");
            l.add_css_class ("caption");
            l.wrap = true;
            l.xalign = 0;
            s.append (l);
            return s;
        }
        var send = flat ("Export for Council…");
        send.halign = Gtk.Align.START;
        send.clicked.connect (() => export_proposal.begin (p.product.id));
        s.append (send);
        answers_cell (s, p);
        show_refusal (s, p.product.id);
        var buttons = row (4);
        var ok = Crimson.pill ("Ratify");
        ok.clicked.connect (() => decide (p, DecisionStatus.RATIFIED, null));
        var no = Crimson.pill ("Reject");
        no.clicked.connect (() => decide (p, DecisionStatus.REJECTED, null));
        buttons.append (ok); buttons.append (no);
        s.append (buttons);
        var am = row (4);
        var amount = new Gtk.Entry ();
        amount.placeholder_text = "amend to";
        amount.width_request = 90;
        var amend = Crimson.pill ("Amend");
        amend.clicked.connect (() => {
            double v = 0;
            if (double.try_parse (amount.text.strip (), out v)) decide (p, DecisionStatus.AMENDED, v);
            else { say (p.product.name + ": give the amended quota as a number.", true); refresh (); }
        });
        am.append (amount); am.append (amend);
        s.append (am);
        return s;
    }

    /// The councils' signed decisions on a proposal, and a button to record what they come to (each council one
    /// vote). Recording still goes through the plan's own rules: a major shift needs its quorum.
    private void answers_cell (Gtk.Box s, ProductResult p) {
        var list = Decisions.answers (plan, period, p.product.id);
        if (list.length == 0) return;
        s.append (muted ("Replies to the latest proposal (%.12s)".printf (list[0].proposal)));
        for (int i = 0; i < list.length; i++) {
            var a = list[i];
            string what;
            if (a.outcome == "adopted") what = "%s %s".printf (Engine.fmt (a.amount), p.product.unit);
            else what = a.outcome;
            string how = "withdrawn";
            if (a.how != "") how = "by " + a.how;
            var l = new Gtk.Label ("%s: %s (%s)".printf (a.council, what, how));
            l.add_css_class ("caption");
            l.wrap = true;
            l.xalign = 0;
            s.append (l);
        }
        var f = Decisions.from_answers (plan, period, p);
        if (f.why_not != null) { s.append (muted (f.why_not)); return; }
        var take = Crimson.pill ("Record the councils' decision");
        take.halign = Gtk.Align.START;
        take.clicked.connect (() => {
            var who = new StringBuilder ();
            for (int i = 0; i < list.length; i++) { if (who.len > 0) who.append (", "); who.append (list[i].council); }
            var err = Decisions.decide (plan, period, p, f.status, f.value, who.str, f.votes_for, f.votes_against, f.note);
            if (err != null) refused.insert (p.product.id, err);
            else { refused.remove (p.product.id); changed (); }
            refresh ();
        });
        s.append (take);
    }

    internal Gtk.Widget period_picker () {
        var periods = plan.periods ();
        var line = row (10);
        var l = new Gtk.Label ("Period");
        l.add_css_class ("h2");
        line.append (l);
        if (periods.length == 0) { line.append (muted ("No reports yet")); return line; }
        string[] items = {};
        int at = 0;
        int latest = plan.latest_period ();
        for (int i = 0; i < periods.length; i++) {
            items += "%d%s%s".printf (periods[i], periods[i] == latest ? " (latest)" : "", Closings.is_closed (plan, periods[i]) ? " · closed" : "");
            if (periods[i] == period) at = i;
        }
        var box = new Gtk.DropDown.from_strings (items);
        box.selected = at;
        box.notify["selected"].connect (() => {
            var chosen = periods[box.selected];
            if (chosen != period) { period = chosen; Idle.add (() => { refresh (); return Source.REMOVE; }); }
        });
        line.append (box);
        return line;
    }

    // ── Quotas ──
    private Gtk.Widget quotas_page () {
        var col = page_box ("3 · EXECUTION · QUOTAS ENACTED", "Period %d: quotas by council".printf (period),
            "What the councils enacted, shared among the local councils in proportion to what each can make, region by region. Export writes one file per council, to send to its workplaces.");
        col.append (period_picker ());
        var sum = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        sum.append (Crimson.kicker ("THE PERIOD'S QUOTAS"));
        var g = table ("Product,Proposed,Decision,Quota,Decided by,Votes");
        for (int i = 0; i < plan.products.length; i++) {
            var p = plan.products[i];
            var d = Decisions.find (plan, period, p.id);
            g.attach (cell (p.name, false, true), 0, i + 1);
            g.attach (cell (d == null ? "–" : Engine.fmt (d.proposed) + " " + p.unit, true), 1, i + 1);
            var b = d == null ? Crimson.badge ("UNDECIDED") : Crimson.badge (d.status.word ().up (), d.status != DecisionStatus.REJECTED);
            b.halign = Gtk.Align.START;
            g.attach (b, 2, i + 1);
            g.attach (cell (d != null && d.value != null ? Engine.fmt ((double) d.value) + " " + p.unit : "–", true, true), 3, i + 1);
            g.attach (cell (d != null ? d.decided_by : ""), 4, i + 1);
            string votes = "";
            if (d != null) votes = d.major ? "%d for, %d against (quorum %d)".printf (d.votes_for, d.votes_against, d.quorum) : "not needed";
            g.attach (cell (votes), 5, i + 1);
        }
        sum.append (g);
        col.append (sum);

        var quotas = Engine.disaggregate (plan, period);
        if (quotas.length == 0) {
            col.append (in_panel (muted ("No quota has been enacted for this period yet: ratify or amend the proposals in Plan.")));
            return col;
        }
        var regions = new GenericArray<string> ();
        for (int i = 0; i < quotas.length; i++) if (!Engine.contains (regions, quotas[i].region)) regions.add (quotas[i].region);
        for (int ri = 0; ri < regions.length; ri++) {
            var box = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
            box.append (Crimson.kicker (regions[ri].up (), true));
            box.append (wide (shares_table (quotas, regions[ri], "–")));
            col.append (box);
        }
        var export = Crimson.pill ("Export the quotas", true);
        export.halign = Gtk.Align.START;
        export.clicked.connect (() => { export_quotas (); refresh (); });
        col.append (export);
        return col;
    }

    /// The councils' shares, a row per council (region: only that region's; "" every one).
    internal Gtk.Grid shares_table (GenericArray<CouncilQuota> quotas, string region, string none) {
        var heads = new StringBuilder ("Council");
        for (int j = 0; j < plan.products.length; j++) heads.append (",%s (%s)".printf (plan.products[j].name.replace (",", " "), plan.products[j].unit.replace (",", " ")));
        var t = table (heads.str);
        var councils = new GenericArray<string> ();
        for (int i = 0; i < quotas.length; i++)
            if ((region == "" || quotas[i].region == region) && !Engine.contains (councils, quotas[i].council)) councils.add (quotas[i].council);
        for (int c = 0; c < councils.length; c++) {
            t.attach (cell (councils[c], false, true), 0, c + 1);
            for (int j = 0; j < plan.products.length; j++) {
                string v = none;
                for (int i = 0; i < quotas.length; i++)
                    if (quotas[i].council == councils[c] && quotas[i].product == plan.products[j].id) v = Engine.fmt (quotas[i].quota);
                t.attach (cell (v, true), j + 1, c + 1);
            }
        }
        return t;
    }

    internal void export_quotas () {
        var folder = Path.build_filename (plans_folder (), "Quotas", PlanCsv.safe (plan.name), "period-%d".printf (period));
        try {
            var files = PlanCsv.export_quotas (plan, period, folder);
            say ("Wrote %d files to %s: one for everything, and one for each council in its region's folder.".printf (files.length, folder));
        } catch (Error e) { say ("The quotas couldn't be written: " + e.message, true); }
    }

    // ── Ledger ──
    private Gtk.Widget ledger_page () {
        var col = page_box ("VERIFICATION LEDGER", "Every report, sealed as it came in",
            "Each report is recorded with a checksum of its figures, and each entry is sealed with the one before it. A report changed afterwards no longer matches, and an entry changed or removed breaks the chain from there on.");
        var check = Ledger.verify (plan);
        var head = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        head.append (Crimson.kicker (check.ok ? "CHECKED · INTACT" : "CHECKED · PROBLEM", true));
        head.append (plain (check.summary (), true));
        col.append (head);
        var box = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        box.append (Crimson.kicker ("%d ENTRIES".printf (plan.ledger.length)));
        var g = table ("#,Council,Period,Report's checksum,Sealed with,Entry,Recorded");
        int row_ = 1;
        for (int i = plan.ledger.length - 1; i >= 0 && row_ <= 200; i--, row_++) {
            var e = plan.ledger[i];
            g.attach (cell ((e.index + 1).to_string (), true), 0, row_);
            g.attach (cell (e.council, false, true), 1, row_);
            g.attach (cell (e.period.to_string (), true), 2, row_);
            g.attach (mono (e.report.substring (0, int.min (16, e.report.length))), 3, row_);
            g.attach (mono (e.previous.substring (0, int.min (16, e.previous.length))), 4, row_);
            g.attach (mono (e.hash.substring (0, int.min (16, e.hash.length))), 5, row_);
            g.attach (cell (local_date (e.when, true)), 6, row_);
        }
        box.append (wide (g));
        if (plan.ledger.length > 200) box.append (muted ("The newest 200 are shown; every entry is checked."));
        col.append (box);
        return col;
    }

    // ── files ──

    private static string path_for (Plan plan) {
        DirUtils.create_with_parents (plans_folder (), 0700);
        var b = PlanCsv.safe (plan.name);
        var p = Path.build_filename (plans_folder (), b + ".plan.json");
        for (int k = 2; FileUtils.test (p, FileTest.EXISTS); k++) p = Path.build_filename (plans_folder (), "%s %d.plan.json".printf (b, k));
        return p;
    }

    /// The plans in Plans, the newest first.
    private static GenericArray<string> plan_files () {
        var list = new GenericArray<string> ();
        try {
            var d = Dir.open (plans_folder ());
            string? f;
            while ((f = d.read_name ()) != null) if (f.has_suffix (".plan.json")) list.add (Path.build_filename (plans_folder (), f));
        } catch (Error e) { }
        list.sort ((a, b) => {
            var x = mtime (a), y = mtime (b);
            return x < y ? 1 : x > y ? -1 : 0;
        });
        return list;
    }

    private static int64 mtime (string f) {
        try { return File.new_for_path (f).query_info (FileAttribute.TIME_MODIFIED, 0).get_modification_date_time ().to_unix (); }
        catch (Error e) { return 0; }
    }

    private static string modified (string f) {
        try { return File.new_for_path (f).query_info (FileAttribute.TIME_MODIFIED, 0).get_modification_date_time ().to_local ().format ("%-d %b %Y %H:%M"); }
        catch (Error e) { return ""; }
    }

    private static string? latest_plan () {
        var list = plan_files ();
        return list.length > 0 ? list[0] : null;
    }

    internal void open_file (string file, bool quiet = false) {
        try {
            plan = Plan.load (file);
            save_warning.visible = false;
            path = file;
            result_ = null;
            if (!quiet) say ("Opened %s.".printf (Path.get_basename (file)));
        } catch (Error e) {
            if (quiet) { plan = Example.small_economy (); path = path_for (plan); save_plan (); }
            say ("%s couldn't be opened: %s".printf (Path.get_basename (file), e.message), true);
        }
    }

    internal void new_plan (bool empty) {
        plan = empty ? new Plan () : Example.small_economy ();
        if (autosave) path = path_for (plan);
        period = plan.latest_period ();
        result_ = null;
        save_plan ();
        if (empty && simple) set_view (false, false);
        say (empty ? "A new, empty plan: add products in Economy and councils in Councils, then take in their reports." : "Opened a copy of the example economy.");
        show_page (empty ? "economy" : simple ? "simple" : "overview");
    }

    internal void save_plan () {
        if (!autosave || path == null) return;
        try {
            plan.save (path);
            save_warning.visible = false;
        } catch (Error e) { save_warning.failed (e); }
    }

    // ── the view: simple or advanced, remembered ──

    private static string view_file () {
        return Path.build_filename (Environment.get_user_config_dir (), "crimson-planner", "view");
    }

    /// The view last used on this computer (simple, unless the advanced one was chosen).
    private static bool load_simple () {
        string text;
        try { return !FileUtils.get_contents (view_file (), out text) || text.strip () != "advanced"; }
        catch (Error e) { return true; }
    }

    internal void set_view (bool simple_view, bool show = true) {
        simple = simple_view;
        if (autosave)
            try {
                DirUtils.create_with_parents (Path.get_dirname (view_file ()), 0755);
                FileUtils.set_contents (view_file (), simple_view ? "simple\n" : "advanced\n");
            } catch (Error e) { }
        build_nav ();
        if (show) show_page (simple_view ? "simple" : "overview");
    }

    /// For the screenshots: a page of the example (at a period, or the latest), without saving anything.
    public void sample (string page_id, int at_period = 0) {
        if (at_period > 0) period = at_period;
        decided_by = "Northern Regional Council";
        simple = page_id == "simple" || page_id == "howto";
        result_ = null;
        build_nav ();
        show_page (page_id);
    }
}

}
