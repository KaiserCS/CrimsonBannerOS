// SPDX-License-Identifier: GPL-3.0-or-later
// Planner's simple view: the same plan, in plain words, for anyone. One page walks through a period in the order it
// happens (hand in the reports, check what stands out, decide each product, send out the shares), and a second says
// how it works without the arithmetic. Every decision here is the same decision the advanced pages record.
namespace Planner {

using Ui;

public class SimplePages : Object {
    private unowned PlannerWindow w;

    public SimplePages (PlannerWindow w) { this.w = w; }

    // ── This period ──
    public Gtk.Widget this_period () {
        var plan = w.plan;
        int period = w.period;
        var col = w.page_box ("PERIOD %d · IN PLAIN WORDS".printf (period), plan.name,
            "Planner suggests how much of each product to make next, from what the councils report. It only suggests: the councils decide. Go through the four steps in order.");
        col.append (w.period_picker ());
        var r = w.result ();

        // 1 · the reports
        int reporting = r.councils_reporting.length, all = plan.councils ().length;
        string reported;
        if (all == 0) reported = "There are no councils in this plan yet. Add them in the advanced view, under Councils.";
        else if (reporting == all) reported = "All %d councils have reported for period %d.".printf (all, period);
        else reported = "%d of %d councils have reported for period %d. Still to come: %s.".printf (reporting, all, period, PlannerWindow.join (r.councils_missing));
        var s1 = step ("1", "Hand in the councils' reports", reported);
        s1.append (PlannerWindow.muted ("A report is a spreadsheet file (CSV) saying, for each product, how much was made, how much people took, and how much is left. You can also drop report files on this window."));
        var actions = row ();
        var choose = Crimson.pill ("Choose report files", true);
        choose.clicked.connect (() => w.choose_reports ());
        var form = Crimson.pill ("Write a blank form");
        form.clicked.connect (() => { w.write_form (); w.refresh (); });
        actions.append (choose);
        actions.append (form);
        s1.append (actions);
        col.append (in_panel (s1));

        // 2 · what stands out
        var s2 = step ("2", "Check anything that looks wrong",
            r.flags.length == 0 && r.ledger_intact
                ? "Nothing stands out. Every report is in line with that council's earlier ones and its neighbours', and none has been changed since it was handed in."
                : "Some figures should be counted again before the products they affect are decided.");
        if (!r.ledger_intact)
            s2.append (plain ("A report has been changed since it was handed in, so it no longer matches its record. Ask the council to send it again.", true));
        for (int i = 0; i < r.flags.length; i++)
            s2.append (plain ("%s. %s. Ask %s to count it again.".printf (r.flags[i].council, r.flags[i].why, r.flags[i].council), true));
        col.append (in_panel (s2));

        // 3 · decide
        if (!r.productive || r.products.length == 0) {
            col.append (in_panel (step ("3", "Decide each product", r.problem ?? "There's nothing to decide until the councils' reports are in.")));
            return col;
        }
        int undecided = 0;
        bool small_waiting = false;
        for (int i = 0; i < r.products.length; i++) {
            if (Decisions.find (plan, period, r.products[i].product.id) != null) continue;
            undecided++;
            if (!r.products[i].major) small_waiting = true;
        }
        var s3 = step ("3", "Decide each product",
            undecided == 0 ? "Every product is decided for this period."
            : "%d of %d products still to decide. Agree to Planner's figure, change it, or reject it.".printf (undecided, r.products.length));
        s3.append (w.who_decides (false));
        if (small_waiting) {
            var easy = Crimson.pill ("Agree to every small change");
            easy.halign = Gtk.Align.START;
            easy.clicked.connect (() => w.ratify_small ("Agreed to %d product%s.", "Say which council is deciding first."));
            s3.append (easy);
        }
        for (int i = 0; i < r.products.length; i++) s3.append (product_card (r, r.products[i]));
        col.append (in_panel (s3));

        // 4 · send out
        var shares = Engine.disaggregate (plan, period);
        var s4 = step ("4", "Send each council its share",
            shares.length == 0
                ? "Once a product is decided, its quota is shared among the councils by how much each can make, and each council gets a file of its own."
                : "%d of %d products are decided. Each council's share is in proportion to how much it can make.".printf (plan.products.length - undecided, plan.products.length));
        if (shares.length > 0) {
            s4.append (wide (w.shares_table (shares, "", "not decided")));
            var export = Crimson.pill ("Write each council's file", true);
            export.halign = Gtk.Align.START;
            export.clicked.connect (() => { w.export_quotas (); w.refresh (); });
            s4.append (export);
        }
        col.append (in_panel (s4));
        return col;
    }

