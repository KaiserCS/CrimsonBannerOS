// SPDX-License-Identifier: GPL-3.0-or-later
// The Economic Planning Algorithm, as transparent arithmetic: every figure can be traced back to the reports.
//   1. Logging: the councils' reports for the period, added up per product.
//   2. Sorting: turnover against its target (the shadow price), demand smoothed with the periods before, and the
//      stock correction, give each product's final demand.
//   3. Execution: Leontief's input–output model gives the gross output that meets final demand and every sector's
//      inputs; labour and capacity are checked; the proposal is what fits; councils' reports that stand out are
//      flagged for a recount.
namespace Planner {

/// Turnover against its target: the shadow price's signal.
public enum StockSignal { RAPID, NORMAL, LOW, NO_STOCK }

public class ProductResult : Object {
    public Product product;
    public double produced;
    public double depleted;
    public double stock;
    /// Lost, spoilt or broken in the period (version 2 reports).
    public double lost;
    /// Losses, smoothed like demand: what is expected to be lost next period, and so has to be made as well.
    public double expected_losses;
    /// Depletion over the average stock held in the period (times the stock turned over).
    public double turnover;
    public double target_turnover;
    public StockSignal sig;
    /// Depletion, smoothed with the periods before it: the demand expected next period.
    public double expected_demand;
    public double target_stock;
    /// What people need of it next period: expected demand, plus or minus the stock correction.
    public double final_demand;
    /// Outstanding needs due by the period planned, added to final demand once (needs.vala).
    public double needs;
    /// What has to be made to meet final demand and every other sector's use of it (Leontief).
    public double gross_output;
    /// The part of the gross output other sectors use up.
    public double intermediate_use;
    /// Hours of labour one unit takes, directly and through everything it's made from.
    public double labour_value;
    public double direct_labour;
    public double? capacity;
    /// The quota proposed: the gross output, scaled down if capacity or labour can't meet it all.
    public double proposed;
    public double? last_enacted;
    /// Change of the proposal from the last quota enacted (null: none enacted before).
    public double? change;
    public bool major;
}

public class Flag : Object {
    public string council;
    public string product;
    public string why;
    public double value;
    public Flag (string council, string product, string why, double value) {
        this.council = council; this.product = product; this.why = why; this.value = value;
    }
}

public class CouncilQuota : Object {
    public string region;
    public string council;
    public string product;
    public double quota;
    public CouncilQuota (string region, string council, string product, double quota) {
        this.region = region; this.council = council; this.product = product; this.quota = quota;
    }
}

public class PlanResult : Object {
    public int period;
    public bool productive;
    public double spectral_radius;
    public string? problem;
    public GenericArray<ProductResult> products = new GenericArray<ProductResult> ();
    public double labour_required;
    public double? labour_available;
    /// Labour the proposals take (under labour_required when capacity or labour can't meet the whole need).
    public double labour_proposed;
    /// What the whole plan was multiplied by to fit the labour available (1: labour didn't limit it).
    public double labour_scale = 1;
    /// What held the proposals under the need: products at their capacity, or labour. Empty: nothing.
    public GenericArray<string> limits = new GenericArray<string> ();
    public bool fits { get { return limits.length == 0; } }
    public GenericArray<Flag> flags = new GenericArray<Flag> ();
    public GenericArray<string> councils_reporting = new GenericArray<string> ();
    public GenericArray<string> councils_missing = new GenericArray<string> ();
    public bool ledger_intact = true;

    public ProductResult? find (string id) {
        for (int i = 0; i < products.length; i++) if (products[i].product.id == id) return products[i];
        return null;
    }

    public bool limited_by (string limit) {
        for (int i = 0; i < limits.length; i++) if (limits[i] == limit) return true;
        return false;
    }

