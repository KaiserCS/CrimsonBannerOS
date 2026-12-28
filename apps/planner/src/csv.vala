// SPDX-License-Identifier: GPL-3.0-or-later
// The plain files councils send and receive, readable in any spreadsheet:
//   reports in:  council,period,product,produced,depleted,stock[,lost]   (one file may hold many councils, as a region's;
//                v2 adds lost. With v3 physical,reserved, stock means available.)
//   capacity in: council,period,product,capacity[,basis,note]      (what each council says it can make, from Resources)
//   quotas out:  region,council,product,unit,quota                  (one file per council, and one for everything)
// A product is named by its id or its name.
namespace Planner {

public class ImportResult : Object {
    public GenericArray<Report> reports = new GenericArray<Report> ();
    public GenericArray<string> problems = new GenericArray<string> ();
    public int repeated;
}

namespace PlanCsv {
    public const string REPORT_HEADER = "council,period,product,produced,depleted,stock";
    public const string CAPACITY_HEADER = "council,period,product,capacity";

    /// Reads councils' reports. Unknown councils or products, and bad lines, are listed, not guessed at.
    public ImportResult read_reports (Plan plan, string text, string source) {
        var res = inspect_reports (plan, text, source);
        for (int i = res.reports.length - 1; i >= 0; i--) {
            var closed = Closings.refused (plan, res.reports[i].period);
            if (closed == null) continue;
            res.problems.add (closed);
            res.reports.remove_index (i);
        }
        return res;
    }

    /// Read before checking the close so the preview can identify an unchanged resubmission of a sealed report.
    internal ImportResult inspect_reports (Plan plan, string text, string source) {
        var res = new ImportResult ();
        var lines = text.replace ("\r\n", "\n").split ("\n");
        int start = 0;
        while (start < lines.length && (lines[start].strip () == "" || lines[start].chug ().has_prefix ("#"))) start++;
        if (start >= lines.length) { res.problems.add ("The file is empty."); return res; }
        var head = split (lines[start]);
        var names = new GenericArray<string> ();
        for (int i = 0; i < head.length; i++) names.add (head[i].strip ().down ());
        int c_c = col (names, "council"), c_p = col (names, "period"), c_pr = col (names, "product");
        int c_made = col (names, "produced"), c_dep = col (names, "depleted"), c_st = col (names, "stock"), c_lost = col (names, "lost");
        int physical = col (names, "physical"), reserved = col (names, "reserved");
        if ((physical >= 0) != (reserved >= 0)) {
            res.problems.add ("Include both physical and reserved stock in a split report.");
            return res;
        }
        if (c_c < 0 || c_p < 0 || c_pr < 0 || c_dep < 0 || c_st < 0) {
            res.problems.add ("The first line has to name the columns: " + REPORT_HEADER);
            return res;
        }
        for (int i = start + 1; i < lines.length; i++) {
            var raw = lines[i];
            if (raw.strip () == "" || raw.chug ().has_prefix ("#")) continue;
            var f = split (raw);
            var council = get (f, c_c);
            var match = plan.council_named (council, true);
            if (match == null) { res.problems.add ("Line %d: no council called \"%s\" (add it in Councils first).".printf (i + 1, council)); continue; }
            int period = 0;
            if (!int.try_parse (get (f, c_p), out period) || period < 1) {
                res.problems.add ("Line %d: the period has to be a whole number from 1 (got \"%s\").".printf (i + 1, get (f, c_p)));
                continue;
            }
            var prod_name = get (f, c_pr);
            Product? product = plan.product (prod_name);
            if (product == null)
                for (int k = 0; k < plan.products.length; k++)
                    if (plan.products[k].name.casefold () == prod_name.casefold ()) { product = plan.products[k]; break; }
            if (product == null) { res.problems.add ("Line %d: no product called \"%s\" (Economy lists them).".printf (i + 1, prod_name)); continue; }
            double dep = 0, st = 0, made = 0, lost = 0;
            var lost_text = c_lost < 0 || get (f, c_lost) == "" ? "0" : get (f, c_lost);
            if (!num (get (f, c_dep), out dep) || !num (get (f, c_st), out st) || !num (c_made < 0 ? "0" : get (f, c_made), out made)
                || !num (lost_text, out lost)) {
                res.problems.add ("Line %d: produced, depleted, stock and lost have to be numbers, none below 0.".printf (i + 1));
                continue;
            }
            double? held = null;
            if (reserved >= 0 && (get (f, physical) != "unknown" || get (f, reserved) != "unknown")) {
                double total = 0, locked = 0;
                if (!num (get (f, physical), out total) || !num (get (f, reserved), out locked)
                    || !(st + locked).is_finite () || Math.fabs (total - (st + locked)) > double.max (1e-9, total * 1e-14)) {
                    res.problems.add ("Line %d: available stock plus reserved must equal physical stock.".printf (i + 1));
                    continue;
                }
                held = locked;
            }
            Report? r = null;
            for (int k = 0; k < res.reports.length; k++)
                if (res.reports[k].council == match.name && res.reports[k].period == period) { r = res.reports[k]; break; }
            if (r == null) {
                r = new Report ();
                r.council = match.name; r.period = period; r.imported = now_iso (); r.source = source;
                res.reports.add (r);
            }
            var earlier = r.line (product.id);
            if (earlier != null) {
                if (earlier.produced == made && earlier.depleted == dep && earlier.stock == st && earlier.lost == lost && earlier.reserved == held)
                    res.repeated++;
                else res.problems.add ("Line %d gives different figures for %s, period %d, %s in the same file.".printf (
                    i + 1, match.name, period, product.name));
                continue;
            }
            var l = new ReportLine ();
            l.product = product.id; l.produced = made; l.depleted = dep; l.stock = st; l.lost = lost; l.reserved = held;
            r.lines.add (l);
        }
        return res;
    }

