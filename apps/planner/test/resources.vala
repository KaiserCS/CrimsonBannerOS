// SPDX-License-Identifier: GPL-3.0-or-later
// Resources to Planner and back: Ashford follows Planner's example plan, closes its period 5, and Planner takes in the
// report (version 2, with losses) and the capacity, its ledger still holding; then Planner's quotas go back to Ashford.
// Built only where apps/resources is beside apps/planner (meson.build).

int failures = 0;

void check (bool ok, string what) {
    if (!ok) { failures++; printerr ("FAIL: %s\n", what); }
}

int main () {
    var plan = Planner.Example.small_economy ();
    var x = Resources.Example.ashford ();
    try {
        var dir = DirUtils.make_tmp ("plan-catalogue-XXXXXX");
        var path = Path.build_filename (dir, "example.plan.json");
        plan.save (path);
        var document = Crimson.Core.read_text (path);
        FileUtils.remove (path);
        DirUtils.remove (dir);
        string untouched = x.to_json ();
        foreach (var bad in new string[] {
            """{"format":"crimson-planner","version":2,"products":[{"id":"a","name":"A"}]}""",
            """{"format":"crimson-council","products":[{"id":"a","name":"A"}]}""",
            """{"format":"crimson-planner","products":[]}""", """{"products":null}""", "{}"
        }) {
            try { Planner.Plan.from_json (bad); check (false, "Planner accepted an incompatible file"); }
            catch (Crimson.Core.DocumentError e) {}
            try { Resources.follow_plan (x, bad, "other"); check (false, "Resources accepted an incompatible file"); }
            catch (Resources.StoreError e) {}
            check (x.to_json () == untouched, "an incompatible plan leaves Resources unchanged");
        }
        var words = Resources.follow_plan (x, document, "example.plan.json", "2026-12-16");
        check (x.region == "Northern Region" && x.plan_products.length == plan.products.length, "Ashford follows the plan: " + words);
        for (int i = 0; i < x.periods.length; i++) {
            var p = x.periods[i];
            check (plan.calendar.period_of (p.start) == p.number && plan.calendar.period_of (p.end) == p.number, "the same calendar, period %d".printf (p.number));
        }

        var c = Resources.close_period (x, 5, "", "2026-12-16");
        var rep = Planner.PlanCsv.read_reports (plan, c.report, Resources.report_file (x, c));
        check (rep.problems.length == 0, "the report reads: " + (rep.problems.length > 0 ? rep.problems[0] : ""));
        check (rep.reports.length == 1 && rep.reports[0].council == "Ashford" && rep.reports[0].period == 5, "Ashford's period 5");
        check (rep.reports[0].lines.length == plan.products.length, "a line for every product");
        int before = plan.ledger.length;
        Planner.Ledger.record (plan, rep.reports[0]);
        check (plan.ledger.length == before + 1 && Planner.Ledger.verify (plan).ok, "recorded, and the ledger holds");
        // period 4, closed earlier, had clothing lost to a leak: sent again, it replaces the report Planner had
        var four = Planner.PlanCsv.read_reports (plan, x.closing (4).report, "ashford-period-4.report.csv");
        check (four.problems.length == 0 && four.reports[0].line ("clothing").lost > 0, "period 4, with its losses");
        Planner.Ledger.record (plan, four.reports[0]);
        check (Planner.Ledger.verify (plan).ok, "the ledger holds with a version 2 report in it");
        var r = Planner.Engine.run (plan, 5);
        check (r.productive && r.find ("clothing").expected_losses > 0, "the plan worked out, expecting losses");

        var cap = Planner.PlanCsv.read_capacity (plan, c.capacity);
        check (cap.problems.length == 0 && cap.lines.length == 5, "the capacity reads");
        Planner.PlanCsv.apply_capacity (plan, cap);
        check (plan.council_named ("Ashford").cap ("steel") == 760, "Ashford's stated steel capacity is in the plan");

        var folder = DirUtils.make_tmp ("quotas-XXXXXX");
        var files = Planner.PlanCsv.export_quotas (plan, 3, folder);
        string all;
        FileUtils.get_contents (files[0], out all);
        var source = Path.get_basename (files[0]);
        int period = Resources.quota_period_from_name (source);
        check (period == 4, "the shares decided in period 3 apply in period 4");
        var q = Resources.read_quotas (x, all, period, source);
        if (q.problems.length > 0) printerr ("  %s\n", q.problems[0]);
        check (q.problems.length == 0 && q.lines.length > 0 && q.others > 0, "Planner's quotas back in Ashford, the other councils' left out");
        for (int i = 0; i < files.length; i++) FileUtils.remove (files[i]);
        foreach (var region in new string[] { "Northern Region", "Southern Region" }) DirUtils.remove (Path.build_filename (folder, region));
        DirUtils.remove (folder);
    } catch (Error e) {
        failures++;
        printerr ("FAIL: %s\n", e.message);
    }
    if (failures > 0) { printerr ("%d failed\n", failures); return 1; }
    print ("Resources to Planner and back: passed\n");
    return 0;
}
