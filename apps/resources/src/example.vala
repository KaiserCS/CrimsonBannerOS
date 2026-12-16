// SPDX-License-Identifier: GPL-3.0-or-later
// Ashford, from Planner's example economy (apps/planner/src/example.vala): its five products linked by Planner's ids,
// the things its workplaces use, and five and a half periods of movements: a mistake put right, losses, a stocktake's
// differences, diesel below its floor and seed potatoes running short. The figures are invented; only their shape is
// meant to be realistic.
namespace Resources {

namespace Example {

    private int seed;

    private double rnd () {
        uint32 s = (uint32) seed * 1103515245u + 12345u;
        seed = (int) (s & 0x7fffffffu);
        return seed / (double) 0x7fffffff;
    }

    private double about (double v) { return v * (0.94 + 0.12 * rnd ()); }
    private double r0 (double v) { return Math.rint (v); }
    private double r1 (double v) { return Math.rint (v * 10) / 10; }

    private Store s;

    private void go (string date, string kind, Item it, double quantity, Place? from, Place? to, Place? workplace = null,
                     string purpose = "", string handler = "Logistics team", string note = "") {
        if (quantity <= 0) return;
        var e = new Entry ();
        e.date = date; e.kind = kind; e.item = it.id; e.quantity = quantity;
        e.from = from != null ? from.id : ""; e.to = to != null ? to.id : "";
        e.workplace = workplace != null ? workplace.id : ""; e.purpose = purpose; e.handler = handler; e.note = note;
        try { s.record (e); } catch (StoreError err) { warning ("example: %s %s on %s: %s", e.kind, it.name, date, err.message); }
    }

    /// As much as asked, but never more than there is.
    private double upto (double want, Item it, Place at) { return double.min (want, s.on_hand (it.id, at.id)); }

