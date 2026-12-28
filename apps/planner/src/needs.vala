// SPDX-License-Identifier: GPL-3.0-or-later
// Needs (PLAN.md 2, PLANNING-SUITE.md step 4): what councils have asked for that isn't met yet. Each need is one
// request (its reference, as Resources numbers them: R-2026-004), for one product, an amount by a period. What has
// been delivered or cancelled against it is recorded as running totals at the end of a period, never as amounts to
// add: taking the same figures in twice changes nothing, and a request met in part is carried into the next period
// as its balance, once. 1,000 asked for and 700 delivered leaves 300 outstanding, however often either is taken in.
//
// A need still outstanding when a period's figures are worked out, and due by the period being planned, is added to
// that period's final demand, unless the planners have confirmed it's already part of what people usually use
// (in_forecast): the usual use is already in expected demand, and a need is never counted twice.
//
// The needs file, version 1, a snapshot of a council's requests at the end of a period:
//   council,period,request,product,unit,amount,due,delivered,cancelled[,kind,note]
// Resources will write it; Planner reads it first (PLANNING-SUITE.md: change the reader before enabling the writer).
namespace Planner {

/// The running totals against a need at the end of a period.
public class NeedUpdate : Object {
    public int period;
    public double delivered;
    public double cancelled;
    /// Where it came from: a file's name (and whether it was signed), or "by hand".
    public string source = "";
    public string when = "";
}

public class Need : Object {
    /// The request's reference: unique in the plan.
    public string id = "";
    public string council = "";
    public string product = "";
    public double amount;
    /// The period it was asked for in, and the period it's needed by.
    public int raised;
    public int due;
    /// essential, recurring, replacement, maintenance, reserve, expansion or seasonal.
    public string kind = "essential";
    /// The planners have confirmed it's already part of what people usually use (expected demand): not added again.
    public bool in_forecast;
    public string note = "";
    public GenericArray<NeedUpdate> updates = new GenericArray<NeedUpdate> ();

    /// The latest totals at the end of period t, or null when nothing was known by then.
    public NeedUpdate? at (int t) {
        NeedUpdate? best = null;
        for (int i = 0; i < updates.length; i++)
            if (updates[i].period <= t && (best == null || updates[i].period >= best.period)) best = updates[i];
        return best;
    }

    public double delivered_by (int t) { var u = at (t); return u == null ? 0 : u.delivered; }
    public double cancelled_by (int t) { var u = at (t); return u == null ? 0 : u.cancelled; }

    /// What's still to come at the end of period t (never below 0).
    public double outstanding (int t) {
        if (at (t) == null) return 0;
        return double.max (0, amount - delivered_by (t) - cancelled_by (t));
    }

    /// Known by the end of period t, still outstanding then, and due by the period planned from it (t + 1).
    public bool counts_for (int t) {
        return at (t) != null && due <= t + 1 && outstanding (t) > 1e-9;
    }
}

namespace Needs {

    public const string HEADER = "council,period,request,product,unit,amount,due,delivered,cancelled";
    public const string[] KINDS = { "essential", "recurring", "replacement", "maintenance", "reserve", "expansion", "seasonal" };

    public bool known_kind (string k) {
        foreach (var x in KINDS) if (x == k) return true;
        return false;
    }

    /// A council's request by its reference. References are the council's own (Resources numbers each council's
    /// requests R-2026-001 on), so two councils can each have an R-2026-001.
    public Need? find (Plan plan, string council, string id) {
        for (int i = 0; i < plan.needs.length; i++)
            if (plan.needs[i].id == id && plan.needs[i].council.casefold () == council.casefold ()) return plan.needs[i];
        return null;
    }

    /// What a product's outstanding needs add to final demand, planned from period t.
    public double added (Plan plan, string product, int t) {
        double total = 0;
        for (int i = 0; i < plan.needs.length; i++) {
            var n = plan.needs[i];
            if (n.product == product && !n.in_forecast && n.counts_for (t)) total += n.outstanding (t);
        }
        return total;
    }

    /// The needs outstanding at the end of period t that are already overdue (due by t), for the Needs page.
    public int overdue (Plan plan, int t) {
        int count = 0;
        for (int i = 0; i < plan.needs.length; i++)
            if (plan.needs[i].at (t) != null && plan.needs[i].due <= t && plan.needs[i].outstanding (t) > 1e-9) count++;
        return count;
    }

