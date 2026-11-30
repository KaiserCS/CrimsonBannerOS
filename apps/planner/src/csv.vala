// SPDX-License-Identifier: GPL-3.0-or-later
// The plain files councils send and receive, readable in any spreadsheet:
//   reports in:  council,period,product,produced,depleted,stock     (one file may hold many councils, as a region's)
//   quotas out:  region,council,product,unit,quota                  (one file per council, and one for everything)
// A product is named by its id or its name.
namespace Planner {

public class ImportResult : Object {
    public GenericArray<Report> reports = new GenericArray<Report> ();
    public GenericArray<string> problems = new GenericArray<string> ();
}

namespace PlanCsv {
    public const string REPORT_HEADER = "council,period,product,produced,depleted,stock";

    /// Reads councils' reports. Unknown councils or products, and bad lines, are listed, not guessed at.
    public ImportResult read_reports (Plan plan, string text, string source) {
        var res = new ImportResult ();
        var lines = text.replace ("\r\n", "\n").split ("\n");
        int start = 0;
        while (start < lines.length && (lines[start].strip () == "" || lines[start].chug ().has_prefix ("#"))) start++;
        if (start >= lines.length) { res.problems.add ("The file is empty."); return res; }
        var head = split (lines[start]);
        var names = new GenericArray<string> ();
        for (int i = 0; i < head.length; i++) names.add (head[i].strip ().down ());
        int c_c = col (names, "council"), c_p = col (names, "period"), c_pr = col (names, "product");
        int c_made = col (names, "produced"), c_dep = col (names, "depleted"), c_st = col (names, "stock");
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
            double dep = 0, st = 0, made = 0;
            if (!num (get (f, c_dep), out dep) || !num (get (f, c_st), out st) || !num (c_made < 0 ? "0" : get (f, c_made), out made)) {
                res.problems.add ("Line %d: produced, depleted and stock have to be numbers, none below 0.".printf (i + 1));
                continue;
            }
            Report? r = null;
            for (int k = 0; k < res.reports.length; k++)
                if (res.reports[k].council == match.name && res.reports[k].period == period) { r = res.reports[k]; break; }
            if (r == null) {
                r = new Report ();
                r.council = match.name; r.period = period; r.imported = now_iso (); r.source = source;
                res.reports.add (r);
            }
            for (int k = r.lines.length - 1; k >= 0; k--) if (r.lines[k].product == product.id) r.lines.remove_index (k);
            var l = new ReportLine ();
            l.product = product.id; l.produced = made; l.depleted = dep; l.stock = st;
            r.lines.add (l);
        }
        return res;
    }

    private int col (GenericArray<string> names, string name) {
        for (int i = 0; i < names.length; i++) if (names[i] == name) return i;
        return -1;
    }

    private string get (GenericArray<string> f, int c) {
        return c >= 0 && c < f.length ? f[c].strip () : "";
    }

    public string write_reports (Plan plan, GenericArray<Report> reports) {
        var sorted = new GenericArray<Report> ();
        for (int i = 0; i < reports.length; i++) sorted.add (reports[i]);
        sorted.sort ((a, b) => a.period != b.period ? a.period - b.period : strcmp (a.council, b.council));
        var sb = new StringBuilder (REPORT_HEADER);
        sb.append_c ('\n');
        for (int i = 0; i < sorted.length; i++) {
            var r = sorted[i];
            for (int k = 0; k < r.lines.length; k++) {
                var l = r.lines[k];
                sb.append ("%s,%d,%s,%s,%s,%s\n".printf (cell (r.council), r.period, cell (l.product),
                    Ledger.r (l.produced), Ledger.r (l.depleted), Ledger.r (l.stock)));
            }
        }
        return sb.str;
    }

    /// The quotas for a period: everything in one file, and one file per council, in region folders.
    public GenericArray<string> export_quotas (Plan plan, int period, string folder) throws Error {
        var quotas = Engine.disaggregate (plan, period);
        var written = new GenericArray<string> ();
        DirUtils.create_with_parents (folder, 0755);
        const string HEADER = "region,council,product,unit,quota\n";
        var all = new StringBuilder (HEADER);
        for (int i = 0; i < quotas.length; i++) all.append (line (plan, quotas[i]));
        var all_path = Path.build_filename (folder, "quotas-period-%d.csv".printf (period));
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
            var file = Path.build_filename (dir, safe (quotas[i].council) + ".csv");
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

    private bool num (string s, out double v) {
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
        var fields = new GenericArray<string> ();
        var sb = new StringBuilder ();
        bool quoted = false;
        for (int i = 0; i < line.length; i++) {
            char c = line[i];
            if (quoted) {
                if (c == '"' && i + 1 < line.length && line[i + 1] == '"') { sb.append_c ('"'); i++; }
                else if (c == '"') quoted = false;
                else sb.append_c (c);
            }
            else if (c == '"') quoted = true;
            else if (c == ',') { fields.add (sb.str); sb.truncate (0); }
            else sb.append_c (c);
        }
        fields.add (sb.str);
        return fields;
    }
}

}