    /// Held back itself (at its capacity, or by labour), rather than moved a little by another product's trim.
    public bool limited (ProductResult p) { return limited_by (p.product.name + " capacity") || limited_by ("labour"); }
}

/// The share of the plan that fits, and what limited it.
public class Fitted : Object {
    public double[] output;
    public double labour_scale = 1;
    public GenericArray<string> limits = new GenericArray<string> ();
}

namespace Engine {

    private double[] sum (Plan plan, int period, int field) {
        int n = plan.products.length;
        var a = new double[n];
        for (int r = 0; r < plan.reports.length; r++) {
            var rep = plan.reports[r];
            if (rep.period != period) continue;
            for (int i = 0; i < n; i++) {
                var l = rep.line (plan.products[i].id);
                if (l == null) continue;
                a[i] += field == 0 ? l.produced : field == 1 ? l.depleted : field == 2 ? l.stock : l.lost;
            }
        }
        return a;
    }

    /// Expected final use and losses for t + 1. Closing uses the same smoothing as the plan, without solving
    /// the input-output model or letting reports from after t enter the forecast.
    public double[] forecast (Plan plan, int t, out double[] losses) {
        int n = plan.products.length;
        var expected = new double[n];
        losses = new double[n];
        double weight = plan.settings.smoothing;
        bool first = true;
        var periods = plan.periods ();
        for (int k = periods.length - 1; k >= 0; k--) {
            if (periods[k] > t) continue;
            var d = sum (plan, periods[k], 1);
            var g = sum (plan, periods[k], 3);
            for (int i = 0; i < n; i++) {
                expected[i] = first ? d[i] : weight * d[i] + (1 - weight) * expected[i];
                losses[i] = first ? g[i] : weight * g[i] + (1 - weight) * losses[i];
            }
            first = false;
        }
        return expected;
    }

