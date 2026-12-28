// SPDX-License-Identifier: GPL-3.0-or-later
// Planner's engine: the arithmetic against examples worked by hand, the example economy's flags and limits, the
// ledger, the files councils send, the councils' decisions, and a plan written by the earlier (C#) Planner.
using Planner;

bool near_enough (double a, double b) { return Math.fabs (a - b) <= 1e-9 * double.max (1, Math.fabs (b)); }

/// The Ashford exercise's plan: one product, steel in tonnes, and the Ashford council (no capacity stated).
Plan ashford_plan () {
    var p = new Plan ();
    p.name = "Ashford";
    p.add_product ("Steel", "t", 15);
    var r = new Region ();
    r.name = "Ashford region";
    var c = new Council ();
    c.name = "Ashford";
    r.councils.add (c);
    p.regions.add (r);
    return p;
}

void take_report (Plan p, string csv) {
    var res = PlanCsv.read_reports (p, csv, "report.csv");
    if (res.problems.length > 0) error ("%s", res.problems[0]);
    for (int i = 0; i < res.reports.length; i++) Ledger.record (p, res.reports[i]);
}

Plan reopen (Plan p) {
    try { return Plan.from_json (p.to_json ()); } catch (Error e) { error ("%s", e.message); }
}

/// Two sectors: A = [[0.2, 0.3], [0.4, 0.1]], labour [1, 2].
Plan two (double[]? a = null) {
    var p = new Plan ();
    p.add_product ("Grain", "t", 1);
    p.add_product ("Tools", "units", 2);
    double[] m = a ?? new double[] { 0.2, 0.3, 0.4, 0.1 };
    for (int i = 0; i < 2; i++) for (int j = 0; j < 2; j++) p.set_a (i, j, m[i * 2 + j]);
    var r = new Region ();
    r.name = "R";
    var c = new Council ();
    c.name = "C";
    r.councils.add (c);
    p.regions.add (r);
    return p;
}

void report (Plan p, int period, string council, string[] products, double[] figures, double[]? lost = null) {
    var r = new Report ();
    r.council = council; r.period = period; r.imported = "2026-01-%02dT00:00:00Z".printf (period);
    for (int i = 0; i < products.length; i++) {
        var l = new ReportLine ();
        l.product = products[i]; l.produced = figures[i * 3]; l.depleted = figures[i * 3 + 1]; l.stock = figures[i * 3 + 2];
        if (lost != null) l.lost = lost[i];
        r.lines.add (l);
    }
    Ledger.record (p, r);
}

/// A council's decision on Planner's quota q, as Council's decision_record would write it.
Exchange.Decision answer_from (Plan plan, Exchange.Quota q, string council, string outcome, double amount) throws Error {
    var d = new Exchange.Decision ();
    d.issuer = council; d.answers = Exchange.Decision.PLANNER; d.recipient = plan.name; d.proposal = q.reference ();
    d.motion = "P-1"; d.decision_id = "D-1"; d.period = 4; d.item = "clothing"; d.name = q.name; d.unit = q.unit;
    d.outcome = outcome; d.amount = amount; d.proposed = q.amount; d.how = "vote"; d.rules_version = 1; d.date = "2026-08-01";
    return d;
}

void near (double got, double want, double tol, string what) {
    if (got.is_nan () || Math.fabs (got - want) > tol) error ("%s: got %.10g, expected %.10g", what, got, want);
}

const string[] GT = { "grain", "tools" };

// Closing a period (PLAN.md 4): sealed as it stood, nothing more taken in for it, reopened only with a correction
void closing () throws Error {
    var plan = ashford_plan ();
    string head = "council,period,product,produced,depleted,stock,lost\n";
    assert (!Closings.can_close (plan, 1));                                            // nothing reported
    take_report (plan, head + "Ashford,1,steel,80,60,35,5\n");
    take_report (plan, head + "Ashford,3,steel,70,60,45,0\n");
    assert (!Closings.can_close (plan, 3));                                            // in order
    try { Closings.close (plan, 1, " "); error ("closed by nobody"); } catch (Error e) {}
    var c1 = Closings.close (plan, 1, "The planning committee", "2026-08-01T10:00:00Z");
    assert (Closings.is_closed (plan, 1) && c1.figures.contains ("product,steel,made,80\n") && c1.figures.contains ("council,Ashford,reported,yes\n"));
    // nothing more for a closed period: a recount, a decision, a need's figures
    var recount = PlanCsv.read_reports (plan, head + "Ashford,1,steel,90,60,35,5\n", "recount.csv");
    assert (recount.reports.length == 0 && recount.problems[0].contains ("closed on 1 Aug 2026 by The planning committee"));
    assert (preview (plan, head + "Ashford,1,steel,80,60,35,5\n").duplicates == 1);
    assert (!preview (plan, head + "Ashford,1,steel,90,60,35,5\n").applicable);
    var r1 = Engine.run (plan, 1);
    assert (Decisions.decide (plan, 1, r1.products[0], DecisionStatus.RATIFIED, null, "Ashford").contains ("closed"));
    var late_need = Needs.read (plan, "council,period,request,product,unit,amount,due,delivered,cancelled\nAshford,1,R-1,steel,t,5,2,0,0\n", "x");
    assert (late_need.changes == 0 && late_need.problems[0].contains ("closed"));
    // a council missing for the period keeps it open
    take_report (plan, head + "Ashford,2,steel,75,65,45,0\n");
    var other = new Council ();
    other.name = "Brightwater";
    plan.regions[0].councils.add (other);
    assert (!Closings.can_close (plan, 2));
    plan.regions[0].councils.remove_index (1);
    var r2 = Engine.run (plan, 2);
    assert (Decisions.decide (plan, 2, r2.products[0], DecisionStatus.REJECTED, null, "Ashford") == null);
    Closings.close (plan, 2, "The planning committee");
    assert (Closings.differences (plan, Closings.standing (plan, 2).figures, Closings.figures (plan, 2)).length == 0);
    // a closed period's decision can't be taken back, nor a proposal for it sent
    assert (Decisions.remove (plan, Decisions.find (plan, 2, "steel")).contains ("closed") && Decisions.find (plan, 2, "steel") != null);
    try { Decisions.proposal (plan, 1, "steel"); error ("a proposal for a closed period"); } catch (IOError.INVALID_DATA e) {}
    // reopened from the latest, with who and why
    try { Closings.reopen (plan, 1, "The planning committee", "A recount"); error ("reopened out of order"); } catch (Error e) {}
    try { Closings.reopen (plan, 2, "The planning committee", " "); error ("reopened without a reason"); } catch (Error e) {}
    Closings.reopen (plan, 2, "The planning committee", "Ashford's recount of steel");
    assert (!Closings.is_closed (plan, 2) && Closings.revising (plan, 2) != null);
    var again = PlanCsv.read_reports (plan, head + "Ashford,2,steel,79,65,49,0\n", "recount.csv");
    assert (again.problems.length == 0);
    Ledger.record (plan, again.reports[0]);
    var c2 = Closings.close (plan, 2, "The planning committee");
    assert (c2.revises != "" && c2.reason == "Ashford's recount of steel");
    assert (c2.changes.contains ("Steel, made: 75 → 79") && c2.changes.contains ("Steel, handed out") == false);
    assert (Closings.verify (plan).length == 0 && Ledger.verify (plan).ok);
    // kept in the plan file; a changed record, or a report slipped in after the close, shows
    var copy = reopen (plan);
    assert (Closings.is_closed (copy, 1) && Closings.is_closed (copy, 2) && copy.closings.length == 4 && Closings.verify (copy).length == 0);
    copy.closings[0].by = "Someone else";
    assert (Closings.verify (copy).length == 1 && Closings.verify (copy)[0].contains ("broken at entry 1"));
    var slipped = reopen (plan);
    var sneaky = PlanCsv.read_reports (ashford_plan (), head + "Ashford,2,steel,99,65,49,0\n", "x").reports[0];
    Ledger.record (slipped, sneaky);
    assert (Closings.verify (slipped)[0].contains ("after the period closed"));
    // closing period 3 now: its turn has come
    assert (Closings.can_close (plan, 3));
}

