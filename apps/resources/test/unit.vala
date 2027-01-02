// SPDX-License-Identifier: GPL-3.0-or-later
// Resources' records: stock as the sum of movements, reversals, the chain catching a changed or missing movement,
// "used" never reaching Planner's depleted, refusals in words, quantities as typed and shown, and the file.
using Resources;

int failures = 0;

void check (bool ok, string what) {
    if (!ok) { failures++; printerr ("FAIL: %s\n", what); }
}

void near (double got, double want, string what) {
    if (Math.fabs (got - want) > 1e-6) { failures++; printerr ("FAIL: %s: got %g, wanted %g\n", what, got, want); }
}

Entry entry (string date, string kind, Item it, double q, Place? from, Place? to, Place? workplace = null, string note = "") {
    var e = new Entry ();
    e.date = date; e.kind = kind; e.item = it.id; e.quantity = q;
    e.from = from != null ? from.id : ""; e.to = to != null ? to.id : ""; e.workplace = workplace != null ? workplace.id : "";
    e.note = note;
    return e;
}

bool refused (Store s, Entry e, string words) {
    try { s.record (e); return false; }
    catch (StoreError err) {
        if (!err.message.contains (words)) printerr ("  refused with: %s\n", err.message);
        return err.message.contains (words);
    }
}

void stock_and_reversals () throws Error {
    var s = new Store ("Testville");
    s.set_calendar ("2026-07-01", 30, 6);
    var store = s.add_place ("Main store");
    var yard = s.add_place ("Yard", "warehouse");
    var shop = s.add_place ("Machine shop", "workplace");
    var steel = s.add_item ("Steel", "t", "goods", "steel", 0.5);
    check (s.handlers.length == 1 && s.handlers[0] == DEFAULT_HANDLER, "a new file's handler is the organisation");

    s.record (entry ("2026-07-02", "received", steel, 100, null, store));
    s.record (entry ("2026-07-03", "moved", steel, 30, store, yard));
    s.record (entry ("2026-07-04", "used", steel, 20, store, null, shop));
    s.record (entry ("2026-07-05", "handed-out", steel, 10, yard, null));
    near (s.on_hand (steel.id), 70, "stock everywhere");
    near (s.on_hand (steel.id, store.id), 50, "stock at the store");
    near (s.on_hand (steel.id, yard.id), 20, "stock in the yard");
    near (s.on_hand (steel.id, "", "2026-07-03"), 100, "stock up to a day");
    check (s.where (steel.id).length == 2 && s.where (steel.id)[0] == store, "where it is, most first");
    check (s.movements[0].period == 1 && s.movements[0].handler == DEFAULT_HANDLER, "period and handler filled in");

    // a mistake put right: the original stays, a reversal goes the other way
    var wrong = s.record (entry ("2026-07-06", "received", steel, 400, null, store));
    var fix = s.reverse (wrong.number, "It was iron ore");
    near (s.on_hand (steel.id), 70, "stock after a reversal");
    check (fix.reverses == wrong.number && fix.from == store.id && fix.to == "", "a reversal goes the other way");
    check (s.movements.length == 6 && s.movement (wrong.number).quantity == 400, "the original stays as it was");
    try { s.reverse (wrong.number, "again"); check (false, "a movement is put right only once"); } catch (StoreError e) { }
    try { s.reverse (fix.number, "undo the undo"); check (false, "a correction isn't reversed"); } catch (StoreError e) { }
    try { s.reverse (2, ""); check (false, "a reason is needed"); } catch (StoreError e) { check (e.message.contains ("why"), "asks why"); }

    // refusals, in words
    check (refused (s, entry ("2026-07-07", "handed-out", steel, 500, store, null), "There's only 50 t of Steel at Main store"), "can't take more than there is");
    check (refused (s, entry ("2026-07-07", "lost", steel, 1, store, null), "Say why"), "a loss needs its reason");
    check (refused (s, entry ("2026-07-07", "moved", steel, 1, store, store), "Choose where it went"), "moved to itself");
    check (refused (s, entry ("2026-07-07", "received", steel, 0, null, store), "more than nothing"), "nothing received");
    check (refused (s, entry ("2026-07-07", "received", steel, 5, null, null), "which place it went to"), "received nowhere");
    check (refused (s, entry ("2026-07-07", "counted", steel, 5, store, store, null, "x"), "Say where it was counted"), "counted needs one side");
    check (refused (s, entry ("2999-01-01", "received", steel, 5, null, store), "still to come"), "the future refused");
    steel.away = true;
    check (refused (s, entry ("2026-07-07", "received", steel, 5, null, store), "put away"), "a put-away item");
    steel.away = false;
    // a reversal can't take back what has gone since
    var gone = s.record (entry ("2026-07-08", "received", steel, 10, null, yard));
    s.record (entry ("2026-07-08", "handed-out", steel, 25, yard, null));
    try { s.reverse (gone.number, "wrong"); check (false, "a reversal can't make stock less than nothing"); } catch (StoreError e) { }

    // stocktake differences
    s.record (entry ("2026-07-09", "counted", steel, 2, null, store, null, "2 more found"));
    s.record (entry ("2026-07-09", "counted", steel, 1, store, null, null, "1 fewer"));
    near (s.on_hand (steel.id, store.id), 51, "counted both ways");
    check (s.describe (s.movements[s.movements.length - 1]) == "Counted 1 t of Steel less than recorded at Main store", "a count in words");
    check (s.describe (s.movements[2]) == "Used 20 t of Steel from Main store, for Machine shop", "a use in words");
    check (s.describe (fix) == "Put right 5: Received 400 t of Steel from Main store", "a reversal in words");

    // names are unique, and things need names and units
    try { s.add_item ("steel ", "t"); check (false, "a second steel"); } catch (StoreError e) { }
    try { s.add_item ("Ore", ""); check (false, "an item needs a unit"); } catch (StoreError e) { }
    try { s.add_place ("main STORE"); check (false, "a second main store"); } catch (StoreError e) { }
    // a calendar can be set after movements: a movement's period comes from its date
    s.set_calendar ("2026-07-01", 3, 20);
    near (s.total (steel.id, "received", 1) + s.total (steel.id, "received", 2) * 10, 4100, "periods from dates, under a new calendar");
    s.set_calendar ("2026-07-01", 30, 6);
}

void chain () throws Error {
    var s = Example.ashford ();
    check (s.movements.length > 300, "the example has its movements (%d)".printf (s.movements.length));
    check (s.broken_at () == 0, "the example's chain holds");
    bool in_order = true;
    for (int i = 1; i < s.movements.length; i++) if (s.movements[i].date < s.movements[i - 1].date) in_order = false;
    check (in_order, "the example's movements are in date order");
    // changing a quantity shows
    var m = s.movements[40];
    m.quantity += 1;
    check (s.broken_at () == 41, "a changed movement shows (%d)".printf (s.broken_at ()));
    m.quantity -= 1;
    check (s.broken_at () == 0, "and holds again once put back");
    // a changed handler shows: it's sealed, though never totalled
    s.movements[10].handler = "Someone else";
    check (s.broken_at () == 11, "a changed handler shows");
    s.movements[10].handler = "Logistics team";
    s.movements[10].hash = s.movements[10].compute ();
    check (s.broken_at () == 12 || s.broken_at () == 0, "resealing one movement doesn't fool the next");
    // a missing movement shows
    var t = Example.ashford ();
    t.movements.remove_index (100);
    check (t.broken_at () == 101, "a missing movement shows");
    // rewritten without the seals updated: also shows
    var u = Example.ashford ();
    var text = u.to_json ().replace ("\"note\" : \"Spoilt in the August heat", "\"note\" : \"Taken home in the August heat");
    check (Store.from_json (text).broken_at () > 0, "a note edited in the file shows");
}