    public Store ashford () {
        s = new Store ("Ashford");
        s.region = "Northern Region";
        s.handlers = new GenericArray<string> ();
        s.handlers.add ("Logistics team");
        s.handlers.add ("Main store");
        s.handlers.add (DEFAULT_HANDLER);
        try {
            s.set_calendar ("2026-07-01", 30, 6);
            var store = s.add_place ("Main store", "store");
            var north = s.add_place ("North warehouse", "warehouse");
            var farms = s.add_place ("Ashford farms", "workplace");
            var power = s.add_place ("Power station", "workplace");
            var works = s.add_place ("Steelworks", "workplace");
            var shop = s.add_place ("Machine shop", "workplace");
            var garments = s.add_place ("Garment workshop", "workplace");
            var canteen = s.add_place ("Canteen", "canteen");

            // Planner's products, by Planner's ids, holding Planner's stock cover
            var produce = s.add_item ("Produce", "t", "goods", "produce", 0.3);
            var electricity = s.add_item ("Electricity", "MWh", "goods", "electricity", 0.05);
            var steel = s.add_item ("Steel", "t", "goods", "steel", 0.5);
            var machinery = s.add_item ("Machinery", "units", "goods", "machinery", 0.6);
            var clothing = s.add_item ("Clothing", "thousand garments", "goods", "clothing", 0.5);
            // what the workplaces use, not in the plan
            var ore = s.add_item ("Iron ore", "t", "material", "", 0.5);
            var fabric = s.add_item ("Cotton fabric", "m", "material", "", 1);
            var seed_potatoes = s.add_item ("Seed potatoes", "t", "material", "", 2);
            var diesel = s.add_item ("Diesel", "l", "consumable", "", 0, 3000);
            var oil = s.add_item ("Lubricating oil", "l", "consumable", "", 0, 200);
            var thread = s.add_item ("Sewing thread", "spools", "consumable", "", 1);
            var bearings = s.add_item ("Spare bearings", "units", "part", "", 0, 20);
            bearings.notes = "6204 sealed bearings, for the machine shop's lathes and the garment workshop's frames.";

            seed = 11;
            for (int p = 1; p <= 6; p++) {
                var start = s.period (p).start;
                int weeks = p < 6 ? 4 : 3;      // the last period up to 14 December
                if (p == 1) {
                    go (start, "received", diesel, 12000, null, store, null, "", "Main store", "Opening stock, brought in from the old depot");
                    go (start, "received", seed_potatoes, 40, null, north, null, "", "Logistics team", "From the regional seed bank");
                    go (start, "received", bearings, 60, null, store, null, "", "Main store");
                    go (start, "received", fabric, 30000, null, store, null, "", "Logistics team", "From Eastvale council");
                }
                if (p % 2 == 1) {
                    go (add_days (start, 1), "received", thread, 400, null, store, null, "", "Main store");
                    if (p > 1) go (add_days (start, 1), "received", fabric, 6000, null, store, null, "", "Logistics team", "From Eastvale council");
                }
                go (add_days (start, 1), "received", oil, 400, null, store, null, "", "Main store");
                go (add_days (start, 4), "used", seed_potatoes, 6, north, null, farms);
                // the lathes' bearings, changed in turn at their upkeep
                go (add_days (start, 12), "used", bearings, 2, store, null, shop, p % 2 == 1 ? "Lathe 1" : "Lathe 2", "Main store",
                    "Upkeep of %s: bearings changed, slides oiled".printf (p % 2 == 1 ? "Lathe 1" : "Lathe 2"));

                for (int w = 0; w < weeks; w++) {
                    var d = add_days (start, p < 6 ? 2 + 7 * w : 1 + 5 * w);
                    var d2 = add_days (d, 1);
                    // farms: produce into the warehouse, handed out to the district, some through the canteen
                    go (d, "made", produce, r0 (about (1300)), null, north, farms);
                    go (d2, "handed-out", produce, upto (r0 (about (1150)), produce, north), north, null, null, "the district's shops");
                    if (w % 2 == 1) {
                        go (d2, "moved", produce, 120, north, store, null, "", "Logistics team");
                        go (add_days (d2, 1), "handed-out", produce, upto (r0 (about (110)), produce, store), store, null, canteen, "", "Main store");
                    }
                    // power: made and handed out to the grid
                    var mwh = r0 (about (3500));
                    go (d, "made", electricity, mwh, null, power, power);
                    go (d, "handed-out", electricity, upto (r0 (mwh * (0.97 + 0.03 * rnd ())), electricity, power), power, null, null, "the grid");
                    // steel from ore; some used by the machine shop, the rest handed out
                    go (d, "received", ore, r0 (about (300)), null, north, null, "", "Logistics team", "From the Northern Region's mines");
                    go (d2, "used", ore, upto (r0 (about (290)), ore, north), north, null, works);
                    go (d2, "made", steel, r0 (about (172)), null, store, works);
                    go (add_days (d2, 1), "used", steel, upto (r0 (about (60)), steel, store), store, null, shop, "", "Main store");
                    go (add_days (d2, 2), "handed-out", steel, upto (r0 (about (85)), steel, store), store, null, null, "builders' yards", "Main store");
                    // machinery and clothing
                    go (d2, "made", machinery, r0 (about (34)), null, store, shop);
                    go (add_days (d2, 2), "handed-out", machinery, upto (r0 (about (30)), machinery, store), store, null, null, "farms and workshops", "Main store");
                    go (d2, "made", clothing, r1 (about (26.5)), null, store, garments);
                    go (add_days (d2, 2), "handed-out", clothing, upto (r1 (about (24)), clothing, store), store, null, null, "the district's shops", "Main store");
                    go (d2, "used", fabric, upto (r0 (about (900)), fabric, store), store, null, garments, "", "Main store");
                    go (d2, "used", thread, upto (r0 (about (40)), thread, store), store, null, garments, "", "Main store");
                    go (d2, "used", oil, upto (r0 (about (90)), oil, store), store, null, shop, "", "Main store");
                    // diesel for the farms' machines
                    go (d, "received", diesel, 4000, null, store, null, "", "Main store");
                    go (d2, "used", diesel, upto (r0 (about (4150)), diesel, store), store, null, farms);
                }

                if (p == 2) {
                    go (add_days (start, 20), "lost", produce, 35, north, null, null, "", "Logistics team", "Spoilt in the August heat: the warehouse's cooling failed");
                    go (add_days (start, 22), "sent", steel, 80, store, null, null, "Brightwater council", "Main store");
                }
                if (p == 4) go (add_days (start, 15), "lost", clothing, 0.4, store, null, null, "", "Main store", "Water damage from a leak in the store's roof");
                if (p == 5) {
                    // a mistake put right: ore recorded as steel
                    var day = add_days (start, 18);
                    go (day, "received", steel, 400, null, store, null, "", "Logistics team", "From the Northern Region's mines");
                    int wrong = s.movements.length;
                    try { s.reverse (wrong, "It was iron ore, not steel: recorded again as ore", "Logistics team", day); }
                    catch (StoreError err) { warning ("example: %s", err.message); }
                    go (day, "received", ore, 400, null, north, null, "", "Logistics team", "From the Northern Region's mines");
                    // the stocktake's differences
                    var counted = add_days (start, 27);
                    go (counted, "counted", bearings, 3, store, null, null, "", "Main store", "3 fewer on the shelf than recorded");
                    go (counted, "counted", thread, 12, null, store, null, "", "Main store", "A box of 12 found behind the fabric");
                }
            }
            // the first delivery against the bearings request (add_requests), agreed in November
            go ("2026-12-01", "received", bearings, 20, null, store, null, "R-2026-001", "Main store", "The first delivery; the rest promised for January");
            // diesel ends below its floor: 2,100 l
            go ("2026-12-14", "used", diesel, s.on_hand (diesel.id, store.id) - 2100, store, null, farms, "", "Logistics team", "Ploughing before the frost");
        } catch (StoreError e) {
            warning ("example: %s", e.message);
        }
        return in_date_order (s);
    }