    /// One capacity line read from a council's file.
    public class CapacityLine : Object {
        public string council;
        public int period;
        public string product;
        public double capacity;
        public string basis;
        public string note;
    }

    public class CapacityResult : Object {
        public GenericArray<CapacityLine> lines = new GenericArray<CapacityLine> ();
        public GenericArray<string> problems = new GenericArray<string> ();
        public int repeated;
    }

    /// Reads what councils say they can make (Resources writes these when a period closes). apply_capacity then
    /// puts the lines in the councils' capacity.
    public CapacityResult read_capacity (Plan plan, string text) {
        var res = new CapacityResult ();
        var lines = text.replace ("\r\n", "\n").split ("\n");
        int start = 0;
        while (start < lines.length && (lines[start].strip () == "" || lines[start].chug ().has_prefix ("#"))) start++;
        if (start >= lines.length) { res.problems.add ("The file is empty."); return res; }
        var head = split (lines[start]);
        var names = new GenericArray<string> ();
        for (int i = 0; i < head.length; i++) names.add (head[i].strip ().down ());
        int c_c = col (names, "council"), c_p = col (names, "period"), c_pr = col (names, "product"), c_cap = col (names, "capacity");
        int c_b = col (names, "basis"), c_n = col (names, "note");
        if (c_c < 0 || c_p < 0 || c_pr < 0 || c_cap < 0) {
            res.problems.add ("The first line has to name the columns: " + CAPACITY_HEADER);
            return res;
        }
        for (int i = start + 1; i < lines.length; i++) {
            var raw = lines[i];
            if (raw.strip () == "" || raw.chug ().has_prefix ("#")) continue;
            var f = split (raw);
            var council = plan.council_named (get (f, c_c), true);
            if (council == null) { res.problems.add ("Line %d: no council called \"%s\" (add it in Councils first).".printf (i + 1, get (f, c_c))); continue; }
            int period = 0;
            if (!int.try_parse (get (f, c_p), out period) || period < 1) {
                res.problems.add ("Line %d: the period has to be a whole number from 1 (got \"%s\").".printf (i + 1, get (f, c_p)));
                continue;
            }
            var prod_name = get (f, c_pr);
            Product? product = plan.product (prod_name);
            if (product == null)
                for (int k = 0; k < plan.products.length; k++)
                    if (plan.products[k].name.casefold () == prod_name.casefold ()) { product = plan.products[k]; break; }
            if (product == null) { res.problems.add ("Line %d: no product called \"%s\" (Economy lists them).".printf (i + 1, prod_name)); continue; }
            double cap = 0;
            if (!num (get (f, c_cap), out cap)) { res.problems.add ("Line %d: the capacity has to be a number, not below 0.".printf (i + 1)); continue; }
            CapacityLine? earlier = null;
            foreach (var entry in res.lines)
                if (entry.council == council.name && entry.product == product.id && entry.period == period) earlier = entry;
            if (earlier != null) {
                if (earlier.capacity == cap) res.repeated++;
                else res.problems.add ("Line %d gives a different capacity for %s, period %d, %s in the same file.".printf (
                    i + 1, council.name, period, product.name));
                continue;
            }
            var l = new CapacityLine ();
            l.council = council.name; l.period = period; l.product = product.id; l.capacity = cap;
            l.basis = get (f, c_b); l.note = get (f, c_n);
            res.lines.add (l);
        }
        return res;
    }