    /// Works out a period's plan (period 0: the latest reported).
    public PlanResult run (Plan plan, int period = 0, string affected = "", double? ceiling = null, double extra = 0) {
        plan.normalise ();
        int t = period > 0 ? period : plan.latest_period ();
        int n = plan.products.length;
        var s = plan.settings;
        var res = new PlanResult ();
        res.period = t;
        res.ledger_intact = Ledger.verify (plan).ok;
        if (n == 0) { res.problem = "There are no products yet (Economy)."; return res; }

        // ── 1. logging: the period's figures per product, and every earlier period's depletion for smoothing ──
        var produced = sum (plan, t, 0);
        var depleted = sum (plan, t, 1);
        var stock = sum (plan, t, 2);
        var lost = sum (plan, t, 3);
        double[]? prev_stock = null;
        foreach (int previous in plan.periods ()) {
            if (previous >= t) continue;
            prev_stock = sum (plan, previous, 2);
            break;
        }

        // ── 2. sorting: expected demand (smoothed), turnover and the stock correction → final demand ──
        double[] expected_lost;
        var expected = forecast (plan, t, out expected_lost);
        var final_d = new double[n];
        var turnover = new double[n];
        var target = new double[n];
        var target_stock = new double[n];
        var sig = new StockSignal[n];
        var needs = new double[n];
        for (int i = 0; i < n; i++) {
            double cover = double.max (plan.products[i].stock_cover, 1e-9);
            target[i] = 1 / cover;
            // stock at the start: the last period's end, or worked back from this one's figures
            double start = prev_stock != null ? prev_stock[i] : double.max (0, stock[i] - produced[i] + depleted[i] + lost[i]);
            double avg = (start + stock[i]) / 2;
            turnover[i] = avg > 0 ? depleted[i] / avg : depleted[i] > 0 ? double.INFINITY : 0;
            sig[i] = avg <= 0 && depleted[i] > 0 ? StockSignal.NO_STOCK
                : turnover[i] > target[i] * (1 + s.turnover_band) ? StockSignal.RAPID
                : turnover[i] < target[i] * (1 - s.turnover_band) ? StockSignal.LOW
                : StockSignal.NORMAL;
            target_stock[i] = cover * expected[i];
            needs[i] = Needs.added (plan, plan.products[i].id, t);
            if (plan.products[i].id == affected) needs[i] += extra;
            final_d[i] = double.max (0, expected[i] + expected_lost[i] + (target_stock[i] - stock[i]) / double.max (s.correction_periods, 1))
                + needs[i];
        }

        // ── 3. execution: Leontief's x = (I − A)⁻¹ d, labour values v = l (I − A)⁻¹ ──
        var a = matrix (plan);
        double rho = spectral_radius (a, n);
        var labour = new double[n];
        for (int i = 0; i < n; i++) labour[i] = plan.products[i].labour;
        var ia = identity_minus (a, n);
        // For nonnegative A, a positive u with Au < u proves productivity, even in
        // sectors with no demand. The displayed eigenvalue is only an estimate.
        var ones = new double[n];
        for (int i = 0; i < n; i++) ones[i] = 1;
        var u = solve (ia, n, ones);
        bool productive = u != null;
        if (u != null) {
            var used = multiply (a, n, u);
            for (int i = 0; i < n; i++)
                if (!(u[i] > 0 && used[i] < u[i]) || u[i].is_infinity () != 0) productive = false;
        }
        double[]? x = productive ? solve (ia, n, final_d) : null;
        double[]? v = productive ? solve (transpose (ia, n), n, labour) : null;
        res.spectral_radius = rho;
        if (x == null || v == null) {
            res.productive = false;
            res.problem = rho >= 1
                ? "This economy can't produce a surplus. The input table's largest eigenvalue is %s and has to be under 1. Lower some inputs in Economy.".printf (fixed (rho, 3))
                : "Planner couldn't verify that this economy can produce a surplus. Check the inputs in Economy.";
            return res;
        }
        res.productive = true;
        var intermediate = multiply (a, n, x);
        res.labour_required = dot (labour, x);

        // capacity per product (the councils' sum; none given: no limit) and the share of the plan that fits
        var councils = plan.councils ();
        var capacity = new double?[n];
        for (int i = 0; i < n; i++) {
            var id = plan.products[i].id;
            bool any = false;
            double total = 0;
            for (int c = 0; c < councils.length; c++) if (councils[c].has (id)) { any = true; total += councils[c].cap (id); }
            capacity[i] = any ? (double?) total : null;
            if (id == affected && ceiling != null) capacity[i] = any ? double.min (total, (double) ceiling) : (double) ceiling;
        }
        var fitted = fit (plan, ia, final_d, capacity, labour);
        res.limits = fitted.limits;
        res.labour_scale = fitted.labour_scale;

        for (int i = 0; i < n; i++) {
            var p = plan.products[i];
            var r = new ProductResult ();
            r.product = p;
            r.produced = produced[i]; r.depleted = depleted[i]; r.stock = stock[i];
            r.lost = lost[i]; r.expected_losses = expected_lost[i];
            r.turnover = turnover[i]; r.target_turnover = target[i]; r.sig = sig[i];
            r.expected_demand = expected[i]; r.target_stock = target_stock[i]; r.final_demand = final_d[i]; r.needs = needs[i];
            r.gross_output = x[i]; r.intermediate_use = intermediate[i]; r.labour_value = v[i]; r.direct_labour = labour[i] * x[i];
            r.capacity = capacity[i];
            r.proposed = fitted.output[i];
            r.last_enacted = last_enacted (plan, p.id, t);
            r.change = r.last_enacted != null && (double) r.last_enacted > 0 ? (double?) ((r.proposed - (double) r.last_enacted) / (double) r.last_enacted) : null;
            r.major = r.last_enacted == null || r.change == null || Math.fabs ((double) r.change) > s.major_shift;
            res.products.add (r);
        }

        res.labour_available = s.labour_available;
        res.labour_proposed = dot (labour, fitted.output);
        res.flags = anomalies (plan, t);
        for (int r = 0; r < plan.reports.length; r++) {
            var rep = plan.reports[r];
            if (rep.period == t && !contains (res.councils_reporting, rep.council)) res.councils_reporting.add (rep.council);
        }
        for (int c = 0; c < councils.length; c++)
            if (!contains (res.councils_reporting, councils[c].name)) res.councils_missing.add (councils[c].name);
        return res;
    }