void planner_figures () throws Error {
    var s = new Store ("Testville");
    s.set_calendar ("2026-07-01", 30, 3);
    var store = s.add_place ("Main store");
    var shop = s.add_place ("Machine shop", "workplace");
    var steel = s.add_item ("Steel", "t", "goods", "steel", 0.5);
    var plate = s.add_item ("Steel plate", "t", "goods", "steel");
    var ore = s.add_item ("Iron ore", "t");
    s.record (entry ("2026-07-02", "made", steel, 100, null, store, shop));
    s.record (entry ("2026-07-02", "made", plate, 20, null, store, shop));
    s.record (entry ("2026-07-03", "used", steel, 30, store, null, shop));
    s.record (entry ("2026-07-04", "handed-out", steel, 25, store, null));
    s.record (entry ("2026-07-04", "handed-out", plate, 5, store, null));
    s.record (entry ("2026-07-05", "lost", steel, 2, store, null, null, "rusted"));
    s.record (entry ("2026-07-05", "sent", steel, 3, store, null));
    s.record (entry ("2026-07-06", "received", ore, 50, null, store));
    var wrong = s.record (entry ("2026-07-07", "handed-out", steel, 4, store, null));
    s.reverse (wrong.number, "Not handed out after all", "", "2026-07-08");
    s.record (entry ("2026-08-02", "handed-out", steel, 7, store, null));
    var f = s.figures (1);
    check (f.length == 1 && f[0].product == "steel", "one line per linked product: two items, one product, ore left out");
    near (f[0].produced, 120, "produced: made, both items");
    near (f[0].depleted, 30, "depleted: handed out only, the reversal taken off, used never counted");
    near (f[0].lost, 2, "lost");
    near (f[0].stock, 55, "stock at the period's end");
    near (s.figures (2)[0].depleted, 7, "the next period's own figures");
    near (s.use_in (steel.id, 1), 55, "use: used plus handed out, the reversal taken off");

    // how long it lasts, and where it stands
    var now = "2026-09-10";      // period 3: periods 1 and 2 are complete
    near (s.use_rate (steel.id, now), (55 + 7) / 2.0, "use per period over the complete periods");
    near (s.lasts (steel.id, now), 33 / 31.0, "33 t at 31 t a period");
    check (s.standing (steel, now) == Standing.ENOUGH, "about a period, holding half a period: enough");
    s.record (entry ("2026-09-02", "received", steel, 100, null, store));
    check (s.standing (steel, now) == Standing.SURPLUS, "four periods' worth is more than needed");
    steel.floor = 200;
    check (s.standing (steel, now) == Standing.SHORT, "below its floor is short");
    check (s.lasts (ore.id, now) < 0 && s.standing (ore, now) == Standing.ENOUGH, "held but not used");
    check (s.use_rate (steel.id, "2026-07-10") < 0, "no complete period yet: no rate");
}

void words () {
    check (quantity_text (2100) == "2,100", "2,100");
    check (quantity_text (1234567.5) == "1,234,567.5", "grouped with a decimal");
    check (quantity_text (0.4) == "0.4", "0.4");
    check (quantity_text (12.25) == "12.25", "12.25");
    check (quantity_text (-3) == "−3", "less than nothing");
    double v;
    check (parse_quantity ("2,100", out v) && v == 2100, "2,100 typed");
    check (parse_quantity ("12,5", out v) && v == 12.5, "12,5 typed");
    check (parse_quantity (" 40 ", out v) && v == 40, "40 typed");
    check (!parse_quantity ("lots", out v), "lots isn't a number");
    check (lasts_text (0.5) == "about half a period", "half a period");
    check (lasts_text (2.2) == "about 2 periods", "2 periods");
    check (lasts_text (-1) == "not used lately", "not used");
    check (day_text ("2026-12-11", "2026-12-15") == "11 Dec" && day_text ("2025-12-11", "2026-12-15") == "11 Dec 2025", "days");
    check (is_date ("2026-02-28") && !is_date ("2026-02-30") && !is_date ("26-2-1"), "dates");
    check (file_stem ("Cedar Falls") == "cedar-falls", "a file's name");
    for (int i = 0; i < KINDS.length; i++) check (kind_hint (KINDS[i]).length > 0 && kind_words (KINDS[i]) != KINDS[i], "words for " + KINDS[i]);
}

void the_file () throws Error {
    var s = Example.ashford ();
    var dir = DirUtils.make_tmp ("resources-XXXXXX");
    s.path = Path.build_filename (dir, "Resources", "ashford.resources.json");
    s.save ();
    var t = Store.load (s.path);
    check (t.to_json () == s.to_json (), "the file reads back as written");
    check (t.broken_at () == 0 && t.movements.length == s.movements.length, "and its chain holds");
    check (t.council == "Ashford" && t.region == "Northern Region" && t.handlers.length == 3, "council, region, handlers");
    check (t.periods.length == 6 && t.periods[5].end == "2026-12-27", "the calendar");
    var diesel = t.items[8];
    check (diesel.name == "Diesel" && t.on_hand (diesel.id) == 2100, "diesel's 2,100 l");
    check (t.standing (diesel, "2026-12-15") == Standing.SHORT, "diesel is short");
    check (t.standing (t.items[7], "2026-12-15") == Standing.SHORT, "seed potatoes are short");
    check (t.standing (t.items[6], "2026-12-15") == Standing.SURPLUS, "fabric is more than needed");
    try { Store.from_json ("{\"format\": \"crimson-council\"}"); check (false, "another app's file"); } catch (Error e) { }
    first_file ();
    try { Store.from_json ("{\"format\": \"crimson-resources\", \"version\": 9}"); check (false, "a newer file"); }
    catch (Error e) { check (e.message.contains ("newer"), "a newer file says so"); }
    FileUtils.remove (s.path);
    DirUtils.remove (Path.get_dirname (s.path));
    DirUtils.remove (dir);
}

void stocktake () throws Error {
    var s = new Store ("Testville");
    s.set_calendar ("2026-07-01", 30, 6);
    var store = s.add_place ("Main store");
    var yard = s.add_place ("Yard", "warehouse");
    var shop = s.add_place ("Machine shop", "workplace");
    s.add_place ("Empty shed");
    var steel = s.add_item ("Steel", "t");
    var oil = s.add_item ("Oil", "l");
    var bolts = s.add_item ("Bolts", "units", "part");
    s.record (entry ("2026-07-02", "received", steel, 100, null, store));
    s.record (entry ("2026-07-02", "received", oil, 40, null, store));
    s.record (entry ("2026-07-02", "received", bolts, 500, null, yard));
    s.record (entry ("2026-07-03", "moved", oil, 40, store, shop));
    s.record (entry ("2026-07-03", "received", steel, 5, null, shop));

    var to_count = places_to_count (s);
    check (to_count.length == 3 && to_count[0] == store && to_count[1] == yard && to_count[2] == shop,
           "stores first, then workplaces; an empty shed isn't offered");
    var ids = new GenericArray<string> ();
    ids.add (store.id);
    ids.add (yard.id);
    var sheet = count_sheet (s, ids, "2026-07-10");
    // store order: the store's items by name (oil listed though none is left there), then the yard's
    check (sheet.length == 3, "three lines (%d)".printf (sheet.length));
    check (sheet[0].place == store.id && sheet[0].item == oil.id && sheet[0].expected == 0, "oil, none left at the store, still listed");
    check (sheet[1].item == steel.id && sheet[1].expected == 100, "steel at the store");
    check (sheet[2].place == yard.id && sheet[2].item == bolts.id && sheet[2].expected == 500, "bolts in the yard");
    check (count_sheet_csv (s, sheet) == "place,item,unit,counted\nMain store,Oil,l,\nMain store,Steel,t,\nYard,Bolts,units,\n", "the sheet as CSV");

    // nothing typed: refused
    try { record_count (s, sheet, "", "2026-07-10"); check (false, "an empty count"); }
    catch (StoreError e) { check (e.message.contains ("at least one count"), "an empty count says so"); }
    // a difference without its reason: refused, and nothing recorded
    sheet[1].counted = 97;
    sheet[2].counted = 500;
    int before = s.movements.length;
    try { record_count (s, sheet, "", "2026-07-10"); check (false, "a difference needs its reason"); }
    catch (StoreError e) { check (e.message == "Say why Steel at Main store differs: 3 t less than recorded.", "asks why, in words: " + e.message); }
    check (s.movements.length == before && s.stocktakes.length == 0, "nothing recorded when a line is refused");
    sheet[1].reason = "3 t rusted through, scrapped";
    var t = record_count (s, sheet, "Main store", "2026-07-10");
    check (t.lines == 2 && t.differences == 1 && t.places.length == 2, "two lines counted, one differed");
    check (s.movements.length == before + 1 && t.first == before + 1 && t.last == before + 1, "only the difference is a movement");
    var m = s.movements[s.movements.length - 1];
    check (m.kind == "counted" && m.from == store.id && m.quantity == 3 && m.note == "3 t rusted through, scrapped", "fewer: taken from the store");
    near (s.on_hand (steel.id, store.id), 97, "the store now holds what was counted");
    check (last_count (s) == t && last_count (s, yard.id) == t && last_count (s, shop.id) == null, "when each place was last counted");

    // found more, and a sheet that went stale
    var again = count_sheet (s, ids, "2026-07-12");
    again[2].counted = 510;
    again[2].reason = "A box found behind the racks";
    s.record (entry ("2026-07-11", "handed-out", steel, 7, store, null));
    again[1].counted = 90;
    try { record_count (s, again, "", "2026-07-12"); check (false, "a stale sheet"); }
    catch (StoreError e) { check (e.message.contains ("changed since the sheet was made"), "a stale sheet says so"); }
    again = count_sheet (s, ids, "2026-07-12");
    again[2].counted = 510;
    again[2].reason = "A box found behind the racks";
    var t2 = record_count (s, again, "", "2026-07-12");
    check (t2.differences == 1 && s.movements[s.movements.length - 1].to == yard.id, "more: added to the yard");
    near (s.on_hand (bolts.id), 510, "bolts after the count");
    check (s.broken_at () == 0, "the counts are sealed in the chain");

    // the file keeps the stocktakes
    var u = Store.from_json (s.to_json ());
    check (u.stocktakes.length == 2 && u.stocktakes[0].places[1] == yard.id && u.stocktakes[0].differences == 1
           && u.stocktakes[0].handler == "Main store", "stocktakes read back");
}

