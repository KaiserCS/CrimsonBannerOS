// SPDX-License-Identifier: GPL-3.0-or-later
// The advanced view's Needs and Results pages (PLAN.md 2 and 4): what councils have asked for and what's still owed,
// and each product's period planned against what happened (needs.vala, results.vala).
namespace Planner {

using Ui;

public class PeriodPages : Object {
    private unowned PlannerWindow w;

    public PeriodPages (PlannerWindow w) { this.w = w; }

    /// Whether the reopening form is showing, for the period it's for.
    private int reopening;
    private string reopen_reason = "";

    private static Gtk.Label muted (string text) { return PlannerWindow.muted (text); }

    // ── Needs ──

    public Gtk.Widget needs_page () {
        var plan = w.plan;
        int t = w.period;
        var col = w.page_box ("1 · LOGGING · NEEDS", "Needs",
            "What councils have asked for, by request, and what's been delivered or cancelled against it. What's still owed at the end of a period, and due by the next one, is added to that product's need for the next period, once: delivered and cancelled are running totals, so taking the same figures in again changes nothing.");

        var imp = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        imp.append (Crimson.kicker ("TAKE IN NEEDS"));
        imp.append (muted ("A CSV file of a council's requests at the end of a period: %s, and kind and note if given. Delivered and cancelled are totals to date. A request taken in again is brought up to date; one whose amount, product or due period changed is left out, as a changed request needs a new reference. A signature beside the file (.asc) is checked, as for reports.".printf (Needs.HEADER)));
        var choose = Crimson.pill ("Choose a needs file…", true);
        choose.halign = Gtk.Align.START;
        choose.clicked.connect (() => w.choose_reports ());
        imp.append (choose);
        col.append (imp);

        col.append (add_form ());

        var list = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        int owed = 0;
        for (int i = 0; i < plan.needs.length; i++) if (plan.needs[i].outstanding (t) > 1e-9) owed++;
        int late = Needs.overdue (plan, t);
        list.append (Crimson.kicker ("AT THE END OF PERIOD %d".printf (t), true));
        if (plan.needs.length == 0) {
            list.append (muted ("No needs yet. Take in a council's needs file, or add one above."));
            col.append (list);
            return col;
        }
        string head;
        string late_text = "";
        if (late == 1) late_text = ", 1 of them overdue";
        else if (late > 1) late_text = ", %d of them overdue".printf (late);
        string count = owed == 1 ? "1 need is" : "%d needs are".printf (owed);
        if (owed == 0) head = "Every need known by period %d is met or cancelled.".printf (t);
        else head = "%s still owed%s. What's due by period %d is in the plan for it, once.".printf (count, late_text, t + 1);
        list.append (plain (head));

        var g = table ("Request,Council,Product,Asked for,Due,Delivered to date,Cancelled to date,Still owed,Kind,In the plan,In usual use");
        var order = new GenericArray<Need> ();
        for (int i = 0; i < plan.needs.length; i++) order.add (plan.needs[i]);
        order.sort_with_data ((a, b) => {
            bool oa = a.outstanding (t) > 1e-9, ob = b.outstanding (t) > 1e-9;
            if (oa != ob) return oa ? -1 : 1;
            if (a.due != b.due) return a.due - b.due;
            return strcmp (a.id, b.id);
        });
        for (int i = 0; i < order.length; i++) {
            var n = order[i];
            var p = plan.product (n.product);
            string unit = p == null ? "" : " " + p.unit;
            int row = i + 1;
            g.attach (cell (n.id, false, true), 0, row);
            g.attach (cell (n.council), 1, row);
            g.attach (cell (p == null ? n.product : p.name), 2, row);
            g.attach (cell (Engine.fmt (n.amount) + unit, true), 3, row);
            g.attach (cell ("period %d".printf (n.due)), 4, row);
            if (n.at (t) == null) {
                g.attach (cell ("–", true), 5, row);
                g.attach (cell ("–", true), 6, row);
                g.attach (cell ("not known yet", true), 7, row);
            } else {
                var delivered = number (n.delivered_by (t), (v) => set_totals (n, v ?? 0, n.cancelled_by (t)), 90);
                delivered.update_property (Gtk.AccessibleProperty.LABEL, "%s delivered to the end of period %d".printf (n.id, t), -1);
                var cancelled = number (n.cancelled_by (t), (v) => set_totals (n, n.delivered_by (t), v ?? 0), 90);
                cancelled.update_property (Gtk.AccessibleProperty.LABEL, "%s cancelled to the end of period %d".printf (n.id, t), -1);
                bool open = !Closings.is_closed (plan, t);
                delivered.sensitive = open;
                cancelled.sensitive = open;
                g.attach (delivered, 5, row);
                g.attach (cancelled, 6, row);
                double o = n.outstanding (t);
                var left = cell (o > 1e-9 ? Engine.fmt (o) + unit : "met", true, o > 1e-9 && n.due <= t);
                g.attach (left, 7, row);
            }
            g.attach (cell (n.kind), 8, row);
            g.attach (cell (state (n, t)), 9, row);
            var usual = new Gtk.CheckButton ();
            usual.update_property (Gtk.AccessibleProperty.LABEL, "%s is already in usual use".printf (n.id), -1);
            usual.active = n.in_forecast;
            usual.tooltip_text = "Tick when this request is part of what people usually use, which expected demand already counts: it isn't added again.";
            usual.toggled.connect (() => { n.in_forecast = usual.active; w.changed (true); });
            g.attach (usual, 10, row);
        }
        list.append (wide (g));
        if (Closings.is_closed (plan, t))
            list.append (muted ("Delivered and cancelled are what the request had by the end of period %d. The period is closed, so they're as it was closed with: reopen it in Results to correct them.".printf (t)));
        else
            list.append (muted ("Delivered and cancelled are what the request had by the end of period %d. Change them here when a council tells you by other means; the change is kept as made by hand.".printf (t)));
        col.append (list);
        return col;
    }

