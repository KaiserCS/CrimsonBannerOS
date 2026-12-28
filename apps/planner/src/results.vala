// SPDX-License-Identifier: GPL-3.0-or-later
// Planned against actual (PLAN.md 4): for one period, each product's quota that stood (decided on the period before),
// what the councils made, used and lost, what was asked for and delivered, and what's still owed. Nothing is summed
// across products: tonnes and garments don't add up. A share with nothing to divide by (no quota, a quota of 0) is
// left unavailable, never 0 or 100%. Shortages of essential needs are listed on their own.
namespace Planner {

namespace Results {

    // A fixed set of group-level explanations. No names, free text or inferred causes.
    public const string[] REASONS = { "", "materials", "equipment", "energy", "transport", "weather",
                                      "demand", "stocks", "requests", "correction" };

    public string reason_label (string code) {
        switch (code) {
        case "materials": return "Material supply";
        case "equipment": return "Equipment or upkeep";
        case "energy": return "Energy supply";
        case "transport": return "Transport or delivery";
        case "weather": return "Weather or harvest";
        case "demand": return "Change in usual use";
        case "stocks": return "Stock availability";
        case "requests": return "New or cancelled requests";
        case "correction": return "Reporting correction";
        default: return "No reason recorded";
        }
    }

    public class Comparison : Object {
        public int period;
        public string product;
        public string unit;
        public string measure;
        public double? planned;
        public double? actual;
        public string reason = "";

        public Comparison (int period, Product p, string measure, double? planned, double? actual) {
            this.period = period; product = p.id; unit = p.unit; this.measure = measure;
            this.planned = planned; this.actual = actual;
        }

        public double? difference () {
            if (planned == null || actual == null) return null;
            double delta = (double) actual - (double) planned;
            return Math.fabs (delta) < 1e-9 ? 0 : delta;
        }

        public bool differs () {
            var d = difference ();
            return d != null && (double) d != 0;
        }

        public bool same_figures (Comparison other) {
            return period == other.period && product == other.product && measure == other.measure
                && unit == other.unit && planned == other.planned && actual == other.actual;
        }
    }

    public class Row : Object {
        public Product product;
        /// The quota that stood in the period: the one enacted before it, or null when none ever was.
        public double? quota;
        /// How it came to stand, in words.
        public string quota_how = "";
        /// Whether any council reported the product for the period.
        public bool reported;
        public double produced;
        public double depleted;
        public double lost;
        /// What the councils can make in a period, as stated now (null: nobody stated it).
        public double? capacity;
        /// Needs due in the period, delivered against needs in it, and still owed at its end on needs due by then.
        public double due;
        public double delivered;
        public double outstanding;
        public double essential_outstanding;
        public bool unit_changed;
        public Comparison production;
        public Comparison use;
        public Comparison requests;

        public Comparison[] comparisons () { return { production, use, requests }; }

        /// Made against the quota (produced ÷ quota), or null when there's nothing to divide by.
        public double? made_share () {
            if (quota == null || (double) quota <= 0 || production.actual == null) return null;
            return produced / (double) quota;
        }

        /// The quota above what the councils can make, or 0.
        public double capacity_gap () {
            if (quota == null || capacity == null) return 0;
            return double.max (0, (double) quota - (double) capacity);
        }
    }

    public class Review : Object {
        public int period;
        public GenericArray<Row> rows = new GenericArray<Row> ();
        /// "R-2026-004: 15 t of Steel for Ashford, due in period 3", for each essential need still owed.
        public GenericArray<string> essential_short = new GenericArray<string> ();
        public GenericArray<string> councils_missing = new GenericArray<string> ();

        public Row? find (string product_id) {
            for (int i = 0; i < rows.length; i++) if (rows[i].product.id == product_id) return rows[i];
            return null;
        }
    }