    /// The same movements recorded again in the order of their dates (the loop above writes a week's at once), so the
    /// ledger reads as a storekeeper would have kept it.
    private Store in_date_order (Store first) {
        Store again;
        try { again = Store.from_json (first.to_json ()); } catch (Error e) { return first; }
        again.movements = new GenericArray<Movement> ();
        var order = new GenericArray<Movement> ();
        for (int i = 0; i < first.movements.length; i++) order.add (first.movements[i]);
        order.sort ((a, b) => a.date != b.date ? strcmp (a.date, b.date) : a.number - b.number);
        var renumbered = new HashTable<int, int> (direct_hash, direct_equal);
        for (int i = 0; i < order.length; i++) {
            var m = order[i];
            try {
                if (m.reverses > 0) {
                    renumbered.insert (m.number, again.reverse (renumbered.get (m.reverses), m.note, m.handler, m.date).number);
                    continue;
                }
                var e = new Entry ();
                e.date = m.date; e.kind = m.kind; e.item = m.item; e.quantity = m.quantity; e.from = m.from; e.to = m.to;
                e.workplace = m.workplace; e.purpose = m.purpose; e.handler = m.handler; e.note = m.note;
                renumbered.insert (m.number, again.record (e).number);
            } catch (StoreError err) {
                warning ("example, in date order: %s %s on %s: %s", m.kind, first.item_name (m.item), m.date, err.message);
            }
        }
        // the stocktakes: one in period 3 that found everything as recorded, and period 5's, whose two differences
        // are the `counted` movements above
        var stores = new GenericArray<string> ();
        stores.add (again.places[0].id);
        stores.add (again.places[1].id);
        add_stocktake (again, "2026-09-24", stores);
        add_stocktake (again, "2026-11-25", stores);
        try { add_equipment (again); } catch (StoreError e) { warning ("example equipment: %s", e.message); }
        try { add_periods (again); } catch (StoreError e) { warning ("example periods: %s", e.message); }
        try { add_requests (again); } catch (Error e) { warning ("example requests: %s", e.message); }
        return again;
    }