    private string state (Need n, int t) {
        if (n.at (t) == null) return "Not known by period %d".printf (t);
        if (n.outstanding (t) <= 1e-9) return "Nothing owed";
        if (n.in_forecast) return "In usual use";
        if (n.due > t + 1) return "Due in period %d".printf (n.due);
        return "Period %d's plan".printf (t + 1);
    }

    private void set_totals (Need n, double delivered, double cancelled) {
        int t = w.period;
        var closed = Closings.refused (w.plan, t);
        if (closed != null) { w.say (closed, true); w.refresh (); return; }
        if (delivered + cancelled > n.amount * (1 + 1e-9)) {
            w.say ("%s: more delivered and cancelled (%s) than was asked for (%s).".printf (n.id, Engine.fmt (delivered + cancelled), Engine.fmt (n.amount)), true);
            w.refresh ();
            return;
        }
        var before = n.at (t - 1);
        if (before != null && (delivered < before.delivered - 1e-9 || cancelled < before.cancelled - 1e-9)) {
            w.say ("%s: running totals can't fall below period %d's (%s delivered, %s cancelled).".printf (
                n.id, before.period, Engine.fmt (before.delivered), Engine.fmt (before.cancelled)), true);
            w.refresh ();
            return;
        }
        Needs.add_update (n, t, delivered, cancelled, "by hand");
        w.changed (true);
    }