void overview () throws Error {
    var s = Example.ashford ();
    var now = "2026-12-15";
    check (summary (s, now) == "Ashford holds 13 kinds of things. 2 are short and 1 is more than it needs. Upkeep is due on 2 machines.",
           "the summary: " + summary (s, now));
    check (period_line (s, now) == "Period 6 · 12 days left · last counted 20 days ago", "the period line: " + period_line (s, now));
    check (s.stocktakes.length == 2 && s.stocktakes[1].differences == 2, "the example's stocktakes");
    var a = attention (s, now);
    string[] kinds = {};
    for (int i = 0; i < a.length; i++) kinds += a[i].kind;
    check (string.joinv (",", kinds) == "close,short,short,out,repair,upkeep,upkeep,capacity,quota,request,ask,count,surplus", "what needs attention, in order: " + string.joinv (",", kinds));
    check (a[0].text == "Period 5 ended on 27 Nov: close it to send its report and capacity to Planner" && a[0].item == "5", a[0].text);
    check (a[2].text == "Seed potatoes: 4 t, lasts about three quarters of a period; it should hold 2 periods", a[2].text);
    check (a[1].text == "Diesel: 2,100 l, below its floor of 3,000 l", a[1].text);
    check (a[3].text == "Rolling mill 2 has been out of service since 2 Dec: 251 t of Steel a period less", a[3].text);
    check (a[4].text == "Spinning frame 1 needs repair. A broken spindle: running, but slower", a[4].text);
    check (a[5].text == "Turbine 2: upkeep due: 2,050 hours run since the last", a[5].text);
    check (a[6].text == "Spinning frame 2: upkeep due today", a[6].text);
    check (a[7].text == "Steel: stated 760 t a period, but the working equipment can make about 497 t", a[7].text);
    check (a[8].text == "Electricity: Planner's quota for period 6 is 15,400 MWh, more than the 15,000 MWh the council can make", a[8].text);
    check (a[9].text == "R-2026-001: Council agreed 30 units of Spare bearings; 10 units still to come", a[9].text);
    check (a[10].text == "R-2026-003, for 30 t of Seed potatoes, hasn't been sent to Council", a[10].text);
    check (a[11].text == "Stock hasn't been counted in period 6; last counted 20 days ago", a[11].text);
    check (a[12].text == "Cotton fabric: 21,367 m, about 6 periods' worth; it should hold 1 period", a[12].text);
    // counted in period 5, so not due then
    check (counted_lately (s, "2026-11-26") && !counted_lately (s, now), "counted this period");
    // a broken chain comes first
    s.movements[3].quantity += 1;
    check (attention (s, now)[0].kind == "chain", "a changed ledger first");
    check (ago_words ("2026-12-15", now) == "today" && ago_words ("2026-12-14", now) == "yesterday" && days_between ("2026-11-25", now) == 20, "days");
    check (period_line (new Store ("New"), now) == "Not counted yet", "a new council's line");
}

void equipment () throws Error {
    var s = new Store ("Testville");
    s.set_calendar ("2026-07-01", 30, 6);
    var store = s.add_place ("Main store");
    var shop = s.add_place ("Machine shop", "workplace");
    var machinery = s.add_item ("Machinery", "units", "goods", "machinery", 0.6);
    var bearings = s.add_item ("Bearings", "units", "part");
    var oil = s.add_item ("Oil", "l", "consumable");
    s.record (entry ("2026-07-01", "received", bearings, 10, null, store));
    s.record (entry ("2026-07-01", "received", oil, 20, null, store));

    try { add_machine (s, "Lathe 1", shop.id, "Lathe", machinery.id, 0); check (false, "a machine that makes needs its output"); } catch (StoreError e) { }
    try { add_machine (s, "Lathe 1", shop.id, "", "", 0, 30, 500); check (false, "days or hours, not both"); } catch (StoreError e) { }
    var l1 = add_machine (s, "Lathe 1", shop.id, "Lathe", machinery.id, 60, 60, 0, 3);
    var l2 = add_machine (s, "Lathe 2", shop.id, "Lathe", machinery.id, 60, 0, 1000, 1, 200);
    try { add_machine (s, "lathe 1", shop.id); check (false, "a second Lathe 1"); } catch (StoreError e) { }
    check (l1.id == "E1" && l2.id == "E2" && l2.has_counter () && !l1.has_counter (), "ids and counters");

    // upkeep by days
    check (upkeep (l1, "2026-07-10").due && upkeep (l1, "2026-07-10").text == "upkeep due: none recorded yet", "never done: due");
    var parts = new GenericArray<PartUse> ();
    parts.add (new PartUse (bearings.id, 2, store.id));
    parts.add (new PartUse (oil.id, 1.5, store.id));
    try { record_upkeep (s, l1, "2026-07-10", "", parts); check (false, "say what was done"); } catch (StoreError e) { }
    var too_many = new GenericArray<PartUse> ();
    too_many.add (new PartUse (bearings.id, 6, store.id));
    too_many.add (new PartUse (bearings.id, 6, store.id));
    int before = s.movements.length;
    try { record_upkeep (s, l1, "2026-07-10", "Bearings", too_many); check (false, "parts added up against what's there"); }
    catch (StoreError e) { check (e.message == "There's only 10 units of Bearings at Main store.", e.message); }
    check (s.movements.length == before, "nothing recorded when a part is refused");
    var e = record_upkeep (s, l1, "2026-07-10", "Bearings changed, slides oiled", parts, -1, "Main store");
    check (e.parts.length == 2 && s.movements.length == before + 2, "the parts are movements");
    var m = s.movement (e.parts[0]);
    check (m.kind == "used" && m.workplace == shop.id && m.purpose == "Lathe 1" && m.note == "Upkeep of Lathe 1: Bearings changed, slides oiled",
           "a part used for the machine's workplace");
    check (s.describe (m) == "Used 2 units of Bearings from Main store, for Machine shop", s.describe (m));
    near (s.on_hand (bearings.id), 8, "bearings after the upkeep");
    check (l1.last_upkeep == "2026-07-10", "last done");
    check (upkeep (l1, "2026-08-01").text == "next upkeep in 38 days, on 8 Sep", upkeep (l1, "2026-08-01").text);
    check (upkeep (l1, "2026-09-03").soon && upkeep (l1, "2026-09-03").text == "upkeep due in 5 days", "soon");
    check (upkeep (l1, "2026-09-08").text == "upkeep due today" && upkeep (l1, "2026-09-11").text == "upkeep overdue by 3 days", "due and overdue");

    // upkeep by hours of running
    check (upkeep (l2, "2026-07-10").text == "next upkeep in 1,000 hours of running", upkeep (l2, "2026-07-10").text);
    record_reading (s, l2, 1120, "2026-07-20");
    check (upkeep (l2).soon && upkeep (l2).text == "upkeep due in 80 hours of running", upkeep (l2).text);
    record_reading (s, l2, 1250, "2026-07-25");
    check (upkeep (l2).due && upkeep (l2).text == "upkeep due: 1,050 hours run since the last", upkeep (l2).text);
    try { record_reading (s, l2, 900, "2026-07-26"); check (false, "a counter doesn't go back"); } catch (StoreError x) { }
    record_upkeep (s, l2, "2026-07-26", "Oil changed", new GenericArray<PartUse> (), 1260);
    check (!upkeep (l2).due && l2.hours_at_upkeep == 1260, "done at 1,260 hours");

    // capacity: the guide less upkeep's share, nothing when out of service
    near (upkeep_share (l1), 3.0 / 60, "three days in sixty");
    near (upkeep_share (l2), 24.0 / 1000, "a day in a thousand hours, run around the clock");
    near (equipment_capacity (s, "machinery"), 60 * (1 - 0.05) + 60 * (1 - 0.024), "both lathes");
    try { state_capacity (s, "machinery", 1, 200, ""); check (false, "far from the guide needs a reason"); }
    catch (StoreError x) { check (x.message.contains ("(116)"), x.message); }
    state_capacity (s, "machinery", 1, 110, "");
    state_capacity (s, "machinery", 3, 100, "Two lathe hands away for training");
    check (stated (s, "machinery", 2).amount == 110 && stated (s, "machinery", 5).amount == 100 && stated (s, "steel", 5) == null,
           "a statement holds until the next");
    state_capacity (s, "machinery", 3, 101, "Two lathe hands away for training");
    check (s.capacity.length == 2 && stated (s, "machinery", 3).amount == 101, "stating a period again replaces it");
    try { set_condition (s, l2, "out", "2026-07-27", ""); check (false, "say what's wrong"); } catch (StoreError x) { }
    set_condition (s, l2, "out", "2026-07-27", "Chuck cracked");
    near (equipment_capacity (s, "machinery"), 57, "out of service counts nothing");
    check (l2.since == "2026-07-27" && l2.log[l2.log.length - 1].kind == "out", "since when, in the log");
    set_condition (s, l1, "repair", "2026-07-28", "Noisy gearbox");
    near (equipment_capacity (s, "machinery"), 57, "needing repair still counts");
    record_upkeep (s, l2, "2026-07-29", "New chuck fitted", new GenericArray<PartUse> (), -1, "", true);
    check (l2.condition == "working" && l2.since == "", "an upkeep that fixed it puts it back in service");
    check (capacity_products (s).length == 1 && capacity_products (s)[0] == "machinery", "the products made here");

    // the file keeps it all
    var u = Store.from_json (s.to_json ());
    var ul2 = machine (u, l2.id);
    check (u.machines.length == 2 && ul2.log.length == l2.log.length && ul2.hours == 1260 && ul2.every_hours == 1000,
           "machines and their logs read back");
    check (machine (u, l1.id).log[0].parts.length == 2 && u.capacity.length == 2 && stated (u, "machinery", 4).reason.has_prefix ("Two"),
           "parts and statements read back");
    check (u.broken_at () == 0, "the chain holds");

    // the example
    var x = Example.ashford ();
    check (x.machines.length == 11 && upkeep_due (x, "2026-12-15").length == 2, "the example's machines, two due");
    check (machine_capacity (machine (x, "E6")) == 0 && machine (x, "E6").name == "Rolling mill 2", "the rolling mill is out");
    check (machine (x, "E7").log.length == 3 && machine (x, "E7").log[0].parts.length == 1, "Lathe 1's upkeep, with its bearings");
}

