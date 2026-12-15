// SPDX-License-Identifier: GPL-3.0-or-later
// Councils decide; the plan only advises. A quota becomes the period's only once a council ratifies it, amends it or
// rejects it (the last enacted quota then stands). A major shift, a change beyond the plan's threshold from the last
// quota enacted, also needs a quorum of councils' votes in favour: the human-in-the-loop override.
namespace Planner {

namespace Decisions {

    public Exchange.Quota proposal (Plan plan, int period, string product) throws Error {
        if (period < 1 || !Ledger.verify (plan).ok)
            throw new IOError.INVALID_DATA ("Check the period and resolve any ledger errors before signing.");
        if (find (plan, period, product) != null)
            throw new IOError.EXISTS ("This proposal has already been decided.");
        var result = Engine.run (plan, period);
        if (!result.productive) throw new IOError.INVALID_DATA ("Resolve the plan's input requirements first.");
        foreach (var p in result.products) {
            if (p.product.id != product) continue;
            var q = new Exchange.Quota ();
            q.plan = plan.name;
            q.period = period;
            q.product = product;
            q.name = p.product.name;
            q.unit = p.product.unit;
            q.amount = p.proposed;
            q.ledger = plan.ledger.length > 0 ? plan.ledger[plan.ledger.length - 1].hash : Ledger.GENESIS;
            q.body ();
            return q;
        }
        throw new IOError.NOT_FOUND ("The product is no longer in the plan.");
    }

    /// Records a decision; returns why it can't be recorded, or null.
    public string? decide (Plan plan, int period, ProductResult r, DecisionStatus status, double? amended_to,
                           string decided_by, int votes_for = 0, int votes_against = 0, string note = "") {
        if (decided_by.strip () == "") return "Write which council is deciding (the box above the products) first.";
        if (status == DecisionStatus.PROPOSED) return "A decision ratifies, amends or rejects.";
        double? value = status == DecisionStatus.RATIFIED ? (double?) r.proposed
                      : status == DecisionStatus.AMENDED ? amended_to
                      : r.last_enacted;
        if (status == DecisionStatus.AMENDED
            && (value == null || (double) value < 0 || ((double) value).is_nan () || ((double) value).is_infinity () != 0))
            return "An amended quota has to be a number, 0 or more.";
        // is what's enacted a major shift? (the proposal's own flag, or the amended figure's change)
        bool major = status == DecisionStatus.RATIFIED ? r.major
                   : status == DecisionStatus.AMENDED ? is_major (plan, (double) value, r.last_enacted)
                   : false;
        int quorum = plan.settings.quorum;
        if (major && (votes_for < quorum || votes_for <= votes_against))
            return "This is a major shift (%s): it needs a quorum, %d councils' votes in favour and more for than against (now %d for, %d against).".printf (
                describe ((double) value, r.last_enacted), quorum, votes_for, votes_against);
        for (int i = plan.decisions.length - 1; i >= 0; i--)
            if (plan.decisions[i].period == period && plan.decisions[i].product == r.product.id) plan.decisions.remove_index (i);
        var d = new QuotaDecision ();
        d.period = period; d.product = r.product.id; d.proposed = r.proposed; d.status = status; d.value = value;
        d.decided_by = decided_by.strip (); d.major = major; d.votes_for = votes_for; d.votes_against = votes_against;
        d.quorum = quorum; d.note = note; d.when = now_iso ();
        plan.decisions.add (d);
        return null;
    }

    public bool is_major (Plan plan, double value, double? last) {
        return last == null || (double) last <= 0 || Math.fabs ((value - (double) last) / (double) last) > plan.settings.major_shift;
    }

    public string describe (double value, double? last) {
        return last != null && (double) last > 0
            ? "%s on the last quota".printf (Engine.signed_percent ((value - (double) last) / (double) last))
            : "no quota enacted before";
    }

    public QuotaDecision? find (Plan plan, int period, string product_id) {
        return Engine.decision (plan, period, product_id);
    }

    public void remove (Plan plan, QuotaDecision d) {
        for (int i = plan.decisions.length - 1; i >= 0; i--) if (plan.decisions[i] == d) plan.decisions.remove_index (i);
    }
}

}