    private Gtk.Widget add_form () {
        var plan = w.plan;
        var box = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        box.append (Crimson.kicker ("ADD A NEED BY HAND"));
        var councils = plan.councils ();
        var council_names = new Gtk.StringList (null);
        for (int i = 0; i < councils.length; i++) council_names.append (councils[i].name);
        var product_names = new Gtk.StringList (null);
        for (int i = 0; i < plan.products.length; i++) product_names.append ("%s (%s)".printf (plan.products[i].name, plan.products[i].unit));
        var kinds = new Gtk.StringList (null);
        foreach (var k in Needs.KINDS) kinds.append (k);
        var reference = new Gtk.Entry ();
        reference.placeholder_text = "R-2026-010";
        reference.width_request = 130;
        var council = new Gtk.DropDown (council_names, null);
        var product = new Gtk.DropDown (product_names, null);
        var kind = new Gtk.DropDown (kinds, null);
        var amount = new Gtk.Entry ();
        amount.input_purpose = Gtk.InputPurpose.NUMBER;
        amount.width_request = 90;
        var due = new Gtk.Entry ();
        due.input_purpose = Gtk.InputPurpose.DIGITS;
        due.width_request = 70;
        due.text = (w.period + 1).to_string ();
        var add = Crimson.pill ("Add need", true);
        add.valign = Gtk.Align.END;
        var r = row (10);
        r.append (labelled ("Request", reference));
        r.append (labelled ("Council", council));
        r.append (labelled ("Product", product));
        r.append (labelled ("Amount", amount));
        r.append (labelled ("Due in period", due));
        r.append (labelled ("Kind", kind));
        r.append (add);
        box.append (wide (r));
        add.clicked.connect (() => {
            var id = reference.text.strip ();
            double a = 0;
            int d = 0;
            if (id == "") { w.say ("Give the request its reference.", true); w.refresh (); return; }
            if (councils.length == 0 || plan.products.length == 0) { w.say ("Add councils and products first.", true); w.refresh (); return; }
            var closed = Closings.refused (plan, int.max (w.period, 1));
            if (closed != null) { w.say (closed + " Add the need in an open period.", true); w.refresh (); return; }
            var named = councils[(int) council.selected].name;
            if (Needs.find (plan, named, id) != null) { w.say ("%s already has a need %s.".printf (named, id), true); w.refresh (); return; }
            if (!double.try_parse (amount.text.strip (), out a) || a <= 0 || !a.is_finite ()) { w.say ("The amount has to be a number above 0.", true); w.refresh (); return; }
            if (!int.try_parse (due.text.strip (), out d) || d < 1) { w.say ("The period it's due has to be a whole number from 1.", true); w.refresh (); return; }
            var n = new Need ();
            n.id = id;
            n.council = named;
            n.product = plan.products[(int) product.selected].id;
            n.amount = a;
            n.raised = int.max (w.period, 1);
            n.due = d;
            n.kind = Needs.KINDS[(int) kind.selected];
            plan.needs.add (n);
            Needs.add_update (n, n.raised, 0, 0, "by hand");
            w.say ("Added %s.".printf (id));
            w.changed (true);
        });
        return box;
    }

    // ── Results ──

    private string selected_measure = "production";

    private Gtk.Widget reason_field (Results.Comparison c, string name, string title, bool closed) {
        if (!c.differs ()) return cell ("–");
        if (closed) return cell (Results.reason_label (c.reason));
        string[] labels = {};
        uint selected = 0;
        foreach (var code in Results.REASONS) {
            if (c.reason == code) selected = labels.length;
            labels += Results.reason_label (code);
        }
        var choice = new Gtk.DropDown.from_strings (labels);
        choice.selected = selected;
        choice.update_property (Gtk.AccessibleProperty.LABEL,
            "Reason for the difference in %s for %s in period %d".printf (title.down (), name, c.period), -1);
        choice.notify["selected"].connect (() => {
            uint index = choice.selected;
            if (index >= Results.REASONS.length) return;
            try {
                Results.record_reason (w.plan, c, Results.REASONS[index]);
                w.changed (Closings.revising (w.plan, c.period) != null);
            } catch (Error e) { w.say (e.message, true); w.refresh (); }
        });
        return choice;
    }

    // Use the same precision on both sides of a comparison and its difference, including thousands.
    private string quantity (double? value) {
        if (value == null) return "–";
        double x = (double) value;
        if (x > 0 && x < 0.000001) return "<0.000001";
        string[] parts = Engine.fixed (x, x < 0.01 ? 6 : 3).split (".");
        var whole = Engine.grouped (double.parse (parts[0]));
        return parts.length == 1 ? whole : whole + "." + parts[1];
    }