    public bool contains (GenericArray<string> list, string item) {
        for (int i = 0; i < list.length; i++) if (list[i] == item) return true;
        return false;
    }

    /// The most of the need that capacity and labour allow. A product over its capacity has its own final demand cut
    /// by the excess, divided by how much its demand raises its own output, as often as needed; if what's left is
    /// other sectors' use of it, the whole plan is scaled to fit. Then, if labour falls short, the whole plan is
    /// scaled to it.
    public Fitted fit (Plan plan, double[] ia, double[] final_d, double?[] capacity, double[] labour) {
        int n = final_d.length;
        var d = final_d.copy ();
        var f = new Fitted ();
        var x = solve (ia, n, d);
        // how much one more unit of each product's own demand raises its own output (the Leontief inverse's
        // diagonal, at least 1): its demand is cut by the excess over this, so its output lands on its capacity
        var self_ = new double[n];
        for (int i = 0; i < n; i++) {
            var e = new double[n];
            e[i] = 1;
            self_[i] = double.max (1, solve (ia, n, e)[i]);
        }
        for (int round = 0; round < 100; round++) {
            bool cut = false;
            double scale = 1;
            for (int i = 0; i < n; i++) {
                if (capacity[i] == null) continue;
                double cap = (double) capacity[i];
                if (x[i] <= cap * (1 + 1e-9)) continue;
                var name = plan.products[i].name + " capacity";
                if (!contains (f.limits, name)) f.limits.add (name);
                if (d[i] > 1e-9) {
                    d[i] = double.max (0, d[i] - (x[i] - cap) / self_[i]);
                    cut = true;
                } else scale = double.min (scale, cap / x[i]);
            }
            // Recompute after direct cuts. Shared limits all refer to the same
            // output, so apply only the tightest ratio once.
            if (!cut) {
                if (scale >= 1) break;
                for (int j = 0; j < n; j++) d[j] *= scale;
            }
            x = solve (ia, n, d);
        }
        var avail = plan.settings.labour_available;
        if (avail != null && dot (labour, x) > (double) avail * (1 + 1e-9)) {
            double k = (double) avail / dot (labour, x);
            for (int j = 0; j < n; j++) x[j] *= k;
            f.limits.add ("labour");
            f.labour_scale = k;
        }
        for (int j = 0; j < n; j++) x[j] = double.max (0, x[j]);
        f.output = x;
        return f;
    }

    /// The quota last enacted for a product before a period (ratified or amended), if any.
    public double? last_enacted (Plan plan, string product_id, int before_period) {
        QuotaDecision? best = null;
        for (int i = 0; i < plan.decisions.length; i++) {
            var d = plan.decisions[i];
            if (d.product != product_id || d.period >= before_period || d.value == null) continue;
            if (d.status != DecisionStatus.RATIFIED && d.status != DecisionStatus.AMENDED) continue;
            if (best == null || d.period > best.period || (d.period == best.period && time_of (d.when) > time_of (best.when))) best = d;
        }
        return best != null ? best.value : null;
    }

    // ── fraud and volatility: reports that stand out ──

    /// The least spread taken for a set of figures, as a share of their median: a few periods of steady figures have
    /// almost none, and ordinary growth or noise would otherwise look like fraud. At 10%, with the threshold at 3.5,
    /// a figure about half again above or below the median is flagged.
    public const double RELATIVE_FLOOR = 0.10;