    public enum CapacityState { NEWER, DUPLICATE, OBSOLETE, EARLIER_IN_FILE, CONFLICT }

    public CapacityState capacity_state (Council c, CapacityLine l, CapacityResult cap) {
        foreach (var entry in cap.lines)
            if (entry.council == l.council && entry.product == l.product && entry.period > l.period)
                return CapacityState.EARLIER_IN_FILE;
        int latest = c.capacity_period.get (l.product);
        if (l.period > latest) return CapacityState.NEWER;
        if (l.period < latest) return CapacityState.OBSOLETE;
        return c.cap (l.product) == l.capacity ? CapacityState.DUPLICATE : CapacityState.CONFLICT;
    }

    /// Puts capacity lines into the councils' capacity: for each council and product, the latest period's line wins.
    public int apply_capacity (Plan plan, CapacityResult cap) {
        int applied = 0;
        for (int i = 0; i < cap.lines.length; i++) {
            var l = cap.lines[i];
            var c = plan.council_named (l.council, true);
            if (c == null) continue;
            var state = capacity_state (c, l, cap);
            if (state == CapacityState.EARLIER_IN_FILE || state == CapacityState.DUPLICATE) continue;
            if (state != CapacityState.NEWER) {
                cap.problems.add ("%s already has a capacity for %s from period %d. Check it in Councils.".printf (
                    l.council, l.product, c.capacity_period.get (l.product)));
                continue;
            }
            c.capacity_period.insert (l.product, l.period);
            c.capacity.insert (l.product, l.capacity);
            applied++;
        }
        return applied;
    }

    public int col (GenericArray<string> names, string name) {
        for (int i = 0; i < names.length; i++) if (names[i] == name) return i;
        return -1;
    }

    public string get (GenericArray<string> f, int c) {
        return c >= 0 && c < f.length ? f[c].strip () : "";
    }