    private string difference_text (Results.Comparison c) {
        var delta = c.difference ();
        if (delta == null) return "–";
        double d = (double) delta;
        if (d == 0) return "0";
        return (d > 0 ? "+" : "−") + quantity (Math.fabs (d));
    }

    private Gtk.Widget comparison_panel (Results.Review v) {
        var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 10);
        var stack = new Gtk.Stack ();
        stack.hhomogeneous = false;
        stack.vhomogeneous = false;
        var tabs = new Gtk.StackSwitcher ();
        tabs.stack = stack;
        tabs.halign = Gtk.Align.START;
        panel.append (tabs);
        bool closed = Closings.is_closed (w.plan, v.period);
        string[] measures = { "production", "use", "requests" };
        string[] titles = { "Production", "Handouts", "Extra requests" };
        string[] headers = { "Quota,Made", "Forecast,Handed out", "Planned,Required" };
        string[] captions = {
            "Compare what councils made with the quota in force. Quota met is production divided by a positive quota.",
            "The previous close saved the forecast of final use. Handouts show what people received. A shortage can limit handouts even when demand is high.",
            "Extra requests exclude usual use. Required includes arrears and new requests due by this period, less earlier deliveries and cancellations. Deliveries this period count towards meeting that requirement."
        };
        for (int k = 0; k < measures.length; k++) {
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            string caption = captions[k];
            bool baseline = false;
            for (int i = 0; i < v.rows.length; i++)
                if (v.rows[i].comparisons ()[k].planned != null) baseline = true;
            if (k > 0 && !baseline) caption += " No forecast was saved for this period.";
            box.append (muted (caption));
            var grid = table ("Product,Unit," + headers[k] + ",Difference," + (k == 0 ? "Quota met," : "") + "Reason");
            for (int i = 0; i < v.rows.length; i++) {
                var r = v.rows[i];
                var change = r.comparisons ()[k];
                int line = i + 1;
                var target = cell (quantity (change.planned), true);
                if (k == 0) {
                    target.tooltip_text = r.quota_how;
                    target.update_property (Gtk.AccessibleProperty.DESCRIPTION, r.quota_how, -1);
                }
                string actual = quantity (change.actual);
                if (r.unit_changed) actual = "Check unit";
                else if (v.councils_missing.length > 0 && r.reported && k < 2)
                    actual = quantity (k == 0 ? r.produced : r.depleted) + " so far";
                cells (grid, line, { cell (r.product.name, false, true), cell (r.product.unit), target,
                                     cell (actual, true), cell (difference_text (change), true, change.differs ()) });
                if (k == 0) {
                    var share = r.made_share ();
                    grid.attach (cell (share == null ? "–" : Engine.percent ((double) share), true), 5, line);
                }
                grid.attach (reason_field (change, r.product.name, titles[k], closed), k == 0 ? 6 : 5, line);
            }
            box.append (wide (grid));
            stack.add_titled (box, measures[k], titles[k]);
        }
        stack.visible_child_name = selected_measure;
        stack.notify["visible-child-name"].connect (() => { selected_measure = stack.visible_child_name ?? "production"; });
        panel.append (stack);
        if (!closed) panel.append (muted ("Choose a reason only when the cause is known. A change to either figure calls for a fresh review."));
        return panel;
    }

