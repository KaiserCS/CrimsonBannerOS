// SPDX-License-Identifier: GPL-3.0-or-later
// "How was this calculated?": a product's proposal, explained from its own figures (trace.vala), first in a few
// sentences and then step by step, each figure with the sum that gives it. It reads the plan; it changes nothing.
using Planner;
using Planner.Ui;

public class ExplainWindow : Gtk.Window {
    /// The steps, grouped as the calculation runs (trace.vala's IDs).
    private const string[] GROUPS = {
        "Reported this period", "produced depleted stock lost",
        "What people will need", "expected_demand expected_losses target_stock stock_correction final_demand",
        "What has to be made", "intermediate_use gross_output",
        "What fits", "capacity labour_scale proposed labour_value",
        "Compared with before", "last_enacted change"
    };

    public Explanation explanation { get; private set; }
    /// Where the window's own parts go after the steps (the optional local explanation, LOCAL-AI-PLAN.md).
    public Gtk.Box extra { get; private set; }
    private Gtk.ScrolledWindow scroll;

    public ExplainWindow (Gtk.Window parent, PlanResult r, Explanation e) {
        explanation = e;
        transient_for = parent;
        modal = false;
        title = "How %s's proposal was worked out".printf (e.product_name);
        default_width = 720;
        default_height = 760;

        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        col.margin_start = 26; col.margin_end = 26; col.margin_top = 22; col.margin_bottom = 22;
        col.append (Crimson.kicker ("Period %d".printf (e.period)));
        var heading = new Gtk.Label (title);
        heading.add_css_class ("h1");
        heading.xalign = 0;
        heading.wrap = true;
        col.append (heading);
        string from;
        if (r.councils_reporting.length == 0) from = "No council has reported for this period.";
        else from = "From the reports of %s. Figures are rounded to show them; the arithmetic keeps every digit.".printf (
            PlannerWindow.join (r.councils_reporting));
        col.append (PlannerWindow.muted (from));

        var short_ = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        short_.append (Crimson.kicker ("In short", true));
        var summary = plain (e.summary ());
        summary.max_width_chars = 76;
        short_.append (summary);
        col.append (short_);

        var steps = Crimson.panel (Gtk.Orientation.VERTICAL, 6);
        steps.append (Crimson.kicker ("Step by step", true));
        // one grid for every group, so the figures line up down the whole panel
        var grid = new Gtk.Grid ();
        grid.column_spacing = 18;
        grid.row_spacing = 2;
        int row = 0;
        for (int g = 0; g < GROUPS.length; g += 2) {
            var group = Crimson.kicker (GROUPS[g]);
            group.margin_top = g == 0 ? 2 : 10;
            group.margin_bottom = 2;
            grid.attach (group, 0, row++, 3, 1);
            foreach (var id in GROUPS[g + 1].split (" ")) {
                var s = e.step (id);
                if (s == null) continue;
                var name = new Gtk.Label ("<b>%s</b>".printf (Markup.escape_text (s.label)));
                name.use_markup = true;
                name.xalign = 0;
                name.valign = Gtk.Align.START;
                name.width_chars = 20;
                name.wrap = true;
                grid.attach (name, 0, row);
                var figure = new Gtk.Label (s.shown ());
                figure.xalign = 1;
                figure.valign = Gtk.Align.START;
                var tabular = new Pango.AttrList ();
                tabular.insert (Pango.AttrFontFeatures.@new ("tnum 1"));
                figure.attributes = tabular;
                if (s.value == null) figure.add_css_class ("muted");
                grid.attach (figure, 1, row);
                var how = new Gtk.Label (s.how);
                how.add_css_class ("caption");
                how.xalign = 0;
                how.wrap = true;
                how.hexpand = true;
                how.max_width_chars = 52;
                how.margin_bottom = 6;
                grid.attach (how, 2, row);
                // a screen reader hears each step as one sentence
                name.update_property (Gtk.AccessibleProperty.LABEL, "%s: %s. %s".printf (s.label, s.shown (), s.how), -1);
                row++;
            }
        }
        steps.append (grid);
        col.append (steps);

        if (e.sources.length > 0) {
            var src = Crimson.panel (Gtk.Orientation.VERTICAL, 6);
            src.append (Crimson.kicker ("The councils' reports", true));
            var table = new Gtk.Grid ();
            table.column_spacing = 18;
            table.row_spacing = 4;
            string[] heads = { "Council", "Made", "Used up", "In stock", "Lost" };
            for (int c = 0; c < heads.length; c++) {
                var h = Crimson.kicker (heads[c]);
                h.wrap = false;
                h.xalign = c == 0 ? 0 : 1;
                table.attach (h, c, 0);
            }
            for (int i = 0; i < e.sources.length; i++) {
                var s = e.sources[i];
                double[] figures = { s.produced, s.depleted, s.stock, s.lost };
                var name = new Gtk.Label (s.council);
                name.xalign = 0;
                table.attach (name, 0, i + 1);
                for (int c = 0; c < figures.length; c++) {
                    var l = new Gtk.Label (Engine.fmt (figures[c]));
                    l.xalign = 1;
                    var tab = new Pango.AttrList ();
                    tab.insert (Pango.AttrFontFeatures.@new ("tnum 1"));
                    l.attributes = tab;
                    table.attach (l, c + 1, i + 1);
                }
            }
            src.append (table);
            src.append (PlannerWindow.muted ("In %s, as each council reported it. The figures above are these added up.".printf (e.unit)));
            col.append (src);
        }

        extra = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        col.append (extra);

        var close = Crimson.pill ("Close");
        close.halign = Gtk.Align.END;
        close.clicked.connect (() => this.close ());

        scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = col;
        scroll.hexpand = true;
        scroll.vexpand = true;
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        page.append (scroll);
        page.append (close);
        child = Crimson.glass_page (this, page, null, close);

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k == Gdk.Key.Escape) { this.close (); return true; }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);
    }

    /// To the foot of the window, where the local explanation is (for the pictures).
    public void scroll_to_end () {
        var adj = scroll.vadjustment;
        adj.value = adj.upper - adj.page_size;
    }
}