void variances () throws Error {
    var plan = ashford_plan ();
    plan.settings.smoothing = 0.5;
    report (plan, 1, "Ashford", { "steel" }, { 80, 60, 35 });
    var first = Closings.close (plan, 1, "Planning committee");
    assert (Results.period (plan, 1).rows[0].use.planned == null);
    // Old closings have no baseline. A newer engine must not invent one from today's settings.
    var legacy = reopen (plan);
    var old = legacy.closings[0];
    foreach (var field in new string[] { "unit,t", "forecast,60", "planned-needs,0", "required,0" })
        old.figures = old.figures.replace ("product,steel," + field + "\n", "");
    old.hash = old.seal ();
    assert (Closings.figures (legacy, 1) == old.figures && Closings.verify (legacy).length == 0);
    assert (Results.period (legacy, 2).rows[0].use.planned == null);
    assert (first.figures.contains ("product,steel,forecast,60\n"));

    report (plan, 2, "Ashford", { "steel" }, { 70, 40, 50 });
    var head = Needs.HEADER + "\n";
    Needs.apply (plan, Needs.read (plan, head + "Ashford,2,R1,steel,t,75,3,60,0\n", "before.csv"));
    var engine = Engine.run (plan, 2).products[0];
    assert (Decisions.decide (plan, 2, engine, DecisionStatus.AMENDED, 85, "Ashford", 3, 0) == null);
    var second = Closings.close (plan, 2, "Planning committee");
    plan.settings.smoothing = 1;
    assert (second.figures == Closings.figures (plan, 2));
    var pending = Results.period (plan, 3).rows[0];
    assert (pending.production.difference () == null && pending.use.difference () == null && pending.requests.difference () == null);

    report (plan, 3, "Ashford", { "steel" }, { 78, 55, 49 });
    var data = head + "Ashford,3,R1,steel,t,75,3,70,3\nAshford,3,R2,steel,t,7,3,2,0\nAshford,3,R3,steel,t,6,3,0,0\n";
    Needs.apply (plan, Needs.read (plan, data, "after.csv"));
    Needs.find (plan, "Ashford", "R3").in_forecast = true;
    var row = Results.period (plan, 3).rows[0];
    assert (row.production.difference () == -7 && row.use.planned == 50 && row.use.planned == engine.expected_demand);
    assert (row.use.difference () == 5 && row.requests.planned == 15);
    // 75 less the prior 60 and the cancelled 3, plus a new 7. The 10 received in period 3 still had to be supplied.
    assert (row.requests.actual == 19 && row.requests.difference () == 4);
    var partial = reopen (plan);
    var another = new Council ();
    another.name = "Brightwater";
    partial.regions[0].councils.add (another);
    var missing = Results.period (partial, 3).rows[0];
    assert (missing.made_share () == null && missing.production.difference () == null && missing.use.difference () == null);
    partial.products[0].unit = "kg";
    partial.regions[0].councils.remove_index (1);
    assert (Results.period (partial, 3).rows[0].use.difference () == null);

    try { Results.record_reason (plan, row.production, "a name"); error ("free text accepted"); }
    catch (IOError.INVALID_DATA e) {}
    Results.record_reason (plan, row.production, "materials");
    Results.record_reason (plan, row.production, "equipment");
    Results.record_reason (plan, row.use, "demand");
    Results.record_reason (plan, row.use, "");
    Results.record_reason (plan, row.requests, "requests");
    plan = reopen (plan);
    row = Results.period (plan, 3).rows[0];
    assert (plan.variance_reasons.length == 2 && row.production.reason == "equipment" && row.use.reason == "");
    assert (row.requests.reason == "requests");
    var third = Closings.close (plan, 3, "Planning committee");
    assert (Results.history (plan, 3).contains ("missed 1 of 1 targets") && Results.history (plan, 3).contains ("gap 7"));
    assert (third.figures.contains ("product,steel,reason-production,equipment\n") && plan.variance_reasons.length == 0);
    plan = reopen (plan);
    Needs.find (plan, "Ashford", "R3").in_forecast = false;
    row = Results.period (plan, 3).rows[0];
    assert (row.production.reason == "equipment" && row.requests.actual == 19 && row.requests.reason == "requests");
    try { Results.record_reason (plan, row.production, "weather"); error ("closed reason changed"); }
    catch (IOError.INVALID_DATA e) {}
    Closings.reopen (plan, 3, "Planning committee", "Recount");
    assert (Results.period (plan, 3).rows[0].production.reason == "equipment");
    report (plan, 3, "Ashford", { "steel" }, { 86, 55, 57 });
    try { Results.record_reason (plan, row.production, "energy"); error ("stale figures accepted"); }
    catch (IOError.INVALID_DATA e) {}
    var corrected = Results.period (plan, 3).rows[0];
    assert (corrected.production.difference () == 1 && corrected.production.reason == "" && corrected.requests.reason == "");
    Results.record_reason (plan, corrected.production, "correction");
    var revision = Closings.close (plan, 3, "Planning committee");
    assert (!Results.history (plan, 3).contains ("gap 7"));
    assert (revision.revises == third.hash && revision.changes.contains ("Equipment or upkeep → Reporting correction"));
    assert (Closings.verify (plan).length == 0 && Ledger.verify (plan).ok);
    plan.closings[1].figures = second.figures.replace ("forecast,50", "forecast,100");
    assert (Closings.verify (plan).length > 0 && Results.period (plan, 3).rows[0].use.planned == null);
}

ImportPreview preview (Plan plan, string text, string file = "council.csv") throws Error {
    return new ImportPreview (plan, new Exchange.ImportFile (file, text));
}

void check_report_review () throws Error {
    var plan = two ();
    string csv = PlanCsv.REPORT_HEADER + ",lost\nC,1,Grain,10,8,4,1\nC,1,tools,5,4,2,0\n";
    var before = plan.to_json ();
    var first = preview (plan, csv + "C,1,grain,10.0,8,4,1\n", "/from/C/report.csv");
    assert (first.applicable && first.changes == 1 && first.duplicates == 1 && first.version == 2);
    assert (first.body ().contains ("stock 4, lost 1") && first.body ().contains ("PROPOSALS"));
    assert (plan.to_json () == before && plan.ledger.length == 0);
    try { first.accept (reopen (plan)); error ("used preview on another document"); }
    catch (IOError.BUSY e) {}
    var dir = DirUtils.make_tmp ("plan-review-XXXXXX");
    var path = Path.build_filename (dir, "plan.json");
    plan.save (path);
    try {
        try { first.accept (plan, Path.build_filename (path, "cannot-save")); error ("write to a regular file as directory"); }
        catch (FileError e) {}
        assert (first.applicable && Plan.load (path).to_json () == before && plan.to_json () == before);
        first.watch (path);
        var original = Crimson.Core.read_text (path);
        var other = Plan.load (path);
        other.name = "Changed in a second window";
        other.save (path);
        try { first.accept (plan, path); error ("overwrote a newer file"); }
        catch (IOError.BUSY e) {}
        assert (Plan.load (path).name == other.name && plan.to_json () == before);
        var late = preview (plan, csv);
        late.watch (path);
        try { late.accept (plan, path); error ("overwrote an edit made before review"); }
        catch (Crimson.Core.DocumentError.CHANGED e) {}
        assert (late.applicable && Plan.load (path).name == other.name && plan.to_json () == before);
        FileUtils.remove (path);
        try { first.accept (plan, path); error ("recreated a deleted file"); }
        catch (IOError.BUSY e) {}
        try { plan.save (path); error ("autosave recreated a deleted file"); }
        catch (Crimson.Core.DocumentError.CHANGED e) {}
        // Simulate a drive returning with the exact original document.
        Crimson.Core.save_private (path, original);
        var applied = first.accept (plan, path);
        assert (!first.applicable && applied.to_json () == Plan.load (path).to_json ());
        try { first.accept (plan); error ("used a review twice"); }
        catch (IOError.INVALID_DATA e) {}
        plan = Plan.load (path);
    } finally { FileUtils.remove (path); DirUtils.remove (dir); }
    assert (plan.ledger.length == 1 && Ledger.verify (plan).ok && plan.imports.entries.length == 1);
    var record = plan.imports.entries[0];
    assert (record.revision == plan.ledger[0].report && record.prior == "" && record.period == 1);
    assert (record.source == "report.csv" && record.signer == "" && !plan.imports.describe ().contains ("/from/"));
    var again = preview (plan, PlanCsv.REPORT_HEADER + ",lost\nC,1,Tools,5,4,2,0\nC,1,grain,10,8,4,1\n", "renamed.csv");
    assert (again.duplicates == 1 && !again.applicable && plan.ledger.length == 1);
    Decisions.exported (plan, Decisions.proposal (plan, 1, "grain"));
    string replacement = csv.replace (",8,4,1", ",8,1,1");
    var change = preview (plan, replacement);
    assert (change.body ().contains ("review the proposal already sent"));
    var stale = preview (plan, replacement);
    plan.settings.smoothing = 0.6;
    try { stale.accept (plan); error ("applied after a setting changed"); }
    catch (IOError.BUSY e) {}
    plan = reopen (preview (plan, replacement).accept (plan));
    assert (plan.imports.entries[1].prior == record.revision && plan.exports.length == 1);
    assert (plan.ledger.length == 2 && Ledger.verify (plan).ok);
    var old = preview (plan, csv);
    assert (old.obsolete == 1 && !old.applicable);
    before = plan.to_json ();
    foreach (string bad in new string[] {
        csv + "C,1,grain,11,8,4,1\n", csv + "D,1,grain,1,1,1,0\n",
        PlanCsv.REPORT_HEADER + "\nC,1,grain,11,8,4\n",
        csv.replace ("stock,lost", "stock,stock"), csv + "C,2,grain,11,8,4,1,2\n",
        csv.replace ("Grain", "\"Grain"), csv.replace ("Grain", "Gr\"ai\"n"), csv.replace ("Grain", "absent")
    }) {
        var invalid = preview (plan, bad);
        assert (invalid.problems > 0 && !invalid.applicable);
        try { invalid.accept (plan); error ("part of a damaged file accepted"); }
        catch (IOError.INVALID_DATA e) {}
    }
    assert (plan.to_json () == before);
    plan.settings.trusted_keys.add ("00112233");
    assert (preview (plan, csv).problems > 0);
    plan.settings.trusted_keys.remove_index (0);
    plan.reports[0].line ("grain").stock = 100;
    assert (!Ledger.verify (plan).ok);
    plan = preview (plan, replacement).accept (plan);
    assert (Ledger.verify (plan).ok);
    plan.ledger[0].hash = Ledger.GENESIS;
    assert (!preview (plan, replacement).applicable);
}