    /// Planner's example plan followed (its products and calendar), periods 1 to 4 closed the day after each ended
    /// (period 5 is ready to close), and Planner's quotas for period 6 taken in. Nothing is written or signed.
    private void add_periods (Store st) throws StoreError {
        string[,] products = { { "produce", "Produce", "t" }, { "electricity", "Electricity", "MWh" }, { "steel", "Steel", "t" },
                               { "machinery", "Machinery", "units" }, { "clothing", "Clothing", "thousand garments" } };
        for (int i = 0; i < 5; i++) {
            var p = new PlanProduct ();
            p.id = products[i, 0]; p.name = products[i, 1]; p.unit = products[i, 2];
            p.cover = named (st, p.name).cover;
            st.plan_products.add (p);
        }
        st.plan_file = "Example: a small economy";
        for (int n = 1; n <= 4; n++) close_period (st, n, "Logistics team", add_days (st.period (n).end, 1));
        var csv = "region,council,product,unit,quota\n" +
                  "Northern Region,Ashford,Produce,t,4620\n" +
                  "Northern Region,Ashford,Electricity,MWh,15400\n" +
                  "Northern Region,Ashford,Steel,t,610\n" +
                  "Northern Region,Ashford,Machinery,units,124\n" +
                  "Northern Region,Ashford,Clothing,thousand garments,98\n" +
                  "Northern Region,Brightwater,Produce,t,3900\n";
        take_quotas (st, read_quotas (st, csv, 6, "quotas-period-6.csv"));
    }

    /// Three requests to Ashford's Council: spare bearings agreed, amended to 30 of the 40 asked, with 20 come in;
    /// a gearbox for the rolling mill, sent and waiting; and seed potatoes, asked today and not sent. The decision is
    /// taken in through the same path as a signed one, with no signature: the example signs nothing.
    private void add_requests (Store st) throws Error {
        var shop = st.places[5].id;
        var works = st.places[4].id;
        var bearings = named (st, "Spare bearings");
        var gearbox = st.add_item ("Rolling mill gearbox", "units", "part", "", 0);
        var seed = named (st, "Seed potatoes");

        var b = ask_for (st, bearings.id, 40, "2026-11-30", shop, "The lathes and spinning frames wear through them faster since the second shift started", "2026-11-03");
        var x = request_record (st, b);
        request_sent (st, b, x, "2026-11-03");
        var d = new Exchange.Decision ();
        d.issuer = st.council; d.answers = Exchange.Decision.RESOURCES; d.recipient = st.council; d.proposal = x.reference ();
        d.motion = "P-2026-014"; d.decision_id = "D-2026-009"; d.period = x.period; d.item = bearings.id; d.name = bearings.name;
        d.unit = bearings.unit; d.outcome = "adopted"; d.amount = 30; d.proposed = 40; d.how = "vote"; d.rules_version = 1;
        d.date = "2026-11-10";
        take_request_decision (st, d, "example: not signed");
        // its first 20 came in on 1 December (recorded with the other movements, in date order)

        var g = ask_for (st, gearbox.id, 1, "2027-01-15", works, "The rolling mill's gearbox cracked; the mill is out of service until it's replaced", "2026-12-03");
        request_sent (st, g, request_record (st, g), "2026-12-03");

        ask_for (st, seed.id, 30, "2027-02-15", st.places[2].id, "Seed for the spring planting: the stock runs out before February", "2026-12-14");
    }

    private Item named (Store st, string name) {
        for (int i = 0; i < st.items.length; i++) if (st.items[i].name == name) return st.items[i];
        return st.items[0];
    }

    private void done (Machine m, string date, string what, double hours = -1) {
        var e = new ServiceEntry ();
        e.date = date; e.kind = "upkeep"; e.what = what; e.hours = hours;
        m.log.add (e);
        m.last_upkeep = date;
    }

