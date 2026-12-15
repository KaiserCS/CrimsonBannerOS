// SPDX-License-Identifier: GPL-3.0-or-later
// Run only from test.sh, in its disposable keyring.
async void exercise () throws Error {
    var plan = Planner.Example.small_economy ();
    var r = Planner.Engine.run (plan, 4);
    var product = r.products[0];
    var proposal = Planner.Decisions.proposal (plan, 4, product.product.id);
    assert (proposal.amount == product.proposed);
    var data = yield proposal.sign ();
    var org = new Council.Organization ("Test council");
    try { org.submit_quota (proposal); error ("unsigned quota accepted"); }
    catch (IOError.INVALID_DATA e) {}
    var q = yield Exchange.Quota.verify (data);
    assert (q.signer == Environment.get_variable ("TEST_FINGERPRINT"));
    assert (q.amount == proposal.amount && q.period == 4 && q.product == product.product.id);
    var motion = org.submit_quota (q);
    assert (motion.status == "submitted" && org.decisions.length == 0);
    var reopened = Council.Organization.from_json (org.to_json ());
    assert (reopened.broken_at () == 0 && reopened.proposals.length == 1);
    assert (reopened.proposals[0].resolution == proposal.resolution ());
    try { reopened.submit_quota (q); error ("duplicate quota accepted"); }
    catch (IOError.EXISTS e) {}
    q.period++;
    try { reopened.submit_quota (q); error ("post-verification change accepted"); }
    catch (IOError.INVALID_DATA e) {}
    var original = proposal.body ();
    proposal.amount += 1;
    try { yield Exchange.Quota.verify (proposal.body () + data.substring (original.length)); error ("tamper accepted"); }
    catch (IOError.FAILED e) {}
    try { yield Exchange.Quota.verify (original); error ("missing signature accepted"); }
    catch (IOError.INVALID_DATA e) {}
    plan.ledger[0].hash = "altered";
    try { Planner.Decisions.proposal (plan, 4, product.product.id); error ("damaged ledger accepted"); }
    catch (IOError.INVALID_DATA e) {}
    assert (org.decisions.length == 0 && reopened.proposals.length == 1);
}

int main () {
    if (Environment.get_variable ("TEST_FINGERPRINT") == null) return 2;
    var loop = new MainLoop ();
    exercise.begin ((o, r) => {
        try { exercise.end (r); } catch (Error e) { error ("%s", e.message); }
        loop.quit ();
    });
    loop.run ();
    print ("Signed Planner to Council exchange passed.\n");
    return 0;
}
