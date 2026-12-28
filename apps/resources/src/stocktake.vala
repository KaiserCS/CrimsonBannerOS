// SPDX-License-Identifier: GPL-3.0-or-later
// Counting the stores (RESOURCES-PLAN.md, "Stocktake"): a sheet to count from, in store order; the counts typed in;
// every difference with its reason, recorded together as `counted` movements. A stocktake that finds nothing wrong
// still says the stores were counted, so the Overview knows when they last were. No GTK here.
namespace Resources {

/// A line of the count sheet: what's recorded at a place, and what was found there.
public class CountLine : Object {
    public string place = "";
    public string item = "";
    public double expected;
    /// What was found; less than nothing while it hasn't been counted.
    public double counted = -1;
    public string reason = "";

    public bool is_counted () { return counted >= 0; }
    public double difference () { return is_counted () ? counted - expected : 0; }
    public bool differs () { return is_counted () && Math.fabs (counted - expected) > 1e-9; }
}

/// A stocktake done: when, where, how many lines were counted and how many differed, and the movements it recorded.
public class Stocktake : Object {
    public string date = "";
    public GenericArray<string> places = new GenericArray<string> ();
    public int lines;
    public int differences;
    public string handler = "";
    /// The first and last `counted` movements it recorded, or 0 when nothing differed.
    public int first;
    public int last;

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "date", date);
        b.set_member_name ("places"); b.begin_array ();
        for (int i = 0; i < places.length; i++) b.add_string_value (places[i]);
        b.end_array ();
        J.puti (b, "lines", lines); J.puti (b, "differences", differences); J.put (b, "handler", handler);
        J.puti (b, "first", first); J.puti (b, "last", last);
        b.end_object ();
    }

    public static Stocktake read (Json.Object o) {
        var x = new Stocktake ();
        x.date = J.s (o, "date");
        if (o.has_member ("places") && o.get_member ("places").get_node_type () == Json.NodeType.ARRAY)
            foreach (var n in o.get_array_member ("places").get_elements ())
                if (n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string)) x.places.add (n.get_string ());
        x.lines = J.i (o, "lines"); x.differences = J.i (o, "differences"); x.handler = J.s (o, "handler");
        x.first = J.i (o, "first"); x.last = J.i (o, "last");
        return x;
    }
}

/// Whether an item has ever been at a place (so a sheet lists it even when the records say none is left).
private bool ever_at (Store s, string item_id, string place_id) {
    for (int i = 0; i < s.movements.length; i++) {
        var m = s.movements[i];
        if (m.item == item_id && (m.from == place_id || m.to == place_id)) return true;
    }
    return false;
}

/// The places worth counting: stores, warehouses and canteens holding anything, then workplaces that do.
public GenericArray<Place> places_to_count (Store s) {
    var list = new GenericArray<Place> ();
    var places = s.active_places ();
    for (int pass = 0; pass < 2; pass++)
        for (int i = 0; i < places.length; i++) {
            bool workplace = places[i].kind == "workplace";
            if ((pass == 0) == workplace) continue;
            var items = s.active_items ();
            for (int k = 0; k < items.length; k++)
                if (ever_at (s, items[k].id, places[i].id)) { list.add (places[i]); break; }
        }
    return list;
}

/// The count sheet, in store order: place by place as chosen, and each place's items by name, with what's recorded
/// there on `date`. Items that have been at a place are listed even when none is recorded there now.
public GenericArray<CountLine> count_sheet (Store s, GenericArray<string> place_ids, string date = today ()) {
    var lines = new GenericArray<CountLine> ();
    var items = s.active_items ();
    for (int p = 0; p < place_ids.length; p++)
        for (int i = 0; i < items.length; i++) {
            if (!ever_at (s, items[i].id, place_ids[p])) continue;
            var l = new CountLine ();
            l.place = place_ids[p];
            l.item = items[i].id;
            l.expected = s.on_hand (items[i].id, place_ids[p], date);
            lines.add (l);
        }
    return lines;
}