    /// One line of a needs file, read and checked.
    public class Line : Object {
        public int line;
        public string id;
        public string council;
        public string product;
        public double amount;
        public int period;
        public int due;
        public double delivered;
        public double cancelled;
        public string kind = "essential";
        public string note = "";
    }

    /// What taking a needs file in would do, worked out before anything changes.
    public class Preview : Object {
        public GenericArray<Line> added = new GenericArray<Line> ();
        public GenericArray<Line> updated = new GenericArray<Line> ();
        /// The same figures as already held: nothing to do.
        public GenericArray<Line> duplicates = new GenericArray<Line> ();
        /// Older than what's already held: the newer figures stand.
        public GenericArray<Line> obsolete = new GenericArray<Line> ();
        /// Lines left out, and why.
        public GenericArray<string> problems = new GenericArray<string> ();
        public string source = "";

        public int changes { get { return added.length + updated.length; } }

        public string summary () {
            var parts = new GenericArray<string> ();
            if (added.length > 0) parts.add (added.length == 1 ? "1 new need" : "%d new needs".printf (added.length));
            if (updated.length > 0) parts.add (updated.length == 1 ? "1 need brought up to date" : "%d needs brought up to date".printf (updated.length));
            if (duplicates.length > 0) parts.add (duplicates.length == 1 ? "1 already held" : "%d already held".printf (duplicates.length));
            if (obsolete.length > 0) parts.add (obsolete.length == 1 ? "1 older than what's held" : "%d older than what's held".printf (obsolete.length));
            if (problems.length > 0) parts.add (problems.length == 1 ? "1 line left out" : "%d lines left out".printf (problems.length));
            if (parts.length == 0) return "The file holds no needs.";
            return string.joinv (", ", parts.data);
        }
    }

    private bool same (double a, double b) { return Math.fabs (a - b) <= 1e-9 * double.max (1, Math.fabs (b)); }

