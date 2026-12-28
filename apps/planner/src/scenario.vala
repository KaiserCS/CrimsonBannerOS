// SPDX-License-Identifier: GPL-3.0-or-later
namespace Planner {

// Both runs use the same current assumptions except for the explicit overrides.
// Even Engine.run's normalisation happens on private copies.
public class Scenario : Object {
    public PlanResult base_case;
    public PlanResult alternative;

    public Scenario (Plan source, int period, double cover_percent, double? hours) throws Error {
        if (period < 1 || !cover_percent.is_finite () || cover_percent < 0 ||
            (hours != null && (!((double) hours).is_finite () || (double) hours < 0)))
            throw new IOError.INVALID_ARGUMENT ("Use non-negative numbers for reserve cover and labour hours.");
        string snapshot = source.to_json ();
        var original = Plan.from_json (snapshot);
        var trial = Plan.from_json (snapshot);
        for (int i = 0; i < trial.products.length; i++)
            trial.products[i].stock_cover *= cover_percent / 100;
        trial.settings.labour_available = hours;
        base_case = calculate (original, period);
        alternative = calculate (trial, period);
    }

    private PlanResult calculate (Plan plan, int period) throws Error {
        var r = Engine.run (plan, period);
        if (r.problem != null) throw new IOError.INVALID_DATA (r.problem);
        if (!r.ledger_intact) throw new IOError.INVALID_DATA ("Check the ledger before comparing plans.");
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