    /// Reports far from their own council's history, or far from their peers that period, measured in robust
    /// deviations (the median and the median absolute deviation, so one bad figure doesn't hide another).
    public GenericArray<Flag> anomalies (Plan plan, int period) {
        var flags = new GenericArray<Flag> ();
        double k = plan.settings.anomaly_threshold;
        var now = new GenericArray<Report> ();
        for (int r = 0; r < plan.reports.length; r++) if (plan.reports[r].period == period) now.add (plan.reports[r]);
        var councils = plan.councils ();
        for (int pi = 0; pi < plan.products.length; pi++) {
            var p = plan.products[pi];
            // against its own history (three earlier periods at least)
            for (int r = 0; r < now.length; r++) {
                var line = now[r].line (p.id);
                if (line == null) continue;
                var history = new GenericArray<double?> ();
                for (int h = 0; h < plan.reports.length; h++) {
                    var hr = plan.reports[h];
                    if (hr.council != now[r].council || hr.period >= period) continue;
                    var hl = hr.line (p.id);
                    if (hl != null) history.add (hl.depleted);
                }
                if (history.length < 3) continue;
                double z = robust_z (line.depleted, history, RELATIVE_FLOOR);
                if (Math.fabs (z) > k)
                    flags.add (new Flag (now[r].council, p.id, "%s: %s %s used up, far %s its own last %d periods (median %s)".printf (
                        p.name, fmt (line.depleted), p.unit, z > 0 ? "above" : "below", history.length, fmt (median (history))), z));
            }
            // against its peers this period, per unit of capacity where it's known (four councils at least)
            var names = new GenericArray<string> ();
            var rates = new GenericArray<double?> ();
            for (int r = 0; r < now.length; r++) {
                var line = now[r].line (p.id);
                if (line == null) continue;
                Council? c = null;
                for (int ci = 0; ci < councils.length; ci++) if (councils[ci].name == now[r].council) { c = councils[ci]; break; }
                double basis = c != null && c.has (p.id) && c.cap (p.id) > 0 ? c.cap (p.id) : 1;
                names.add (now[r].council);
                rates.add (line.depleted / basis);
            }
            if (rates.length >= 4)
                for (int r = 0; r < rates.length; r++) {
                    var others = new GenericArray<double?> ();
                    for (int o = 0; o < rates.length; o++) if (names[o] != names[r]) others.add (rates[o]);
                    double z = robust_z ((double) rates[r], others, RELATIVE_FLOOR);
                    bool already = false;
                    for (int f = 0; f < flags.length; f++) if (flags[f].council == names[r] && flags[f].product == p.id) already = true;
                    if (Math.fabs (z) > k && !already)
                        flags.add (new Flag (names[r], p.id, "%s: far %s the other councils this period, for its capacity".printf (p.name, z > 0 ? "above" : "below"), z));
                }
        }
        // a report changed since it was imported
        var check = Ledger.verify (plan);
        for (int i = 0; i < check.altered.length; i++)
            flags.add (new Flag (check.altered[i].council, "", "its report for period %d has changed since it was imported (the ledger doesn't match)".printf (check.altered[i].period), double.NAN));
        return flags;
    }

    public double median (GenericArray<double?> values) {
        var a = new double[values.length];
        for (int i = 0; i < values.length; i++) a[i] = (double) values[i];
        if (a.length == 0) return 0;
        sort (a);
        return a.length % 2 == 1 ? a[a.length / 2] : (a[a.length / 2 - 1] + a[a.length / 2]) / 2;
    }

    private void sort (double[] a) {
        for (int i = 1; i < a.length; i++) {
            double v = a[i];
            int j = i - 1;
            while (j >= 0 && a[j] > v) { a[j + 1] = a[j]; j--; }
            a[j + 1] = v;
        }
    }

    /// How far a value is from others, in robust standard deviations: 0.6745 · (x − median) / MAD, the MAD no less
    /// than floor · |median|.
    public double robust_z (double value, GenericArray<double?> others, double floor = 0) {
        double med = median (others);
        var dev = new GenericArray<double?> ();
        for (int i = 0; i < others.length; i++) dev.add (Math.fabs ((double) others[i] - med));
        double mad = double.max (median (dev), floor * Math.fabs (med));
        if (mad < 1e-12) return Math.fabs (value - med) < 1e-9 ? 0 : (value > med ? double.MAX : -double.MAX);
        return 0.6745 * (value - med) / mad;
    }