    /// Reads a needs file and works out what it would change. Unknown councils or products, a unit other than the
    /// product's, figures that don't add up, and a request whose terms differ from the one held are listed, not
    /// guessed at.
    public Preview read (Plan plan, string text, string source) {
        var p = new Preview ();
        p.source = source;
        var lines = text.replace ("\r\n", "\n").split ("\n");
        int start = 0;
        while (start < lines.length && (lines[start].strip () == "" || lines[start].chug ().has_prefix ("#"))) start++;
        if (start >= lines.length) { p.problems.add ("The file is empty."); return p; }
        var head = PlanCsv.split (lines[start]);
        var names = new GenericArray<string> ();
        for (int i = 0; i < head.length; i++) names.add (head[i].strip ().down ());
        int c_c = PlanCsv.col (names, "council"), c_p = PlanCsv.col (names, "period"), c_r = PlanCsv.col (names, "request");
        int c_pr = PlanCsv.col (names, "product"), c_u = PlanCsv.col (names, "unit"), c_a = PlanCsv.col (names, "amount");
        int c_d = PlanCsv.col (names, "due"), c_del = PlanCsv.col (names, "delivered"), c_can = PlanCsv.col (names, "cancelled");
        int c_k = PlanCsv.col (names, "kind"), c_n = PlanCsv.col (names, "note");
        if (c_c < 0 || c_p < 0 || c_r < 0 || c_pr < 0 || c_u < 0 || c_a < 0 || c_d < 0 || c_del < 0 || c_can < 0) {
            p.problems.add ("The first line has to name the columns: " + HEADER);
            return p;
        }
        var seen = new HashTable<string, Line> (str_hash, str_equal);
        for (int i = start + 1; i < lines.length; i++) {
            var raw = lines[i];
            if (raw.strip () == "" || raw.chug ().has_prefix ("#")) continue;
            var f = PlanCsv.split (raw);
            int at = i + 1;
            var l = new Line ();
            l.line = at;
            l.id = PlanCsv.get (f, c_r);
            if (l.id == "") { p.problems.add ("Line %d: the request has no reference.".printf (at)); continue; }
            var council = plan.council_named (PlanCsv.get (f, c_c), true);
            if (council == null) { p.problems.add ("Line %d: no council called \"%s\" (add it in Councils first).".printf (at, PlanCsv.get (f, c_c))); continue; }
            l.council = council.name;
            string key = l.council + "\n" + l.id;
            var prod_name = PlanCsv.get (f, c_pr);
            Product? product = plan.product (prod_name);
            if (product == null)
                for (int k = 0; k < plan.products.length; k++)
                    if (plan.products[k].name.casefold () == prod_name.casefold ()) { product = plan.products[k]; break; }
            if (product == null) { p.problems.add ("Line %d: no product called \"%s\" (Economy lists them).".printf (at, prod_name)); continue; }
            l.product = product.id;
            var unit = PlanCsv.get (f, c_u);
            if (unit.casefold () != product.unit.casefold ()) {
                p.problems.add ("Line %d: %s is asked for in %s, but %s is planned in %s. Convert it before sending.".printf (
                    at, l.id, unit == "" ? "no unit" : unit, product.name, product.unit));
                continue;
            }
            if (!int.try_parse (PlanCsv.get (f, c_p), out l.period) || l.period < 1
                || !int.try_parse (PlanCsv.get (f, c_d), out l.due) || l.due < 1) {
                p.problems.add ("Line %d: the period and the period it's due have to be whole numbers from 1.".printf (at));
                continue;
            }
            if (!PlanCsv.num (PlanCsv.get (f, c_a), out l.amount) || !PlanCsv.num (PlanCsv.get (f, c_del), out l.delivered)
                || !PlanCsv.num (PlanCsv.get (f, c_can), out l.cancelled) || l.amount <= 0) {
                p.problems.add ("Line %d: the amount has to be a number above 0, and delivered and cancelled numbers from 0.".printf (at));
                continue;
            }
            if (l.delivered + l.cancelled > l.amount * (1 + 1e-9)) {
                p.problems.add ("Line %d: %s has more delivered and cancelled (%s) than was asked for (%s).".printf (
                    at, l.id, Engine.fmt (l.delivered + l.cancelled), Engine.fmt (l.amount)));
                continue;
            }
            if (c_k >= 0 && PlanCsv.get (f, c_k) != "") {
                l.kind = PlanCsv.get (f, c_k).down ();
                if (!known_kind (l.kind)) { p.problems.add ("Line %d: \"%s\" isn't a kind of need (%s).".printf (at, l.kind, string.joinv (", ", KINDS))); continue; }
            }
            if (c_n >= 0) l.note = PlanCsv.get (f, c_n);
            var earlier = seen[key];
            if (earlier != null) {
                if (earlier.product == l.product && earlier.period == l.period && earlier.due == l.due &&
                    earlier.amount == l.amount && earlier.delivered == l.delivered && earlier.cancelled == l.cancelled &&
                    earlier.kind == l.kind && earlier.note == l.note) p.duplicates.add (l);
                else p.problems.add ("Line %d gives different terms or figures for %s's %s in the same file.".printf (at, l.council, l.id));
                continue;
            }
            seen[key] = l;

            var held = find (plan, l.council, l.id);
            var closed = Closings.refused (plan, l.period);
            if (held == null) {
                if (closed != null) p.problems.add ("Line %d: %s".printf (at, closed));
                else p.added.add (l);
                continue;
            }
            if (held.product != l.product || !same (held.amount, l.amount) || held.due != l.due) {
                p.problems.add ("Line %d: %s differs from the request held (%s %s of %s, due in period %d). A changed request needs a new reference.".printf (
                    at, l.id, Engine.fmt (held.amount), product.unit, product.name, held.due));
                continue;
            }
            NeedUpdate? same_period = null;
            int newest = 0;
            for (int k = 0; k < held.updates.length; k++) {
                if (held.updates[k].period == l.period) same_period = held.updates[k];
                newest = int.max (newest, held.updates[k].period);
            }
            if (same_period != null) {
                if (same (same_period.delivered, l.delivered) && same (same_period.cancelled, l.cancelled)) p.duplicates.add (l);
                else p.problems.add ("Line %d: %s already has figures for period %d that differ from these (%s delivered, %s cancelled). Correct them by hand on the Needs page if these are right.".printf (
                    at, l.id, l.period, Engine.fmt (same_period.delivered), Engine.fmt (same_period.cancelled)));
                continue;
            }
            if (l.period < newest) { p.obsolete.add (l); continue; }
            if (closed != null) { p.problems.add ("Line %d: %s".printf (at, closed)); continue; }
            var before = held.at (l.period);
            if (before != null && (l.delivered < before.delivered - 1e-9 || l.cancelled < before.cancelled - 1e-9)) {
                p.problems.add ("Line %d: %s shows less delivered or cancelled than period %d did. Running totals never fall; correct it by hand if they should.".printf (
                    at, l.id, before.period));
                continue;
            }
            p.updated.add (l);
        }
        return p;
    }

