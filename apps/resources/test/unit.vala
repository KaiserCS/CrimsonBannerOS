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
    try { s.set_calendar ("2026-07-01", 30, 6); check (false, "the calendar is set before the first movement"); } catch (StoreError e) { }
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
    check (summary (s, now) == "Ashford holds 12 kinds of things. 2 are short and 1 is more than it needs.", "the summary: " + summary (s, now));
    check (period_line (s, now) == "Period 6 · 12 days left · last counted 20 days ago", "the period line: " + period_line (s, now));
    check (s.stocktakes.length == 2 && s.stocktakes[1].differences == 2, "the example's stocktakes");
    var a = attention (s, now);
    string[] kinds = {};
    for (int i = 0; i < a.length; i++) kinds += a[i].kind;
    check (string.joinv (",", kinds) == "short,short,count,surplus", "what needs attention, in order: " + string.joinv (",", kinds));
    check (a[1].text == "Seed potatoes: 4 t, lasts about three quarters of a period; it should hold 2 periods", a[1].text);
    check (a[0].text == "Diesel: 2,100 l, below its floor of 3,000 l", a[0].text);
    check (a[2].text == "Stock hasn't been counted in period 6; last counted 20 days ago", a[2].text);
    check (a[3].text == "Cotton fabric: 21,367 m, about 6 periods' worth; it should hold 1 period", a[3].text);
    // counted in period 5, so not due then
    check (counted_lately (s, "2026-11-26") && !counted_lately (s, now), "counted this period");
    // a broken chain comes first
    s.movements[3].quantity += 1;
    check (attention (s, now)[0].kind == "chain", "a changed ledger first");
    check (ago_words ("2026-12-15", now) == "today" && ago_words ("2026-12-14", now) == "yesterday" && days_between ("2026-11-25", now) == 20, "days");
    check (period_line (new Store ("New"), now) == "Not counted yet", "a new council's line");
}

int main () {
    try {
        stock_and_reversals ();
        chain ();
        planner_figures ();
        words ();
        the_file ();
        stocktake ();
        overview ();
    } catch (Error e) {
        failures++;
        printerr ("FAIL: %s\n", e.message);
    }
    if (failures > 0) { printerr ("%d failed\n", failures); return 1; }
    print ("Resources: all passed\n");
    return 0;
}