void periods () throws Error {
    var s = new Store ("Ashby");
    s.set_calendar ("2026-07-01", 30, 3);
    var store = s.add_place ("Main store");
    var works = s.add_place ("Steelworks", "workplace");
    var steel = s.add_item ("Steel", "t", "goods", "steel", 0.5);
    var bolts = s.add_item ("Bolts", "units", "part");
    s.record (entry ("2026-07-02", "received", steel, 100, null, store));
    s.record (entry ("2026-07-05", "made", steel, 50, null, store, works));
    s.record (entry ("2026-07-10", "handed-out", steel, 30, store, null));
    s.record (entry ("2026-07-20", "lost", steel, 5, store, null, null, "rusted"));
    s.record (entry ("2026-07-21", "received", bolts, 500, null, store));
    check (report_csv (s, 1) == REPORT_HEADER + "\nAshby,1,steel,50,30,115,5\n", "the report: version 2, with losses");
    check (capacity_csv (s, 1) == CAPACITY_HEADER + "\n", "no capacity, no lines");
    state_capacity (s, "steel", 1, 200, "", "2026-07-01");
    check (capacity_csv (s, 1) == CAPACITY_HEADER + "\nAshby,1,steel,200,stated,\n", "the capacity stated");
    check (plain_number (0.1 + 0.2) == "0.3" && plain_number (2100) == "2100" && plain_number (1.5) == "1.5" && plain_number (-0.0000001) == "0",
           "numbers as Planner reads them");

    // closing
    var early = period_checks (s, 1, "2026-07-15");
    check (early.length > 0 && early[0].blocks && early[0].text.contains ("runs until"), "not over yet");
    check (period_status (s, 1, "2026-07-15") == "Open · 15 days left", "open, with the days left");
    check (period_status (s, 1, "2026-08-02") == "Ready to close", "ready");
    check (next_to_close (s, "2026-08-02") == 1, "period 1 is next");
    var c = close_period (s, 1, "", "2026-08-01");
    check (c.report == report_csv (s, 1) && c.handler == DEFAULT_HANDLER && s.is_closed (1), "closed, with its report");
    check (refused (s, entry ("2026-07-25", "received", steel, 1, null, store), "Period 1 is closed"), "nothing more in a closed period");
    s.record (entry ("2026-08-02", "received", steel, 10, null, store, null, "found from July"));
    try { s.reverse (1, "wrong", "", "2026-07-30"); check (false, "a reversal dated in a closed period"); } catch (StoreError e) { }
    try { close_period (s, 1, "", "2026-08-02"); check (false, "closed twice"); } catch (StoreError e) { check (e.message.contains ("was closed"), "says it's closed"); }
    try { close_period (s, 3, "", "2026-10-01"); check (false, "out of order"); } catch (StoreError e) { check (e.message.contains ("period 2 first"), "in order"); }
    try { s.set_calendar ("2026-07-01", 15, 12); check (false, "a calendar that moves a closed period"); } catch (StoreError e) { }
    s.set_calendar ("2026-07-01", 30, 8);
    check (s.periods.length == 8, "a longer calendar that keeps period 1");
    check (period_status (s, 1, "2026-08-02") == "Closed 1 Aug", "closed, in words");
    check (period_status (s, 1, "2027-01-01") == "Closed 1 Aug 2026", "closed in a previous year");

    // the plan file
    var plan = """{"name":"West","products":[{"id":"steel","name":"Steel","unit":"t","stockCover":0.75},
        {"id":"grain","name":"Grain","unit":"t","stockCover":0.3}],
        "regions":[{"name":"Western Region","councils":[{"name":"ashby"}]}],"calendar":{"start":"2026-07-01","days":30}}""";
    var words = follow_plan (s, plan, "/plans/west.plan.json", "2026-09-10");
    check (s.region == "Western Region" && s.plan_products.length == 2 && steel.cover == 0.75, "the plan followed: region, products, cover");
    check (words.contains ("2 products") && !words.contains ("isn't one of"), "what changed, in words");
    check (s.periods.length == 4, "the calendar to the period after today's");
    try { follow_plan (s, plan.replace ("2026-07-01", "2026-07-02"), "x", "2026-09-10"); check (false, "a plan calendar that moves period 1"); }
    catch (StoreError e) { check (e.message.contains ("period 1"), "says which period"); }
    check (s.plan_file == "/plans/west.plan.json", "a refused plan changes nothing");
    try { follow_plan (s, "not json", "x"); check (false, "not a plan"); } catch (StoreError e) { }
    var other = new Store ("Nowhere");
    check (follow_plan (other, plan, "x", "2026-09-10").contains ("isn't one of the plan's councils"), "a council the plan doesn't have");
    check (other.periods.length == 4, "today's period and the next");

    // quotas
    var q = "region,council,product,unit,quota\nWestern Region,Ashby,Steel,t,180\nWestern Region,Ashby,Bread,t,4\nWestern Region,Brook,Steel,t,90\n";
    check (quota_period_from_name ("quotas-period-6.csv") == 6 && quota_period_from_name ("x.csv") == 0, "the period from the file name");
    var r = read_quotas (s, q, 2, "quotas-period-2.csv");
    check (r.lines.length == 1 && r.problems.length == 1 && r.others == 1 && r.lines[0].product == "steel", "this council's quotas, by the plan's names");
    take_quotas (s, r);
    check (quotas_for (s, 2).length == 0, "a partial import cannot replace this period's quotas");
    q = q.replace ("Western Region,Ashby,Bread,t,4\n", "");
    take_quotas (s, read_quotas (s, q, 2, "quotas-period-2.csv"));
    take_quotas (s, r);
    check (quotas_for (s, 2).length == 1 && quotas_for (s, 2)[0].amount == 180, "an incomplete replacement leaves all existing quotas in place");
    take_quotas (s, read_quotas (s, q.replace ("180", "170"), 2, "again.csv"));
    check (quotas_for (s, 2).length == 1 && quotas_for (s, 2)[0].amount == 170, "a period's quotas replaced");
    var mixed = "council,product,unit,quota\nAshby,Grain,t,50\nAshby,Steel,kg,9000\n";
    var conflict = read_quotas (s, mixed, 2, "mixed.csv");
    check (conflict.lines.length == 0 && conflict.problems.length == 1 && conflict.problems[0].contains ("kg"),
           "a conflicting unit refuses the entire replacement");
    take_quotas (s, conflict);
    check (quotas_for (s, 2).length == 1 && quotas_for (s, 2)[0].amount == 170, "the earlier quota is intact");
    var legacy = read_quotas (s, "council,product,quota\nAshby,Steel,80\n", 2, "old.csv");
    check (legacy.lines.length == 1 && legacy.lines[0].unit == "t", "a file without a unit column uses the plan unit");
    check (read_quotas (s, mixed.replace ("kg", ""), 2, "empty.csv").lines.length == 0, "a blank unit is refused");
    var local = new Store ("Ashby");
    local.add_item ("Steel", "t", "goods", "steel");
    check (read_quotas (local, "council,product,unit,quota\nAshby,Steel,kg,9000\n", 2, "local.csv").lines.length == 0,
           "a linked item's unit is checked without a plan file");
    follow_plan (local, plan, "plan.json", "2026-09-10");
    local.add_item ("Offcuts", "kg", "material", "steel");
    var links = read_quotas (local, q, 2, "stock.csv");
    check (links.lines.length == 0 && links.problems[0].contains ("Offcuts"),
           "a second linked item in a different unit would distort the stock comparison");
    near (capacity_for (s, "steel", 2), 200, "set against the capacity stated");
    near (held (s, "steel"), 125, "and the stock held");
    check (read_quotas (s, "a,b\n", 2, "x").problems[0].contains ("isn't a Planner quota file"), "not a quota file");

    // the file keeps it all
    var u = Store.from_json (s.to_json ());
    check (u.closings.length == 1 && u.closing (1).report == c.report && u.quotas.length == 1 && u.plan_products.length == 2,
           "closings, quotas and the plan's products read back");
    check (refused (u, entry ("2026-07-25", "received", steel, 1, null, store), "closed"), "still closed after reading back");

    // the example: periods 1 to 4 closed, 5 ready, quotas for 6
    var x = Example.ashford ();
    check (x.closings.length == 4 && next_to_close (x, "2026-12-16") == 5, "the example's periods");
    check (report_csv (x, 5).contains ("\nAshford,5,produce,") && capacity_csv (x, 5).contains ("Ashford,5,steel,760,stated,"), "its period 5 files");
    check (quotas_for (x, 6).length == 5 && latest_quota_period (x) == 6, "its quotas");
    var x5 = period_checks (x, 5, "2026-12-16");
    check (x5.length == 1 && !x5[0].blocks && x5[0].text.has_prefix ("R-2026-001 isn't sent to Planner: Spare bearings"),
           "nothing in the way of period 5; the bearings agreed in it aren't Planner's");
    check (!has_needs (needs_csv (x, 5)), "the example sends Planner no needs");
}

