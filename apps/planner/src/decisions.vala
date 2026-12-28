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
        var closed = Closings.refused (plan, period);
        if (closed != null) throw new IOError.INVALID_DATA (closed);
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
        var closed = Closings.refused (plan, period);
        if (closed != null) return closed;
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

    /// Keeps a signed proposal's reference, so a council's decision can be matched to exactly what was sent.
    public void exported (Plan plan, Exchange.Quota q) throws Error {
        var reference = q.reference ();
        for (int i = 0; i < plan.exports.length; i++) if (plan.exports[i].reference == reference) return;
        var x = new ExportedProposal ();
        x.reference = reference; x.period = q.period; x.product = q.product; x.amount = q.amount; x.when = now_iso ();
        plan.exports.add (x);
    }

    /// Takes in a council's signed decision on one of this plan's proposals, given the key that signed it
    /// (Exchange.Decision.verify's signer). It's refused, in words, unless it's for this plan, answers a proposal the
    /// plan sent, and is new; a later decision from the same council replaces an earlier one only when it says so.
    /// Nothing is enacted here: the planners record the decision themselves (from_answers helps).
    public CouncilAnswer take_answer (Plan plan, Exchange.Decision d, string signer) throws Error {
        if (d.answers != Exchange.Decision.PLANNER) throw new IOError.INVALID_DATA ("This decision answers a Resources request, not a Planner proposal.");
        if (d.recipient != plan.name) throw new IOError.INVALID_DATA ("This decision is for the plan “%s”, not “%s”.".printf (d.recipient, plan.name));
        if (signer == "" || (d.signer != "" && (d.signer != signer || !d.verified ())))
            throw new IOError.INVALID_DATA ("Check the decision's signature first.");
        var reference = d.reference ();
        for (int i = 0; i < plan.answers.length; i++)
            if (plan.answers[i].reference == reference) throw new IOError.EXISTS ("%s's decision on %s was already taken in on %s.".printf (d.issuer, d.motion, plan.answers[i].taken.substring (0, 10)));
        ExportedProposal? sent = null;
        for (int i = 0; i < plan.exports.length; i++) if (plan.exports[i].reference == d.proposal) sent = plan.exports[i];
        if (sent == null) throw new IOError.NOT_FOUND ("This answers a proposal this plan has no record of sending (period %d, %s). Check it came from this plan.".printf (d.period, d.name));
        if (sent.period != d.period || sent.product != d.item || Math.fabs (sent.amount - d.proposed) > 1e-9)
            throw new IOError.INVALID_DATA ("The decision's period, product or amount proposed doesn't match the proposal it names.");
        var product = plan.product (sent.product);
        if (product == null || d.unit != product.unit)
            throw new IOError.INVALID_DATA ("The decision's product or unit doesn't match the plan. Check the proposal before recording it.");
        if (!Exchange.Signed.trusted (signer, plan.settings.trusted_keys))
            throw new IOError.PERMISSION_DENIED ("It's signed by %s, which isn't one of this plan's trusted keys (Economy).".printf (Exchange.Signed.spaced (signer)));
        CouncilAnswer? replaced = null;
        for (int i = 0; i < plan.answers.length; i++) {
            var a = plan.answers[i];
            if (a.superseded_by != "" || a.proposal != d.proposal || a.council != d.issuer) continue;
            if (d.supersedes != a.reference)
                throw new IOError.INVALID_DATA ("%s already sent a decision on this proposal, and this one doesn't say it replaces it. Ask them which stands.".printf (d.issuer));
            replaced = a;
        }
        if (d.supersedes != "" && replaced == null)
            throw new IOError.INVALID_DATA ("This decision replaces one this plan hasn't taken in. Take in the earlier one first, or ask %s.".printf (d.issuer));
        var n = new CouncilAnswer ();
        n.reference = reference; n.proposal = d.proposal; n.council = d.issuer; n.motion = d.motion; n.decision_id = d.decision_id;
        n.period = d.period; n.product = d.item; n.outcome = d.outcome; n.amount = d.amount; n.proposed = d.proposed;
        n.how = d.how; n.rules_version = d.rules_version; n.signer = signer; n.date = d.date; n.taken = now_iso ();
        if (replaced != null) replaced.superseded_by = reference;
        plan.answers.add (n);
        return n;
    }

    public string? latest_export (Plan plan, int period, string product) {
        for (int i = plan.exports.length - 1; i >= 0; i--) {
            var sent = plan.exports[i];
            if (sent.period == period && sent.product == product) return sent.reference;
        }
        return null;
    }

    /// The councils' decisions on the latest distinct export for this product and period.
    public GenericArray<CouncilAnswer> answers (Plan plan, int period, string product) {
        var list = new GenericArray<CouncilAnswer> ();
        var active = latest_export (plan, period, product);
        if (active == null) return list;
        for (int i = 0; i < plan.answers.length; i++) {
            var a = plan.answers[i];
            if (a.period == period && a.product == product && a.proposal == active && a.superseded_by == "") list.add (a);
        }
        return list;
    }

    /// What the councils' decisions come to: the amount most adopted it, as Planner's decision, each council one
    /// vote. Null, with why, when they don't come to one figure.
    public class FromAnswers : Object {
        public DecisionStatus status;
        public double value;
        public int votes_for;
        public int votes_against;
        public string note = "";
        public string? why_not = null;
    }

    public FromAnswers from_answers (Plan plan, int period, ProductResult r) {
        var f = new FromAnswers ();
        var list = answers (plan, period, r.product.id);
        var amounts = new GenericArray<double?> ();
        var counts = new GenericArray<int?> ();
        var councils = new StringBuilder ();
        for (int i = 0; i < list.length; i++) {
            var a = list[i];
            if (councils.len > 0) councils.append (", ");
            councils.append ("%s %s (%s)".printf (a.council, a.outcome, a.motion));
            if (a.outcome == "rejected") { f.votes_against++; continue; }
            if (a.outcome != "adopted") continue;
            int k = 0;
            for (; k < amounts.length; k++) if (Math.fabs ((double) amounts[k] - a.amount) < 1e-9) break;
            if (k == amounts.length) { amounts.add (a.amount); counts.add (0); }
            counts[k] = (int) counts[k] + 1;
        }
        f.note = "From the councils' signed decisions: " + councils.str;
        if (amounts.length == 0) {
            f.why_not = list.length == 0 ? "No council has sent its decision yet." : "No council adopted it.";
            if (f.votes_against > 0 && list.length > 0) { f.status = DecisionStatus.REJECTED; f.why_not = null; }
            return f;
        }
        int best = 0;
        bool tie = false;
        for (int k = 1; k < amounts.length; k++) {
            if ((int) counts[k] > (int) counts[best]) { best = k; tie = false; }
            else if ((int) counts[k] == (int) counts[best]) tie = true;
        }
        if (tie) { f.why_not = "Councils adopted different amounts, as many for each: decide here which stands."; return f; }
        f.value = (double) amounts[best];
        f.votes_for = (int) counts[best];
        f.status = Math.fabs (f.value - r.proposed) < 1e-9 ? DecisionStatus.RATIFIED : DecisionStatus.AMENDED;
        return f;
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

    /// Takes a decision back, so the product can be decided again; returns why it can't be, or null.
    public string? remove (Plan plan, QuotaDecision d) {
        var closed = Closings.refused (plan, d.period);
        if (closed != null) return closed;
        for (int i = plan.decisions.length - 1; i >= 0; i--) if (plan.decisions[i] == d) plan.decisions.remove_index (i);
        return null;
    }
}

}
