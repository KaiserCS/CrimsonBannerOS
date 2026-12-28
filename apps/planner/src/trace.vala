// SPDX-License-Identifier: GPL-3.0-or-later
// How a product's proposal was worked out (PLAN.md, 3): every step of the arithmetic with its figure and the sum
// that gives it, and a plain explanation built from those figures alone. Nothing is guessed: a figure nobody gave
// (a capacity, an earlier quota) stays unknown, never zero, and where the figures can't say why, the explanation says
// so. This is what "How was this calculated?" shows, with or without Models; the step IDs are the facts an optional
// local model may refer to (LOCAL-AI-PLAN.md).
namespace Planner {

public class TraceStep : Object {
    /// Stable: also the fact's name a local model refers to.
    public string id;
    public string label;
    /// null: unknown (nobody gave it), shown as such.
    public double? value;
    public string unit;
    /// How the figure is arrived at, with the sum where there is one.
    public string how;

    public TraceStep (string id, string label, double? value, string unit, string how) {
        this.id = id; this.label = label; this.value = value; this.unit = unit; this.how = how;
    }

    /// The figure as shown: rounded, with its unit, or "not known".
    public string shown () {
        if (value == null) return "not known";
        if (unit == "%") return Engine.signed_percent ((double) value);
        if (unit == "×") return "× " + Engine.fixed ((double) value, 3);
        if (unit == "") return Engine.fmt ((double) value);
        return Engine.fmt ((double) value) + " " + unit;
    }
}

/// One council's report of a product, as the period's figures were added up from it.
public class SourceReport : Object {
    public string council;
    public double produced;
    public double depleted;
    public double stock;
    public double lost;
}

public class Explanation : Object {
    public int period;
    public string product_id;
    public string product_name;
    public string unit;
    public GenericArray<TraceStep> steps = new GenericArray<TraceStep> ();
    /// The councils' reports the period's figures are added up from, in the plan's order.
    public GenericArray<SourceReport> sources = new GenericArray<SourceReport> ();
    /// The plain explanation, a sentence at a time.
    public GenericArray<string> sentences = new GenericArray<string> ();
    /// What the sentences say about limits, as yes or no (facts a local model is given with the figures).
    public bool at_own_capacity;
    public bool plan_short_of_labour;
    public bool plan_held_by_other_capacity;

    public TraceStep? step (string id) {
        for (int i = 0; i < steps.length; i++) if (steps[i].id == id) return steps[i];
        return null;
    }

    public string summary () {
        var b = new StringBuilder ();
        for (int i = 0; i < sentences.length; i++) {
            if (i > 0) b.append (" ");
            b.append (sentences[i]);
        }
        return b.str;
    }
}

namespace Explain {

    /// Figures this close (a millionth of the need) are the same: the arithmetic runs in floating point.
    private bool same (double a, double b, double scale) {
        return Math.fabs (a - b) <= double.max (Math.fabs (scale), 1) * 1e-6;
    }

    private string amount (double v, string unit) { return Engine.fmt (v) + " " + unit; }

    /// A limit as the engine names it, in words: "Clothing capacity" → "Clothing's capacity".
    private string limit_words (string limit) {
        if (limit == "labour") return "the labour available";
        if (limit.has_suffix (" capacity")) return limit.substring (0, limit.length - 9) + "'s capacity";
        return limit;
    }

    private string joined (GenericArray<string> items) {
        var b = new StringBuilder ();
        for (int i = 0; i < items.length; i++) {
            if (i > 0) b.append (i == items.length - 1 ? " and " : ", ");
            b.append (items[i]);
        }
        return b.str;
    }