    public Review period (Plan plan, int t) {
        var v = new Review ();
        v.period = t;
        var previous = Closings.product_figures (plan, t - 1);
        var closed = Closings.is_closed (plan, t);
        var current = Closings.product_figures (plan, t);
        var councils = plan.councils ();
        var reported_by = new GenericArray<string> ();
        for (int i = 0; i < plan.reports.length; i++) {
            var rep = plan.reports[i];
            if (rep.period == t && !Engine.contains (reported_by, rep.council)) reported_by.add (rep.council);
        }
        for (int c = 0; c < councils.length; c++)
            if (!Engine.contains (reported_by, councils[c].name)) v.councils_missing.add (councils[c].name);

        for (int k = 0; k < plan.products.length; k++) {
            var p = plan.products[k];
            var row = new Row ();
            row.product = p;
            row.quota = Engine.last_enacted (plan, p.id, t);
            var d = Decisions.find (plan, t - 1, p.id);
            if (d == null) row.quota_how = row.quota == null ? "No quota enacted yet." : "Enacted before period %d.".printf (t - 1);
            else if (d.status == DecisionStatus.REJECTED)
                row.quota_how = row.quota == null ? "Rejected, with no earlier quota to stand." : "Rejected; the last enacted quota stood.";
            else if (d.status == DecisionStatus.PROPOSED) row.quota_how = "Not decided yet.";
            else row.quota_how = "%s in period %d.".printf (d.status == DecisionStatus.AMENDED ? "Amended" : "Ratified", t - 1);

            for (int i = 0; i < plan.reports.length; i++) {
                var rep = plan.reports[i];
                if (rep.period != t) continue;
                var line = rep.line (p.id);
                if (line == null) continue;
                row.reported = true;
                row.produced += line.produced; row.depleted += line.depleted; row.lost += line.lost;
            }
            bool any = false;
            double total = 0;
            for (int c = 0; c < councils.length; c++) if (councils[c].has (p.id)) { any = true; total += councils[c].cap (p.id); }
            row.capacity = any ? (double?) total : null;

            double required = 0;
            for (int i = 0; i < plan.needs.length; i++) {
                var n = plan.needs[i];
                if (n.product != p.id || n.at (t) == null) continue;
                if (n.due == t) row.due += n.amount;
                row.delivered += n.delivered_by (t) - n.delivered_by (t - 1);
                if (n.due <= t) {
                    // Extra demand that fell to this period, including accrued arrears. Deliveries in t
                    // met part of this requirement. Earlier deliveries and all cancellations are excluded.
                    if (!n.in_forecast)
                        required += double.max (0, n.amount - n.delivered_by (t - 1) - n.cancelled_by (t));
                    double owed = n.outstanding (t);
                    row.outstanding += owed;
                    if (n.kind == "essential" && owed > 1e-9) {
                        row.essential_outstanding += owed;
                        v.essential_short.add ("%s: %s %s of %s for %s, due in period %d".printf (
                            n.id, Engine.fmt (owed), p.unit, p.name, n.council, n.due));
                    }
                }
            }
            string key = p.id + ",";
            string unit = Uri.escape_string (p.unit);
            row.unit_changed = (previous.contains (key + "unit") && previous[key + "unit"] != unit)
                            || (current.contains (key + "unit") && current[key + "unit"] != unit);
            bool complete = row.reported && v.councils_missing.length == 0;
            double? observed = closed ? figure (current, key + "required") : (double?) required;
            row.production = new Comparison (t, p, "production", row.quota, complete ? (double?) row.produced : null);
            row.use = new Comparison (t, p, "use", figure (previous, key + "forecast"), complete ? (double?) row.depleted : null);
            row.requests = new Comparison (t, p, "requests", figure (previous, key + "planned-needs"),
                                           v.councils_missing.length == 0 ? observed : null);
            foreach (var change in row.comparisons ()) {
                if (row.unit_changed) { change.planned = null; change.actual = null; continue; }
                if (!change.differs ()) continue;
                if (closed) {
                    var code = current.lookup (key + "reason-" + change.measure);
                    if (code != null && code in REASONS) change.reason = code;
                } else {
                    for (int i = 0; i < plan.variance_reasons.length; i++) {
                        var saved = plan.variance_reasons[i];
                        if (change.same_figures (saved)) change.reason = saved.reason;
                    }
                }
            }
            v.rows.add (row);
        }
        return v;
    }

    // Only compare intact, standing closes in the same unit. Use capacity and
    // quotas as recorded then, never today's edited capacity.
    public string history (Plan plan, int through) {
        if (Closings.verify (plan).length > 0 || !Ledger.verify (plan).ok)
            return "Review the ledger and closing history before comparing periods.";
        var text = new StringBuilder ();
        var periods = plan.periods ();
        var snapshots = new GenericArray<HashTable<string, string>> ();
        foreach (int t in periods) snapshots.add (Closings.product_figures (plan, t));
        foreach (var product in plan.products) {
            string key = product.id + ",";
            int compared = 0, missed = 0, constrained = 0;
            var lines = new StringBuilder ();
            double? newer_gap = null;
            int newer_period = 0;
            for (int i = 0; i < periods.length; i++) {
                int t = periods[i];
                if (t > through) continue;
                var at = snapshots[i];
                if (at.lookup (key + "unit") != Uri.escape_string (product.unit)) continue;
                var quota = figure (at, key + "quota");
                var made = figure (at, key + "made");
                var capacity = figure (at, key + "capacity");
                if (quota == null || made == null) continue;
                compared++;
                double gap = double.max (0, (double) quota - (double) made);
                if (gap > 1e-9) missed++;
                bool over = capacity != null && (double) quota > (double) capacity + 1e-9;
                if (over) constrained++;
                string change = "";
                if (newer_period == t + 1 && newer_gap != null && gap > 1e-9)
                    change = " · next gap %s (%s)".printf (Engine.fmt ((double) newer_gap),
                        (double) newer_gap < gap - 1e-9 ? "smaller" : (double) newer_gap > gap + 1e-9 ? "larger" : "unchanged");
                lines.append_printf ("P%d · target %s · made %s · gap %s%s%s\n", t, Engine.fmt ((double) quota),
                    Engine.fmt ((double) made), Engine.fmt (gap), over ? " · above stated capacity" : "", change);
                var reason = at.lookup (key + "reason-production");
                if (reason != null && reason in REASONS) lines.append_printf ("  Recorded reason · %s\n", reason_label (reason));
                foreach (var answer in Decisions.answers (plan, t - 1, product.id))
                    lines.append_printf ("  P%d council response · %s · motion %s · %s\n", t - 1, answer.council, answer.motion, answer.outcome);
                newer_gap = gap;
                newer_period = t;
            }
            if (compared > 0) text.append_printf ("%s (%s) · missed %d of %d targets · above capacity %d times\n%s",
                product.name, product.unit, missed, compared, constrained, lines.str);
            // Outstanding balances are snapshots. Never add the same arrears across periods.
            foreach (var council in plan.councils ()) {
                int count = 0;
                var owed = new StringBuilder ();
                for (int i = 0; i < periods.length; i++) {
                    int t = periods[i];
                    if (t > through || snapshots[i].lookup (key + "unit") != Uri.escape_string (product.unit)) continue;
                    double quantity = 0;
                    foreach (var need in plan.needs)
                        if (need.product == product.id && need.council == council.name && need.due <= t)
                            quantity += need.outstanding (t);
                    if (quantity <= 1e-9) continue;
                    count++;
                    owed.append_printf ("  P%d · %s", t, Engine.fmt (quantity));
                }
                if (count >= 2) text.append_printf ("%s · %s still owed (%s)%s\n", council.name, product.name, product.unit, owed.str);
            }
        }
        return text.len == 0 ? "No comparable closed periods yet." : text.str.strip ();
    }