    /// Takes the previewed changes in. Returns how many needs changed.
    public int apply (Plan plan, Preview p) {
        if (p.problems.length > 0) return 0;
        foreach (var l in p.added)
            if (find (plan, l.council, l.id) != null || Closings.is_closed (plan, l.period)) return 0;
        foreach (var l in p.updated) {
            var n = find (plan, l.council, l.id);
            if (n == null || Closings.is_closed (plan, l.period)) return 0;
            foreach (var update in n.updates) if (update.period >= l.period) return 0;
        }
        string when = now_iso ();
        for (int i = 0; i < p.added.length; i++) {
            var l = p.added[i];
            var n = new Need ();
            n.id = l.id; n.council = l.council; n.product = l.product; n.amount = l.amount;
            n.raised = l.period; n.due = l.due; n.kind = l.kind; n.note = l.note;
            plan.needs.add (n);
            add_update (n, l.period, l.delivered, l.cancelled, p.source, when);
        }
        for (int i = 0; i < p.updated.length; i++) {
            var l = p.updated[i];
            var n = find (plan, l.council, l.id);
            if (n != null) add_update (n, l.period, l.delivered, l.cancelled, p.source, when);
        }
        return p.changes;
    }

    public void add_update (Need n, int period, double delivered, double cancelled, string source, string when = "") {
        for (int i = n.updates.length - 1; i >= 0; i--) if (n.updates[i].period == period) n.updates.remove_index (i);
        var u = new NeedUpdate ();
        u.period = period; u.delivered = delivered; u.cancelled = cancelled; u.source = source;
        u.when = when == "" ? now_iso () : when;
        n.updates.add (u);
        n.updates.sort ((a, b) => a.period - b.period);
    }

    // ── the plan file ──

    public void write (Json.Builder b, Plan plan) {
        if (plan.needs.length == 0) return;
        b.set_member_name ("needs");
        b.begin_array ();
        for (int i = 0; i < plan.needs.length; i++) {
            var n = plan.needs[i];
            b.begin_object ();
            J.put (b, "id", n.id); J.put (b, "council", n.council); J.put (b, "product", n.product);
            J.putd (b, "amount", n.amount); J.puti (b, "raised", n.raised); J.puti (b, "due", n.due);
            J.put (b, "kind", n.kind); J.putb (b, "inForecast", n.in_forecast); J.put (b, "note", n.note);
            b.set_member_name ("updates");
            b.begin_array ();
            for (int k = 0; k < n.updates.length; k++) {
                var u = n.updates[k];
                b.begin_object ();
                J.puti (b, "period", u.period); J.putd (b, "delivered", u.delivered); J.putd (b, "cancelled", u.cancelled);
                J.put (b, "source", u.source); J.put (b, "when", u.when);
                b.end_object ();
            }
            b.end_array ();
            b.end_object ();
        }
        b.end_array ();
    }

    public void read_plan (Json.Object o, Plan plan) {
        var list = J.arr (o, "needs");
        if (list == null) return;
        foreach (var node in list.get_elements ()) {
            if (node.get_node_type () != Json.NodeType.OBJECT) continue;
            var no = node.get_object ();
            var n = new Need ();
            n.id = J.s (no, "id"); n.council = J.s (no, "council"); n.product = J.s (no, "product");
            n.amount = J.d (no, "amount"); n.raised = J.i (no, "raised"); n.due = J.i (no, "due");
            n.kind = J.s (no, "kind", "essential"); n.in_forecast = J.b (no, "inForecast"); n.note = J.s (no, "note");
            var us = J.arr (no, "updates");
            if (us != null) foreach (var un in us.get_elements ()) {
                if (un.get_node_type () != Json.NodeType.OBJECT) continue;
                var uo = un.get_object ();
                var u = new NeedUpdate ();
                u.period = J.i (uo, "period"); u.delivered = J.d (uo, "delivered"); u.cancelled = J.d (uo, "cancelled");
                u.source = J.s (uo, "source"); u.when = J.s (uo, "when");
                n.updates.add (u);
            }
            if (n.id != "") plan.needs.add (n);
        }
    }
}

}