    /// How product p's proposal in result r came about.
    public Explanation product (Plan plan, PlanResult r, ProductResult p) {
        var e = new Explanation ();
        var s = plan.settings;
        string u = p.product.unit;
        e.period = r.period;
        e.product_id = p.product.id;
        e.product_name = p.product.name;
        e.unit = u;
        int reporting = r.councils_reporting.length;
        string from = reporting == 1 ? "1 council's report" : "%d councils' reports".printf (reporting);
        double cover = p.product.stock_cover;
        double correction = p.target_stock - p.stock;
        double periods = double.max (s.correction_periods, 1);
        double stock_correction = correction / periods;

        e.steps.add (new TraceStep ("produced", "Made", p.produced, u, "Added up from %s for period %d.".printf (from, r.period)));
        e.steps.add (new TraceStep ("depleted", "Used up or handed out", p.depleted, u, "Added up from the same reports."));
        e.steps.add (new TraceStep ("stock", "Planning stock", p.stock, u, "At the end of period %d. Split reports exclude reserved quantities. Older reports give no split.".printf (r.period)));
        e.steps.add (new TraceStep ("lost", "Lost, spoilt or broken", p.lost, u, "Added up from the same reports (a report without losses counts none)."));
        e.steps.add (new TraceStep ("expected_demand", "Expected demand", p.expected_demand, u,
            "What was used up, smoothed with the periods before: each new period counts %s, everything before it %s.".printf (
                Engine.percent (s.smoothing), Engine.percent (1 - s.smoothing))));
        e.steps.add (new TraceStep ("expected_losses", "Expected losses", p.expected_losses, u,
            "Losses smoothed the same way: what will be lost has to be made too."));
        e.steps.add (new TraceStep ("target_stock", "Stock it should hold", p.target_stock, u,
            "%s period%s of expected demand: %s × %s.".printf (Engine.fmt (cover), cover == 1 ? "" : "s",
                Engine.fmt (cover), Engine.fmt (p.expected_demand))));
        e.steps.add (new TraceStep ("stock_correction", "Stock correction", stock_correction, u,
            "(%s − %s) ÷ %s: the gap to the stock it should hold, closed over %s periods.".printf (
                Engine.fmt (p.target_stock), Engine.fmt (p.stock), Engine.fmt (periods), Engine.fmt (periods))));
        string floor = p.expected_demand + p.expected_losses + stock_correction < 0 ? ", which comes out below zero, so 0" : "";
        // a step of its own only where there are needs, so plans without any explain as before
        if (p.needs > 0) {
            int count = 0;
            for (int i = 0; i < plan.needs.length; i++) {
                var nd = plan.needs[i];
                if (nd.product == p.product.id && !nd.in_forecast && nd.counts_for (r.period)) count++;
            }
            e.steps.add (new TraceStep ("outstanding_needs", "Outstanding needs", p.needs, u,
                "%s still to be delivered at the end of period %d against %s due by period %d (Needs), counted once.".printf (
                    Engine.fmt (p.needs), r.period, count == 1 ? "1 request" : "%d requests".printf (count), r.period + 1)));
            e.steps.add (new TraceStep ("final_demand", "Final demand", p.final_demand, u,
                "Expected demand + expected losses + stock correction%s + outstanding needs: %s + %s + %s + %s.".printf (
                    floor == "" ? "" : " (at least 0)", Engine.fmt (p.expected_demand), Engine.fmt (p.expected_losses),
                    Engine.fmt (stock_correction), Engine.fmt (p.needs))));
        } else {
            e.steps.add (new TraceStep ("final_demand", "Final demand", p.final_demand, u,
                "Expected demand + expected losses + stock correction: %s + %s + %s%s.".printf (
                    Engine.fmt (p.expected_demand), Engine.fmt (p.expected_losses), Engine.fmt (stock_correction), floor)));
        }
        e.steps.add (new TraceStep ("intermediate_use", "Other sectors' use", p.intermediate_use, u,
            "What the other sectors use of it to make their own products, at the full need (from the input table)."));
        e.steps.add (new TraceStep ("gross_output", "Need", p.gross_output, u,
            "Final demand + other sectors' use: %s + %s.".printf (Engine.fmt (p.final_demand), Engine.fmt (p.intermediate_use))));
        string cap_how;
        if (p.capacity == null) cap_how = "No council stated a capacity for it, so its own capacity sets no limit.";
        else cap_how = "What the councils stated they can make in a period, added up.";
        e.steps.add (new TraceStep ("capacity", "Capacity", p.capacity, u, cap_how));
        if (r.limited_by ("labour"))
            e.steps.add (new TraceStep ("labour_scale", "Scaled to labour", r.labour_scale, "×",
                "The plan needs more labour than is available, so every product's figure is multiplied by %s.".printf (
                    Engine.fixed (r.labour_scale, 3))));
        e.steps.add (new TraceStep ("proposed", "Proposed target", p.proposed, u,
            "The need, or the most of it that capacity and labour allow."));
        e.steps.add (new TraceStep ("labour_value", "Labour in one unit", p.labour_value, "h",
            "Hours, directly and through everything it's made from."));
        string last_how;
        if (p.last_enacted == null) last_how = "No quota has been enacted for it before.";
        else last_how = "The quota last ratified or amended for it, before period %d.".printf (r.period);
        e.steps.add (new TraceStep ("last_enacted", "Last enacted quota", p.last_enacted, u, last_how));
        string change_how;
        if (p.change == null) change_how = "There is no earlier quota to compare with.";
        else change_how = "(%s − %s) ÷ %s.".printf (Engine.fmt (p.proposed), Engine.fmt ((double) p.last_enacted), Engine.fmt ((double) p.last_enacted));
        e.steps.add (new TraceStep ("change", "Change", p.change, "%", change_how));

        for (int i = 0; i < plan.reports.length; i++) {
            var rep = plan.reports[i];
            if (rep.period != r.period) continue;
            var line = rep.line (p.product.id);
            if (line == null) continue;
            var src = new SourceReport ();
            src.council = rep.council;
            src.produced = line.produced; src.depleted = line.depleted; src.stock = line.stock; src.lost = line.lost;
            e.sources.add (src);
        }

        // ── the explanation, from these figures only ──
        e.sentences.add ("It needs %s: %s for people next period and %s that other sectors use to make their own products.".printf (
            amount (p.gross_output, u), amount (p.final_demand, u), amount (p.intermediate_use, u)));
        double shortfall = p.gross_output - p.proposed;
        bool whole = same (p.proposed, p.gross_output, p.gross_output);
        e.at_own_capacity = !whole && p.capacity != null && same (p.proposed, (double) p.capacity, p.gross_output);
        for (int i = 0; i < r.limits.length; i++) {
            if (r.limits[i] == "labour") e.plan_short_of_labour = true;
            else if (r.limits[i] != p.product.name + " capacity" && r.limits[i].has_suffix (" capacity"))
                e.plan_held_by_other_capacity = true;
        }
        if (p.capacity == null) e.sentences.add ("No council stated a capacity for it, so its own capacity sets no limit.");
        else {
            double cap = (double) p.capacity;
            if (cap + double.max (cap, 1) * 1e-6 >= p.gross_output)
                e.sentences.add ("The councils can make %s, which covers the need.".printf (amount (cap, u)));
            else e.sentences.add ("That is more than the councils can make, %s, so no more than that can be made.".printf (amount (cap, u)));
        }
        if (whole) e.sentences.add ("Planner proposes %s, the whole need.".printf (amount (p.proposed, u)));
        else if (e.at_own_capacity)
            e.sentences.add ("Planner proposes %s, at capacity: %s short of the need.".printf (amount (p.proposed, u), amount (shortfall, u)));
        else {
            e.sentences.add ("Planner proposes %s, %s under the need.".printf (amount (p.proposed, u), amount (shortfall, u)));
            // below a capacity that the need was over (the worked example); under a capacity that covers the need
            // anyway, the gap to it says nothing
            if (p.capacity != null && p.proposed < (double) p.capacity && p.gross_output > (double) p.capacity)
                e.sentences.add ("That is %s below its capacity.".printf (amount ((double) p.capacity - p.proposed, u)));
            // what held the plan back is known; how much of this product's gap each limit explains isn't
            var others = new GenericArray<string> ();
            for (int i = 0; i < r.limits.length; i++)
                if (r.limits[i] != p.product.name + " capacity") others.add (limit_words (r.limits[i]));
            if (others.length == 0) e.sentences.add ("These figures alone don't show why.");
            else e.sentences.add ("The plan as a whole was held back by %s, which can lower this proposal too, but these figures don't show by how much.".printf (joined (others)));
        }
        if (p.last_enacted == null) e.sentences.add ("No quota has been enacted for it before, so this first quota needs a quorum.");
        else if (p.change != null) {
            string major = "";
            if (p.major) major = ", a major shift, so it needs a quorum";
            e.sentences.add ("The last enacted quota was %s; this is %s%s.".printf (
                amount ((double) p.last_enacted, u), Engine.signed_percent ((double) p.change), major));
        }
        return e;
    }
}

}
