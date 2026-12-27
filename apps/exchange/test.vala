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

/// Needs to Planner (RESOURCES-PLAN.md, "Files exchanged"): a request Council agreed goes into the needs file Resources
/// writes when it closes a period, signed; Planner checks the signature and takes it in, adding what's still owed to
/// the plan once. The next period's file brings it up to date; a changed file is refused.
async void needs_to_planner () throws Error {
    string fpr = Environment.get_variable ("TEST_FINGERPRINT");
    var s = new Resources.Store ("Ashford");
    s.set_calendar ("2026-07-01", 30, 6);
    var store = s.add_place ("Main store");
    var steel = s.add_item ("Steel", "t", "goods", "steel", 0.5);
    var req = Resources.ask_for (s, steel.id, 75, "2026-11-20", "", "The new rolling line", "2026-10-29");
    var x = Resources.request_record (s, req);
    Resources.request_sent (s, req, x, "2026-10-29");
    var d = new Exchange.Decision ();
    d.issuer = s.council; d.answers = Exchange.Decision.RESOURCES; d.recipient = s.council; d.proposal = x.reference ();
    d.motion = "P-2026-030"; d.decision_id = "D-2026-020"; d.period = x.period; d.item = steel.id; d.name = "Steel"; d.unit = "t";
    d.outcome = "adopted"; d.amount = 75; d.proposed = 75; d.how = "authority"; d.rules_version = 1; d.date = "2026-10-30";
    Resources.take_request_decision (s, d, fpr);
    var e = new Resources.Entry ();
    e.date = "2026-11-02"; e.kind = "received"; e.item = steel.id; e.quantity = 60; e.to = store.id; e.purpose = req.number;
    s.record (e);
    var c5 = Resources.close_period (s, 5, "", "2026-11-28");
    var dir = DirUtils.make_tmp ("needs-XXXXXX");
    var paths = Resources.write_period_files (s, c5, dir);
    assert (paths.length == 3);
    string text;
    FileUtils.get_contents (paths[2], out text);
    var sig = yield Exchange.Signed.sign (text);

    // Planner: the signature first, then the file
    var plan = Planner.Example.small_economy ();
    plan.needs = new GenericArray<Planner.Need> ();       // the example's own R-2026-001 for Ashford is another request
    assert ((yield Exchange.Signed.verify (text, sig)) == fpr);
    try { yield Exchange.Signed.verify (text.replace (",60,", ",0,"), sig); error ("a changed needs file accepted"); }
    catch (Error err) {}
    var preview = Planner.Needs.read (plan, text, Path.get_basename (paths[2]));
    assert (preview.added.length == 1 && preview.problems.length == 0);
    Planner.Needs.apply (plan, preview);
    var need = Planner.Needs.find (plan, "Ashford", req.number);
    assert (need.council == "Ashford" && need.product == "steel" && need.amount == 75 && need.due == 5 && need.raised == 5);
    assert (need.outstanding (5) == 15 && need.counts_for (5));
    // the same file again changes nothing
    assert (Planner.Needs.read (plan, text, "again").changes == 0);
    // the rest comes in in period 6: brought up to date, nothing owed
    e.date = "2026-12-01"; e.quantity = 15;
    s.record (e);
    var c6 = Resources.close_period (s, 6, "", "2026-12-28");
    var p6 = Planner.Needs.read (plan, c6.needs, "ashford-period-6.needs.csv");
    assert (p6.updated.length == 1 && p6.problems.length == 0);
    Planner.Needs.apply (plan, p6);
    assert (need.outstanding (6) == 0 && need.outstanding (5) == 15);
    foreach (var f in paths) FileUtils.remove (f);
    DirUtils.remove (dir);
}

private void check_private (string path) throws Error {
    var info = File.new_for_path (path).query_info (FileAttribute.UNIX_MODE, FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
    assert ((info.get_attribute_uint32 (FileAttribute.UNIX_MODE) & 077) == 0);
}

// The working documents contain the full internal history, unlike the files sent to other councils.
private void storage () throws Error {
    var tmp = DirUtils.make_tmp ("crimson-records-XXXXXX");
    var dir = Path.build_filename (tmp, "records");
    var plan = Planner.Example.small_economy ();
    var org = new Council.Organization ("Example committee");
    var store = new Resources.Store ("Example store");
    var file = Path.build_filename (dir, "plan.json");
    org.path = Path.build_filename (dir, "organisation.json");
    store.path = Path.build_filename (dir, "stock.json");
    string[] paths = { file, org.path, store.path };
    for (int pass = 0; pass < 2; pass++) {
        if (pass == 1) foreach (var path in paths) assert (FileUtils.chmod (path, 0644) == 0);
        plan.save (file);
        org.save ();
        store.save ();
        check_private (dir);
        foreach (var path in paths) check_private (path);
        assert (Planner.Plan.load (file).name == plan.name);
        assert (Council.Organization.load (org.path).name == org.name);
        assert (Resources.Store.load (store.path).council == store.council);
    }
    // A directory at the destination makes the final replacement fail, even as root.
    org.path = store.path = dir;
    try { org.save (); error ("Council ignored a failed save"); } catch (Error e) {}
    try { store.save (); error ("Resources ignored a failed save"); } catch (Error e) {}
    try { plan.save (dir); error ("Planner ignored a failed save"); } catch (Error e) {}
    foreach (var path in paths) assert (FileUtils.remove (path) == 0);
    assert (DirUtils.remove (dir) == 0 && DirUtils.remove (tmp) == 0);
    print ("Private record creation, replacement and failed saves passed.\n");
}

int main (string[] args) {
    if (args.length == 2 && args[1] == "--storage-only") {
        try { storage (); } catch (Error e) { error ("%s", e.message); }
        return 0;
    }
    if (Environment.get_variable ("TEST_FINGERPRINT") == null) return 2;
    var loop = new MainLoop ();
    exercise.begin ((o, r) => {
        try { exercise.end (r); } catch (Error e) { error ("%s", e.message); }
        decisions_back.begin ((o2, r2) => {
            try { decisions_back.end (r2); } catch (Error e) { error ("%s", e.message); }
            needs_to_planner.begin ((o3, r3) => {
                try { needs_to_planner.end (r3); } catch (Error e) { error ("%s", e.message); }
                loop.quit ();
            });
        });
    });
    loop.run ();
    print ("Signed Planner to Council exchange, decisions back to Planner and Resources, and needs to Planner, passed.\n");
    return 0;
}