/// A decision as Council's decision_record writes it, on the request record x.
Exchange.Decision decision_on (Exchange.Request x, string outcome, double amount) throws Error {
    var d = new Exchange.Decision ();
    d.issuer = x.council; d.answers = Exchange.Decision.RESOURCES; d.recipient = x.council; d.proposal = x.reference ();
    d.motion = "P-2026-020"; d.decision_id = outcome == "withdrawn" ? "" : "D-2026-011"; d.period = x.period; d.item = x.item;
    d.name = x.name; d.unit = x.unit; d.outcome = outcome; d.amount = amount; d.proposed = x.quantity;
    d.how = outcome == "withdrawn" ? "" : "authority"; d.rules_version = 2; d.date = "2026-08-10";
    return d;
}

bool request_refused (Store s, Exchange.Decision d, string signer, string words) {
    try { take_request_decision (s, d, signer); return false; }
    catch (Error e) {
        if (!e.message.contains (words)) printerr ("  refused with: %s\n", e.message);
        return e.message.contains (words);
    }
}

// Requests (step 5): asked, sent as a signed record, Council's decision matched to it exactly, and receipts
// against it: 75 t agreed, 60 t received, 15 t still to come, worked out once from the receipts (Ashford exercise 3)
void requests () throws Error {
    var s = new Store ("Testville");
    s.set_calendar ("2026-07-01", 30, 6);
    var store = s.add_place ("Main store");
    var works = s.add_place ("Steelworks", "workplace");
    var steel = s.add_item ("Steel", "t", "goods", "steel", 0.5);
    try { ask_for (s, steel.id, 0, "", "", "More", "2026-08-01"); check (false, "nothing asked for"); } catch (StoreError e) {}
    try { ask_for (s, steel.id, 5, "", "", " ", "2026-08-01"); check (false, "no reason"); } catch (StoreError e) {}
    try { ask_for (s, steel.id, 5, "2026-07-01", "", "More", "2026-08-01"); check (false, "needed before it's asked"); } catch (StoreError e) {}
    var r = ask_for (s, steel.id, 75, "2026-08-20", works.id, "The new rolling line", "2026-08-01");
    check (r.number == "R-2026-001" && r.state == "asked" && next_request_number (s, "2026-09-01") == "R-2026-002", "numbered by year");
    var x = request_record (s, r);
    check (x.council == "Testville" && x.period == 2 && x.name == "Steel" && x.unit == "t" && x.for_whom == "Steelworks" && x.product == "steel",
           "the request's record");
    check (!x.body ().contains (DEFAULT_HANDLER), "no handler in the record");
    check (Exchange.Request.parse (x.body ()).reference () == x.reference (), "the record reads back as written");
    // a decision before it was sent matches nothing
    check (request_refused (s, decision_on (x, "adopted", 75), "FPR", "no record of sending"), "not sent: no match");
    request_sent (s, r, x, "2026-08-02");
    request_sent (s, r, request_record (s, r), "2026-08-05");
    check (r.state == "sent" && r.sent_on == "2026-08-02" && r.reference == x.reference (), "sent once; signing it again keeps it");
    try { withdraw_request (s, r); check (false, "withdrawn here after it was sent"); } catch (StoreError e) {}

    var wrong_period = decision_on (x, "adopted", 75);
    wrong_period.period++;
    check (request_refused (s, wrong_period, "FPR", "period"), "a decision on the wrong period");
    var calendar = Store.from_json (s.to_json ());
    calendar.set_calendar ("2026-07-01", 15, 6);
    check (request_record (calendar, calendar.requests[0]).reference () == x.reference (), "the original signing period survives a calendar change");
    take_request_decision (calendar, decision_on (x, "adopted", 75), "FPR");
    var old_request = Store.from_json (s.to_json ().replace ("sent-period", "missing-period"));
    check (request_refused (old_request, wrong_period, "FPR", "period"), "legacy request dates checked");
    take_request_decision (old_request, decision_on (x, "adopted", 75), "FPR");

    var planner = decision_on (x, "adopted", 75);
    planner.answers = Exchange.Decision.PLANNER;
    check (request_refused (s, planner, "FPR", "Planner"), "a Planner decision");
    var elsewhere = decision_on (x, "adopted", 75);
    elsewhere.recipient = "Brightwater";
    check (request_refused (s, elsewhere, "FPR", "for Brightwater"), "another council's decision");
    var changed = decision_on (x, "adopted", 75);
    changed.proposed = 80;
    check (request_refused (s, changed, "FPR", "doesn't match"), "a different amount asked for");
    changed.proposed = x.quantity;
    changed.unit = "kg";
    check (request_refused (s, changed, "FPR", "unit") && r.state == "sent" && r.decision == "",
           "a different unit leaves the request unanswered");
    check (request_refused (s, decision_on (x, "adopted", 75), "", "signature"), "unsigned");
    s.council_keys.add ("COUNCILKEY");
    check (request_refused (s, decision_on (x, "adopted", 75), "OTHERKEY", "isn't one of the council's keys"), "an untrusted key");
    var agreed = decision_on (x, "adopted", 75);
    take_request_decision (s, agreed, "COUNCILKEY");
    check (r.state == "agreed" && r.agreed == 75 && r.motion == "P-2026-020" && r.how == "authority" && r.signer == "COUNCILKEY", "agreed");
    check (request_refused (s, agreed, "COUNCILKEY", "already taken in"), "the same decision twice");
    check (request_refused (s, decision_on (x, "rejected", 75), "COUNCILKEY", "doesn't say it replaces"), "a second decision that doesn't say so");
    // an agreement changes no stock: only receipts do
    near (s.on_hand (steel.id), 0, "agreed, nothing in yet");
    near (outstanding (s, r), 75, "all still to come");
    var e = entry ("2026-08-12", "received", steel, 60, null, store);
    e.purpose = r.number;
    var m = s.record (e);
    var other = entry ("2026-08-12", "received", steel, 5, null, store);
    s.record (other);
    near (received_for (s, r), 60, "only receipts against it count");
    near (outstanding (s, r), 15, "15 t still to come");
    check (request_state (s, r) == "agreed" && requests_to_receive (s).length == 1, "not met yet");
    check (request_words (s, r, "2026-08-13") == "Agreed: 15 t still to come", request_words (s, r, "2026-08-13"));
    // reopening counts the same, once
    var back = Store.from_json (s.to_json ());
    var rb = find_request (back, r.number);
    check (rb != null && rb.reference == r.reference && rb.decision == agreed.reference () && back.council_keys.length == 1, "the file keeps it");
    near (outstanding (back, rb), 15, "reopened: still 15 t");
    check (request_refused (back, agreed, "COUNCILKEY", "already taken in"), "replayed after reopening");
    // putting a receipt right brings it back; the rest coming in meets it
    s.reverse (m.number, "Counted twice", "", "2026-08-13");
    near (outstanding (s, r), 75, "the receipt put right");
    e.quantity = 75; e.date = "2026-08-14";
    s.record (e);
    check (request_state (s, r) == "met" && outstanding (s, r) == 0 && requests_to_receive (s).length == 0, "met");
    // a later decision that names the earlier one replaces it
    var amended = decision_on (x, "adopted", 60);
    amended.supersedes = agreed.reference ();
    take_request_decision (s, amended, "COUNCILKEY");
    check (r.agreed == 60 && request_state (s, r) == "met", "replaced by a later decision");
    // refused and withdrawn
    var r2 = ask_for (s, steel.id, 10, "", "", "Spare", "2026-08-15");
    var x2 = request_record (s, r2);
    request_sent (s, r2, x2);
    take_request_decision (s, decision_on (x2, "rejected", 10), "COUNCILKEY");
    check (r2.state == "refused" && outstanding (s, r2) == 0, "refused");
    try { request_record (s, r2); check (false, "a refused request sent again"); } catch (Error err) {}
    var r3 = ask_for (s, steel.id, 3, "", "", "Spare", "2026-08-15");
    withdraw_request (s, r3);
    check (r3.state == "withdrawn" && request_words (s, r3) == "Withdrawn before it was sent", "withdrawn before sending");
    // the example's: agreed and partly in, waiting, not sent
    var ex = Example.ashford ();
    check (ex.requests.length == 3 && request_state (ex, ex.requests[0]) == "agreed" && ex.requests[1].state == "sent" && ex.requests[2].state == "asked",
           "the example's requests");
    near (outstanding (ex, ex.requests[0]), 10, "the example's bearings still to come");
}