/// Records a stocktake: every counted line checked first (a difference needs its reason, and the records mustn't have
/// changed since the sheet was made), then each difference as a `counted` movement, then the stocktake itself.
/// Nothing is recorded if any line is refused.
public Stocktake record_count (Store s, GenericArray<CountLine> lines, string handler = "", string date = "") throws StoreError {
    var d = date.length > 0 ? date : today ();
    if (!is_date (d)) throw new StoreError.REFUSED ("Give the date as 2026-12-15.");
    if (d > add_days (today (), 1)) throw new StoreError.REFUSED ("That date is still to come. Record the count when it's done.");
    int counted = 0, differing = 0;
    var places = new GenericArray<string> ();
    for (int i = 0; i < lines.length; i++) {
        var l = lines[i];
        if (!l.is_counted ()) continue;
        counted++;
        bool seen = false;
        for (int k = 0; k < places.length; k++) if (places[k] == l.place) seen = true;
        if (!seen) places.add (l.place);
        if (Math.fabs (s.on_hand (l.item, l.place, d) - l.expected) > 1e-9)
            throw new StoreError.REFUSED ("%s at %s has changed since the sheet was made. Make the sheet again.".printf (
                s.item_name (l.item), s.place_name (l.place)));
        if (!l.differs ()) continue;
        differing++;
        if (l.reason.strip ().length == 0)
            throw new StoreError.REFUSED ("Say why %s at %s differs: %s %s %s than recorded.".printf (
                s.item_name (l.item), s.place_name (l.place), quantity_text (Math.fabs (l.difference ())),
                s.item (l.item) != null ? s.item (l.item).unit : "", l.difference () > 0 ? "more" : "less"));
    }
    if (counted == 0) throw new StoreError.REFUSED ("Type at least one count. Lines left empty aren't counted.");
    var t = new Stocktake ();
    t.date = d;
    var batch = new GenericArray<Entry> ();
    t.places = places;
    t.lines = counted;
    t.differences = differing;
    t.handler = handler.strip ().length > 0 ? handler.strip () : (s.handlers.length > 0 ? s.handlers[0] : DEFAULT_HANDLER);
    for (int i = 0; i < lines.length; i++) {
        var l = lines[i];
        if (!l.differs ()) continue;
        var e = new Entry ();
        e.date = d;
        e.kind = "counted";
        e.item = l.item;
        e.quantity = Math.fabs (l.difference ());
        if (l.difference () > 0) e.to = l.place; else e.from = l.place;
        e.handler = t.handler;
        e.note = l.reason.strip ();
        batch.add (e);
    }
    foreach (var m in s.record_batch (batch)) {
        if (t.first == 0) t.first = m.number;
        t.last = m.number;
    }
    s.stocktakes.add (t);
    return t;
}

/// The last stocktake that counted a place ("" for any place), or null.
public Stocktake? last_count (Store s, string place_id = "") {
    Stocktake? best = null;
    for (int i = 0; i < s.stocktakes.length; i++) {
        var t = s.stocktakes[i];
        bool here = place_id.length == 0;
        for (int k = 0; k < t.places.length && !here; k++) if (t.places[k] == place_id) here = true;
        if (here && (best == null || t.date >= best.date)) best = t;
    }
    return best;
}

/// The count sheet as CSV, to print and count from: place, item, unit, and an empty column for the count.
public string count_sheet_csv (Store s, GenericArray<CountLine> lines, bool with_expected = false) {
    var sb = new StringBuilder (with_expected ? "place,item,unit,recorded,counted\n" : "place,item,unit,counted\n");
    for (int i = 0; i < lines.length; i++) {
        var l = lines[i];
        var it = s.item (l.item);
        sb.append ("%s,%s,%s".printf (csv_cell (s.place_name (l.place)), csv_cell (s.item_name (l.item)), csv_cell (it != null ? it.unit : "")));
        if (with_expected) sb.append (",%s".printf (csv_cell (quantity_text (l.expected).replace (",", ""))));
        sb.append (",\n");
    }
    return sb.str;
}

public string csv_cell (string v) {
    if (!v.contains (",") && !v.contains ("\"") && !v.contains ("\n")) return v;
    return "\"" + v.replace ("\"", "\"\"") + "\"";
}

}