    public Gtk.Widget results_page () {
        var plan = w.plan;
        int t = w.period;
        var col = w.page_box ("4 · RESULTS", "Period %d · Planned against actual".printf (t),
            "A positive difference means the actual amount exceeded the plan. A dash means the comparison is unavailable or no reason applies.");
        col.append (w.period_picker ());
        var v = Results.period (plan, t);
        if (plan.products.length > 0) col.append (scenario_panel (w, plan, t));
        var history = new Gtk.Expander ("Review closed periods and persistent needs");
        var summary = muted ("Production gaps compare recorded targets with output. A capacity warning alone cannot establish cause. Repeated balances may include the same undelivered request.");
        history.child = summary;
        history.notify["expanded"].connect (() => {
            if (history.expanded) summary.label = Results.history (plan, t) + "\n\nCapacity warnings do not establish cause. Repeated balances can include the same outstanding request.";
        });
        col.append (history);
        if (v.councils_missing.length > 0)
            col.append (in_panel (plain ("Still to report for period %d: %s. Their figures are missing, not zero.".printf (t, PlannerWindow.join (v.councils_missing)))));

        var short = Crimson.panel (Gtk.Orientation.VERTICAL, 6);
        short.append (Crimson.kicker ("ESSENTIAL NEEDS STILL OWED", v.essential_short.length > 0));
        if (v.essential_short.length == 0) short.append (muted ("No essential need due by period %d is still owed.".printf (t)));
        else for (int i = 0; i < v.essential_short.length; i++) short.append (plain (v.essential_short[i] + "."));
        col.append (short);

        col.append (comparison_panel (v));

        var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        panel.append (Crimson.kicker ("CAPACITY AND FULFILMENT"));
        var g = table ("Product,Unit,Lost,Can make,Delivered on needs,Still owed");
        for (int i = 0; i < v.rows.length; i++) {
            var r = v.rows[i];
            int row = i + 1;
            cells (g, row, { cell (r.product.name, false, true), cell (r.product.unit), cell (r.reported ? Engine.fmt (r.lost) : "–", true) });
            double gap = r.capacity_gap ();
            string can = r.capacity == null ? "not stated" : Engine.fmt ((double) r.capacity);
            if (gap > 1e-9) can += " (quota %s above)".printf (Engine.fmt (gap));
            var capacity = cell (can, true, gap > 1e-9);
            if (gap > 1e-9) capacity.update_property (Gtk.AccessibleProperty.DESCRIPTION, "The quota that stood is %s %s above what the councils can make.".printf (Engine.fmt (gap), r.product.unit), -1);
            g.attach (capacity, 3, row);
            g.attach (cell (Engine.fmt (r.delivered), true), 4, row);
            g.attach (cell (Engine.fmt (r.outstanding), true, r.outstanding > 1e-9), 5, row);
        }
        panel.append (wide (g));
        panel.append (muted ("Capacity is the latest estimate. A shortfall leaves the decision in force until councils agree on a revision."));
        col.append (panel);
        col.append (closing_panel (t));
        return col;
    }

    // ── closing the period ──