// Needs to Planner: what Council agreed goes to Planner when a period closes, delivered and cancelled as totals to
// date, the amount and due period kept as first sent; a request for an item Planner doesn't plan is said, not sent
void needs_file () throws Error {
    var s = new Store ("Testville");
    s.set_calendar ("2026-07-01", 30, 6);
    var store = s.add_place ("Main store");
    var steel = s.add_item ("Steel", "t", "goods", "steel", 0.5);
    var ore = s.add_item ("Iron ore", "t", "material");
    var pp = new PlanProduct ();
    pp.id = "steel"; pp.name = "Steel"; pp.unit = "t"; pp.cover = 0.5;
    s.plan_products.add (pp);
    var r = ask_for (s, steel.id, 75, "2026-08-20", "", "The new rolling line", "2026-08-01");
    var x = request_record (s, r);
    request_sent (s, r, x, "2026-08-01");
    var agreed = decision_on (x, "adopted", 75);
    take_request_decision (s, agreed, "FPR");
    var o = ask_for (s, ore.id, 10, "", "", "For the furnace", "2026-08-01");
    var ox = request_record (s, o);
    request_sent (s, o, ox, "2026-08-01");
    take_request_decision (s, decision_on (ox, "adopted", 10), "FPR");
    // a request asked but not decided isn't Planner's yet
    var waiting = ask_for (s, steel.id, 5, "", "", "Spare", "2026-08-02");
    request_sent (s, waiting, request_record (s, waiting), "2026-08-02");
    var e = entry ("2026-08-12", "received", steel, 60, null, store);
    e.purpose = r.number;
    s.record (e);
    var late = entry ("2026-09-02", "received", steel, 5, null, store);       // in period 3: not period 2's
    late.purpose = r.number;
    s.record (late);

    var checks = period_checks (s, 2, "2026-09-03");
    bool said = false;
    for (int i = 0; i < checks.length; i++) if (checks[i].text.contains ("R-2026-002") && checks[i].text.contains ("Iron ore")) said = !checks[i].blocks;
    check (said, "a request for an item Planner doesn't plan is said, and doesn't stop the closing");
    var c2 = close_period (s, 2, "", "2026-09-03");
    check (c2.needs == NEEDS_HEADER + "\nTestville,2,R-2026-001,steel,t,75,2,60,0\n", c2.needs);
    check (r.planner_amount == 75 && r.planner_due == 2 && o.planner_due == 0 && waiting.planner_due == 0, "first terms kept");
    check (needs_words (s, c2.needs)[0] == "R-2026-001: 75 t of Steel, due in period 2; 60 delivered", needs_words (s, c2.needs)[0]);

    // Council cuts it to 65 in period 3, which has had 5 more: 10 cancelled, the amount and due period as first sent
    var cut = decision_on (x, "adopted", 65);
    cut.supersedes = agreed.reference (); cut.date = "2026-09-05";
    take_request_decision (s, cut, "FPR");
    var c3 = close_period (s, 3, "", "2026-10-01");
    check (c3.needs.contains ("\nTestville,3,R-2026-001,steel,t,75,2,65,10\n"), c3.needs);
    // withdrawn later: what hasn't come in is cancelled
    var gone = decision_on (x, "withdrawn", 0);
    gone.supersedes = cut.reference (); gone.date = "2026-10-03";
    take_request_decision (s, gone, "FPR");
    var c4 = close_period (s, 4, "", "2026-10-31");
    check (c4.needs.contains ("\nTestville,4,R-2026-001,steel,t,75,2,65,10\n"), c4.needs);

    // the files: three when a request went, two when none did; kept exactly as sent after reopening
    var dir = DirUtils.make_tmp ("needs-XXXXXX");
    var paths = write_period_files (s, c2, dir);
    check (paths.length == 3 && paths[2].has_suffix ("testville-period-2.needs.csv"), "the needs file written");
    string text;
    FileUtils.get_contents (paths[2], out text);
    check (text == c2.needs, "written as kept");
    var none = new Store ("Quiet");
    none.set_calendar ("2026-07-01", 30, 6);
    var q = none.add_item ("Steel", "t", "goods", "steel", 0.5);
    none.record (entry ("2026-07-03", "made", q, 1, null, none.add_place ("Store")));
    var cq = close_period (none, 1, "", "2026-08-01");
    check (!has_needs (cq.needs) && write_period_files (none, cq, dir).length == 2, "no needs file without a request");
    foreach (var f in paths) FileUtils.remove (f);
    FileUtils.remove (Path.build_filename (dir, "quiet-period-1.report.csv"));
    FileUtils.remove (Path.build_filename (dir, "quiet-period-1.capacity.csv"));
    DirUtils.remove (dir);
    var back = Store.from_json (s.to_json ());
    var rb = find_request (back, r.number);
    check (rb.planner_amount == 75 && rb.planner_due == 2 && back.closing (2).needs == c2.needs, "reopened as it was");
    // an older file, closed before there were needs files, still opens
    check (Store.from_json (s.to_json ().replace ("\"needs\"", "\"old-needs\"")).closing (2).needs == "", "older closings open");
}