    /// The workplaces' machines, the council's capacity statements, and the state they're in by mid-December: upkeep
    /// due on a turbine and a spinning frame, a spinning frame needing repair, and a rolling mill out of service.
    private void add_equipment (Store st) throws StoreError {
        var store = st.places[0].id; var farms = st.places[2].id; var power = st.places[3].id; var works = st.places[4].id;
        var shop = st.places[5].id; var garments = st.places[6].id;
        var produce = named (st, "Produce").id; var electricity = named (st, "Electricity").id; var steel = named (st, "Steel").id;
        var machinery = named (st, "Machinery").id; var clothing = named (st, "Clothing").id;

        var h1 = add_machine (st, "Harvester 1", farms, "Combine harvester", produce, 2700, 60, 0, 2);
        done (h1, "2026-11-02", "Blades sharpened, belts and filters changed");
        var h2 = add_machine (st, "Harvester 2", farms, "Combine harvester", produce, 2700, 60, 0, 2);
        done (h2, "2026-11-20", "Blades sharpened, belts and filters changed");
        var t1 = add_machine (st, "Turbine 1", power, "Steam turbine", electricity, 8000, 0, 2000, 3, 10400);
        done (t1, "2026-10-12", "Bearings inspected, oil changed", 10400);
        record_reading (st, t1, 12360, "2026-12-14");
        var t2 = add_machine (st, "Turbine 2", power, "Steam turbine", electricity, 8000, 0, 2000, 3, 9800);
        done (t2, "2026-09-28", "Bearings inspected, oil changed", 9800);
        record_reading (st, t2, 11850, "2026-12-14");
        var furnace = add_machine (st, "Blast furnace", works, "Furnace", steel, 520, 90, 0, 4);
        done (furnace, "2026-10-05", "Lining patched, tuyeres checked");
        var mill = add_machine (st, "Rolling mill 2", works, "Rolling mill", steel, 260, 60, 0, 2);
        done (mill, "2026-10-20", "Rolls dressed, gearbox oil changed");
        var lathes = new Machine[] {
            add_machine (st, "Lathe 1", shop, "Lathe", machinery, 70, 60, 0, 1),
            add_machine (st, "Lathe 2", shop, "Lathe", machinery, 70, 60, 0, 1)
        };
        // their upkeep's parts are the bearings in the ledger
        for (int i = 0; i < st.movements.length; i++) {
            var m = st.movements[i];
            if (m.kind != "used" || !m.purpose.has_prefix ("Lathe ")) continue;
            var lathe = lathes[m.purpose == "Lathe 1" ? 0 : 1];
            done (lathe, m.date, "Bearings changed, slides oiled");
            lathe.log[lathe.log.length - 1].parts.add (m.number);
        }
        var f1 = add_machine (st, "Spinning frame 1", garments, "Spinning frame", clothing, 55, 60, 0, 1);
        done (f1, "2026-11-30", "Spindles cleaned, drafting rollers set");
        var f2 = add_machine (st, "Spinning frame 2", garments, "Spinning frame", clothing, 55, 60, 0, 1);
        done (f2, "2026-10-16", "Spindles cleaned, drafting rollers set");
        var forklift = add_machine (st, "Forklift", store, "Forklift truck", "", 0, 30);
        done (forklift, "2026-11-20", "Brakes and forks checked, battery topped up");

        // what the council states it can make, from period 1 (the harvest, not the harvesters, sets produce)
        state_capacity (st, "produce", 1, 5000, "The fields set it: the harvesters could take in more than they grow", "2026-07-01");
        state_capacity (st, "electricity", 1, 15000, "", "2026-07-01");
        state_capacity (st, "steel", 1, 760, "", "2026-07-01");
        state_capacity (st, "machinery", 1, 136, "", "2026-07-01");
        state_capacity (st, "clothing", 1, 105, "", "2026-07-01");

        set_condition (st, f1, "repair", "2026-12-09", "A broken spindle: running, but slower");
        set_condition (st, mill, "out", "2026-12-02", "Gearbox cracked; a new one is asked for");
    }

    private void add_stocktake (Store st, string date, GenericArray<string> places) {
        var t = new Stocktake ();
        t.date = date;
        t.places = places;
        t.lines = count_sheet (st, places, date).length;
        t.handler = "Main store";
        for (int i = 0; i < st.movements.length; i++) {
            var m = st.movements[i];
            if (m.kind != "counted" || m.date != date) continue;
            t.differences++;
            if (t.first == 0) t.first = m.number;
            t.last = m.number;
        }
        st.stocktakes.add (t);
    }
}

}