    /// One product, said plainly: how its stock stands, what Planner suggests, and the decision.
    private Gtk.Widget product_card (PlanResult r, ProductResult p) {
        var plan = w.plan;
        var u = p.product.unit;
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        box.margin_top = 10;
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        var head = row (10);
        var name = new Gtk.Label (p.product.name);
        name.add_css_class ("title-3");
        name.add_css_class ("h2");
        head.append (name);
        var b = Crimson.badge (simple_signal (p.sig), p.sig == StockSignal.RAPID || p.sig == StockSignal.NO_STOCK);
        b.valign = Gtk.Align.CENTER;
        head.append (b);
        box.append (head);
        string how;
        switch (p.sig) {
        case StockSignal.RAPID: how = "People are taking it faster than the stock can keep up with."; break;
        case StockSignal.NO_STOCK: how = "There's none left in stock."; break;
        case StockSignal.LOW: how = "More is in stock than people are taking, so less needs making."; break;
        default: how = "What's in stock and what people take are in balance."; break;
        }
        box.append (plain (how));
        string change;
        if (p.change == null) change = "the first quota for it";
        else if (Math.fabs ((double) p.change) < 0.0005) change = "the same as last time";
        else change = Engine.signed_percent ((double) p.change) + " on last time";
        box.append (plain ("Planner suggests making %s %s (%s).".printf (Engine.fmt (p.proposed), u, change), true));
        if (r.limited (p) && p.gross_output - p.proposed > p.gross_output * 1e-6)
            box.append (plain ("That's %s %s less than is needed: %s can't stretch further.".printf (Engine.fmt (p.gross_output - p.proposed), u, PlannerWindow.join (r.limits, " and "))));
        box.append (w.how_button (p));
        if (p.major)
            box.append (plain ("This is a big change, so it needs at least %d councils' votes in favour, and more for than against.".printf (plan.settings.quorum)));

        var d = Decisions.find (plan, w.period, p.product.id);
        if (d != null) {
            var done = row (10);
            string said = d.status == DecisionStatus.RATIFIED ? "Agreed" : d.status == DecisionStatus.AMENDED ? "Changed" : "Rejected";
            var l = plain ("%s: %s, by %s.".printf (said, d.value != null ? "%s %s".printf (Engine.fmt ((double) d.value), u) : "no quota", d.decided_by), true);
            done.append (l);
            var again = flat ("Decide again");
            again.clicked.connect (() => { Decisions.remove (plan, d); w.changed (true); });
            done.append (again);
            box.append (done);
            return box;
        }
        w.show_refusal (box, p.product.id);
        var buttons = row ();
        var agree = Crimson.pill ("Agree", true);
        agree.clicked.connect (() => w.decide (p, DecisionStatus.RATIFIED, null));
        var amount = new Gtk.Entry ();
        amount.placeholder_text = "another figure";
        amount.width_request = 130;
        var amend = Crimson.pill ("Change");
        amend.clicked.connect (() => {
            double v = 0;
            if (double.try_parse (amount.text.strip (), out v)) w.decide (p, DecisionStatus.AMENDED, v);
            else { w.say (p.product.name + ": write the figure you want as a number, then press Change.", true); w.refresh (); }
        });
        var reject = Crimson.pill ("Reject");
        reject.clicked.connect (() => w.decide (p, DecisionStatus.REJECTED, null));
        buttons.append (agree); buttons.append (amount); buttons.append (amend); buttons.append (reject);
        box.append (buttons);
        box.append (PlannerWindow.muted (p.last_enacted != null
            ? "Rejecting keeps last period's quota, %s %s.".printf (Engine.fmt ((double) p.last_enacted), u)
            : "Rejecting leaves it without a quota this period."));
        return box;
    }

    private static string simple_signal (StockSignal s) {
        switch (s) {
        case StockSignal.RAPID: return "RUNNING SHORT";
        case StockSignal.NO_STOCK: return "NONE LEFT";
        case StockSignal.LOW: return "TOO MUCH IN STOCK";
        default: return "IN BALANCE";
        }
    }

    // ── How it works ──
    public Gtk.Widget how_it_works () {
        var plan = w.plan;
        var col = w.page_box ("HOW PLANNING WORKS", "From reports to quotas",
            "The whole process, without the arithmetic. Everything Planner works out can be traced back to what the councils reported, and nothing leaves this computer.");
        part (col, "1", "Councils count", {
            "At the end of each period, every local council counts three things for each product: how much its workplaces made, how much people took from the shops and stores, and how much is left.",
            "It hands these figures in as a report. Each report is sealed as it comes in, so a figure changed afterwards shows up." });
        part (col, "2", "Planner works out what's needed", {
            "If people took a lot and little is left, more is needed next time; if stock is piling up, less is. Planner smooths this over the last few periods, so one odd period doesn't swing the plan.",
            "Making one thing uses up others: a tractor needs steel, bread needs flour. So Planner adds what every workplace needs from the others, not only what people take home.",
            "Then it checks what fits: how much each council can make, and how many hours of work there are. If something can't be met in full, it says by how much." });
        part (col, "3", "Councils decide", {
            "Planner's figures are suggestions. A council agrees to each one, changes it, or rejects it, in which case last period's quota stands.",
            "A big change (more than %s on last time, or a product's first quota) needs at least %d councils' votes in favour.".printf (Engine.percent (plan.settings.major_shift), plan.settings.quorum) });
        part (col, "4", "Shares go out", {
            "Each decided quota is shared among the local councils by how much each can make. Every council gets a file with its share, to pass on to its workplaces.",
            "Then the next period begins, and the councils count again." });
        var more = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        more.append (plain ("Every figure, the formulas behind them and the sealed record of reports are in the advanced view.", true));
        var go = Crimson.pill ("Open the advanced view");
        go.halign = Gtk.Align.START;
        go.clicked.connect (() => w.set_view (false));
        more.append (go);
        col.append (more);
        return col;
    }

    private void part (Gtk.Box col, string n, string title, string[] lines) {
        var s = step (n, title, lines[0]);
        for (int i = 1; i < lines.length; i++) s.append (plain (lines[i]));
        col.append (in_panel (s));
    }
}

}