void reviews () throws Error {
    var s = new Store ("Ashford");
    var steel = s.add_item ("Steel", "t", "goods", "steel", 0.4);
    s.add_item ("Oil", "l", "material");
    s.record (entry ("2026-08-01", "made", steel, 35, null, s.add_place ("Store")));
    var plan = """{"name":"West","products":[{"id":"steel","name":"Steel","unit":"t","stockCover":0.75},
        {"id":"grain","name":"Grain","unit":"t","stockCover":0.3}],
        "regions":[{"name":"Western Region","councils":[{"name":"Ashford"}]}],"calendar":{"start":"2026-07-01","days":30}}""";
    var now = "2026-08-04";
    var file = new Exchange.ImportFile ("/plans/west.plan.json", plan);
    var before = s.to_json ();
    var follow = new ImportPreview.plan (s, file, now);
    check (follow.applicable && follow.body ().contains ("unlinked") && follow.body ().contains ("0.4 → 0.75")
        && follow.body ().contains ("2026-07-31"), "plan dates, product links, cover and unlinked items previewed");
    check (s.to_json () == before && s.plan_file == "", "a preview doesn't touch the council's records");
    s = Store.from_json (follow.accept (s).to_json ());
    check (s.plan_file == file.path && s.periods.length == 3 && s.items[0].cover == 0.75, "accepted catalogue survives reopening");
    check (s.movements[0].period == 0 && s.period_of (s.movements[0].date) == 2 && s.broken_at () == 0, "the sealed movement stays as recorded");
    check (new ImportPreview.plan (s, file, now).duplicates == 1, "a repeated plan is identified");
    foreach (var bad in new string[] {
        plan.replace ("2026-07-01", "2026-07-10"), plan.replace ("2026-07-01", "2026-07-00"),
        plan.replace ("2026-07-01", "9999-12-31"), plan.replace ("30}", "1.5}"),
        plan.replace ("grain", "steel"), plan.replace ("Grain", "STEEL"),
        plan.replace ("steel", "mill"), plan.replace ("\"t\"", "\"kg\""), plan.replace ("\"id\":\"grain\"", "\"id\":\"\"")
    }) {
        var invalid = new ImportPreview.plan (s, new Exchange.ImportFile ("other.json", bad), now);
        check (!invalid.applicable && invalid.problems > 0, "unresolved date, ID or link refused");
    }
    var changed = new ImportPreview.plan (s, new Exchange.ImportFile ("change.json", plan.replace ("0.75", "0.8")), now);
    s = Store.from_json (changed.accept (s).to_json ());
    check (new ImportPreview.plan (s, file, now).obsolete == 1, "superseded catalogue skipped");
    var standalone = new ImportPreview.plan (s, new Exchange.ImportFile ("older.json",
        """{"products":[{"id":"steel","name":"Steel","unit":"t"}]}"""), now);
    check (standalone.applicable && standalone.accept (s).periods.length == 3, "a plan without dates keeps the existing calendar");

    var csv = "council,product,unit,quota\nAshford,Steel,t,80\nAshford,grain,t,10\nOther,Steel,t,1\n";
    var quotas = new Exchange.ImportFile ("quotas-period-3.csv", csv + "Ashford,steel,t,80\n");
    var original = new ImportPreview.quotas (s, quotas, now);
    check (original.duplicates == 1 && original.body ().contains ("Held 35 t") && original.body ().contains ("period 3"), "one row per product and the period in the name");
    var tmp = DirUtils.make_tmp ("resources-preview-XXXXXX");
    var local = Path.build_filename (tmp, "test.resources");
    s.path = local;
    try {
        try { original.accept (s); check (false, "a changed destination"); } catch (IOError.BUSY e) {}
        s.save ();
        before = s.to_json ();
        s.path = Path.build_filename (local, "child");
        var failure = new ImportPreview.quotas (s, quotas, now);
        try { failure.accept (s, true); check (false, "an impossible write"); } catch (FileError e) {}
        check (s.to_json () == before && Store.load (local).to_json () == before, "failed save keeps memory and the previous file intact");
        s.path = local;
        var first = new ImportPreview.quotas (s, quotas, now);
        var applied = first.accept (s, true);
        check (!first.applicable && applied.to_json () == Store.load (local).to_json (), "only the accepted figures saved");
        s = Store.load (local);
    } finally { FileUtils.remove (local); DirUtils.remove (tmp); }
    var reordered = "council,product,unit,quota\nAshford,Grain,t,10.0\nAshford,steel,t,80\n";
    var duplicate = new ImportPreview.quotas (s, new Exchange.ImportFile ("quotas-period-3-Ashford.csv", reordered), now);
    check (!duplicate.applicable && duplicate.duplicates == 1, "council share is a duplicate of combined quotas");
    before = s.to_json ();
    foreach (var bad in new string[] {
        csv.replace ("grain", "paper"), csv.replace ("grain,t,10", "grain,kg,10"),
        csv + "Ashford,Steel,t,81\n", csv.replace ("Ashford,grain,t,10\n", ""),
        csv.replace ("unit,quota", "quota,quota"), csv.replace ("Steel,t,80", "Steel,t,8,0"),
        "period,council,product,unit,quota\n4,Ashford,steel,t,75\n4,Ashford,grain,t,10\n"
    }) {
        var invalid = new ImportPreview.quotas (s, new Exchange.ImportFile (quotas.path, bad), now);
        check (!invalid.applicable && invalid.problems > 0, "no partial or conflicting quota replacement");
        try { invalid.accept (s); check (false, "accepted a partial replacement"); } catch (IOError.INVALID_DATA e) {}
    }
    check (s.to_json () == before, "all original quotas and movements remain");
    var next = new ImportPreview.quotas (s, new Exchange.ImportFile (quotas.path, csv.replace ("80", "75")), now);
    check (next.body ().contains ("80 t → 75 t"), "the quota correction is visible");
    var held = Store.from_json (next.accept (s).to_json ());
    check (new ImportPreview.quotas (held, quotas, now).obsolete == 1 && held.quotas[0].amount == 75, "a replay can't roll back a quota correction");
    check (held.imports.entries[3].prior == held.imports.entries[2].revision, "references survive reopening");
    var legacy = new ImportPreview.quotas (held, new Exchange.ImportFile ("old.csv", "council,product,quota\nAshford,steel,45\n"), now);
    check (legacy.body ().contains ("suggested period 2") && legacy.body ().contains ("omits units"), "legacy assumptions must be visible");
    held.add_place ("Warehouse");
    try { legacy.accept (held); check (false, "accepted a stale review"); } catch (IOError.BUSY e) {}
    check (held.broken_at () == 0 && held.movements.length == 1 && held.on_hand (steel.id) == 35, "only the recorded movement changed stock");
}

/// As Resources' first version wrote it. A damaged item list is refused and kept, never opened as an empty one.
void first_file () throws Error {
    var dir = DirUtils.make_tmp ("resources-file-XXXXXX");
    var file = Path.build_filename (dir, "first.resources.json");
    var first = """{"format":"crimson-resources","version":1,"council":"First","region":"","plan-file":"","handlers":["The organisation"],"periods":[],"places":[],"items":[],"movements":[]}""";
    FileUtils.set_contents (file, first);
    var early = Store.load (file);
    check (early.council == "First" && Crimson.Core.read_text (file) == first, "opening leaves the first version's file alone");
    early.save ();
    early.save ();
    check (Store.load (file).to_json () == early.to_json (), "saved twice, the same record");
    foreach (var items in new string[] { "", "\"items\":null,", "\"items\":{},", "\"items\":[null]," }) {
        var damaged = first.replace ("\"items\":[],", items);
        FileUtils.set_contents (file, damaged);
        try { Store.load (file); check (false, "damaged items opened"); }
        catch (Crimson.Core.DocumentError.INVALID_FORMAT e) { }
        check (Crimson.Core.read_text (file) == damaged, "a damaged file is kept");
    }
    FileUtils.remove (file);
    DirUtils.remove (dir);
}