void check_figures_review () throws Error {
    var plan = ashford_plan ();
    take_report (plan, PlanCsv.REPORT_HEADER + "\nAshford,1,steel,80,60,35\n");
    string cap = PlanCsv.CAPACITY_HEADER + "\nAshford,1,steel,80\n";
    var changed = preview (plan, cap + "Ashford,2,steel,0\nAshford,2,Steel,0.0\n");
    assert (changed.duplicates == 1 && changed.obsolete == 1 && changed.changes == 1);
    assert (changed.body ().contains ("Not stated → 0 t") && !plan.councils ()[0].has ("steel"));
    plan = reopen (changed.accept (plan));
    assert (plan.councils ()[0].has ("steel") && plan.councils ()[0].cap ("steel") == 0);
    assert (preview (plan, cap).obsolete == 1);
    assert (preview (plan, cap + "Ashford,2,steel,0\n").duplicates == 1);
    assert (!preview (plan, cap + "Ashford,2,steel,10\n").applicable);
    assert (!preview (plan, cap + "Ashford,3,steel,80\nAshford,3,steel,70\n").applicable);
    string needs = Needs.HEADER + "\nAshford,1,R-1,steel,t,75,2,60,0\n";
    var requests = preview (plan, needs);
    assert (requests.changes == 1 && requests.body ().contains ("→ 15 t") && plan.needs.length == 0);
    plan = reopen (requests.accept (plan));
    assert (preview (plan, needs).duplicates == 1 && Needs.added (plan, "steel", 1) == 15);
    var updated = preview (plan, needs.replace ("Ashford,1", "Ashford,3").replace ("60,0", "67,3"));
    assert (updated.body ().contains ("15 t → 5 t"));
    plan = reopen (updated.accept (plan));
    assert (Needs.added (plan, "steel", 3) == 5 && plan.imports.entries[2].prior == plan.imports.entries[1].revision);
    assert (preview (plan, needs.replace ("Ashford,1", "Ashford,2")).obsolete == 1);
    assert (!preview (plan, needs + "Ashford,2,R-2,steel,kg,75,2,60,0\n").applicable);
}

