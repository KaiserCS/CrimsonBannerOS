// SPDX-License-Identifier: GPL-3.0-or-later
namespace Planner {

// Both runs use the same current assumptions except for the explicit overrides.
// Even Engine.run's normalisation happens on private copies.
public class Scenario : Object {
    public PlanResult base_case;
    public PlanResult alternative;

    public string revision;
    public string assumptions;
    private string inputs;
    private string references = "";

    // A saved comparison can restore its inputs only on its exact source revision.
    // Always recalculate the results. Never import the displayed numbers.
    public static string[] restore (Plan plan, int period, string data) throws Error {
        var lines = data.split ("\n", 4);
        if (lines.length < 4 || lines[0] != "Planner scenario v1" || data.contains (Exchange.Signed.ARMOR))
            throw new IOError.INVALID_DATA ("Choose a saved local comparison.");
        var fields = lines[2].split ("|");
        if (fields.length != 8 || fields[0] != "Inputs" || fields[1] != Ledger.sha256 (plan.to_json ())
            || fields[2] != period.to_string ())
            throw new IOError.INVALID_DATA ("Open the same source plan revision and reporting period before restoring this comparison.");
        var id = Uri.unescape_string (fields[5]);
        if (id == null || plan.index_of (id) < 0)
            throw new IOError.INVALID_DATA ("The scenario product is missing.");
        fields[5] = id;
        foreach (int i in new int[] { 3, 4, 6, 7 }) {
            double value;
            if ((i == 4 || i == 6) && fields[i] == "") continue;
            if (!PlanCsv.num (fields[i], out value)) throw new IOError.INVALID_DATA ("Invalid comparison figures.");
        }
        fields[0] = lines[1];
        return fields;
    }
    public double[] essential;
    public double[] baseline_coverage;
    public double[] trial_coverage;

    public Scenario (Plan source, int period, double cover_percent, double? hours,
                     string affected = "", double? ceiling = null, double extra = 0) throws Error {
        if (source.products.length == 0 || ((ceiling != null || extra != 0) && source.product (affected) == null)
            || (ceiling != null && (!((double) ceiling).is_finite () || (double) ceiling < 0))
            || !extra.is_finite () || extra < 0)
            throw new IOError.INVALID_ARGUMENT ("Choose a product and non-negative limits and demand.");
        if (period < 1 || period == int.MAX || !cover_percent.is_finite () || cover_percent < 0 ||
            (hours != null && (!((double) hours).is_finite () || (double) hours < 0)))
            throw new IOError.INVALID_ARGUMENT ("Use non-negative numbers for reserve cover and labour hours.");
        string snapshot = source.to_json ();
        var original = Plan.from_json (snapshot);
        var trial = Plan.from_json (snapshot);
        for (int i = 0; i < trial.products.length; i++)
            trial.products[i].stock_cover *= cover_percent / 100;
        trial.settings.labour_available = hours;
        base_case = calculate (original, period);
        alternative = calculate (trial, period, affected, ceiling, extra);
        revision = Ledger.sha256 (snapshot);
        inputs = string.join ("|", "Inputs", revision, period.to_string (), cover_percent.to_string (),
            hours == null ? "" : ((double) hours).to_string (), Uri.escape_string (affected == "" ? trial.products[0].id : affected),
            ceiling == null ? "" : ((double) ceiling).to_string (), extra.to_string ());
        foreach (var result in base_case.products) {
            var q = new Exchange.Quota ();
            q.plan = original.name;
            q.period = period;
            q.product = result.product.id;
            q.name = result.product.name;
            q.unit = result.product.unit;
            q.amount = result.proposed;
            q.ledger = original.ledger.length == 0 ? Ledger.GENESIS : original.ledger[original.ledger.length - 1].hash;
            try { references += "Proposal " + q.reference () + "\n"; }
            catch (Error e) { /* A local product can lack fields required for signing. */ }
        }
        assumptions = "Reserve cover %s%% of current · hours %s".printf (cover_percent.to_string (),
            hours == null ? "unlimited" : ((double) hours).to_string ());
        if (ceiling != null || extra > 0) {
            var p = trial.product (affected);
            assumptions += " · %s (%s) additional demand %s, output ceiling %s".printf (p.name, p.unit,
                extra.to_string (), ceiling == null ? "unchanged" : ((double) ceiling).to_string ());
        }
        essential = new double[trial.products.length];
        foreach (var need in trial.needs) {
            int index = trial.index_of (need.product);
            if (index >= 0 && need.kind == "essential" && need.counts_for (period))
                essential[index] += need.outstanding (period);
        }
        baseline_coverage = coverage (original, base_case);
        trial_coverage = coverage (trial, alternative);
    }

