// SPDX-License-Identifier: GPL-3.0-or-later
// Planned against actual (PLAN.md 4): for one period, each product's quota that stood (decided on the period before),
// what the councils made, used and lost, what was asked for and delivered, and what's still owed. Nothing is summed
// across products: tonnes and garments don't add up. A share with nothing to divide by (no quota, a quota of 0) is
// left unavailable, never 0 or 100%. Shortages of essential needs are listed on their own.
namespace Planner {

namespace Results {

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

        /// Made against the quota (produced ÷ quota), or null when there's nothing to divide by.
        public double? made_share () {
            if (quota == null || (double) quota <= 0 || !reported) return null;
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

            for (int i = 0; i < plan.needs.length; i++) {
                var n = plan.needs[i];
                if (n.product != p.id || n.at (t) == null) continue;
                if (n.due == t) row.due += n.amount;
                row.delivered += n.delivered_by (t) - n.delivered_by (t - 1);
                if (n.due <= t) {
                    double owed = n.outstanding (t);
                    row.outstanding += owed;
                    if (n.kind == "essential" && owed > 1e-9) {
                        row.essential_outstanding += owed;
                        v.essential_short.add ("%s: %s %s of %s for %s, due in period %d".printf (
                            n.id, Engine.fmt (owed), p.unit, p.name, n.council, n.due));
                    }
                }
            }
            v.rows.add (row);
        }
        return v;
    }
}

}