    private Gtk.Widget closing_panel (int t) {
        var plan = w.plan;
        var box = Crimson.panel (Gtk.Orientation.VERTICAL, 10);
        var c = Closings.standing (plan, t);
        box.append (Crimson.kicker (c != null ? "PERIOD %d IS CLOSED".printf (t) : "CLOSING PERIOD %d".printf (t), c == null));
        var broken = Closings.verify (plan);
        for (int i = 0; i < broken.length; i++) box.append (plain (broken[i]));

        if (c != null) {
            box.append (plain ("Closed on %s by %s. Its reports, decisions and needs can't change: a recount or a correction is taken in after reopening it.".printf (
                local_date (c.when), c.by)));
            if (c.revises != "") {
                box.append (plain ("Closed again after a correction: %s".printf (c.reason)));
                if (c.changes == "") box.append (muted ("Nothing in its figures changed."));
                else foreach (var line in c.changes.split ("\n")) box.append (plain ("• " + line));
            }
            var drift = Closings.differences (plan, c.figures, Closings.figures (plan, t));
            if (drift.length > 0) {
                box.append (plain ("Since it closed, these figures read differently (capacity and the plan's products can change; a closed period's reports and decisions can't):"));
                for (int i = 0; i < drift.length; i++) box.append (plain ("• " + drift[i]));
            }
            if (Closings.last_closed (plan) != t) {
                box.append (muted ("To correct it, reopen the later periods first, from period %d back.".printf (Closings.last_closed (plan))));
                return box;
            }
            if (reopening != t) {
                var open = Crimson.pill ("Reopen to correct…");
                open.halign = Gtk.Align.START;
                open.clicked.connect (() => { reopening = t; w.refresh (); });
                box.append (open);
                return box;
            }
            var why = new Gtk.Entry ();
            why.placeholder_text = "Ashford's recount of steel, signed 20 Dec";
            why.text = reopen_reason;
            why.hexpand = true;
            why.changed.connect (() => { reopen_reason = why.text; });
            var who = new Gtk.Entry ();
            who.text = w.decided_by;
            who.placeholder_text = "The planning committee";
            who.changed.connect (() => { w.decided_by = who.text.strip (); });
            var r = row (10);
            r.append (labelled ("What's being corrected", why));
            r.append (labelled ("Reopened by", who));
            var go = Crimson.pill ("Reopen period %d".printf (t), true);
            go.valign = Gtk.Align.END;
            var no = Crimson.pill ("Not now");
            no.valign = Gtk.Align.END;
            no.clicked.connect (() => { reopening = 0; w.refresh (); });
            go.clicked.connect (() => {
                try {
                    Closings.reopen (plan, t, who.text, why.text);
                    reopening = 0; reopen_reason = "";
                    w.say ("Period %d is reopened. Take in the correction, then close it again: the closing records what changed.".printf (t));
                    w.changed (true);
                } catch (Error e) { w.say (e.message, true); w.refresh (); }
            });
            r.append (go);
            r.append (no);
            box.append (wide (r));
            box.append (muted ("The closing stays on record. Reopening says who and why; closing it again records the correction and what changed."));
            return box;
        }

        var old = Closings.revising (plan, t);
        if (old != null) {
            var last = Closings.latest (plan, t);
            box.append (plain ("Reopened on %s by %s: %s".printf (local_date (last.when), last.by, last.reason)));
            var changes = Closings.differences (plan, old.figures, Closings.figures (plan, t));
            if (changes.length == 0) box.append (muted ("Nothing has changed since it was closed on %s.".printf (local_date (old.when))));
            else {
                box.append (plain ("Changed since it was closed on %s, and recorded when it's closed again:".printf (local_date (old.when))));
                for (int i = 0; i < changes.length; i++) box.append (plain ("• " + changes[i]));
            }
        }
        var checks = Closings.checks (plan, t);
        bool blocked = false;
        for (int i = 0; i < checks.length; i++) {
            var r = row (10);
            var b = Crimson.badge (checks[i].blocks ? "BEFORE CLOSING" : "WORTH KNOWING", checks[i].blocks);
            b.valign = Gtk.Align.START;
            r.append (b);
            var text = plain (checks[i].text);
            text.hexpand = true;
            r.append (text);
            box.append (r);
            blocked |= checks[i].blocks;
        }
        if (blocked) return box;
        var who = new Gtk.Entry ();
        who.text = w.decided_by;
        who.placeholder_text = "The planning committee";
        who.width_request = 260;
        who.changed.connect (() => { w.decided_by = who.text.strip (); });
        var r = row (10);
        r.append (labelled ("Closed by (a council or committee)", who));
        var close = Crimson.pill ("Close period %d".printf (t), true);
        close.valign = Gtk.Align.END;
        close.clicked.connect (() => {
            try {
                Closings.close (plan, t, who.text);
                w.say ("Period %d is closed. Its figures are sealed as they stand; a recount or correction needs it reopened.".printf (t));
                w.changed (true);
            } catch (Error e) { w.say (e.message, true); w.refresh (); }
        });
        r.append (close);
        box.append (r);
        box.append (muted ("Closing seals these figures and reasons, the councils' reports and decisions, and the forecast for period %d. Reopen the period to make corrections.".printf (t + 1)));
        return box;
    }

}

}