    private double? figure (HashTable<string, string> values, string key) {
        var text = values.lookup (key);
        double x = 0;
        if (text == null || !double.try_parse (text, out x) || !x.is_finite () || x < 0) return null;
        return x;
    }

    /// A correction to either number invalidates the previous explanation. Recheck the displayed figures
    /// before saving, including when a report arrived while the choice was open.
    public void record_reason (Plan plan, Comparison shown, string code) throws Error {
        var closed = Closings.refused (plan, shown.period);
        if (closed != null) throw new IOError.INVALID_DATA (closed);
        if (!(code in REASONS)) throw new IOError.INVALID_DATA ("Choose a reason from the list.");
        var row = period (plan, shown.period).find (shown.product);
        Comparison? match = null;
        if (row != null) foreach (var c in row.comparisons ()) if (c.same_figures (shown) && c.differs ()) match = c;
        if (match == null) throw new IOError.INVALID_DATA ("Review the latest figures before recording a reason for a difference.");
        for (int i = plan.variance_reasons.length - 1; i >= 0; i--) {
            var old = plan.variance_reasons[i];
            if (old.period == shown.period && old.product == shown.product && old.measure == shown.measure)
                plan.variance_reasons.remove_index (i);
        }
        match.reason = code;
        if (code != "") plan.variance_reasons.add (match);
        shown.reason = code;
    }

    public void clear_drafts (Plan plan, int t) {
        for (int i = plan.variance_reasons.length - 1; i >= 0; i--)
            if (plan.variance_reasons[i].period == t) plan.variance_reasons.remove_index (i);
    }

    public void write (Json.Builder b, Plan plan) {
        if (plan.variance_reasons.length == 0) return;
        b.set_member_name ("varianceReasons");
        b.begin_array ();
        for (int i = 0; i < plan.variance_reasons.length; i++) {
            var c = plan.variance_reasons[i];
            b.begin_object ();
            J.puti (b, "period", c.period); J.put (b, "product", c.product); J.put (b, "unit", c.unit);
            J.put (b, "measure", c.measure); J.putd (b, "planned", c.planned); J.putd (b, "actual", c.actual);
            J.put (b, "reason", c.reason);
            b.end_object ();
        }
        b.end_array ();
    }

    public void read_plan (Json.Object o, Plan plan) {
        var list = J.arr (o, "varianceReasons");
        if (list == null) return;
        foreach (var node in list.get_elements ()) {
            if (node.get_node_type () != Json.NodeType.OBJECT) continue;
            var data = node.get_object ();
            var p = plan.product (J.s (data, "product"));
            int t = J.i (data, "period");
            var measure = J.s (data, "measure");
            var code = J.s (data, "reason");
            if (p == null || p.unit != J.s (data, "unit") || t < 1 || Closings.is_closed (plan, t)) continue;
            if (!(measure in new string[] { "production", "use", "requests" }) || code == "" || !(code in REASONS)) continue;
            var c = new Comparison (t, p, measure, J.dn (data, "planned"), J.dn (data, "actual"));
            if (!c.differs () || !((double) c.planned).is_finite () || !((double) c.actual).is_finite ()) continue;
            c.reason = code;
            plan.variance_reasons.add (c);
        }
    }
}

}