    // ── computational execution: quotas down to regions and councils ──

    /// The latest decision on a product for a period, if any.
    public QuotaDecision? decision (Plan plan, int period, string product_id) {
        QuotaDecision? best = null;
        for (int i = 0; i < plan.decisions.length; i++) {
            var d = plan.decisions[i];
            if (d.period != period || d.product != product_id) continue;
            if (best == null || time_of (d.when) > time_of (best.when)) best = d;
        }
        return best;
    }

    /// Each product's enacted quota split among the councils, in proportion to their capacity for it (or, where no
    /// capacity is known, to what they made this period; or else evenly).
    public GenericArray<CouncilQuota> disaggregate (Plan plan, int period) {
        var list = new GenericArray<CouncilQuota> ();
        var cs = new GenericArray<Council> ();
        var rn = new GenericArray<string> ();
        for (int r = 0; r < plan.regions.length; r++)
            for (int c = 0; c < plan.regions[r].councils.length; c++) { cs.add (plan.regions[r].councils[c]); rn.add (plan.regions[r].name); }
        if (cs.length == 0) return list;
        for (int pi = 0; pi < plan.products.length; pi++) {
            var p = plan.products[pi];
            var d = decision (plan, period, p.id);
            if (d == null || d.value == null) continue;
            double quota = (double) d.value;
            var w = new double[cs.length];
            double total = 0;
            for (int k = 0; k < cs.length; k++) { w[k] = cs[k].has (p.id) ? cs[k].cap (p.id) : 0; total += w[k]; }
            if (total <= 0) {
                total = 0;
                for (int k = 0; k < cs.length; k++) {
                    w[k] = 0;
                    for (int r = 0; r < plan.reports.length; r++)
                        if (plan.reports[r].council == cs[k].name && plan.reports[r].period == period) {
                            var l = plan.reports[r].line (p.id);
                            w[k] = l != null ? l.produced : 0;
                            break;
                        }
                    total += w[k];
                }
            }
            if (total <= 0) { total = cs.length; for (int k = 0; k < cs.length; k++) w[k] = 1; }
            for (int k = 0; k < cs.length; k++)
                if (w[k] > 0) list.add (new CouncilQuota (rn[k], cs[k].name, p.id, quota * w[k] / total));
        }
        return list;
    }

    // ── linear algebra (matrices as n·n arrays, row by row) ──

    public double[] matrix (Plan plan) {
        int n = plan.products.length;
        var a = new double[n * n];
        for (int i = 0; i < n; i++)
            for (int j = 0; j < n; j++) a[i * n + j] = double.max (0, plan.a (i, j));
        return a;
    }

    public double[] identity_minus (double[] a, int n) {
        var m = new double[n * n];
        for (int i = 0; i < n; i++)
            for (int j = 0; j < n; j++) m[i * n + j] = (i == j ? 1 : 0) - a[i * n + j];
        return m;
    }

    public double[] transpose (double[] a, int n) {
        var t = new double[n * n];
        for (int i = 0; i < n; i++)
            for (int j = 0; j < n; j++) t[j * n + i] = a[i * n + j];
        return t;
    }

    public double[] multiply (double[] a, int n, double[] x) {
        var y = new double[n];
        for (int i = 0; i < n; i++)
            for (int j = 0; j < x.length; j++) y[i] += a[i * n + j] * x[j];
        return y;
    }

    public double dot (double[] a, double[] b) {
        double s = 0;
        for (int i = 0; i < a.length && i < b.length; i++) s += a[i] * b[i];
        return s;
    }

