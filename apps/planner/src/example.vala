// SPDX-License-Identifier: GPL-3.0-or-later
// A small made-up economy to try Planner with: five sectors, two regions of three councils, four periods of reports
// (the last with one council's figures out of line, to show a recount), and the third period's quotas ratified.
// The figures are invented; only their shape is meant to be realistic.
namespace Planner {

namespace Example {

    private int seed;

    /// The same simple generator as before, so the example comes out the same.
    private double rnd () {
        uint32 s = (uint32) seed * 1103515245u + 12345u;
        seed = (int) (s & 0x7fffffffu);
        return seed / (double) 0x7fffffff;
    }

    /// Rounded half to even, as .NET's Math.Round is.
    private double round (double v) { return Math.rint (v); }
    private double round1 (double v) { return Math.rint (v * 10) / 10; }

    private string day (int days) {
        return new DateTime.utc (2026, 7, 1, 9, 0, 0).add_days (days).format ("%Y-%m-%dT%H:%M:%SZ");
    }

    public Plan small_economy () {
        var plan = new Plan ();
        plan.name = "Example: a small economy";
        plan.calendar.start = "2026-07-01";        // thirty-day periods, as Resources' Ashford keeps them
        plan.calendar.days = 30;
        var produce = plan.add_product ("Produce", "t", 20);
        var power = plan.add_product ("Electricity", "MWh", 5);
        var steel = plan.add_product ("Steel", "t", 15);
        var machines = plan.add_product ("Machinery", "units", 400);
        var clothing = plan.add_product ("Clothing", "thousand garments", 300);
        produce.stock_cover = 0.3; power.stock_cover = 0.05; steel.stock_cover = 0.5; machines.stock_cover = 0.6; clothing.stock_cover = 0.5;

        // what one unit of the column's product uses up of the row's
        Product[] of =   { produce, produce, power, power, power, power, power, steel, steel, machines, machines, machines, machines, machines, clothing };
        Product[] into = { produce, clothing, produce, power, steel, machines, clothing, machines, power, produce, power, steel, machines, clothing, clothing };
        double[] amount = { 0.05, 0.20, 0.10, 0.05, 0.50, 2.0, 0.30, 1.50, 0.002, 0.002, 0.001, 0.01, 0.02, 0.005, 0.01 };
        for (int k = 0; k < amount.length; k++) plan.set_a (plan.index_of (of[k].id), plan.index_of (into[k].id), amount[k]);

        // councils, with what each can make in a period
        string[] regions = { "Northern Region", "Southern Region" };
        string[,] names = { { "Ashford", "Brightwater", "Cedar Falls" }, { "Dunmore", "Eastvale", "Fairhaven" } };
        string[] ids = { produce.id, power.id, steel.id, machines.id, clothing.id };
        double[] base_cap = { 9000, 30000, 3000, 450, 160 };
        seed = 7;
        for (int r = 0; r < 2; r++) {
            var region = new Region ();
            region.name = regions[r];
            for (int c = 0; c < 3; c++) {
                var council = new Council ();
                council.name = names[r, c];
                for (int k = 0; k < ids.length; k++) council.capacity.insert (ids[k], round (base_cap[k] * (0.7 + 0.6 * rnd ())));
                region.councils.add (council);
            }
            plan.regions.add (region);
        }

        // four periods of reports: what people took, what was made, what's left in stock
        double[] demand = { 5200, 14000, 600, 120, 95 };
        double[] stock_share = { 0.30, 0.05, 0.50, 1.10, 0.25 };
        var stocks = new HashTable<string, double?> (str_hash, str_equal);
        var councils = plan.councils ();
        for (int period = 1; period <= 4; period++)
            for (int ci = 0; ci < councils.length; ci++) {
                var c = councils[ci];
                var report = new Report ();
                report.council = c.name; report.period = period; report.imported = day (30 * period); report.source = "example";
                for (int pi = 0; pi < plan.products.length; pi++) {
                    var p = plan.products[pi];
                    double total = 0;
                    for (int k = 0; k < councils.length; k++) total += councils[k].cap (p.id);
                    double share = c.cap (p.id) / total;
                    double used = demand[pi] * 6 * share * (1 + 0.03 * period) * (0.94 + 0.12 * rnd ());
                    if (period == 4 && c.name == "Eastvale" && p.id == clothing.id) used *= 4;     // out of line: a recount
                    var key = c.name + "\n" + p.id;
                    double before = stocks.contains (key) ? (double) stocks.get (key) : used * stock_share[pi];
                    double made = used * (0.95 + 0.1 * rnd ());
                    double after = double.max (0, before + made - used);
                    stocks.insert (key, after);
                    var l = new ReportLine ();
                    l.product = p.id; l.produced = round1 (made); l.depleted = round1 (used); l.stock = round1 (after);
                    report.lines.add (l);
                }
                Ledger.record (plan, report);
            }

        // the third period's quotas, ratified by the regional councils
        var third = Engine.run (plan, 3);
        for (int i = 0; i < third.products.length; i++)
            Decisions.decide (plan, 3, third.products[i], DecisionStatus.RATIFIED, null, "Joint regional councils", 5, 1);
        for (int i = 0; i < plan.decisions.length; i++) plan.decisions[i].when = day (100);

        // labour there is: a little more than the fourth period's plan needs
        var fourth = Engine.run (plan, 4);
        plan.settings.labour_available = Math.rint (fourth.labour_required * 1.06 / 1000) * 1000;
        return plan;
    }
}

}
