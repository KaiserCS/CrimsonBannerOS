// SPDX-License-Identifier: GPL-3.0-or-later
// Run only from test.sh, in its disposable keyring.
// Planner's quota to Council, Council's decisions back to Planner and to Resources, and Resources' requests to Council.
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

/// Decisions back (apps/PLANNING-SUITE.md, order of work 3): Planner's proposal of 90 t to Council, amended to 85 t,
/// adopted, signed and taken in by Planner, matched to the exact proposal; then a Resources request to the same
/// Council, decided and taken in by Resources. Replays, another recipient and a changed record are refused.
async void decisions_back () throws Error {
    var fpr = Environment.get_variable ("TEST_FINGERPRINT");
    var plan = Planner.Example.small_economy ();
    var q = Planner.Decisions.proposal (plan, 4, "steel");
    q.amount = 90;                                         // the suite's controlled proposal
    var sent = yield q.sign ();
    Planner.Decisions.exported (plan, q);

    var org = new Council.Organization ("Ashford");
    var rules = new Council.Ruleset ();
    rules.mode = "authority";
    rules.authority = "The logistics committee";
    org.adopt (rules, "by the founding meeting");
    var p = org.submit_quota (yield Exchange.Quota.verify (sent));
    var a = org.amend_amount (p, "The logistics committee", 85, "The mill is down a shift");
    org.decide_by_authority (null, a.id, "adopted", "");
    assert (p.open && p.amount_now () == 85);              // the amendment alone leaves the motion undecided
    try { org.decision_record (p, "2026-12-16"); error ("an open motion's decision went back"); }
    catch (Council.CouncilError e) {}
    org.decide_by_authority (null, p.id, "adopted", "");
    var d = org.decision_record (p, "2026-12-16");
    var file = yield d.sign ();
    org.decision_returned (p, d);

    // Planner takes it in: checked, matched, kept; no quota changes by itself
    var back = yield Exchange.Decision.verify (file);
    assert (back.signer == fpr && back.amount == 85 && back.proposed == 90 && back.outcome == "adopted" && back.how == "authority");
    assert (back.summary () == "Ashford, motion %s: Steel, period 4, adopted, amended to 85 t (proposed 90), by the named authority under rules version 1.".printf (p.id));
    plan.settings.trusted_keys.add (fpr);
    var answer = Planner.Decisions.take_answer (plan, back, back.signer);
    assert (answer.amount == 85 && answer.proposal == q.reference () && Planner.Decisions.find (plan, 4, "steel") == null);
    try { Planner.Decisions.take_answer (plan, back, back.signer); error ("replayed decision taken in"); }
    catch (IOError.EXISTS e) {}
    var other = Planner.Example.small_economy ();
    other.name = "Another plan";
    try { Planner.Decisions.take_answer (other, back, back.signer); error ("another plan's decision taken in"); }
    catch (IOError.INVALID_DATA e) {}
    // a changed record fails its signature; a decision for a proposal never sent matches nothing
    try { yield Exchange.Decision.verify (file.replace ("\n85\n", "\n90\n")); error ("changed decision accepted"); }
    catch (IOError.FAILED e) {}
    var fresh = Planner.Example.small_economy ();
    try { Planner.Decisions.take_answer (fresh, back, back.signer); error ("a decision on an unsent proposal taken in"); }
    catch (IOError.NOT_FOUND e) {}
    var r = Planner.Engine.run (plan, 4);
    var from = Planner.Decisions.from_answers (plan, 4, r.find ("steel"));
    assert (from.why_not == null && from.value == 85 && from.votes_for == 1);   // one council, one vote

    // Resources asks the same council for more; Council decides; Resources takes the decision in
    var s = new Resources.Store ("Ashford");
    s.set_calendar ("2026-07-01", 30, 6);
    var store = s.add_place ("Main store");
    var works = s.add_place ("Steelworks", "workplace");
    var ore = s.add_item ("Iron ore", "t", "material");
    var req = Resources.ask_for (s, ore.id, 900, "2026-12-20", works.id, "The furnace runs two shifts from December", "2026-11-05");
    var x = Resources.request_record (s, req);
    var signed_request = yield x.sign ();
    Resources.request_sent (s, req, x, "2026-11-05");
    var incoming = yield Exchange.Request.verify (signed_request);
    assert (incoming.signer == fpr && incoming.reference () == req.reference);
    var rp = org.submit_request (incoming);
    try { org.submit_request (incoming); error ("duplicate request accepted"); }
    catch (IOError.EXISTS e) {}
    try { yield Exchange.Request.verify (signed_request.replace ("\n900\n", "\n9000\n")); error ("changed request accepted"); }
    catch (IOError.FAILED e) {}
    org.amend_amount (rp, "The logistics committee", 750, "What the mine can send this period");
    org.decide_by_authority (null, rp.amendments[0].id, "adopted", "");
    org.decide_by_authority (null, rp.id, "adopted", "");
    var rd = org.decision_record (rp, "2026-11-12");
    assert (rd.answers == Exchange.Decision.RESOURCES && rd.recipient == "Ashford" && rd.amount == 750 && rd.proposed == 900);
    var rfile = yield rd.sign ();
    org.decision_returned (rp, rd);
    var rback = yield Exchange.Decision.verify (rfile);
    s.council_keys.add (fpr);
    try { Planner.Decisions.take_answer (plan, rback, rback.signer); error ("Planner took in a Resources decision"); }
    catch (IOError.INVALID_DATA e) {}
    Resources.take_request_decision (s, rback, rback.signer);
    assert (req.state == "agreed" && req.agreed == 750 && Resources.outstanding (s, req) == 750 && s.on_hand (ore.id) == 0);
    try { Resources.take_request_decision (s, rback, rback.signer); error ("replayed decision taken in by Resources"); }
    catch (Resources.StoreError e) {}
    var e = new Resources.Entry ();
    e.date = "2026-12-01"; e.kind = "received"; e.item = ore.id; e.quantity = 600; e.to = store.id; e.purpose = req.number;
    s.record (e);
    assert (Resources.outstanding (s, req) == 150);
    assert (org.broken_at () == 0 && rp.source.returned.length == 1 && p.source.returned.length == 1);
}

int main () {
    if (Environment.get_variable ("TEST_FINGERPRINT") == null) return 2;
    var loop = new MainLoop ();
    exercise.begin ((o, r) => {
        try { exercise.end (r); } catch (Error e) { error ("%s", e.message); }
        decisions_back.begin ((o2, r2) => {
            try { decisions_back.end (r2); } catch (Error e) { error ("%s", e.message); }
            loop.quit ();
        });
    });
    loop.run ();
    print ("Signed Planner to Council exchange, and decisions back to Planner and Resources, passed.\n");
    return 0;
}