    public string write_reports (Plan plan, GenericArray<Report> reports) {
        var sorted = new GenericArray<Report> ();
        for (int i = 0; i < reports.length; i++) sorted.add (reports[i]);
        sorted.sort ((a, b) => a.period != b.period ? a.period - b.period : strcmp (a.council, b.council));
        // the lost column only when there are losses, so version 1 files stay as they were
        bool losses = false;
        for (int i = 0; i < sorted.length; i++) for (int k = 0; k < sorted[i].lines.length; k++) if (sorted[i].lines[k].lost != 0) losses = true;
        var sb = new StringBuilder (REPORT_HEADER);
        bool split_stock = false;
        foreach (var report in sorted) foreach (var line in report.lines)
            if (line.reserved != null) split_stock = true;
        if (losses || split_stock) sb.append (",lost");
        if (split_stock) sb.append (",physical,reserved");
        sb.append_c ('\n');
        for (int i = 0; i < sorted.length; i++) {
            var r = sorted[i];
            for (int k = 0; k < r.lines.length; k++) {
                var l = r.lines[k];
                sb.append ("%s,%d,%s,%s,%s,%s".printf (cell (r.council), r.period, cell (l.product),
                    Ledger.r (l.produced), Ledger.r (l.depleted), Ledger.r (l.stock)));
                if (losses || split_stock) sb.append_c (',').append (Ledger.r (l.lost));
                if (split_stock) {
                    if (l.reserved == null) sb.append (",unknown,unknown");
                    else sb.append_c (',').append (Ledger.r (l.stock + (double) l.reserved)).append_c (',').append (Ledger.r ((double) l.reserved));
                }
                sb.append_c ('\n');
            }
        }
        return sb.str;
    }

    /// The decision belongs to this period. Its shares apply next period, even if a council opens its file later.
    public GenericArray<string> export_quotas (Plan plan, int period, string folder) throws Error {
        if (period < 1 || period == int.MAX) throw new IOError.INVALID_ARGUMENT ("Choose a valid decision period.");
        var quotas = Engine.disaggregate (plan, period);
        var prefix = "quotas-period-%d".printf (period + 1);
        var written = new GenericArray<string> ();
        DirUtils.create_with_parents (folder, 0755);
        const string HEADER = "region,council,product,unit,quota\n";
        var all = new StringBuilder (HEADER);
        for (int i = 0; i < quotas.length; i++) all.append (line (plan, quotas[i]));
        var all_path = Path.build_filename (folder, prefix + ".csv");
        FileUtils.set_contents (all_path, all.str);
        written.add (all_path);
        // one file per council, in the order they first come
        var done = new GenericArray<string> ();
        for (int i = 0; i < quotas.length; i++) {
            var key = quotas[i].region + "\n" + quotas[i].council;
            if (Engine.contains (done, key)) continue;
            done.add (key);
            var sb = new StringBuilder (HEADER);
            for (int k = 0; k < quotas.length; k++)
                if (quotas[k].region == quotas[i].region && quotas[k].council == quotas[i].council) sb.append (line (plan, quotas[k]));
            var dir = Path.build_filename (folder, safe (quotas[i].region));
            DirUtils.create_with_parents (dir, 0755);
            var file = Path.build_filename (dir, prefix + "-" + safe (quotas[i].council) + ".csv");
            FileUtils.set_contents (file, sb.str);
            written.add (file);
        }
        return written;
    }

    private string line (Plan plan, CouncilQuota q) {
        var p = plan.product (q.product);
        return "%s,%s,%s,%s,%s\n".printf (cell (q.region), cell (q.council), cell (p.name), cell (p.unit),
            Ledger.r (Math.rint (q.quota * 1000) / 1000));
    }

    public string safe (string name) {
        var sb = new StringBuilder ();
        int at = 0;
        unichar c;
        while (name.get_next_char (ref at, out c)) sb.append_unichar (c.isalnum () || c == '-' || c == '_' || c == ' ' ? c : '-');
        var s = sb.str.strip ();
        return s.length == 0 ? "unnamed" : s;
    }

    public bool num (string s, out double v) {
        v = 0;
        if (s.strip () == "") return false;
        if (!double.try_parse (s.strip (), out v)) return false;
        return v >= 0 && v.is_infinity () == 0 && !v.is_nan ();
    }

    private string cell (string s) {
        return s.contains (",") || s.contains ("\"") || s.contains ("\n") ? "\"" + s.replace ("\"", "\"\"") + "\"" : s;
    }

    /// One CSV line into its fields (quotes, and doubled quotes inside them).
    public GenericArray<string> split (string line) {
        return Exchange.csv_fields (line);
    }
}

}