int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/recurring-needs", () => {
        try {
            var plan = ashford_plan ();
            var other = new Council ();
            other.name = "Brook";
            plan.regions[0].councils.add (other);
            for (int t = 1; t <= 2; t++) {
                report (plan, t, "Ashford", { "steel" }, { 80, 60, 35 });
                report (plan, t, "Brook", { "steel" }, { 50, 40, 5 });
                if (t == 1)
                    Needs.apply (plan, Needs.read (plan, Needs.HEADER + "\nAshford,1,R1,steel,t,15,1,0,0\nBrook,1,R1,steel,t,10,1,2,0\n", "orders"));
                Closings.close (plan, t, "Committee");
            }
            var history = Results.history (reopen (plan), 2);
            assert (history.contains ("Ashford · Steel still owed (t)  P2 · 15  P1 · 15"));
            assert (history.contains ("Brook · Steel still owed (t)  P2 · 8  P1 · 8"));
            assert (!Results.history (plan, 1).contains ("still owed"));
        } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/split-stock", () => {
        try {
            var p = ashford_plan ();
            string h = PlanCsv.REPORT_HEADER + ",lost,physical,reserved\n";
            string sample = h + "Ashford,1,steel,80,60,25,5,35,10\n";
            var x = preview (p, sample);
            assert (x.applicable && x.version == 3);
            var back = reopen (x.accept (p));
            assert (Ledger.verify (back).ok && back.reports[0].lines[0].reserved == 10);
            assert (PlanCsv.write_reports (back, back.reports) == sample);
            assert (!preview (p, sample.replace ("35,10", "35,12")).applicable);
            assert (!preview (p, sample.replace ("35,10", "35,-10")).applicable);
            assert (!preview (p, sample.replace (",reserved", "")).applicable);
            back.reports[0].lines[0].reserved = 1;
            assert (!Ledger.verify (back).ok);
        } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/scenario", () => {
        try {
            var p = ashford_plan ();
            take_report (p, "council,period,product,produced,depleted,stock,lost\nAshford,1,steel,80,60,35,5\n");
            Closings.close (p, 1, "Planning committee");
            var before = p.to_json ();
            var trial = new Scenario (p, 1, 200, 150);
            var disruption = new Scenario (p, 1, 100, null, "steel", 0, 40);
            assert (disruption.alternative.products[0].proposed == 0);
            assert (disruption.alternative.products[0].gross_output == disruption.base_case.products[0].gross_output + 40);
            var saved = disruption.brief ("Shutdown");
            assert (saved.contains ("output ceiling 0"));
            var fields = Scenario.restore (reopen (p), 1, saved);
            assert (fields[0] == "Shutdown" && fields[5] == "steel" && fields[6] == "0" && fields[7] == "40");
            try { Scenario.restore (p, 2, saved); assert_not_reached (); } catch (IOError.INVALID_DATA e) {}
            var stress = ashford_plan ();
            report (stress, 1, "Ashford", { "steel" }, { 80, 60, 0 });
            Needs.apply (stress, Needs.read (stress, Needs.HEADER + "\nAshford,1,R1,steel,t,15,2,0,0\n", "orders"));
            var shortage = new Scenario (stress, 1, 100, null, "steel", 10);
            assert (shortage.essential[0] == 15 && shortage.baseline_coverage[0] == 15 && shortage.trial_coverage[0] == 0);
            var energy = Example.small_economy ();
            var harvest = new Scenario (energy, 4, 100, null, energy.products[0].id, 1000);
            assert (harvest.alternative.products[0].proposed <= 1000.00001 && harvest.trial_coverage[0] == 0);
            assert (harvest.baseline_coverage[0] == 150);
            var outage = new Scenario (energy, 4, 100, null, energy.products[1].id, 0);
            assert (outage.alternative.products[1].proposed < 1e-6);
            assert (near_enough (trial.base_case.products[0].target_stock, 30));
            assert (near_enough (trial.alternative.products[0].target_stock, 60));
            assert (trial.alternative.limited_by ("labour"));
            assert (near_enough (trial.alternative.products[0].proposed, 10));
            var same = new Scenario (p, 1, 100, null);
            assert (same.base_case.products[0].proposed == same.alternative.products[0].proposed);
            var stopped = new Scenario (p, 1, 100, 0);
            assert (stopped.alternative.products[0].proposed == 0);
            try { new Scenario (p, 1, -1, null); assert_not_reached (); } catch (IOError.INVALID_ARGUMENT e) {}
            try { new Scenario (p, 1, 100, double.NAN); assert_not_reached (); } catch (IOError.INVALID_ARGUMENT e) {}
            assert (p.to_json () == before && Closings.is_closed (p, 1));
        } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/import-review/reports", () => {
        try { check_report_review (); } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/import-review/capacity-needs", () => {
        try { check_figures_review (); } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/shared-limits", () => {
        var p = two (new double[] { 0, 0, 0, 0 });
        p.add_product ("Kit", "units", 1);
        p.set_a (0, 2, 1);
        p.set_a (1, 2, 1);
        p.products[2].stock_cover = 1;
        report (p, 1, "C", { "grain", "tools", "kit" }, { 100, 0, 0, 100, 0, 0, 100, 100, 100 });
        var c = p.councils ()[0];
        c.capacity.insert ("grain", 50);
        c.capacity.insert ("tools", 50);
        near (Engine.run (reopen (p)).find ("kit").proposed, 50, 1e-8, "equal constraints");
        c.capacity.insert ("tools", 40);
        near (Engine.run (p).find ("kit").proposed, 40, 1e-8, "tighter second constraint");
        c.capacity.insert ("grain", 40);
        c.capacity.insert ("tools", 50);
        near (Engine.run (p).find ("kit").proposed, 40, 1e-8, "tighter first constraint");
    });

    Test.add_func ("/capacity-order", () => {
        var p = two ();
        var head = "council,period,product,capacity\nC,";
        PlanCsv.apply_capacity (p, PlanCsv.read_capacity (p, head + "5,grain,950\n"));
        p = reopen (p);
        var old = PlanCsv.read_capacity (p, head + "4,grain,900\n");
        assert (PlanCsv.apply_capacity (p, old) == 0 && old.problems.length == 1);
        assert (PlanCsv.apply_capacity (p, PlanCsv.read_capacity (p, head + "5,grain,950\n")) == 0);
        var conflict = PlanCsv.read_capacity (p, head + "5,grain,810\n");
        assert (PlanCsv.apply_capacity (p, conflict) == 0 && conflict.problems.length == 1);
        assert (p.councils ()[0].cap ("grain") == 950);
        assert (PlanCsv.apply_capacity (p, PlanCsv.read_capacity (p, head + "6,grain,800\n")) == 1);
        assert (p.councils ()[0].cap ("grain") == 800);
    });

    Test.add_func ("/proposal-revisions", () => {
        try {
            var plan = Example.small_economy ();
            var first = Decisions.proposal (plan, 4, "clothing");
            Decisions.exported (plan, first);
            double amount = first.amount - 5;
            Decisions.take_answer (plan, answer_from (plan, first, "Ashford", "adopted", amount), "A");
            var c = plan.councils ()[0];
            c.capacity.insert ("clothing", c.cap ("clothing") + 10);
            var next = Decisions.proposal (plan, 4, "clothing");
            Decisions.exported (plan, next);
            assert (Decisions.answers (plan, 4, "clothing").length == 0);
            Decisions.take_answer (plan, answer_from (plan, next, "Ashford", "adopted", amount), "A");
            Decisions.take_answer (plan, answer_from (plan, next, "Brook", "adopted", amount), "B");
            plan = reopen (plan);
            var r = Engine.run (plan, 4).find ("clothing");
            var f = Decisions.from_answers (plan, 4, r);
            assert (plan.answers.length == 3 && f.votes_for == 2);
            assert (Decisions.decide (plan, 4, r, f.status, f.value, "Council", f.votes_for).contains ("quorum"));
            Decisions.take_answer (plan, answer_from (plan, next, "Carrow", "adopted", amount), "C");
            f = Decisions.from_answers (plan, 4, r);
            assert (f.votes_for == 3);
            assert (Decisions.decide (plan, 4, r, f.status, f.value, "Council", f.votes_for) == null);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/circular-inputs", () => {
        foreach (double coefficient in new double[] { 0.4, 0.5, 0.6 }) {
            var p = two (new double[] { 0, 2, coefficient, 0 });
            report (p, 1, "C", GT, { 10, 10, 5, 10, 10, 5 });
            var r = Engine.run (reopen (p));
            assert (r.productive == (coefficient < 0.5));
            near (r.spectral_radius, Math.sqrt (2 * coefficient), 1e-7, "circular inputs");
        }
        // Equal diagonal entries can make the estimate converge very slowly.
        // The productivity check must still work, even with no demand.
        var slow = two (new double[] { 0.5, 1, 0, 0.5 });
        assert (Engine.run (slow).productive);
        slow.set_a (1, 1, 1.1);
        assert (!Engine.run (slow).productive);
    });

    Test.add_func ("/leontief", () => {
        var p = two ();
        var ia = Engine.identity_minus (Engine.matrix (p), 2);
        var x = Engine.solve (ia, 2, new double[] { 100, 200 });
        near (x[0], 250, 1e-6, "x0");
        near (x[1], 1000.0 / 3, 1e-6, "x1");
        var v = Engine.solve (Engine.transpose (ia, 2), 2, new double[] { 1, 2 });
        near (v[0], 1.7 / 0.6, 1e-6, "v0");
        near (v[1], 1.9 / 0.6, 1e-6, "v1");
        // the labour in final demand, counted through the labour values, is the labour of the gross output
        near (v[0] * 100 + v[1] * 200, 1 * x[0] + 2 * x[1], 1e-6, "labour");
        near (Engine.spectral_radius (Engine.matrix (p), 2), 0.5, 1e-4, "rho");
    });

    Test.add_func ("/unproductive", () => {
        var p = two (new double[] { 0.6, 0.5, 0.5, 0.6 });
        report (p, 1, "C", GT, { 10, 10, 5, 10, 10, 5 });
        var r = Engine.run (p);
        assert (!r.productive);
        near (r.spectral_radius, 1.1, 1e-3, "rho");
        assert (r.problem.contains ("can't produce a surplus"));
    });

    Test.add_func ("/final-demand", () => {
        var p = two (new double[] { 0, 0, 0, 0 });
        p.products[0].stock_cover = 0.5;
        p.settings.smoothing = 0.5;
        p.settings.correction_periods = 2;
        report (p, 1, "C", GT, { 100, 100, 50, 0, 0, 0 });
        report (p, 2, "C", GT, { 200, 200, 50, 0, 0, 0 });
        var g = Engine.run (p).products[0];
        near (g.expected_demand, 150, 1e-6, "expected");      // 0.5·200 + 0.5·100
        near (g.target_stock, 75, 1e-6, "target stock");      // half a period of it
        near (g.final_demand, 150 + (75 - 50) / 2.0, 1e-6, "final");
        near (g.turnover, 4, 1e-6, "turnover");               // 200 used from an average of 50 held
        assert (g.sig == StockSignal.RAPID);                    // against a target of 2
        near (g.gross_output, g.final_demand, 1e-6, "no inputs: the need is the demand");
    });

    Test.add_func ("/turnover", () => {
        var p = two (new double[] { 0, 0, 0, 0 });
        report (p, 1, "C", GT, { 10, 10, 100, 10, 10, 5 });
        report (p, 2, "C", GT, { 10, 10, 100, 10, 10, 5 });
        var r = Engine.run (p);
        assert (r.products[0].sig == StockSignal.LOW);          // 0.1 against a target of 2
        assert (r.products[1].sig == StockSignal.NORMAL);       // 2 against 2
    });

    Test.add_func ("/example-flags", () => {
        var plan = Example.small_economy ();
        var r = Engine.run (plan, 4);
        assert (r.productive && r.ledger_intact);
        assert (r.flags.length >= 1);
        for (int i = 0; i < r.flags.length; i++) {
            if (r.flags[i].council != "Eastvale" || r.flags[i].product != "clothing")
                error ("flagged %s / %s: %s", r.flags[i].council, r.flags[i].product, r.flags[i].why);
        }
        assert (Engine.anomalies (plan, 3).length == 0);
    });

    Test.add_func ("/capacity", () => {
        var plan = Example.small_economy ();
        var r = Engine.run (plan, 4);
        var clothing = r.find ("clothing");
        near (clothing.proposed, (double) clothing.capacity, 1e-3, "clothing at its capacity");
        assert (clothing.gross_output > clothing.proposed);
        assert (r.limited_by ("Clothing capacity"));
        assert (clothing.major);
        var steel = r.find ("steel");
        // steel isn't at its capacity: it only moves by the little less clothing's machinery needs
        assert (Math.fabs (steel.gross_output - steel.proposed) < steel.gross_output * 0.001);
        assert (!steel.major);
        assert ((double) r.labour_available >= r.labour_proposed);
    });

    Test.add_func ("/labour", () => {
        var p = two ();
        report (p, 1, "C", GT, { 100, 100, 50, 100, 100, 50 });
        var full = Engine.run (p);
        p.settings.labour_available = full.labour_required / 2;
        var half = Engine.run (p);
        assert (half.limited_by ("labour"));
        near (half.labour_proposed, full.labour_required / 2, 1e-6, "labour proposed");
        near (half.products[0].proposed, full.products[0].gross_output / 2, 1e-6, "scaled");
    });

    Test.add_func ("/ledger", () => {
        var plan = Example.small_economy ();
        assert (Ledger.verify (plan).ok);
        for (int i = 0; i < plan.reports.length; i++)
            if (plan.reports[i].council == "Dunmore" && plan.reports[i].period == 2) { plan.reports[i].lines[0].depleted += 1; break; }
        var c = Ledger.verify (plan);
        assert (!c.ok);
        assert (c.is_altered ("Dunmore", 2));
        var flags = Engine.anomalies (plan, 4);
        bool caught = false;
        for (int i = 0; i < flags.length; i++) if (flags[i].council == "Dunmore" && flags[i].why.contains ("changed since it was imported")) caught = true;
        assert (caught);

        var other = Example.small_economy ();
        other.ledger[5].council = "Somewhere else";
        assert (Ledger.verify (other).broken_at == 5);
    });

    Test.add_func ("/file", () => {
        var plan = Example.small_economy ();
        try {
            var again = Plan.from_json (plan.to_json ());
            assert (again.to_json () == plan.to_json ());
            assert (Ledger.verify (again).ok);
            near (Engine.run (again, 4).labour_required, Engine.run (plan, 4).labour_required, 1e-6, "same plan");
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/csharp-file", () => {
        // a plan the earlier (C#) Planner saved: it opens, its ledger still checks out, its decisions stand
        try {
            var source = Path.build_filename (Environment.get_variable ("PLANNER_TEST_DIR") ?? "test", "csharp.plan.json");
            var dir = DirUtils.make_tmp ("planner-migration-XXXXXX");
            var path = Path.build_filename (dir, "old.plan.json");
            string original = Crimson.Core.read_text (source);
            Crimson.Core.save_private (path, original);
            var plan = Plan.load (path);
            assert (Crimson.Core.read_text (path) == original);
            assert (plan.name == "Made by the earlier Planner");
            assert (plan.products.length == 2 && plan.a (1, 0) == 0.4);
            var c = Ledger.verify (plan);
            if (!c.ok) error ("the earlier Planner's ledger: %s", c.summary ());
            assert (plan.councils ()[0].cap ("grain") == 500 && !plan.councils ()[0].has ("tools"));
            var d = Decisions.find (plan, 1, "tools");
            assert (d.status == DecisionStatus.REJECTED && d.value == null);
            assert (plan.settings.labour_available == null);
            near ((double) Engine.last_enacted (plan, "grain", 2), 250.5, 1e-9, "the grain quota enacted");
            string snapshot = plan.to_json ();
            assert (!Exchange.plan_document (snapshot).has_member ("format"));
            plan.save (path);
            var upgraded = Crimson.Core.read_text (path);
            var header = Exchange.plan_document (upgraded);
            assert (header.get_string_member ("format") == "crimson-planner" && header.get_int_member ("version") == 1);
            var back = Plan.load (path);
            assert (back.to_json () == snapshot && Ledger.verify (back).ok);
            back.save (path);
            assert (Crimson.Core.read_text (path) == upgraded);
            FileUtils.remove (path);
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/csv", () => {
        var p = two ();
        var csv = "# a region's reports\n" + PlanCsv.REPORT_HEADER + "\n" +
                  "C,1,grain,10,8,4\nC,1,Tools,5,4,\"2\"\nNowhere,1,grain,1,1,1\nC,1,bread,1,1,1\nC,x,grain,1,1,1\nC,1,grain,1,-1,1\n";
        var r = PlanCsv.read_reports (p, csv, "region.csv");
        assert (r.reports.length == 1);
        var rep = r.reports[0];
        assert (rep.lines.length == 2);
        near (rep.line ("tools").depleted, 4, 0, "tools used");
        assert (r.problems.length == 4);
        bool nowhere = false, bread = false;
        for (int i = 0; i < r.problems.length; i++) { nowhere |= r.problems[i].contains ("Nowhere"); bread |= r.problems[i].contains ("bread"); }
        assert (nowhere && bread);
        // taken in twice: the newer replaces the older, and both are in the ledger
        Ledger.record (p, rep);
        Ledger.record (p, PlanCsv.read_reports (p, csv, "again.csv").reports[0]);
        assert (p.reports.length == 1 && p.ledger.length == 2);
        assert (Ledger.verify (p).ok);
        var written = PlanCsv.write_reports (p, p.reports);
        assert (written == PlanCsv.write_reports (p, PlanCsv.read_reports (p, written, "x").reports));
    });

    Test.add_func ("/losses", () => {
        // worked by hand: smoothing 0.5, no inputs, cover 0.5, correction over 2 periods
        var p = two (new double[] { 0, 0, 0, 0 });
        p.products[0].stock_cover = 0.5;
        p.settings.smoothing = 0.5;
        p.settings.correction_periods = 2;
        report (p, 1, "C", GT, { 100, 100, 50, 0, 0, 0 });
        report (p, 2, "C", GT, { 200, 200, 50, 0, 0, 0 });
        var before = Engine.run (p).products[0].final_demand;
        // the same periods with 10 and then 30 lost: expected losses 0.5·30 + 0.5·10 = 20, made good on top
        var q2 = two (new double[] { 0, 0, 0, 0 });
        q2.products[0].stock_cover = 0.5;
        q2.settings.smoothing = 0.5;
        q2.settings.correction_periods = 2;
        report (q2, 1, "C", GT, { 110, 100, 50, 0, 0, 0 }, { 10, 0 });
        report (q2, 2, "C", GT, { 230, 200, 50, 0, 0, 0 }, { 30, 0 });
        assert (Ledger.verify (q2).ok);
        var g = Engine.run (q2).products[0];
        near (g.lost, 30, 1e-9, "lost this period");
        near (g.expected_losses, 20, 1e-6, "expected losses");
        near (g.expected_demand, 150, 1e-6, "demand is still what was used");
        near (g.final_demand, before + 20, 1e-6, "losses made good");
        // a report with no losses hashes as version 1 did
        var plain = new Report ();
        plain.council = "C"; plain.period = 1;
        var l = new ReportLine ();
        l.product = "grain"; l.produced = 1; l.depleted = 2; l.stock = 3;
        plain.lines.add (l);
        assert (Ledger.canonical (plain) == "C\n1\ngrain,1,2,3\n");
        l.lost = 0.5;
        assert (Ledger.canonical (plain) == "C\n1\ngrain,1,2,3,0.5\n");
        // the lost column: read, written only when there are losses, and round trip
        var csv = PlanCsv.REPORT_HEADER + ",lost\nC,3,grain,10,8,4,2\nC,3,tools,5,4,2,\n";
        var rr = PlanCsv.read_reports (q2, csv, "v2.csv");
        assert (rr.problems.length == 0);
        near (rr.reports[0].line ("grain").lost, 2, 0, "lost read");
        near (rr.reports[0].line ("tools").lost, 0, 0, "empty lost cell");
        var w = PlanCsv.write_reports (q2, rr.reports);
        assert (w.has_prefix (PlanCsv.REPORT_HEADER + ",lost\n"));
        assert (!PlanCsv.write_reports (p, p.reports).contains ("lost"));
        try {
            var back = Plan.from_json (q2.to_json ());
            near (back.reports[1].line ("grain").lost, 30, 0, "lost in the file");
            assert (Ledger.verify (back).ok);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/capacity-import", () => {
        var p = two ();
        var csv = "council,period,product,capacity,basis,note\nC,4,grain,900,machines,\nC,5,Grain,950,stated,new mill\nC,5,tools,40,stated,\nC,5,bread,1,,\n";
        var cap = PlanCsv.read_capacity (p, csv);
        assert (cap.lines.length == 3 && cap.problems.length == 1);
        assert (cap.lines[1].basis == "stated" && cap.lines[1].note == "new mill");
        assert (PlanCsv.apply_capacity (p, cap) == 2);
        near (p.councils ()[0].cap ("grain"), 950, 0, "the latest period wins");
        near (p.councils ()[0].cap ("tools"), 40, 0, "tools");
        assert (PlanCsv.read_capacity (p, "council,product\n").problems[0].contains (PlanCsv.CAPACITY_HEADER));
    });

    Test.add_func ("/calendar", () => {
        var p = two ();
        assert (!p.calendar.is_set () && p.calendar.period_of ("2026-07-01") == 0);
        p.calendar.start = "2026-07-01"; p.calendar.days = 30;
        assert (p.calendar.period_of ("2026-07-01") == 1);
        assert (p.calendar.period_of ("2026-07-30") == 1);
        assert (p.calendar.period_of ("2026-07-31") == 2);
        assert (p.calendar.period_of ("2026-06-30") == 0);
        assert (p.calendar.period_start (5) == "2026-10-29");
        assert (p.calendar.period_end (5) == "2026-11-27");
        p.settings.trusted_keys.add ("ABCD");
        try {
            var back = Plan.from_json (p.to_json ());
            assert (back.calendar.start == "2026-07-01" && back.calendar.days == 30);
            assert (back.settings.trusted_keys.length == 1 && back.settings.trusted_keys[0] == "ABCD");
            assert (!two ().to_json ().contains ("calendar"));
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/decisions", () => {
        var plan = Example.small_economy ();
        var r = Engine.run (plan, 4);
        var clothing = r.find ("clothing");
        assert (Decisions.decide (plan, 4, clothing, DecisionStatus.RATIFIED, null, "Council", 1, 0).contains ("quorum"));
        assert (Decisions.decide (plan, 4, clothing, DecisionStatus.RATIFIED, null, "Council", 3, 1) == null);
        near ((double) Decisions.find (plan, 4, "clothing").value, clothing.proposed, 1e-6, "ratified");

        var steel = r.find ("steel");
        assert (Decisions.decide (plan, 4, steel, DecisionStatus.RATIFIED, null, " ").contains ("which council"));
        assert (Decisions.decide (plan, 4, steel, DecisionStatus.REJECTED, null, "Council") == null);
        near ((double) Decisions.find (plan, 4, "steel").value, (double) steel.last_enacted, 1e-6, "rejected: the last quota");
        // an amendment far from the last quota is a major shift too
        assert (Decisions.decide (plan, 4, steel, DecisionStatus.AMENDED, (double) steel.last_enacted * 2, "Council").contains ("major shift"));
    });

    // a council's signed decision back on an exported proposal: matched to it exactly, never enacted by itself, and
    // each council one vote however its members voted (the signature itself is checked in apps/exchange/test.sh)
    Test.add_func ("/council-answers", () => {
        try {
            var plan = Example.small_economy ();
            var r = Engine.run (plan, 4);
            var clothing = r.find ("clothing");
            var q = Decisions.proposal (plan, 4, "clothing");
            var ashford = answer_from (plan, q, "Ashford", "adopted", q.amount - 5);
            try { Decisions.take_answer (plan, ashford, "FPR"); error ("a decision on a proposal never sent taken in"); }
            catch (IOError.NOT_FOUND e) {}
            Decisions.exported (plan, q);
            Decisions.exported (plan, q);
            assert (plan.exports.length == 1);
            try { Decisions.take_answer (plan, ashford, ""); error ("unsigned decision taken in"); }
            catch (IOError.INVALID_DATA e) {}
            var elsewhere = answer_from (plan, q, "Ashford", "adopted", 1);
            elsewhere.recipient = "Another plan";
            try { Decisions.take_answer (plan, elsewhere, "FPR"); error ("another plan's decision taken in"); }
            catch (IOError.INVALID_DATA e) {}
            var changed = answer_from (plan, q, "Ashford", "adopted", 1);
            changed.proposed = q.amount + 1;
            try { Decisions.take_answer (plan, changed, "FPR"); error ("a different amount proposed accepted"); }
            catch (IOError.INVALID_DATA e) {}
            changed.proposed = q.amount;
            changed.unit = "kg";
            try { Decisions.take_answer (plan, changed, "FPR"); error ("a decision in a different unit accepted"); }
            catch (IOError.INVALID_DATA e) {}
            assert (plan.answers.length == 0);
            plan.settings.trusted_keys.add ("OTHER");
            try { Decisions.take_answer (plan, ashford, "FPR"); error ("untrusted key accepted"); }
            catch (IOError.PERMISSION_DENIED e) {}
            plan.settings.trusted_keys.remove_index (0);
            var a = Decisions.take_answer (plan, ashford, "FPR");
            assert (a.outcome == "adopted" && a.council == "Ashford" && plan.answers.length == 1);
            try { Decisions.take_answer (plan, ashford, "FPR"); error ("replayed decision taken in twice"); }
            catch (IOError.EXISTS e) {}
            assert (plan.answers.length == 1 && Decisions.find (plan, 4, "clothing") == null);

            // one council adopting: one vote, not its members' count; the major shift still needs the plan's quorum
            var f = Decisions.from_answers (plan, 4, clothing);
            assert (f.why_not == null && f.status == DecisionStatus.AMENDED && f.votes_for == 1);
            near (f.value, q.amount - 5, 1e-9, "the amended amount");
            assert (Decisions.decide (plan, 4, clothing, f.status, f.value, "Ashford", f.votes_for, f.votes_against, f.note).contains ("quorum"));

            // a later decision from the same council has to say it replaces the first
            var again = answer_from (plan, q, "Ashford", "adopted", q.amount);
            try { Decisions.take_answer (plan, again, "FPR"); error ("a second decision without supersedes accepted"); }
            catch (IOError.INVALID_DATA e) {}
            again.supersedes = ashford.reference ();
            Decisions.take_answer (plan, again, "FPR");
            assert (Decisions.answers (plan, 4, "clothing").length == 1);
            assert (Decisions.take_answer (plan, answer_from (plan, q, "Brook", "adopted", q.amount), "FPR2").outcome == "adopted");
            assert (Decisions.take_answer (plan, answer_from (plan, q, "Carrow", "rejected", q.amount), "FPR3").outcome == "rejected");
            f = Decisions.from_answers (plan, 4, clothing);
            assert (f.status == DecisionStatus.RATIFIED && f.votes_for == 2 && f.votes_against == 1);
            Decisions.take_answer (plan, answer_from (plan, q, "Dunmore", "adopted", q.amount), "FPR4");
            f = Decisions.from_answers (plan, 4, clothing);
            assert (f.votes_for == 3 && f.note.contains ("Carrow rejected"));
            assert (Decisions.decide (plan, 4, clothing, f.status, f.value, "Ashford, Brook, Carrow, Dunmore", f.votes_for, f.votes_against, f.note) == null);
            near ((double) Decisions.find (plan, 4, "clothing").value, q.amount, 1e-9, "recorded from the councils");

            var back = Plan.from_json (plan.to_json ());
            assert (back.exports.length == 1 && back.exports[0].reference == q.reference ());
            assert (back.answers.length == 5 && back.answers[0].superseded_by == again.reference () && back.answers[4].signer == "FPR4");
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/quotas", () => {
        var plan = Example.small_economy ();
        var q = Engine.disaggregate (plan, 3);
        var councils = plan.councils ();
        for (int pi = 0; pi < plan.products.length; pi++) {
            var id = plan.products[pi].id;
            double enacted = (double) Decisions.find (plan, 3, id).value, total = 0, first = -1;
            for (int k = 0; k < q.length; k++) if (q[k].product == id) { total += q[k].quota; if (q[k].council == councils[0].name) first = q[k].quota; }
            near (total, enacted, 1e-6, "shares add up");
            double all = 0;
            for (int c = 0; c < councils.length; c++) all += councils[c].cap (id);
            near (first, enacted * councils[0].cap (id) / all, 1e-6, "by capacity");
        }
        try {
            var dir = DirUtils.make_tmp ("planner-test-XXXXXX");
            var files = PlanCsv.export_quotas (plan, 3, dir);
            assert (files.length == 1 + councils.length);
            assert (Path.get_basename (files[0]) == "quotas-period-4.csv");
            assert (FileUtils.test (Path.build_filename (dir, "Northern Region", "quotas-period-4-Ashford.csv"), FileTest.EXISTS));
        } catch (Error e) { error ("%s", e.message); }
    });

    // How was this calculated? (trace.vala): the worked example of LOCAL-AI-PLAN.md, figures nobody gave, and the
    // example economy's sums added up again
    Test.add_func ("/explain", () => {
        var plan = new Plan ();
        plan.add_product ("Steel", "t", 1);
        var r = new PlanResult ();
        r.period = 2;
        var p = new ProductResult ();
        p.product = plan.products[0];
        p.final_demand = 100; p.intermediate_use = 20; p.gross_output = 120; p.capacity = 100; p.proposed = 90;
        r.products.add (p);
        var e = Explain.product (plan, r, p);
        var all = e.summary ();
        foreach (var want in new string[] { "It needs 120 t: 100 t for people next period and 20 t",
                                            "more than the councils can make, 100 t, so no more than that can be made.",
                                            "Planner proposes 90 t, 30 t under the need.", "That is 10 t below its capacity.",
                                            "These figures alone don't show why.", "first quota needs a quorum" })
            if (!all.contains (want)) error ("missing \"%s\" in: %s", want, all);
        // a cause is never made up: labour, transport or another input isn't named when the plan doesn't show it
        foreach (var never in new string[] { "because", "labour available", "transport" })
            if (all.contains (never)) error ("unsupported \"%s\" in: %s", never, all);
        // the plan's own limits are named, but not as this product's cause
        r.limits.add ("labour");
        all = Explain.product (plan, r, p).summary ();
        assert (all.contains ("held back by the labour available, which can lower this proposal too, but these figures don't show by how much"));
        assert (!all.contains ("don't show why"));

        // capacity and an earlier quota nobody gave stay unknown, never 0
        p.capacity = null; p.proposed = 120;
        e = Explain.product (plan, r, p);
        assert (e.step ("capacity").value == null);
        assert (e.step ("capacity").shown () == "not known");
        assert (e.step ("last_enacted").value == null && e.step ("change").value == null);
        all = e.summary ();
        assert (all.contains ("No council stated a capacity for it, so its own capacity sets no limit."));
        assert (all.contains ("Planner proposes 120 t, the whole need."));
        assert (!all.contains ("0 t below"));

        // the example economy: each step's sum adds up, and clothing is at its capacity
        var ex = Example.small_economy ();
        var res = Engine.run (ex, 4);
        for (int i = 0; i < res.products.length; i++) {
            var q = res.products[i];
            var t = Explain.product (ex, res, q);
            near ((double) t.step ("gross_output").value, (double) t.step ("final_demand").value + (double) t.step ("intermediate_use").value,
                  q.gross_output * 1e-6, q.product.id + ": need = final demand + other sectors' use");
            double sum = (double) t.step ("expected_demand").value + (double) t.step ("expected_losses").value
                       + (double) t.step ("stock_correction").value;
            var owed = t.step ("outstanding_needs");
            near ((double) t.step ("final_demand").value, double.max (0, sum) + (owed == null ? 0 : (double) owed.value), 1e-6,
                  q.product.id + ": final demand");
            near ((double) t.step ("target_stock").value, q.product.stock_cover * q.expected_demand, 1e-6, q.product.id + ": target stock");
        }
        // the period's figures are the councils' reports added up, and each report is shown
        var cl = Explain.product (ex, res, res.find ("clothing"));
        assert (cl.sources.length == res.councils_reporting.length);
        double made = 0;
        for (int i = 0; i < cl.sources.length; i++) made += cl.sources[i].produced;
        near (made, (double) cl.step ("produced").value, 1e-6, "made = the reports added up");
        assert (cl.step ("labour_scale") == null);              // labour didn't limit the example
        // the example's produce: Dunmore's 150 t still owed, carried into period 5's plan once
        var produce = Explain.product (ex, res, res.find ("produce"));
        near ((double) produce.step ("outstanding_needs").value, 150, 1e-9, "Dunmore's request");
        assert (cl.step ("outstanding_needs") == null);         // none for clothing

        // labour short: the factor the whole plan is scaled by is a step of its own
        var lp = two ();
        report (lp, 1, "C", GT, { 100, 100, 50, 100, 100, 50 });
        lp.settings.labour_available = Engine.run (lp).labour_required / 2;
        var lr = Engine.run (lp);
        var lt = Explain.product (lp, lr, lr.products[0]);
        near ((double) lt.step ("labour_scale").value, 0.5, 1e-9, "scaled to labour");
        assert (lt.step ("labour_scale").shown () == "× 0.5");
        assert (lt.summary ().contains ("held back by the labour available"));

        var clothing = cl.summary ();
        if (!clothing.contains ("at capacity")) error ("clothing: %s", clothing);
        assert (clothing.contains ("major shift") || clothing.contains ("first quota"));
    });

    Test.add_func ("/explain-locally", () => {
        var plan = new Plan ();
        plan.add_product ("Steel", "t", 1);
        var r = new PlanResult ();
        r.period = 2;
        r.limits.add ("labour");
        var p = new ProductResult ();
        p.product = plan.products[0];
        p.final_demand = 100; p.intermediate_use = 20; p.gross_output = 120; p.capacity = null; p.proposed = 90;
        r.products.add (p);
        var e = Explain.product (plan, r, p);
        assert (e.plan_short_of_labour && !e.at_own_capacity && !e.plan_held_by_other_capacity);

        // the model is given each step by ID, unknowns as null, the flags, and nothing that names anything
        var facts = Local.facts (e);
        assert (facts.get_size () == e.steps.length + 3);
        assert (facts.get_double_member ("gross_output") == 120);
        assert (facts.get_member ("capacity").is_null ());
        assert (facts.get_boolean_member ("plan_short_of_labour"));
        foreach (var m in facts.get_members ()) assert (e.step (m) != null || m.has_prefix ("at_") || m.has_prefix ("plan_"));
        var shown = Local.facts_text (e);
        assert (shown.contains ("capacity = unknown") && shown.contains ("gross_output = 120") && !shown.contains ("Steel"));

        // Planner's figures go where the model refers to them
        var ok = Local.render ("It needs {gross_output}; { proposed } is proposed. Capacity is {capacity}.", e, true);
        assert (ok.ok);
        assert (ok.references == 3);
        assert (ok.text == "It needs 120 t; 90 t is proposed. Capacity is not known.");
        // while it's written, a reference still being typed is held back
        assert (Local.render ("It needs {gross_ou", e, false).text == "It needs");
        assert (Local.render ("It needs {gross_ou", e, false).ok);
        // finished, anything else sets it aside
        string[] bad = { "It needs 120 t.", "It needs {weather}.", "It needs {gross_output", "", "  ",
                         "About {gross_output}, 3 times {capacity}." };
        foreach (var text in bad) {
            var r2 = Local.render (text, e, true);
            if (r2.ok) error ("not set aside: \"%s\"", text);
        }
        assert (Local.render ("It needs {weather}.", e, true).text == "It needs [?].");
        assert (Local.render ("It needs {weather}.", e, true).problems[0].contains ("{weather}"));

        // the pilot is for the example, unchanged, until the helper is isolated
        var example = Example.small_economy ();
        assert (Local.allowed (example, "none"));
        example.products[0].name = "Grain";
        assert (!Local.allowed (example, "none"));
        assert (!Local.allowed (plan, "none"));
        assert (Local.allowed (plan, "sandbox"));
        // and what the example is doesn't depend on when it's made or saved
        var copy = Example.small_economy ();
        var path = Path.build_filename (Environment.get_tmp_dir (), "planner-local-%u.json".printf (Random.next_int ()));
        try { copy.save (path); copy = Plan.load (path); } catch (Error err) { error ("%s", err.message); }
        FileUtils.unlink (path);
        assert (Local.allowed (copy, "none"));
    });

    Test.add_func ("/copilot", () => {
        var plan = Example.small_economy ();
        var r = Engine.run (plan);
        var c = new Copilot.Context (plan, r);
        assert (c.fits);

        // the products by reference, with their figures; the settings; never a council's name
        var products = c.facts.get_array_member ("products");
        assert (products.get_length () == plan.products.length);
        var first = products.get_object_element (0);
        assert (first.get_string_member ("ref") == "P1" && first.get_string_member ("name") == plan.products[0].name);
        assert (first.get_double_member ("stock_cover") == plan.products[0].stock_cover);
        assert (c.facts.get_object_member ("settings").get_double_member ("smoothing") == plan.settings.smoothing);
        var given = c.facts_text ();
        var councils = plan.councils ();
        for (int i = 0; i < councils.length; i++) assert (!given.contains (councils[i].name));
        foreach (var m in c.facts.get_members ())
            assert (m == "settings" || m == "products" || m == "limits" || m.has_prefix ("councils_"));

        // references read back as Planner's figures
        assert (c.shown ("P1") == plan.products[0].name);
        assert (c.shown ("P1.stock") == Engine.fmt (r.products[0].stock) + " " + plan.products[0].unit);
        assert (c.shown ("plan.turnover_band") == "±25%");
        assert (c.shown ("P99") == null && c.shown ("P1.weather") == null && c.shown ("plan.quorum") == null);
        assert (c.shown ("P01") == null && c.shown ("P0") == null);
        var answer = c.render ("{P1} has {P1.stock} left.", true);
        assert (answer.ok && answer.text == "%s has %s left.".printf (c.shown ("P1"), c.shown ("P1.stock")));
        assert (!c.render ("{P1} has 40 left.", true).ok);
        // a product's reference without its braces is read as one; an unknown one, or any other number, isn't
        answer = c.render ("P1's stock is {P1.stock}.", true);
        assert (answer.ok && answer.text == "%s's stock is %s.".printf (c.shown ("P1"), c.shown ("P1.stock")));
        assert (!c.render ("P99 is short.", true).ok && !c.render ("{P1} needs P1.5 more.", true).ok);

        // a draft that checks out is previewed on a copy, and the plan is untouched until it's applied
        string before = plan.to_json ();
        var d = Copilot.parse ("""{"suggestions": [
            {"product": "P1", "setting": "stock_cover", "to": 1.5, "why": "{P1} sells out: turnover {P1.turnover}."},
            {"product": "", "setting": "correction_periods", "to": 3, "why": "Gaps are made up over {plan.correction_periods}."},
            {"product": "P2", "setting": "capacity", "to": 10, "why": "More."},
            {"product": "P9", "setting": "stock_cover", "to": 1, "why": "x"},
            {"product": "P2", "setting": "stock_cover", "to": 40, "why": "x"},
            {"product": "P2", "setting": "stock_cover", "to": %s, "why": "x"},
            {"product": "P1", "setting": "stock_cover", "to": 2, "why": "again"},
            {"product": "P2", "setting": "smoothing", "to": 0.7, "why": "x"},
            {"product": "P3", "setting": "stock_cover", "to": 0.9, "why": "Hold 3 periods."},
            {"product": "", "setting": "smoothing", "to": 0.9, "why": ""},
            {"product": "", "setting": "turnover_band", "to": "wide", "why": "x"}
        ]}""".printf (Engine.fixed (plan.products[1].stock_cover, 6)), c);
        assert (plan.to_json () == before);
        if (d.changes.length != 2) error ("kept %d: %s", d.changes.length, string.joinv (" | ", d.set_aside.data));
        assert (d.set_aside.length == 9);
        var more = d.changes[0];
        assert (more.product_id == plan.products[0].id && more.from == plan.products[0].stock_cover && more.to == 1.5);
        assert (more.title () == "Hold more %s in stock".printf (plan.products[0].name));
        assert (more.why.contains (plan.products[0].name) && !more.why.contains ("{"));
        assert (more.effects.length > 0);
        var mine = more.effects[0];
        assert (mine.product == plan.products[0].name && mine.after > mine.before);
        assert (d.changes[1].title () == "Make up stock gaps more slowly");
        assert (d.set_aside[0].contains ("may not change"));

        // applied, the plan changes as the preview said; undone, it's as it was
        assert (more.apply (plan));
        assert (plan.products[0].stock_cover == 1.5);
        assert (near_enough (Engine.run (plan).products[0].proposed, mine.after));
        assert (c.stale (plan));
        assert (!more.apply (plan));
        assert (more.undo (plan));
        assert (plan.to_json () == before);
        // a change drafted from a value that has since moved isn't applied
        plan.products[0].stock_cover = 0.9;
        assert (!more.apply (plan));
        plan.products[0].stock_cover = more.from;

        foreach (var bad in new string[] { "", "not json", "[1]", "{\"changes\": []}" }) {
            var nothing = Copilot.parse (bad, c);
            assert (nothing.changes.length == 0 && nothing.set_aside.length == 1);
        }
        assert (Copilot.parse ("{\"suggestions\": []}", c).set_aside.length == 0);

        // a conversation carries the model's own words, references unread, and only so many turns
        var talk = new Copilot.Conversation ();
        talk.add ("What needs attention?", "{P1} does.");
        talk.add ("And then?", " ");
        assert (talk.length == 1);
        var turn = talk.to_array ().get_object_element (0);
        assert (turn.get_string_member ("question") == "What needs attention?" && turn.get_string_member ("answer") == "{P1} does.");
        for (int i = 0; i < 30; i++) talk.add ("Question %d".printf (i), "x");
        assert (talk.length == Copilot.Conversation.MAX_TURNS);
        var kept = talk.to_array ();
        assert (kept.get_object_element (kept.get_length () - 1).get_string_member ("question") == "Question 29");

        // the note to the councils: Planner's figures in it, what it's about and who drafted it around it
        var note = Copilot.briefing (c.render ("{P1} is proposed at {P1.proposed}.\n\nWhy isn't shown.", true).text, plan, r.period, "Test 1B");
        assert (note.has_prefix ("%s, period %d: a note".printf (plan.name, r.period)) && note.contains (c.shown ("P1.proposed")));
        assert (note.contains ("Drafted with Test 1B") && note.contains ("The councils decide") && !note.contains ("{"));
        assert (plan.to_json () == before);

        // a plan too big for the copilot says so
        var big = new Plan ();
        for (int i = 0; i < Copilot.MAX_PRODUCTS + 1; i++) big.add_product ("P%d".printf (i), "t", 1);
        assert (!new Copilot.Context (big, Engine.run (big)).fits);
    });

    Test.add_func ("/needs", () => {
        var plan = ashford_plan ();
        take_report (plan, "council,period,product,produced,depleted,stock,lost\nAshford,1,steel,80,60,35,5\n");
        // 1,000 asked for, 700 delivered: 300 outstanding, however often it's taken in
        string file = "council,period,request,product,unit,amount,due,delivered,cancelled\nAshford,1,R-2026-001,steel,t,1000,2,700,0\n";
        var first = Needs.read (plan, file, "needs.csv");
        assert (first.added.length == 1 && first.problems.length == 0);
        Needs.apply (plan, first);
        var n = Needs.find (plan, "Ashford", "R-2026-001");
        near (n.outstanding (1), 300, 1e-9, "1,000 − 700");
        double base_demand = Engine.run (plan).products[0].final_demand - 300;
        near (Engine.run (plan).products[0].needs, 300, 1e-9, "added once");
        var again = Needs.read (plan, file, "needs.csv");
        assert (again.duplicates.length == 1 && again.changes == 0);
        Needs.apply (plan, again);
        near (Engine.run (plan).products[0].final_demand, base_demand + 300, 1e-9, "not 1,300");
        // the explanation has a step for it, and adds it once
        var r = Engine.run (plan);
        var e = Explain.product (plan, r, r.products[0]);
        near ((double) e.step ("outstanding_needs").value, 300, 1e-9, "the step");
        assert (e.step ("final_demand").how.contains ("+ outstanding needs"));
        // confirmed as part of the usual use: not added again
        n.in_forecast = true;
        near (Engine.run (plan).products[0].needs, 0, 1e-9, "in the forecast");
        n.in_forecast = false;
        // not due by the period planned: not yet
        var later = Needs.read (plan, "council,period,request,product,unit,amount,due,delivered,cancelled\nAshford,1,R-2026-002,steel,t,50,9,0,0\n", "x");
        Needs.apply (plan, later);
        near (Engine.run (plan).products[0].needs, 300, 1e-9, "due later");

        // what isn't taken in, and why
        string bad = "council,period,request,product,unit,amount,due,delivered,cancelled,kind\n"
            + "Nowhere,1,R-9,steel,t,1,2,0,0,\n"              // no such council
            + "Ashford,1,R-10,glass,t,1,2,0,0,\n"             // no such product
            + "Ashford,1,R-11,steel,kg,1000,2,0,0,\n"         // the wrong unit
            + "Ashford,1,R-12,steel,t,10,2,8,5,\n"            // more delivered and cancelled than asked for
            + "Ashford,1,R-13,steel,t,0,2,0,0,\n"             // nothing asked for
            + "Ashford,1,R-14,steel,t,5,2,0,0,whim\n"         // not a kind of need
            + "Ashford,1,R-2026-001,steel,t,1200,2,700,0,\n"  // the terms changed
            + "Ashford,1,R-2026-001,steel,t,1000,2,750,0,\n"  // twice in a file
            + ",1,,steel,t,5,2,0,0,\n";                       // no reference
        var refused = Needs.read (plan, bad, "bad.csv");
        if (refused.problems.length != 9 || refused.changes != 0) error ("%s", string.joinv (" | ", refused.problems.data));
        assert (refused.problems[2].contains ("kg") && refused.problems[2].contains ("Convert"));
        // the same period with different figures, and running totals going down, are left for a person to correct
        var differ = Needs.read (plan, "council,period,request,product,unit,amount,due,delivered,cancelled\nAshford,1,R-2026-001,steel,t,1000,2,650,0\n", "x");
        assert (differ.problems.length == 1 && differ.problems[0].contains ("by hand"));
        take_report (plan, "council,period,product,produced,depleted,stock,lost\nAshford,2,steel,80,60,35,0\n");
        var down = Needs.read (plan, "council,period,request,product,unit,amount,due,delivered,cancelled\nAshford,2,R-2026-001,steel,t,1000,2,600,0\n", "x");
        assert (down.problems.length == 1 && down.problems[0].contains ("never fall"));
        // an older snapshot than the one held is obsolete
        Needs.apply (plan, Needs.read (plan, "council,period,request,product,unit,amount,due,delivered,cancelled\nAshford,2,R-2026-001,steel,t,1000,2,900,0\n", "x"));
        var old = Needs.read (plan, "council,period,request,product,unit,amount,due,delivered,cancelled\nAshford,1,R-2026-001,steel,t,1000,2,700,0\n", "x");
        assert (old.duplicates.length == 1);
        near (n.outstanding (2), 100, 1e-9, "brought up to date");
        near (n.outstanding (1), 300, 1e-9, "period 1 still as it was");

        // a reference is the council's own: another council's R-2026-001 is another need
        var other = new Council ();
        other.name = "Brightwater";
        plan.regions[0].councils.add (other);
        var theirs = Needs.read (plan, "council,period,request,product,unit,amount,due,delivered,cancelled\nBrightwater,2,R-2026-001,steel,t,40,3,0,0\nBrightwater,2,R-2026-001,steel,t,40,3,0,0\n", "brightwater.csv");
        assert (theirs.added.length == 1 && theirs.problems.length == 0 && theirs.duplicates.length == 1);
        assert (Needs.apply (plan, theirs) == 1 && Needs.apply (plan, theirs) == 0);
        assert (Needs.find (plan, "Brightwater", "R-2026-001").amount == 40 && Needs.find (plan, "Ashford", "R-2026-001").amount == 1000);
        // kept in the plan file
        var copy = reopen (plan);
        var cn = Needs.find (copy, "Ashford", "R-2026-001");
        assert (cn != null && cn.updates.length == 2 && cn.amount == 1000 && cn.due == 2 && cn.updates[1].source == "x");
        near (Engine.run (copy, 2).products[0].needs, Engine.run (plan, 2).products[0].needs, 1e-9, "the same after reopening");
    });

    // PLANNING-SUITE.md's Ashford acceptance exercise, Planner's part: steel, in tonnes, over periods 1 to 3
    Test.add_func ("/ashford", () => {
        var plan = ashford_plan ();
        // 1–2. Resources' report: made 80, used 20 as an input (not here: an input is no final use), handed out 60,
        // lost 5, closing stock 35 (the 10 reserved is still physical stock)
        take_report (plan, "council,period,product,produced,depleted,stock,lost\nAshford,1,steel,80,60,35,5\n");
        var r1 = Engine.run (plan, 1).products[0];
        near (r1.depleted, 60, 1e-9, "final use is what was handed out");
        near (r1.stock, 35, 1e-9, "physical stock");
        near (r1.expected_demand, 60, 1e-9, "no reservation counted as a second withdrawal");
        near (r1.expected_losses, 5, 1e-9, "losses on their own");

        // 3. the next period: 75 t required against 60 t delivered leaves 15 t, carried once
        take_report (plan, "council,period,product,produced,depleted,stock,lost\nAshford,2,steel,70,65,40,0\n");
        string needs = "council,period,request,product,unit,amount,due,delivered,cancelled,kind\nAshford,2,R-2026-004,steel,t,75,2,60,0,essential\n";
        Needs.apply (plan, Needs.read (plan, needs, "ashford-period-2.needs.csv"));
        var r2 = Engine.run (plan, 2);
        near (r2.products[0].needs, 15, 1e-9, "15 t outstanding");
        double demand = r2.products[0].final_demand;
        Needs.apply (plan, Needs.read (plan, needs, "ashford-period-2.needs.csv"));       // a duplicate import
        near (Engine.run (plan, 2).products[0].final_demand, demand, 1e-9, "carried once");
        var unit = Needs.read (plan, needs.replace (",t,75", ",kg,75000").replace ("R-2026-004", "R-2026-005"), "x");
        assert (unit.changes == 0 && unit.problems.length == 1);                          // a conflicting unit
        assert (r2.products[0].capacity == null);                                         // a missing capacity report: unknown, not 0
        var review2 = Results.period (plan, 2);
        near (review2.rows[0].outstanding, 15, 1e-9, "owed at the end of period 2");
        assert (review2.essential_short.length == 1 && review2.essential_short[0].has_prefix ("R-2026-004: 15 t of Steel"));
        assert (review2.rows[0].capacity == null && review2.rows[0].capacity_gap () == 0);
        assert (review2.rows[0].made_share () == null);                                   // no quota: no share

        // 4. a controlled proposal of 90 t, amended by the council to 85 t; then a capacity of 80 t
        var controlled = new ProductResult ();
        controlled.product = plan.products[0];
        controlled.proposed = 90;
        controlled.major = false;
        assert (Decisions.decide (plan, 2, controlled, DecisionStatus.AMENDED, 85, "Ashford", 3, 0) == null);
        plan.council_named ("Ashford").capacity.insert ("steel", 80);
        take_report (plan, "council,period,product,produced,depleted,stock,lost\nAshford,3,steel,78,70,48,0\n");
        Needs.apply (plan, Needs.read (plan, needs.replace ("Ashford,2,", "Ashford,3,").replace (",60,0,", ",75,0,"), "ashford-period-3.needs.csv"));
        var review3 = Results.period (plan, 3);
        var row = review3.rows[0];
        near ((double) row.quota, 85, 1e-9, "the amended quota stood in period 3");
        assert (row.quota_how == "Amended in period 2.");
        near (row.capacity_gap (), 5, 1e-9, "5 t above capacity");
        near ((double) row.made_share (), 78.0 / 85, 1e-9, "made against the quota");
        near (row.delivered, 15, 1e-9, "the last 15 t delivered in period 3");
        assert (row.outstanding == 0 && review3.essential_short.length == 0);
        // the gap is shown, and the decision isn't rewritten
        near ((double) Decisions.find (plan, 2, "steel").value, 85, 1e-9, "the decision stands");

        // 5. reopened, everything is as it was; a cancellation closes what's left
        var copy = reopen (plan);
        var again = Results.period (copy, 3).rows[0];
        near ((double) again.quota, 85, 1e-9, "after reopening");
        near (again.capacity_gap (), 5, 1e-9, "after reopening");
        near (Results.period (copy, 2).rows[0].outstanding, 15, 1e-9, "period 2 unchanged");
        Needs.apply (copy, Needs.read (copy, "council,period,request,product,unit,amount,due,delivered,cancelled\nAshford,3,R-2026-006,steel,t,20,3,5,0\n", "x"));
        near (Results.period (copy, 3).rows[0].outstanding, 15, 1e-9, "15 t still owed on the new request");
        Needs.apply (copy, Needs.read (copy, "council,period,request,product,unit,amount,due,delivered,cancelled\nAshford,4,R-2026-006,steel,t,20,3,5,15\n", "x"));
        assert (Needs.find (copy, "Ashford", "R-2026-006").outstanding (4) == 0);
        assert (Ledger.verify (copy).ok);
    });

    Test.add_func ("/closing", () => {
        try { closing (); } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/variances", () => {
        try { variances (); } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/words", () => {
        assert (Engine.fmt (12345.6) == "12,346");
        assert (Engine.fmt (12.34) == "12.3");
        assert (Engine.fmt (1.005) == "1" || Engine.fmt (1.005) == "1.01");
        assert (Engine.fmt (double.INFINITY) == "∞");
        assert (Engine.signed_percent (0.125) == "+12.5%" && Engine.signed_percent (-0.03) == "-3%" && Engine.signed_percent (0.00001) == "0%");
        assert (Ledger.r (5200.5) == "5200.5" && Ledger.r (100) == "100" && Ledger.r (0.1) == "0.1" && Ledger.r (1e16) == "1E+16");
    });

    return Test.run ();
}