    /// Solves m·x = b by Gaussian elimination with partial pivoting; null when m is singular.
    public double[]? solve (double[] m, int n, double[] b) {
        var a = m.copy ();
        var x = b.copy ();
        for (int c = 0; c < n; c++) {
            int piv = c;
            for (int r = c + 1; r < n; r++) if (Math.fabs (a[r * n + c]) > Math.fabs (a[piv * n + c])) piv = r;
            if (Math.fabs (a[piv * n + c]) < 1e-12) return null;
            if (piv != c) {
                for (int k = 0; k < n; k++) { double tmp = a[c * n + k]; a[c * n + k] = a[piv * n + k]; a[piv * n + k] = tmp; }
                double tx = x[c]; x[c] = x[piv]; x[piv] = tx;
            }
            for (int r = c + 1; r < n; r++) {
                double f = a[r * n + c] / a[c * n + c];
                if (f == 0) continue;
                for (int k = c; k < n; k++) a[r * n + k] -= f * a[c * n + k];
                x[r] -= f * x[c];
            }
        }
        for (int r = n - 1; r >= 0; r--) {
            double s = x[r];
            for (int k = r + 1; k < n; k++) s -= a[r * n + k] * x[k];
            x[r] = s / a[r * n + r];
        }
        return x;
    }

    /// The largest eigenvalue of a table of inputs, which are never negative (Perron–Frobenius), found by repeated
    /// multiplication. Under 1, the economy is productive: (I − A)⁻¹ exists and has no negative entries.
    public double spectral_radius (double[] a, int n) {
        if (n == 0) return 0;
        // Start unshifted so acyclic chains reach zero. Adding the identity
        // after n steps breaks cycles and shifts the Perron root by exactly 1.
        var x = new double[n];
        for (int i = 0; i < n; i++) x[i] = 1.0 / n;
        double lambda = 0;
        for (int it = 0; it < 2000; it++) {
            var y = multiply (a, n, x);
            if (it >= n) for (int i = 0; i < n; i++) y[i] += x[i];
            double norm = 0;
            for (int i = 0; i < n; i++) norm += y[i];
            if (norm <= 0) return 0;
            for (int i = 0; i < n; i++) y[i] /= norm;
            double change = 0;
            for (int i = 0; i < n; i++) change += Math.fabs (y[i] - x[i]);
            x = y;
            if (it > n && Math.fabs (norm - lambda) < 1e-12 && change < 1e-12)
                return double.max (0, norm - 1);
            lambda = norm;
        }
        return double.NAN;
    }

    // ── figures as words ──

    /// A number with up to `places` decimals and no trailing zeros (0.###).
    public string fixed (double v, int places) {
        char[] buf = new char[double.DTOSTR_BUF_SIZE];
        string s = v.format (buf, "%." + places.to_string () + "f");
        if (s.contains (".")) {
            while (s.has_suffix ("0")) s = s.substring (0, s.length - 1);
            if (s.has_suffix (".")) s = s.substring (0, s.length - 1);
        }
        if (s == "-0") s = "0";
        return s;
    }

    /// Thousands with commas: 12,345.
    public string grouped (double v) {
        double r = Math.round (v);
        string digits = fixed (Math.fabs (r), 0);
        var sb = new StringBuilder ();
        int len = digits.length;
        for (int i = 0; i < len; i++) {
            if (i > 0 && (len - i) % 3 == 0) sb.append_c (',');
            sb.append_c (digits[i]);
        }
        return (r < 0 ? "-" : "") + sb.str;
    }

    public string fmt (double v) {
        if (v.is_infinity () != 0) return "∞";
        if (v.is_nan ()) return "–";
        if (Math.fabs (v) >= 1000) return grouped (v);
        if (Math.fabs (v) >= 10) return fixed (v, 1);
        return fixed (v, 2);
    }

    /// A share as a percentage with a sign, up to one decimal: +12.5%, -3%, 0%.
    public string signed_percent (double share) {
        double p = Math.round (share * 1000) / 10;
        if (p == 0) return "0%";
        return (p > 0 ? "+" : "-") + fixed (Math.fabs (p), 1) + "%";
    }

    public string percent (double share, int places = 0) {
        return fixed (share * 100, places) + "%";
    }
}

}