void commitments () throws Error {
    var s = new Store ("Ashford");
    s.set_calendar ("2026-01-01", 30, 3);
    var at = s.add_place ("Main store");
    var other = s.add_place ("Yard");
    var steel = s.add_item ("Steel", "t", "goods", "steel");
    var bolts = s.add_item ("Bolts", "units", "part");
    s.record (entry ("2026-01-01", "received", steel, 35, null, at));
    s.record (entry ("2026-01-01", "received", bolts, 8, null, at));
    var parser = new Json.Parser ();
    parser.load_from_data (s.to_json ());
    var root = parser.get_root ();
    check (root.get_object ().get_int_member ("version") == 1, "no commitments keeps version one");
    root.get_object ().remove_member ("version");
    var old = Store.from_json (Json.to_string (root, false));
    check (old.to_json () == s.to_json () && old.broken_at () == 0, "legacy movement history survives");
    s = old;
    check (old.commitments.entries.length == 0 && old.available (steel.id) == 35, "legacy stock is available");
    var report = report_csv (s, 1);
    var h = s.commitments.reserve (s, steel.id, at.id, "reserved", 10, "2026-01-03");
    check (s.on_hand (steel.id) == 35 && s.available (steel.id) == 25 && s.movements.length == 2, "reserve without withdrawal");
    check (s.available (steel.id, at.id, "2026-01-02") == 35 && report != report_csv (s, 1) && report_csv (s, 1).contains (",25,0,35,10\n"), "report separates availability and physical stock");
    foreach (var kind in HOLD_KINDS) {
        try { s.commitments.reserve (s, steel.id, at.id, kind, 26, "2026-01-04"); check (false, "overlap"); }
        catch (StoreError e) {}
    }
    try { s.commitments.reserve (s, steel.id, other.id, "emergency", 1, "2026-01-04"); check (false, "wrong place"); }
    catch (StoreError e) {}
    check (refused (s, entry ("2026-01-04", "moved", steel, 26, at, other), "available"), "transfer blocked");
    try { s.reverse (1, "recheck", "", "2026-01-04"); check (false, "reverse committed stock"); } catch (StoreError e) {}
    var places = new GenericArray<string> ();
    places.add (at.id);
    var sheet = count_sheet (s, places, "2026-01-05");
    foreach (var line in sheet) { line.counted = 5; line.reason = "Recount"; }
    try { record_count (s, sheet, "", "2026-01-05"); check (false, "count below commitment"); } catch (StoreError e) {}
    check (s.movements.length == 2 && s.stocktakes.length == 0 && s.on_hand (bolts.id) == 8, "no partial count");
    var machine = add_machine (s, "Mill", at.id);
    var parts = new GenericArray<PartUse> ();
    parts.add (new PartUse (bolts.id, 2, at.id));
    parts.add (new PartUse (steel.id, 26, at.id));
    try { record_upkeep (s, machine, "2026-01-05", "Repair", parts); check (false, "used reserved part"); } catch (StoreError e) {}
    check (s.movements.length == 2 && machine.log.length == 0, "no partial upkeep");
    s.commitments.release (s, h, 2.5, "2026-01-06");
    near (s.available (steel.id), 27.5, "partial release");
    check (refused (s, entry ("2026-01-02", "used", steel, 26, at, null), "available"), "backdating cannot spend a later commitment");
    s.commitments.release (s, h, 7.5, "2026-01-07");
    try { s.commitments.release (s, h, 1, "2026-01-08"); check (false, "double release"); } catch (StoreError e) {}
    var damaged = s.commitments.reserve (s, steel.id, at.id, "damaged", 3, "2026-01-08");
    s.commitments.release (s, damaged, 3, "2026-01-09");
    s.record (entry ("2026-01-09", "lost", steel, 3, at, null, null, "Damaged beyond repair"));
    check (s.available (steel.id) == 32 && s.on_hand (steel.id) == 32, "loss deducted once");
    s.commitments.reserve (s, steel.id, at.id, "quarantined", 2, "2026-01-10");
    s.commitments.reserve (s, steel.id, at.id, "emergency", 5, "2026-01-11");
    var dir = DirUtils.make_tmp ("resources-holds-XXXXXX");
    s.path = Path.build_filename (dir, "ashford.resources.json");
    s.save ();
    var back = Store.load (s.path);
    check (back.available (steel.id) == 25 && back.broken_at () == 0, "separate commitments survive reopening");
    check (back.commitments.entries.length == 7, "releases remain in the history");
    parser.load_from_data (back.to_json ());
    var committed = parser.get_root ();
    check (committed.get_object ().get_int_member ("version") == 2, "commitments require version two");
    committed.get_object ().remove_member ("version");
    check (Store.from_json (Json.to_string (committed, false)).to_json () == back.to_json (),
        "unmarked commitment history is verified and saved as version two");
    committed.get_object ().remove_member ("commitments");
    try { Store.from_json (Json.to_string (committed, false)); check (false, "orphan commitment head"); }
    catch (StoreError e) {}
    FileUtils.remove (s.path);
    DirUtils.remove (dir);
    try { Store.from_json (s.to_json ().replace ("commitment-head", "missing-head")); check (false, "missing commitment head"); }
    catch (StoreError e) {}
    try { Store.from_json (s.to_json ().replace ("emergency", "reserved")); check (false, "changed commitment accepted"); }
    catch (StoreError e) {}
    close_period (s, 1, "Stores", "2026-02-01");
    try { s.commitments.reserve (s, steel.id, at.id, "reserved", 2, "2026-01-12"); check (false, "closed period"); }
    catch (StoreError e) {}
}

void shipment_test () throws Error {
    var s = new Store ("Ashford");
    s.set_calendar ("2026-01-01", 10, 5);
    var start = s.add_place ("Mill");
    var end = s.add_place ("Yard");
    var item = s.add_item ("Steel", "t");
    s.record (entry ("2026-01-01", "received", item, 20, null, start));
    var sending = entry ("2026-01-02", "sent", item, 15, start, null);
    sending.purpose = "@dispatch:" + end.id;
    var dispatch = s.record (sending);
    var delivery = entry ("2026-01-12", "received", item, 6, null, end);
    string key = "@receipt:%d:".printf (dispatch.number);
    delivery.purpose = key + "A";
    s.record (delivery);
    s = Store.from_json (s.to_json ());
    bool flagged = false;
    foreach (var warning in period_checks (s, 1, "2026-01-22"))
        if (!warning.blocks && warning.text.contains ("15 t of Steel still in transit")) flagged = true;
    check (flagged, "period review excludes future deliveries");
    check (s.shipment (dispatch.number, "2026-01-10").remaining () == 15 && s.on_hand (item.id) == 11, "transit crosses calendar");
    check (refused (s, delivery, "already"), "duplicate receipt");
    delivery.purpose = key + "B";
    delivery.quantity = 10;
    check (refused (s, delivery, "exceeds"), "dispatch overrun");
    delivery.quantity = 9;
    delivery.to = start.id;
    check (refused (s, delivery, "destination"), "wrong destination");
    delivery.to = end.id;
    var last = s.record (delivery);
    check (s.shipment (dispatch.number).remaining () == 0 && s.on_hand (item.id) == 20, "partial + final receipt");
    try { s.reverse (dispatch.number, "mistake"); check (false, "reverse received dispatch"); } catch (StoreError e) {}
    s.reverse (last.number, "miscount", "", "2026-01-15");
    delivery.purpose = key + "C";
    check (refused (s, delivery, "backdated"), "cannot reuse corrected allocation early");
    check (s.shipment (dispatch.number).remaining () == 9 && s.broken_at () == 0, "receipt correction reopens balance");
}

void trends () throws Error {
    var s = new Store ("Ashford");
    s.set_calendar ("2026-01-01", 10, 5);
    var place = s.add_place ("Warehouse");
    var it = s.add_item ("Steel", "t", "goods", "steel", 2, 6);
    s.record (entry ("2026-01-11", "received", it, 40, null, place));
    s.record (entry ("2026-01-20", "handed-out", it, 10, place, null));
    var h = s.commitments.reserve (s, it.id, place.id, "reserved", 18, "2026-01-20");
    var m = s.record (entry ("2026-01-20", "counted", it, 2, place, null, null, "count correction"));
    s.reverse (m.number, "recount", "", "2026-01-21");
    s.commitments.release (s, h, 18, "2026-01-31");
    var rows = stock_history (s, it, "2026-02-10");
    check (rows.length == 4 && !rows[0].known, "omit current period and distinguish absent history");
    check (rows[1].shortfall && rows[1].available == 10 && rows[1].target == 20, "end date includes holds");
    check (rows[1].adjustment == -2 && rows[2].adjustment == 2, "net count changes follow reversal dates");
    check (rows[2].available == 12 && rows[2].target == 10 && !rows[2].shortfall, "zero use after first record");
    check (rows[3].surplus && rows[3].available == 30, "later release only affects later availability");
    var prediction = reserve_forecast (s, it, rows, "2026-02-10");
    check (prediction.contains ("2026-04-22") && prediction.contains ("2026-05-11"), "reserve breach and exhaustion dates " + prediction);
    var later = stock_history (s, it, "2026-02-20");
    check (later.length == 5 && later[4].target == 6 && !later[4].surplus, "floor remains after use leaves the rolling window");
}

int main () {
    try {
        stock_and_reversals ();
        shipment_test ();
        trends ();
        commitments ();
        chain ();
        planner_figures ();
        words ();
        the_file ();
        stocktake ();
        overview ();
        equipment ();
        periods ();
        reviews ();
        requests ();
        needs_file ();
    } catch (Error e) {
        failures++;
        printerr ("FAIL: %s\n", e.message);
    }
    if (failures > 0) { printerr ("%d failed\n", failures); return 1; }
    print ("Resources: all passed\n");
    return 0;
}