    // Upper bound only. Inputs are consumed by fitted output, not unconstrained demand.
    private double[] coverage (Plan plan, PlanResult result) throws Error {
        var amounts = new double[essential.length];
        for (int i = 0; i < essential.length; i++) {
            var p = result.products[i];
            double left = p.stock + p.proposed - p.expected_losses - p.target_stock;
            for (int j = 0; j < essential.length; j++) left -= plan.a (i, j) * result.products[j].proposed;
            if (!left.is_finite () || !essential[i].is_finite ())
                throw new IOError.INVALID_DATA ("Quantities exceed the comparison range.");
            amounts[i] = double.min (essential[i], double.max (0, left));
        }
        return amounts;
    }

    public string brief (string name) throws Error {
        if (name.strip () == "" || name.length > 120 || name.contains ("\n") || name.contains ("\r"))
            throw new IOError.INVALID_ARGUMENT ("Give the alternative a short, single-line name.");
        var b = new StringBuilder ("Planner scenario v1\n");
        b.append_printf ("%s\n%s\nPlanning from period %d for period %d · advisory only\n%s\n", name.strip (), inputs,
            base_case.period, base_case.period + 1, assumptions);
        b.append ("If a proposed quota is rejected, its previous enacted target stands. Without one, no target stands.\n");
        b.append ("Keeping current settings → alternative. Neither changes a vote or records a delivery.\n");
        foreach (var missing in base_case.councils_missing) b.append_printf ("Missing report · %s\n", missing);
        b.append ("Essential coverage is an upper bound after inputs, reserves and losses, before competing uses.\n");
        b.append_printf ("Hours used %s → %s\n", Engine.fmt (base_case.labour_proposed), Engine.fmt (alternative.labour_proposed));
        foreach (var limit in base_case.limits) b.append_printf ("Current limit · %s\n", limit);
        foreach (var limit in alternative.limits) b.append_printf ("Alternative limit · %s\n", limit);
        for (int i = 0; i < essential.length; i++) {
            var a = base_case.products[i];
            var z = alternative.products[i];
            b.append_printf ("%s · if rejected, previous target %s %s\n", a.product.name,
                a.last_enacted == null ? "none" : Engine.fmt ((double) a.last_enacted), a.last_enacted == null ? "" : a.product.unit);
            b.append_printf ("%s (%s) · required %s → %s · proposed %s → %s · target stock %s → %s · essential cover %s → %s of %s\n",
                a.product.name, a.product.unit, Engine.fmt (a.gross_output), Engine.fmt (z.gross_output),
                Engine.fmt (a.proposed), Engine.fmt (z.proposed), Engine.fmt (a.target_stock), Engine.fmt (z.target_stock),
                Engine.fmt (baseline_coverage[i]), Engine.fmt (trial_coverage[i]), Engine.fmt (essential[i]));
        }
        b.append (references);
        if (b.len > 65536 || b.str.contains (Exchange.Signed.ARMOR))
            throw new IOError.INVALID_DATA ("The comparison exceeds the exchange size or contains a signature marker.");
        return b.str;
    }

    private PlanResult calculate (Plan plan, int period, string affected = "", double? ceiling = null, double extra = 0) throws Error {
        var r = Engine.run (plan, period, affected, ceiling, extra);
        if (r.problem != null) throw new IOError.INVALID_DATA (r.problem);
        if (!r.ledger_intact || Closings.verify (plan).length > 0) throw new IOError.INVALID_DATA ("Check the ledger before comparing plans.");
        for (int i = 0; i < r.products.length; i++) {
            var p = r.products[i];
            if (!p.target_stock.is_finite () || !p.gross_output.is_finite () || !p.proposed.is_finite ()
                || !r.labour_proposed.is_finite () || !r.labour_required.is_finite ())
                throw new IOError.INVALID_ARGUMENT ("The figures are too large to compare.");
        }
        return r;
    }
}

}
