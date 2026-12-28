// SPDX-License-Identifier: GPL-3.0-or-later
// The offline exercise in apps/PLANNING-SUITE.md. All files and the signing key live in test.sh's temporary directory.
namespace Ashford {

private string read_file (string path) throws Error {
    string text;
    FileUtils.get_contents (path, out text);
    return text;
}

private Planner.Plan make_plan () {
    var plan = new Planner.Plan ();
    plan.name = "Ashford";
    plan.calendar.start = "2026-01-01";
    plan.calendar.days = 30;
    plan.add_product ("Steel", "t", 15);
    var region = new Planner.Region ();
    region.name = "Ashford region";
    var council = new Planner.Council ();
    council.name = "Ashford";
    region.councils.add (council);
    plan.regions.add (region);
    plan.settings.quorum = 1;    // One council in this example. Its three members still cast just one council vote.
    plan.settings.trusted_keys.add (Environment.get_variable ("TEST_FINGERPRINT"));
    return plan;
}

private void move (Resources.Store s, string item, string date, string kind, double amount,
                   string from, string to, string purpose = "") throws Error {
    var e = new Resources.Entry ();
    e.item = item; e.date = date; e.kind = kind; e.quantity = amount;
    e.from = from; e.to = to; e.purpose = purpose;
    if (kind == "lost") e.note = "Rust in the yard";
    s.record (e);
}

private async Exchange.ImportFile checked_file (Planner.Plan plan, string path) throws Error {
    var signature = yield Exchange.Signed.sign (read_file (path));
    FileUtils.set_contents (path + ".asc", signature);
    var file = yield Exchange.ImportFile.load (path);
    assert (file.signer != "" && Exchange.Signed.trusted (file.signer, plan.settings.trusted_keys));
    assert (!file.text.contains ("Delegate") && !file.text.contains ("Furnace repairs") && !file.text.contains ("Rust in the yard"));
    return file;
}

private async Planner.Plan report (Planner.Plan plan, string path, int period, double stock) throws Error {
    var file = yield checked_file (plan, path);
    var before = plan.to_json ();
    var preview = new Planner.ImportPreview (plan, file);
    assert (preview.applicable && preview.changes == 1 && preview.period == period && plan.to_json () == before);
    var next = preview.accept (plan);
    var r = next.reports[next.reports.length - 1];
    assert (r.period == period && preview.version == 3 && r.line ("steel").stock == stock - 10
            && r.line ("steel").reserved == 10 && Planner.Engine.run (next, period).products[0].stock == stock - 10 && Planner.Ledger.verify (next).ok);
    var again = new Planner.ImportPreview (next, file);
    assert (!again.applicable && again.duplicates == 1 && next.ledger.length == plan.ledger.length + 1);
    return next;
}

private async Planner.Plan needs (Planner.Plan plan, string path) throws Error {
    var file = yield checked_file (plan, path);
    var wrong = Planner.Needs.read (plan, file.text.replace (",t,75,", ",kg,75000,"), Path.get_basename (path));
    assert (wrong.changes == 0 && wrong.problems.length == 1);
    var batch = new Planner.ImportPreview (plan, file);
    assert (batch.applicable && batch.changes == 1);
    var next = batch.accept (plan);
    var repeated = new Planner.ImportPreview (next, file);
    assert (repeated.duplicates == 1 && !repeated.applicable);
    return next;
}

private Council.Meeting open_meeting (Council.Organization org, string date) throws Error {
    var meeting = org.new_meeting ("Planning meeting", date);
    org.open_meeting (meeting, "Delegate A", "Delegate B");
    for (int i = 0; i < org.members.length; i++) org.set_attendance (meeting, org.members[i].id, true);
    return meeting;
}

private Council.Vote adopt (Council.Organization org, Council.Meeting meeting, string id) throws Error {
    var vote = org.start_vote (meeting, id, "secret");
    org.set_secret_count (vote, 3, 0, 0, 3);
    org.close_vote (vote);
    return vote;
}

private async string decision (Council.Organization org, Council.Proposal motion, string date) throws Error {
    var d = org.decision_record (motion, date);
    assert (d.how == "vote");
    var file = yield d.sign ();
    assert (!file.contains ("Delegate") && !file.contains ("Furnace repairs"));
    org.decision_returned (motion, d);
    return file;
}

private string? enact (Planner.Plan plan, double proposed) {
    // Hold the proposal fixed independently of the forecast for this exercise.
    var r = new Planner.ProductResult ();
    r.product = plan.products[0];
    r.proposed = proposed;
    r.major = Planner.Decisions.is_major (plan, proposed, r.last_enacted);
    var f = Planner.Decisions.from_answers (plan, 2, r);
    assert (f.why_not == null && f.votes_for == 1);
    return Planner.Decisions.decide (plan, 2, r, f.status, f.value, "Ashford", f.votes_for, f.votes_against, f.note);
}

private async string review (Planner.Plan plan, Council.Organization org, double proposed, string date) throws Error {
    var q = Planner.Decisions.proposal (plan, 2, "steel");
    q.amount = proposed;
    var sent = yield q.sign ();
    Planner.Decisions.exported (plan, q);
    assert (Planner.Decisions.answers (plan, 2, "steel").length == 0);
    var incoming = yield Exchange.Quota.verify (sent);
    assert (incoming.signer == Environment.get_variable ("TEST_FINGERPRINT"));
    var motion = org.submit_quota (incoming);
    var meeting = open_meeting (org, date);
    if (proposed == 90) {
        var amendment = org.amend_amount (motion, "Delegate A", 85, "One shift lost");
        adopt (org, meeting, amendment.id);
        assert (motion.open && motion.amount_now () == 85);
        try { org.decision_record (motion, date); error ("amendment settled the main motion"); }
        catch (Council.CouncilError.REFUSED e) {}
    }
    adopt (org, meeting, motion.id);
    org.close_meeting (meeting);
    var file = yield decision (org, motion, date);
    if (proposed == 90) {
        try { yield Exchange.Decision.verify (file.replace ("\n85\n", "\n90\n")); error ("altered decision verified"); }
        catch (IOError.FAILED e) {}
    }
    var answer = yield Exchange.Decision.verify (file);
    Planner.Decisions.take_answer (plan, answer, answer.signer);
    assert (Planner.Decisions.find (plan, 2, "steel") == null);
    var stricter = Planner.Plan.from_json (plan.to_json ());
    stricter.settings.quorum = 2;
    var refusal = enact (stricter, proposed);
    assert (refusal != null && refusal.contains ("quorum") && Planner.Decisions.find (stricter, 2, "steel") == null);
    var problem = enact (plan, proposed);
    if (problem != null) error ("%s", problem);
    return file;
}

private Resources.Store allocations (Planner.Plan plan, Resources.Store active, string folder) throws Error {
    var s = active;
    var files = Planner.PlanCsv.export_quotas (plan, 2, folder);
    assert (files.length == 2);
    for (int i = 0; i < files.length; i++) {
        string source = Path.get_basename (files[i]);
        int period = Resources.quota_period_from_name (source);
        assert (period == 3);
        var text = read_file (files[i]);
        var q = Resources.read_quotas (s, text, period, source);
        assert (q.problems.length == 0 && q.lines.length == 1 && q.lines[0].amount == 80);
        var preview = new Resources.ImportPreview.quotas (s, new Exchange.ImportFile (files[i], text));
        if (i == 0) s = preview.accept (s);
        else assert (!preview.applicable && preview.duplicates == 1);
        var wrong = Resources.read_quotas (s, text.replace (",t,80", ",kg,80000"), period, source);
        assert (wrong.lines.length == 0 && wrong.problems.length == 1);
        Resources.take_quotas (s, wrong);
        assert (s.quotas.length == 1 && s.quotas[0].period == 3 && s.quotas[0].amount == 80);
    }
    return s;
}

public async void run (string dir) throws Error {
    var path = Path.build_filename (dir, "plan.json");
    var original = Path.build_filename (dir, "original.decision");
    var plan = make_plan ();
    plan.save (path);
    var s = new Resources.Store ("Ashford");
    s.path = Path.build_filename (dir, "stock.json");
    s.council_keys.add (Environment.get_variable ("TEST_FINGERPRINT"));
    var catalogue = new Resources.ImportPreview.plan (s, new Exchange.ImportFile (path, read_file (path)), "2026-03-10");
    s = catalogue.accept (s);
    var steel = s.add_item ("Steel", "t", "goods", "steel").id;
    var store = s.add_place ("Main store").id;
    var reserve = s.add_place ("Set aside").id;

    // Period 1. Transfer and reservation are distinct. Both stores count towards the stock report.
    move (s, steel, "2026-01-01", "received", 40, "", store);
    move (s, steel, "2026-01-05", "made", 80, "", store);
    move (s, steel, "2026-01-06", "used", 20, store, "");
    move (s, steel, "2026-01-07", "handed-out", 60, store, "");
    move (s, steel, "2026-01-08", "lost", 5, store, "");
    assert (s.on_hand (steel) == 35);
    move (s, steel, "2026-01-30", "moved", 10, store, reserve);
    assert (s.on_hand (steel) == 35 && s.on_hand (steel, store) == 25 && s.on_hand (steel, reserve) == 10);
    s.commitments.reserve (s, steel, reserve, "reserved", 10, "2026-01-30");
    assert (s.available (steel) == 25 && s.available (steel, reserve) == 0 && s.movements.length == 6);
    var first = Resources.close_period (s, 1, "Stores", "2026-01-31");
    var files = Resources.write_period_files (s, first, dir);
    plan = yield report (plan, files[0], 1, 35);
    var scenario = new Planner.Scenario (plan, 1, 150, null, "steel", 20);
    var summary = scenario.brief ("Supply interruption");
    var evidence = summary + (yield Exchange.Signed.sign (summary));
    string verified = yield Council.scenario_evidence (evidence);
    assert (verified.contains ("Supply interruption") && verified.contains (scenario.revision));
    var proposed = Planner.Decisions.proposal (plan, 1, "steel");
    var signed_quota = yield proposed.sign ();
    var exact = yield Exchange.Quota.verify (signed_quota);
    var test_org = new Council.Organization ("Test council");
    var sample_motion = test_org.submit_quota (exact);
    var attached = yield Council.scenario_evidence (evidence, sample_motion.source);
    assert (attached == verified && sample_motion.open);
    proposed.amount += 1;
    var different = yield Exchange.Quota.verify (yield proposed.sign ());
    var other = test_org.submit_quota (different);
    try {
        yield Council.scenario_evidence (evidence, other.source);
        assert_not_reached ();
    } catch (IOError.INVALID_DATA e) {}
    try {
        yield Council.scenario_evidence (evidence.replace ("Supply interruption", "Different case"));
        assert_not_reached ();
    } catch (Error e) {}
    var row = Planner.Results.period (plan, 1).rows[0];
    assert (row.produced == 80 && row.depleted == 60 && row.lost == 5);
    assert (Planner.Engine.run (plan, 1).products[0].expected_demand == 60);
    Planner.Closings.close (plan, 1, "Planning committee");

    // Period 2. An approval moves no stock. Only the receipt against this request reduces the amount owed.
    var org = new Council.Organization ("Ashford");
    org.path = Path.build_filename (dir, "council.json");
    var rules = new Council.Ruleset ();
    rules.mode = "voting"; rules.quorum_kind = "fraction"; rules.quorum_fraction = 0.5; rules.threshold = "simple";
    foreach (var name in new string[] { "Delegate A", "Delegate B", "Delegate C" }) org.add_member (name, "active", true);
    org.adopt (rules, "Founding meeting");
    var req = Resources.ask_for (s, steel, 75, "2026-02-20", "", "Furnace repairs", "2026-02-02");
    var request = Resources.request_record (s, req);
    var signed_request = yield request.sign ();
    Resources.request_sent (s, req, request, "2026-02-02");
    var incoming = yield Exchange.Request.verify (signed_request);
    assert (incoming.signer == Environment.get_variable ("TEST_FINGERPRINT"));
    var motion = org.submit_request (incoming);
    var meeting = open_meeting (org, "2026-02-05");
    var vote = adopt (org, meeting, motion.id);
    org.close_meeting (meeting);
    var agreed = yield Exchange.Decision.verify (yield decision (org, motion, "2026-02-05"));
    Resources.take_request_decision (s, agreed, agreed.signer);
    assert (s.on_hand (steel) == 35 && Resources.outstanding (s, req) == 75);
    move (s, steel, "2026-02-10", "received", 60, "", store, req.number);
    assert (Resources.outstanding (s, req) == 15);
    Resources.state_capacity (s, "steel", 3, 80, "Mill maintenance", "2026-02-15");
    var second = Resources.close_period (s, 2, "Stores", "2026-03-02");
    files = Resources.write_period_files (s, second, dir);
    plan = yield report (plan, files[0], 2, 95);
    plan = yield needs (plan, files[2]);
    var product = Planner.Engine.run (plan, 2).products[0];
    assert (product.needs == 15 && product.capacity == null);

    // A later capacity file exposes a shortfall. Only a fresh proposal and vote can resolve it here.
    var old = yield review (plan, org, 90, "2026-03-02");
    FileUtils.set_contents (original, old);
    var capacity = yield checked_file (plan, files[1]);
    var cap = new Planner.ImportPreview (plan, capacity);
    assert (cap.applicable && cap.changes == 1);
    plan = cap.accept (plan);
    assert (new Planner.ImportPreview (plan, capacity).duplicates == 1);
    var gap = Planner.Results.period (plan, 3).rows[0];
    assert (gap.quota == 85 && gap.capacity_gap () == 5 && Planner.Decisions.find (plan, 2, "steel").value == 85);
    var previous = Planner.Closings.close (plan, 2, "Planning committee");
    Planner.Closings.reopen (plan, 2, "Planning committee", "Mill capacity is 80 t");
    var problem = Planner.Decisions.remove (plan, Planner.Decisions.find (plan, 2, "steel"));
    if (problem != null) error ("%s", problem);
    yield review (plan, org, 80, "2026-03-03");
    var changes = Planner.Closings.differences (plan, previous.figures, Planner.Closings.figures (plan, 2));
    assert (changes.length == 1 && changes[0].contains ("85") && changes[0].contains ("80"));
    var revised = Planner.Closings.close (plan, 2, "Planning committee");
    assert (revised.revises == previous.hash && revised.changes == changes[0]);
    s = allocations (plan, s, dir);
    req = Resources.find_request (s, req.number);
    assert (s.on_hand (steel) == 95);

    // Period 3. A recount cancels only the unfilled balance. Correct the count in this period, leaving period 2 sealed.
    org.recount (vote, 1, 2, 0, "Two ballots misread");
    var cancelled = yield Exchange.Decision.verify (yield decision (org, motion, "2026-03-04"));
    assert (cancelled.supersedes == agreed.reference () && cancelled.outcome == "rejected");
    Resources.take_request_decision (s, cancelled, cancelled.signer);
    assert (Resources.received_for (s, req) == 60 && Resources.outstanding (s, req) == 0);
    move (s, steel, "2026-03-05", "made", 80, "", store);
    var places = new GenericArray<string> ();
    places.add (store);
    var sheet = Resources.count_sheet (s, places, "2026-03-09");
    assert (sheet[0].expected == 165);
    sheet[0].counted = 163;
    sheet[0].reason = "Reweighed returned steel";
    Resources.record_count (s, sheet, "Stores", "2026-03-09");
    var third = Resources.close_period (s, 3, "Stores", "2026-04-01");
    files = Resources.write_period_files (s, third, dir);
    plan = yield report (plan, files[0], 3, 173);
    plan = yield needs (plan, files[2]);
    var balance = Planner.Results.period (plan, 3).rows[0].requests;
    assert (balance.planned == 15 && balance.actual == 0 && balance.difference () == -15);
    Planner.Results.record_reason (plan, balance, "requests");
    Planner.Closings.close (plan, 3, "Planning committee");

    plan.save (path);
    s.save ();
    org.save ();
    plan = Planner.Plan.load (path);
    s = Resources.Store.load (s.path);
    org = Council.Organization.load (org.path);
    var replay = yield Exchange.Decision.verify (read_file (original));
    try { Planner.Decisions.take_answer (plan, replay, replay.signer); error ("old decision accepted"); }
    catch (IOError.EXISTS e) {}
    try { Resources.take_request_decision (s, agreed, agreed.signer); error ("cancelled agreement restored"); }
    catch (Resources.StoreError.REFUSED e) {}
    assert (Planner.Closings.latest (plan, 2).revises == previous.hash && Planner.Closings.verify (plan).length == 0);
    assert (plan.answers.length == 2 && Planner.Decisions.answers (plan, 2, "steel")[0].amount == 80);
    var result = Planner.Results.period (plan, 3).rows[0];
    assert (result.quota == 80 && result.capacity_gap () == 0 && result.made_share () == 1);
    assert (result.production.difference () == 0 && result.requests.reason == "requests");
    var need = Planner.Needs.find (plan, "Ashford", req.number);
    assert (need.outstanding (2) == 15 && need.outstanding (3) == 0 && need.cancelled_by (3) == 15 && need.delivered_by (3) == 60);
    assert (s.requests[0].state == "refused" && s.closing (2).report == second.report && s.on_hand (steel) == 173);
    assert (s.available (steel) == 163 && s.commitments.total (steel) == 10);
    assert (s.stocktakes.length == 1 && s.quotas.length == 1 && s.quotas[0].amount == 80);
    assert (plan.imports.entries.length == 6 && s.imports.entries.length == 2);
    foreach (var receipt in plan.imports.entries) assert (receipt.signer == Environment.get_variable ("TEST_FINGERPRINT"));
    assert (s.broken_at () == 0 && org.broken_at () == 0 && Planner.Ledger.verify (plan).ok);
    print ("Ashford offline period, council votes, revised quota, cancellation and corrected stocktake passed.\n");
}

}
