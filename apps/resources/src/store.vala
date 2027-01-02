// SPDX-License-Identifier: GPL-3.0-or-later
// Resources' records for one council: the things it keeps (items), where it keeps them (places), who handles
// logistics for it (handlers, as the organisation names them), the periods it reports in (Planner's calendar), and
// the ledger of movements. Stock is never typed in: it's the sum of the movements. A movement is never changed or
// deleted; a mistake is put right by a reversal. Each movement is sealed to the one before it with SHA-256, so a
// changed or missing one shows. Nothing is ever added up by handler (PRINCIPLES.md, 12). No GTK here.
namespace Resources {

public const string FORMAT = "crimson-resources";
public const int VERSION = 2;
public const string DEFAULT_HANDLER = "The organisation";

public errordomain StoreError { REFUSED }

// ── reading and writing JSON ──
namespace J {
    public string s (Json.Object o, string k, string fallback = "") {
        if (!o.has_member (k)) return fallback;
        var n = o.get_member (k);
        return n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string) ? n.get_string () : fallback;
    }

    public int i (Json.Object o, string k, int fallback = 0) {
        if (!o.has_member (k)) return fallback;
        var n = o.get_member (k);
        if (n.get_node_type () != Json.NodeType.VALUE) return fallback;
        if (n.get_value_type () == typeof (int64)) return (int) n.get_int ();
        if (n.get_value_type () == typeof (double)) return (int) n.get_double ();
        return fallback;
    }

    public double d (Json.Object o, string k, double fallback = 0) {
        if (!o.has_member (k)) return fallback;
        var n = o.get_member (k);
        if (n.get_node_type () != Json.NodeType.VALUE) return fallback;
        if (n.get_value_type () == typeof (double)) return n.get_double ();
        if (n.get_value_type () == typeof (int64)) return (double) n.get_int ();
        return fallback;
    }

    public bool b (Json.Object o, string k, bool fallback = false) {
        if (!o.has_member (k)) return fallback;
        var n = o.get_member (k);
        return n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (bool) ? n.get_boolean () : fallback;
    }

    public void put (Json.Builder b, string k, string v) { b.set_member_name (k); b.add_string_value (v); }
    public void puti (Json.Builder b, string k, int v) { b.set_member_name (k); b.add_int_value (v); }
    public void putd (Json.Builder b, string k, double v) { b.set_member_name (k); b.add_double_value (v); }
    public void putb (Json.Builder b, string k, bool v) { b.set_member_name (k); b.add_boolean_value (v); }

    public delegate void EachObject (Json.Object o);

    public void each (Json.Object o, string key, EachObject f) {
        if (!o.has_member (key) || o.get_member (key).get_node_type () != Json.NodeType.ARRAY) return;
        foreach (var n in o.get_array_member (key).get_elements ())
            if (n.get_node_type () == Json.NodeType.OBJECT) f (n.get_object ());
    }
}

// ── words ──

/// The kinds of movement, in a storekeeper's words (RESOURCES-PLAN.md, "Words").
public const string[] KINDS = { "received", "made", "used", "handed-out", "sent", "moved", "lost", "counted" };

public string kind_words (string kind) {
    switch (kind) {
    case "received": return "Something came in";
    case "made": return "We made it";
    case "used": return "Used to make something";
    case "handed-out": return "Handed out";
    case "sent": return "Dispatched";
    case "moved": return "Moved between our places";
    case "lost": return "Lost, spoilt or broken";
    case "counted": return "Counted it";
    default: return kind;
    }
}

/// One line under the kind, saying what it's for (so "used" and "handed out" aren't confused).
public string kind_hint (string kind) {
    switch (kind) {
    case "received": return "A delivery, or something from another council. It's added to the place it came into.";
    case "made": return "Made by one of our workplaces. Counts towards what Planner sees as produced.";
    case "used": return "Used up to make something here. Planner already counts inputs, so this isn't handed out.";
    case "handed-out": return "To people, a shop or a canteen. Counts towards what Planner sees as taken (depleted).";
    case "sent": return "Send externally, or select a local destination to track goods until receipt.";
    case "moved": return "From one of our places to another. The total stays the same.";
    case "lost": return "Say why: spoilt, broken, missing. Planner plans for expected losses.";
    case "counted": return "A difference found when the stock was counted. Say what was found.";
    default: return "";
    }
}

/// Past-tense words for a line of the ledger ("Handed out 40 t of Produce from Main store").
public string kind_verb (string kind) {
    switch (kind) {
    case "received": return "Received";
    case "made": return "Made";
    case "used": return "Used";
    case "handed-out": return "Handed out";
    case "sent": return "Sent";
    case "moved": return "Moved";
    case "lost": return "Lost";
    case "counted": return "Counted";
    default: return kind;
    }
}

/// Whether a kind takes from a place, adds to one, or both. "counted" takes one or the other: found more, or less.
public bool kind_takes (string kind) { return kind in new string[] { "used", "handed-out", "sent", "lost", "moved" }; }
public bool kind_adds (string kind) { return kind in new string[] { "received", "made", "moved" }; }

public const string[] ITEM_KINDS = { "material", "goods", "part", "consumable" };
public const string[] PLACE_KINDS = { "store", "warehouse", "workplace", "canteen" };

public string item_kind_words (string kind) {
    switch (kind) {
    case "material": return "Raw material";
    case "goods": return "Finished goods";
    case "part": return "Spare part";
    case "consumable": return "Consumable";
    default: return kind;
    }
}

public string place_kind_words (string kind) {
    switch (kind) {
    case "store": return "Store";
    case "warehouse": return "Warehouse";
    case "workplace": return "Workplace";
    case "canteen": return "Canteen";
    default: return kind;
    }
}

/// A quantity as a storekeeper writes it: thousands grouped, at most two decimals, none when it's whole.
public string quantity_text (double v) {
    bool neg = v < 0;
    double a = Math.fabs (v);
    double r = Math.rint (a * 100) / 100;
    int64 whole = (int64) Math.floor (r);
    int cents = (int) Math.rint ((r - whole) * 100);
    if (cents == 100) { whole++; cents = 0; }
    string digits = whole.to_string ();
    var sb = new StringBuilder ();
    for (int k = 0; k < digits.length; k++) {
        if (k > 0 && (digits.length - k) % 3 == 0) sb.append_c (',');
        sb.append_c (digits[k]);
    }
    if (cents > 0) sb.append (cents % 10 == 0 ? ".%d".printf (cents / 10) : ".%02d".printf (cents));
    return (neg ? "−" : "") + sb.str;
}

/// What a storekeeper types: "2,100", "2100", "12.5", "12,5" (a comma with one or two digits after it is a decimal).
public bool parse_quantity (string text, out double v) {
    v = 0;
    var t = text.strip ().replace (" ", "").replace (" ", "");
    if (t.length == 0) return false;
    int comma = t.last_index_of (",");
    if (comma >= 0 && !t.contains (".") && t.length - comma - 1 <= 2 && t.index_of (",") == comma) t = t.replace (",", ".");
    else t = t.replace (",", "");
    return double.try_parse (t, out v) && v.is_finite ();
}

public string today () {
    return new DateTime.now_local ().format ("%Y-%m-%d");
}

public bool is_date (string s) {
    if (!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.match (s) || s.length != 10) return false;
    int y = int.parse (s.substring (0, 4)), m = int.parse (s.substring (5, 2)), d = int.parse (s.substring (8, 2));
    return y > 1900 && m >= 1 && m <= 12 && d >= 1 && d <= Date.get_days_in_month ((DateMonth) m, (DateYear) y);
}

private DateTime? date_of (string s) {
    if (!is_date (s)) return null;
    return new DateTime.local (int.parse (s.substring (0, 4)), int.parse (s.substring (5, 2)), int.parse (s.substring (8, 2)), 12, 0, 0);
}

/// "11 Dec", or "11 Dec 2025" when it isn't this year's.
public string day_text (string date, string now = today ()) {
    var d = date_of (date);
    if (d == null) return date;
    string month = d.format ("%b");
    return date.substring (0, 4) == now.substring (0, 4) ? "%d %s".printf (d.get_day_of_month (), month)
                                                         : "%d %s %d".printf (d.get_day_of_month (), month, d.get_year ());
}

public string add_days (string date, int days) {
    var d = date_of (date);
    return d == null ? date : d.add_days (days).format ("%Y-%m-%d");
}

// ── what it keeps ──

public class Item : Object {
    public string id = "";
    public string name = "";
    public string unit = "";
    public string kind = "material";
    /// The Planner product it counts towards (Planner's product id), or "": a part needn't be in the plan.
    public string product = "";
    /// How many periods of use to hold (Planner's stock cover, when linked).
    public double cover = 0;
    /// Below this it's short, whatever the rate of use.
    public double floor = 0;
    public string notes = "";
    /// Put away: no longer offered for new movements; old movements keep their meaning.
    public bool away = false;

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "id", id); J.put (b, "name", name); J.put (b, "unit", unit); J.put (b, "kind", kind);
        J.put (b, "product", product); J.putd (b, "cover", cover); J.putd (b, "floor", floor); J.put (b, "notes", notes);
        J.putb (b, "away", away);
        b.end_object ();
    }

    public static Item read (Json.Object o) {
        var x = new Item ();
        x.id = J.s (o, "id"); x.name = J.s (o, "name"); x.unit = J.s (o, "unit"); x.kind = J.s (o, "kind", "material");
        x.product = J.s (o, "product"); x.cover = J.d (o, "cover"); x.floor = J.d (o, "floor"); x.notes = J.s (o, "notes");
        x.away = J.b (o, "away");
        return x;
    }
}

public class Place : Object {
    public string id = "";
    public string name = "";
    public string kind = "store";
    public bool away = false;

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "id", id); J.put (b, "name", name); J.put (b, "kind", kind); J.putb (b, "away", away);
        b.end_object ();
    }

    public static Place read (Json.Object o) {
        var x = new Place ();
        x.id = J.s (o, "id"); x.name = J.s (o, "name"); x.kind = J.s (o, "kind", "store"); x.away = J.b (o, "away");
        return x;
    }
}

/// A period of Planner's calendar: its number and its first and last days (inclusive).
public class Period : Object {
    public int number;
    public string start = "";
    public string end = "";

    public Period (int number, string start, string end) { this.number = number; this.start = start; this.end = end; }

    public bool holds (string date) { return date >= start && date <= end; }
}

public class Movement : Object {
    public int number;
    public string date = "";
    public string kind = "";
    public string item = "";
    /// Always more than nothing, in the item's unit; which way it goes is in `from` and `to`.
    public double quantity;
    /// The place it was taken from, or "" (it came from outside).
    public string from = "";
    /// The place it went to, or "" (it left).
    public string to = "";
    /// The workplace it was for (a place's id), or "".
    public string workplace = "";
    /// What it was for, in words, where no workplace says it.
    public string purpose = "";
    public string handler = "";
    /// The period it falls in, from Planner's calendar; 0 until there's a calendar that holds its date.
    public int period;
    public string note = "";
    /// The movement this one reverses, or 0.
    public int reverses;
    public string previous = "";
    public string hash = "";

    /// What's sealed: every field but the hash, in a fixed order and a fixed number format.
    public string sealed_text () {
        return string.join ("\n", "%d".printf (number), date, kind, item, "%.6f".printf (quantity), from, to, workplace,
                            purpose, handler, "%d".printf (period), note, "%d".printf (reverses), previous);
    }

    public string compute () { return Checksum.compute_for_string (ChecksumType.SHA256, sealed_text ()); }

    /// +1, or −1 for a reversal: what it adds to its kind's total.
    public double sign () { return reverses > 0 ? -1 : 1; }

    public void write (Json.Builder b) {
        b.begin_object ();
        J.puti (b, "number", number); J.put (b, "date", date); J.put (b, "kind", kind); J.put (b, "item", item);
        J.putd (b, "quantity", quantity); J.put (b, "from", from); J.put (b, "to", to); J.put (b, "workplace", workplace);
        J.put (b, "purpose", purpose); J.put (b, "handler", handler); J.puti (b, "period", period); J.put (b, "note", note);
        J.puti (b, "reverses", reverses); J.put (b, "previous", previous); J.put (b, "hash", hash);
        b.end_object ();
    }

    public static Movement read (Json.Object o) {
        var m = new Movement ();
        m.number = J.i (o, "number"); m.date = J.s (o, "date"); m.kind = J.s (o, "kind"); m.item = J.s (o, "item");
        m.quantity = J.d (o, "quantity"); m.from = J.s (o, "from"); m.to = J.s (o, "to"); m.workplace = J.s (o, "workplace");
        m.purpose = J.s (o, "purpose"); m.handler = J.s (o, "handler"); m.period = J.i (o, "period"); m.note = J.s (o, "note");
        m.reverses = J.i (o, "reverses"); m.previous = J.s (o, "previous"); m.hash = J.s (o, "hash");
        return m;
    }
}

/// What's asked of a new movement; Store.record checks it, numbers it, seals it.
public class Entry : Object {
    public string date = "";
    public string kind = "";
    public string item = "";
    public double quantity;
    public string from = "";
    public string to = "";
    public string workplace = "";
    public string purpose = "";
    public string handler = "";
    public string note = "";
}

/// How an item stands: enough, short (below its floor, or lasting less than it should hold), or more than it needs.
public enum Standing { ENOUGH, SHORT, SURPLUS, UNUSED }

/// One council's figures for a Planner product in a period (Planner's report, version 2).
public class Figures : Object {
    public string product = "";
    public double produced;
    public double depleted;
    public double stock;
    public double reserved;
    public double lost;
}

// A tracked dispatch leaves stock until an actual receipt returns it at another
// place in this file. References live in the sealed movement, across periods.
public class Shipment : Object {
    public Movement dispatch;
    public double accepted;
    public double remaining () { return double.max (0, dispatch.quantity - accepted); }
    public string destination () { return dispatch.purpose.substring ("@dispatch:".length); }
}

public class Store : Object {
    internal Crimson.Core.WorkingFile working = new Crimson.Core.WorkingFile ();
    public Shipment? shipment (int number, string through = "") {
        var m = movement (number);
        if (m == null || m.kind != "sent" || !m.purpose.has_prefix ("@dispatch:") || m.reverses > 0
            || (through != "" && m.date > through)) return null;
        var result = new Shipment ();
        result.dispatch = m;
        string prefix = "@receipt:%d:".printf (number);
        foreach (var line in movements) {
            if (through != "" && line.date > through) continue;
            if (line.reverses == number) return null;
            if (line.kind == "received" && line.purpose.has_prefix (prefix))
                result.accepted += line.sign () * line.quantity;
        }
        return result;
    }

    private void check_shipment (Entry e, string date) throws StoreError {
        var key = e.purpose.strip ();
        if (key.has_prefix ("@dispatch:")) {
            var dest = place (key.substring ("@dispatch:".length));
            if (e.kind != "sent" || dest == null || dest.away || dest.id == e.from)
                throw new StoreError.REFUSED ("Choose another active destination for this shipment.");
        } else if (key.has_prefix ("@receipt:")) {
            var parts = key.split (":");
            int n = 0;
            if (e.kind != "received" || parts.length != 3 || !int.try_parse (parts[1], out n)
                || n.to_string () != parts[1] || parts[2].strip () == "")
                throw new StoreError.REFUSED ("Give the dispatch number and a separate delivery reference.");
            var batch = shipment (n);
            if (batch == null || batch.dispatch.item != e.item || batch.destination () != e.to || date < batch.dispatch.date)
                throw new StoreError.REFUSED ("Check the dispatch number, item, destination and receipt date.");
            foreach (var line in movements) if (line.purpose == key)
                throw new StoreError.REFUSED ("This delivery reference has already been recorded for this dispatch.");
            if (batch.remaining () <= 0 || e.quantity > batch.remaining () + 1e-9)
                throw new StoreError.REFUSED ("The receipt exceeds the quantity still in transit.");
            foreach (var line in movements) {
                if (line.reverses == 0 || line.date <= date || !line.purpose.has_prefix ("@receipt:%d:".printf (n))) continue;
                var before = shipment (n, add_days (line.date, -1));
                if (before != null && e.quantity > before.remaining () + 1e-9)
                    throw new StoreError.REFUSED ("This backdated receipt would exceed the dispatch before a correction.");
            }
        }
    }

    public string council = "";
    public string region = "";
    /// The Planner plan file whose period calendar this council follows (RESOURCES-PLAN.md, "Periods").
    public string plan_file = "";
    public GenericArray<string> handlers = new GenericArray<string> ();
    public GenericArray<Item> items = new GenericArray<Item> ();
    public GenericArray<Place> places = new GenericArray<Place> ();
    public GenericArray<Period> periods = new GenericArray<Period> ();
    public Commitments commitments = new Commitments ();
    public GenericArray<Movement> movements = new GenericArray<Movement> ();
    /// The stocktakes: when, which places, how many lines and differences (the differences are `counted` movements).
    public GenericArray<Stocktake> stocktakes = new GenericArray<Stocktake> ();
    /// The equipment the workplaces make things with, and its service logs (equipment.vala).
    public GenericArray<Machine> machines = new GenericArray<Machine> ();
    /// The capacity the council states for Planner, product by product, from a period on (equipment.vala).
    public GenericArray<Statement> capacity = new GenericArray<Statement> ();
    /// The plan's products, as the plan file names them (period.vala): what an item can be linked to.
    public GenericArray<PlanProduct> plan_products = new GenericArray<PlanProduct> ();
    /// The periods closed, each with the report and capacity sent to Planner (period.vala).
    public GenericArray<Closing> closings = new GenericArray<Closing> ();
    /// The quotas taken in from Planner, period by period (period.vala).
    public GenericArray<QuotaLine> quotas = new GenericArray<QuotaLine> ();
    /// The requests to the council's Council, and its decisions (requests.vala).
    public GenericArray<Request> requests = new GenericArray<Request> ();
    /// The fingerprints of the keys the council's decisions are signed with; empty takes any valid signature.
    public GenericArray<string> council_keys = new GenericArray<string> ();
    /// Where it's saved; "" for the example.
    public string path = "";
    public Exchange.ImportHistory imports = new Exchange.ImportHistory ();

    public Store (string council) {
        this.council = council;
        handlers.add (DEFAULT_HANDLER);
    }

    // ── items and places ──

    public Item? item (string id) {
        for (int i = 0; i < items.length; i++) if (items[i].id == id) return items[i];
        return null;
    }

    public Place? place (string id) {
        for (int i = 0; i < places.length; i++) if (places[i].id == id) return places[i];
        return null;
    }

    public string item_name (string id) { var x = item (id); return x == null ? id : x.name; }
    public string place_name (string id) { var x = place (id); return x == null ? id : x.name; }

    private string next_id (string prefix, int count) {
        for (int n = count + 1; ; n++) {
            var id = "%s%d".printf (prefix, n);
            if (item (id) == null && place (id) == null) return id;
        }
    }

    private static bool same_name (string a, string b) { return a.strip ().casefold () == b.strip ().casefold (); }

    public Item add_item (string name, string unit, string kind = "material", string product = "", double cover = 0, double floor = 0) throws StoreError {
        if (name.strip ().length == 0) throw new StoreError.REFUSED ("Give the item a name.");
        if (unit.strip ().length == 0) throw new StoreError.REFUSED ("Say what it's counted in: t, l, units, metres…");
        for (int i = 0; i < items.length; i++)
            if (same_name (items[i].name, name)) throw new StoreError.REFUSED ("There's already an item called %s.".printf (items[i].name));
        if (cover < 0 || floor < 0) throw new StoreError.REFUSED ("How much to hold can't be less than nothing.");
        var x = new Item ();
        x.id = next_id ("I", items.length);
        x.name = name.strip ();
        x.unit = unit.strip ();
        x.kind = kind in ITEM_KINDS ? kind : "material";
        x.product = product.strip ();
        x.cover = cover;
        x.floor = floor;
        items.add (x);
        return x;
    }

    public Place add_place (string name, string kind = "store") throws StoreError {
        if (name.strip ().length == 0) throw new StoreError.REFUSED ("Give the place a name.");
        for (int i = 0; i < places.length; i++)
            if (same_name (places[i].name, name)) throw new StoreError.REFUSED ("There's already a place called %s.".printf (places[i].name));
        var x = new Place ();
        x.id = next_id ("L", places.length);
        x.name = name.strip ();
        x.kind = kind in PLACE_KINDS ? kind : "store";
        places.add (x);
        return x;
    }

    public void add_handler (string name) throws StoreError {
        var n = name.strip ();
        if (n.length == 0) throw new StoreError.REFUSED ("Give the handler a name: a team, a store, or the organisation.");
        for (int i = 0; i < handlers.length; i++) if (same_name (handlers[i], n)) throw new StoreError.REFUSED ("%s is already on the list.".printf (handlers[i]));
        handlers.add (n);
    }

    /// Items still in use, in name order.
    public GenericArray<Item> active_items () {
        var list = new GenericArray<Item> ();
        for (int i = 0; i < items.length; i++) if (!items[i].away) list.add (items[i]);
        list.sort ((a, b) => strcmp (a.name.casefold (), b.name.casefold ()));
        return list;
    }

    public GenericArray<Place> active_places (string? kind = null) {
        var list = new GenericArray<Place> ();
        for (int i = 0; i < places.length; i++)
            if (!places[i].away && (kind == null || places[i].kind == kind)) list.add (places[i]);
        return list;
    }

    // ── periods ──

    public int period_of (string date) {
        for (int i = 0; i < periods.length; i++) if (periods[i].holds (date)) return periods[i].number;
        return 0;
    }

    public Closing? closing (int number) {
        for (int i = 0; i < closings.length; i++) if (closings[i].period == number) return closings[i];
        return null;
    }

    public bool is_closed (int number) { return number > 0 && closing (number) != null; }

    /// Refuses a date in a closed period: its figures have gone to Planner.
    private void open_for (string date) throws StoreError {
        int p = period_of (date);
        if (is_closed (p))
            throw new StoreError.REFUSED ("Period %d is closed: its report has gone to Planner. Record it with today's date, and say in the note when it happened.".printf (p));
    }

    public Period? period (int number) {
        for (int i = 0; i < periods.length; i++) if (periods[i].number == number) return periods[i];
        return null;
    }

    /// The period today falls in, or the last of the calendar once it has run out, or 0 with no calendar.
    public int current_period (string now = today ()) {
        int p = period_of (now);
        if (p > 0 || periods.length == 0) return p;
        return periods[periods.length - 1].number;
    }

    /// A calendar of equal periods, as the plan file gives it (period.vala, follow_plan). A movement's period comes
    /// from its date, so a calendar can be set or corrected later; but not one that moves a period already closed.
    public void set_calendar (string first_day, int days, int count) throws StoreError {
        if (!is_date (first_day)) throw new StoreError.REFUSED ("Give the first day as 2026-07-01.");
        if (days < 1 || count < 1) throw new StoreError.REFUSED ("A period needs at least a day.");
        if ((int64) days * count - 1 > days_between (first_day, "9999-12-31"))
            throw new StoreError.REFUSED ("The calendar goes beyond the last supported date. Check its start and period length.");
        for (int i = 0; i < closings.length; i++) {
            int n = closings[i].period;
            var was = period (n);
            var start = add_days (first_day, (n - 1) * days);
            if (was == null || n > count || was.start != start || was.end != add_days (start, days - 1))
                throw new StoreError.REFUSED ("This calendar moves period %d, which is closed and sent to Planner. Ask the planners which calendar is right.".printf (n));
        }
        periods = new GenericArray<Period> ();
        for (int n = 1; n <= count; n++) {
            var start = add_days (first_day, (n - 1) * days);
            periods.add (new Period (n, start, add_days (start, days - 1)));
        }
    }

    // ── the ledger ──

    public Movement? movement (int number) {
        return number >= 1 && number <= movements.length && movements[number - 1].number == number ? movements[number - 1] : null;
    }

    /// The reversal of a movement, if it's been reversed.
    public Movement? reversal_of (int number) {
        for (int i = 0; i < movements.length; i++) if (movements[i].reverses == number) return movements[i];
        return null;
    }

    /// Checks a movement, numbers it, seals it to the one before and adds it. What can't be right is refused, in words.
    public Movement record (Entry e) throws StoreError {
        if (!(e.kind in KINDS)) throw new StoreError.REFUSED ("Choose what happened.");
        var it = item (e.item);
        if (it == null) throw new StoreError.REFUSED ("Choose the item.");
        if (it.away) throw new StoreError.REFUSED ("%s has been put away. Bring it back in Places and items first.".printf (it.name));
        if (!(e.quantity > 0) || !e.quantity.is_finite ()) throw new StoreError.REFUSED ("Say how much, more than nothing.");
        var date = e.date.length == 0 ? today () : e.date;
        if (!is_date (date)) throw new StoreError.REFUSED ("Give the date as 2026-12-15.");
        if (date > add_days (today (), 1)) throw new StoreError.REFUSED ("That date is still to come. Record it when it's happened.");
        open_for (date);
        string from = e.from, to = e.to;
        if (e.kind == "counted") {
            if ((from.length > 0) == (to.length > 0)) throw new StoreError.REFUSED ("Say where it was counted, and whether more or less was found.");
        } else {
            if (kind_takes (e.kind) && from.length == 0) throw new StoreError.REFUSED ("Say which place it was taken from.");
            if (kind_adds (e.kind) && to.length == 0) throw new StoreError.REFUSED ("Say which place it went to.");
            if (!kind_takes (e.kind)) from = "";
            if (!kind_adds (e.kind)) to = "";
            if (e.kind == "moved" && from == to) throw new StoreError.REFUSED ("It was moved to the place it came from. Choose where it went.");
        }
        if (from.length > 0 && place (from) == null) throw new StoreError.REFUSED ("That place isn't in this file.");
        if (to.length > 0 && place (to) == null) throw new StoreError.REFUSED ("That place isn't in this file.");
        if (e.workplace.length > 0 && place (e.workplace) == null) throw new StoreError.REFUSED ("That workplace isn't in this file.");
        if ((e.kind == "lost" || e.kind == "counted") && e.note.strip ().length == 0)
            throw new StoreError.REFUSED (e.kind == "lost" ? "Say why it was lost: spoilt, broken, missing…" : "Say what the count found.");
        if (from.length > 0) {
            double there = on_hand (it.id, from);
            if (e.quantity > there + 1e-9)
                throw new StoreError.REFUSED ("There's only %s %s of %s at %s. Record what came in first, or count it.".printf (
                    quantity_text (there), it.unit, it.name, place_name (from)));
            check_available (it.id, from, e.quantity, date);
        }
        check_shipment (e, date);
        return seal (date, e.kind, it.id, e.quantity, from, to, e.workplace, e.purpose.strip (),
                     e.handler.strip ().length > 0 ? e.handler.strip () : (handlers.length > 0 ? handlers[0] : DEFAULT_HANDLER),
                     e.note.strip (), 0);
    }

    /// Validate the running balance for every line. No caller sees an incomplete stocktake or parts list.
    internal GenericArray<Movement> record_batch (GenericArray<Entry> batch) throws StoreError {
        var posted = new GenericArray<Movement> ();
        int start = movements.length;
        try {
            foreach (var line in batch) posted.add (record (line));
        } catch (StoreError e) {
            while (movements.length > start) movements.remove_index (movements.length - 1);
            throw e;
        }
        return posted;
    }

    private Movement seal (string date, string kind, string item_id, double quantity, string from, string to, string workplace,
                           string purpose, string handler, string note, int reverses) {
        var m = new Movement ();
        m.number = movements.length + 1;
        m.date = date;
        m.kind = kind;
        m.item = item_id;
        m.quantity = quantity;
        m.from = from;
        m.to = to;
        m.workplace = workplace;
        m.purpose = purpose;
        m.handler = handler;
        m.period = period_of (date);
        m.note = note;
        m.reverses = reverses;
        m.previous = movements.length > 0 ? movements[movements.length - 1].hash : "";
        m.hash = m.compute ();
        movements.add (m);
        return m;
    }

    /// Puts a movement right with a new one going the other way, with the reason. The original stays as it was.
    public Movement reverse (int number, string reason, string handler = "", string date = "") throws StoreError {
        var m = movement (number);
        if (m == null) throw new StoreError.REFUSED ("There's no movement %d.".printf (number));
        if (m.reverses > 0) throw new StoreError.REFUSED ("Movement %d is itself a correction. Record what really happened instead.".printf (number));
        var done = reversal_of (number);
        if (done != null) throw new StoreError.REFUSED ("Movement %d was already put right by %d.".printf (number, done.number));
        if (reason.strip ().length == 0) throw new StoreError.REFUSED ("Say why it's being put right.");
        var batch = shipment (number);
        if (batch != null) {
            string effective = date == "" ? today () : date;
            foreach (var receipt in movements)
                if (receipt.purpose.has_prefix ("@receipt:%d:".printf (number)) && (batch.accepted > 1e-9 || receipt.date > effective))
                    throw new StoreError.REFUSED ("Reverse the receipts first and use a date after their corrections.");
        }
        // what was added is taken back from where it went
        if (m.to.length > 0) {
            double there = on_hand (m.item, m.to);
            if (m.quantity > there + 1e-9)
                throw new StoreError.REFUSED ("Only %s %s is left at %s, so this can't be taken back as it was. Count the stock there instead.".printf (
                    quantity_text (there), item (m.item) != null ? item (m.item).unit : "", place_name (m.to)));
        }
        var d = date.length > 0 ? date : today ();
        if (d < m.date) d = m.date;
        open_for (d);
        if (m.to != "") check_available (m.item, m.to, m.quantity, d);
        return seal (d, m.kind, m.item, m.quantity, m.to, m.from, m.workplace, m.purpose,
                     handler.strip ().length > 0 ? handler.strip () : m.handler, reason.strip (), number);
    }

    /// The first movement that doesn't match the chain (changed, removed or reordered), or 0 if all hold.
    public int broken_at () {
        string prev = "";
        for (int i = 0; i < movements.length; i++) {
            var m = movements[i];
            if (m.number != i + 1 || m.previous != prev || m.compute () != m.hash) return i + 1;
            prev = m.hash;
        }
        return 0;
    }

    // ── stock ──

    /// How much of an item there is at a place ("" for everywhere), from the movements up to and including `upto` ("" for all).
    public double on_hand (string item_id, string place_id = "", string upto = "") {
        double total = 0;
        for (int i = 0; i < movements.length; i++) {
            var m = movements[i];
            if (m.item != item_id || (upto.length > 0 && m.date > upto)) continue;
            if (m.to.length > 0 && (place_id.length == 0 || m.to == place_id)) total += m.quantity;
            if (m.from.length > 0 && (place_id.length == 0 || m.from == place_id)) total -= m.quantity;
        }
        return Math.fabs (total) < 1e-9 ? 0 : total;
    }

    public double available (string item_id, string place_id = "", string upto = "") {
        double free = on_hand (item_id, place_id, upto) - commitments.total (item_id, place_id, upto);
        return Math.fabs (free) < 1e-9 ? 0 : free;
    }

    private void check_available (string item, string place, double quantity, string date) throws StoreError {
        if (commitments.entries.length == 0) return;
        double free = commitments.minimum (this, item, place, date);
        if (free <= 0 || quantity - free >= 1e-9)
            throw new StoreError.REFUSED ("Only %s is available at %s on that date after allowing for later movements and commitments. Check Stock before releasing anything.".printf (
                quantity_text (free), place_name (place)));
    }

    /// Where an item is: the places holding any, most first.
    public GenericArray<Place> where (string item_id) {
        var list = new GenericArray<Place> ();
        for (int i = 0; i < places.length; i++) if (on_hand (item_id, places[i].id) > 0) list.add (places[i]);
        list.sort_with_data ((a, b) => {
            double x = on_hand (item_id, a.id), y = on_hand (item_id, b.id);
            return x > y ? -1 : (x < y ? 1 : 0);
        });
        return list;
    }

    /// The total of one kind of movement for an item in a period, reversals taken off.
    public double total (string item_id, string kind, int period) {
        double t = 0;
        for (int i = 0; i < movements.length; i++) {
            var m = movements[i];
            // the period from the date, by the calendar as it is now (the sealed number is the one it had then)
            if (m.item == item_id && m.kind == kind && period_of (m.date) == period) t += m.sign () * m.quantity;
        }
        return t;
    }

    /// What an item goes through in a period: used to make things plus handed out (RESOURCES-PLAN.md, "lasts").
    public double use_in (string item_id, int period) {
        return total (item_id, "used", period) + total (item_id, "handed-out", period);
    }

    /// Use per period over the last three complete periods before `now`'s; −1 when there's no complete period yet.
    public double use_rate (string item_id, string now = today ()) {
        int cur = current_period (now);
        if (cur <= 1) return -1;
        double sum = 0;
        int n = 0;
        for (int p = cur - 1; p >= 1 && n < 3; p--, n++) sum += use_in (item_id, p);
        return n == 0 ? -1 : sum / n;
    }

    /// How many periods the stock lasts at the rate it's used; −1 when it isn't being used.
    public double lasts (string item_id, string now = today ()) {
        double rate = use_rate (item_id, now);
        if (rate <= 0) return -1;
        return available (item_id, "", now) / rate;
    }

    public Standing standing (Item it, string now = today ()) {
        double have = available (it.id, "", now);
        if (it.floor > 0 && have < it.floor) return Standing.SHORT;
        double l = lasts (it.id, now);
        if (l < 0) return have > 0 || it.floor > 0 ? Standing.ENOUGH : Standing.UNUSED;
        if (it.cover > 0 && l < it.cover) return Standing.SHORT;
        // more than it needs: three times what it should hold, and never less than two periods' worth (only for
        // what has an amount to hold: a spare part kept above a floor isn't a surplus for being used slowly)
        if (it.cover > 0 && l > double.max (it.cover * 3, 2)) return Standing.SURPLUS;
        return Standing.ENOUGH;
    }

    // ── Planner's figures (version 2 of its report: produced, depleted, stock, lost) ──

    /// One council's figures for each linked Planner product in a period. "used" never counts as depleted: Planner's
    /// input–output table already holds inputs (RESOURCES-PLAN.md, "Why used and handed out are apart").
    public GenericArray<Figures> figures (int period_number) {
        var list = new GenericArray<Figures> ();
        var p = period (period_number);
        string end = p != null ? p.end : "";
        for (int i = 0; i < items.length; i++) {
            var it = items[i];
            if (it.product.length == 0) continue;
            Figures? f = null;
            for (int k = 0; k < list.length; k++) if (list[k].product == it.product) f = list[k];
            if (f == null) { f = new Figures (); f.product = it.product; list.add (f); }
            f.produced += total (it.id, "made", period_number);
            f.depleted += total (it.id, "handed-out", period_number);
            f.lost += total (it.id, "lost", period_number);
            f.stock += on_hand (it.id, "", end);
            f.reserved += commitments.total (it.id, "", end);
        }
        return list;
    }

    // ── the file ──

    public string to_json () {
        var b = new Json.Builder ();
        b.begin_object ();
        J.put (b, "format", FORMAT);
        J.puti (b, "version", commitments.entries.length == 0 ? 1 : VERSION);
        if (commitments.entries.length > 0) {
            J.put (b, "commitment-head", commitments.entries[commitments.entries.length - 1].hash);
            b.set_member_name ("commitments"); b.begin_array ();
            foreach (var h in commitments.entries) h.write (b);
            b.end_array ();
        }
        J.put (b, "council", council);
        J.put (b, "region", region);
        J.put (b, "plan-file", plan_file);
        imports.write (b);
        b.set_member_name ("handlers"); b.begin_array ();
        for (int i = 0; i < handlers.length; i++) b.add_string_value (handlers[i]);
        b.end_array ();
        b.set_member_name ("periods"); b.begin_array ();
        for (int i = 0; i < periods.length; i++) {
            b.begin_object ();
            J.puti (b, "number", periods[i].number); J.put (b, "start", periods[i].start); J.put (b, "end", periods[i].end);
            b.end_object ();
        }
        b.end_array ();
        b.set_member_name ("places"); b.begin_array (); for (int i = 0; i < places.length; i++) places[i].write (b); b.end_array ();
        b.set_member_name ("items"); b.begin_array (); for (int i = 0; i < items.length; i++) items[i].write (b); b.end_array ();
        b.set_member_name ("movements"); b.begin_array (); for (int i = 0; i < movements.length; i++) movements[i].write (b); b.end_array ();
        b.set_member_name ("stocktakes"); b.begin_array (); for (int i = 0; i < stocktakes.length; i++) stocktakes[i].write (b); b.end_array ();
        b.set_member_name ("equipment"); b.begin_array (); for (int i = 0; i < machines.length; i++) machines[i].write (b); b.end_array ();
        b.set_member_name ("capacity"); b.begin_array (); for (int i = 0; i < capacity.length; i++) capacity[i].write (b); b.end_array ();
        b.set_member_name ("plan-products"); b.begin_array (); for (int i = 0; i < plan_products.length; i++) plan_products[i].write (b); b.end_array ();
        b.set_member_name ("closings"); b.begin_array (); for (int i = 0; i < closings.length; i++) closings[i].write (b); b.end_array ();
        b.set_member_name ("quotas"); b.begin_array (); for (int i = 0; i < quotas.length; i++) quotas[i].write (b); b.end_array ();
        b.set_member_name ("requests"); b.begin_array (); for (int i = 0; i < requests.length; i++) requests[i].write (b); b.end_array ();
        b.set_member_name ("council-keys"); b.begin_array (); for (int i = 0; i < council_keys.length; i++) b.add_string_value (council_keys[i]); b.end_array ();
        b.end_object ();
        var g = new Json.Generator ();
        g.pretty = true;
        g.indent = 2;
        g.set_root (b.get_root ());
        return g.to_data (null);
    }

    public static Store from_json (string text) throws Error {
        var p = new Json.Parser ();
        p.load_from_data (text, -1);
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT || J.s (root.get_object (), "format") != FORMAT)
            throw new StoreError.REFUSED ("This isn't a Resources file.");
        var o = root.get_object ();
        int version = Crimson.Core.document_version (o, "version", VERSION, 1);
        // A damaged list is refused. Opened as an empty one, the next save would write the loss back.
        bool whole = o.has_member ("items") && o.get_member ("items").get_node_type () == Json.NodeType.ARRAY;
        if (whole) foreach (var n in o.get_array_member ("items").get_elements ())
            whole = whole && n.get_node_type () == Json.NodeType.OBJECT;
        if (!whole) throw new Crimson.Core.DocumentError.INVALID_FORMAT ("The item list is missing or damaged.");
        var s = new Store (J.s (o, "council", "Council"));
        s.region = J.s (o, "region");
        s.plan_file = J.s (o, "plan-file");
        s.imports.read (o);
        if (o.has_member ("handlers") && o.get_member ("handlers").get_node_type () == Json.NodeType.ARRAY) {
            s.handlers = new GenericArray<string> ();
            foreach (var n in o.get_array_member ("handlers").get_elements ())
                if (n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string)) s.handlers.add (n.get_string ());
            if (s.handlers.length == 0) s.handlers.add (DEFAULT_HANDLER);
        }
        J.each (o, "periods", (x) => s.periods.add (new Period (J.i (x, "number"), J.s (x, "start"), J.s (x, "end"))));
        J.each (o, "places", (x) => s.places.add (Place.read (x)));
        J.each (o, "items", (x) => s.items.add (Item.read (x)));
        J.each (o, "movements", (x) => s.movements.add (Movement.read (x)));
        J.each (o, "stocktakes", (x) => s.stocktakes.add (Stocktake.read (x)));
        J.each (o, "equipment", (x) => s.machines.add (Machine.read (x)));
        J.each (o, "capacity", (x) => s.capacity.add (Statement.read (x)));
        J.each (o, "plan-products", (x) => s.plan_products.add (PlanProduct.read (x)));
        J.each (o, "closings", (x) => s.closings.add (Closing.read (x)));
        J.each (o, "quotas", (x) => s.quotas.add (QuotaLine.read (x)));
        J.each (o, "requests", (x) => s.requests.add (Request.read (x)));
        if (o.has_member ("council-keys") && o.get_member ("council-keys").get_node_type () == Json.NodeType.ARRAY)
            foreach (var n in o.get_array_member ("council-keys").get_elements ())
                if (n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string)) s.council_keys.add (n.get_string ());
        // An early file with commitment data must still verify the entire history.
        if (version == 2 || o.has_member ("commitments") || o.has_member ("commitment-head"))
            s.commitments.read (s, o);
        return s;
    }

    public void save (Crimson.Core.Recovery? recovery = null) throws Error {
        if (path.length == 0) throw new StoreError.REFUSED ("No file to save to.");
        working.save (path, to_json (), recovery);
    }

    internal void save_copy (string folder) throws Error {
        path = working.save_copy (folder, ".resources.json", to_json ());
    }

    public static Store load (string path) throws Error {
        var text = Crimson.Core.read_text (path);
        var s = from_json (text);
        s.working = new Crimson.Core.WorkingFile.loaded (path, text);
        s.path = path;
        return s;
    }

    /// A line of the ledger in words: "Handed out 40 t of Produce from Main store, for Canteen".
    public string describe (Movement m) {
        var it = item (m.item);
        string unit = it != null ? it.unit : "";
        var sb = new StringBuilder ();
        if (m.reverses > 0) sb.append ("Put right %d: ".printf (m.reverses));
        if (m.kind == "counted") {
            sb.append ("Counted %s %s of %s %s than recorded at %s".printf (quantity_text (m.quantity), unit, item_name (m.item),
                       m.to.length > 0 ? "more" : "less", place_name (m.to.length > 0 ? m.to : m.from)));
        } else {
            sb.append ("%s %s %s of %s".printf (kind_verb (m.kind), quantity_text (m.quantity), unit, item_name (m.item)));
            if (m.from.length > 0 && m.to.length > 0) sb.append (" from %s to %s".printf (place_name (m.from), place_name (m.to)));
            else if (m.from.length > 0) sb.append (" from %s".printf (place_name (m.from)));
            else if (m.to.length > 0) sb.append (" into %s".printf (place_name (m.to)));
        }
        if (m.workplace.length > 0)
            sb.append ((m.kind == "made" ? ", by %s" : m.kind == "handed-out" ? ", through %s" : ", for %s").printf (place_name (m.workplace)));
        else if (m.purpose.length > 0) sb.append (", for %s".printf (m.purpose));
        return sb.str;
    }
}

/// "about 2 periods", "about half a period", in no more precision than a rate of use has.
public string lasts_text (double periods) {
    if (periods < 0) return "not used lately";
    if (periods < 0.1) return "less than a tenth of a period";
    if (periods < 0.35) return "about a quarter of a period";
    if (periods < 0.65) return "about half a period";
    if (periods < 0.9) return "about three quarters of a period";
    if (periods < 1.5) return "about 1 period";
    if (periods < 10) return "about %d periods".printf ((int) Math.rint (periods));
    return "more than 10 periods";
}

public string standing_words (Standing s) {
    switch (s) {
    case Standing.SHORT: return "Short";
    case Standing.SURPLUS: return "More than needed";
    case Standing.UNUSED: return "None held";
    default: return "Enough";
    }
}

/// A file name for a council: "ashford", "cedar-falls".
public string file_stem (string name) {
    var sb = new StringBuilder ();
    int at = 0;
    unichar c;
    var down = name.down ();
    while (down.get_next_char (ref at, out c)) sb.append_unichar (c.isalnum () ? c : '-');
    string b = sb.str;
    while (b.contains ("--")) b = b.replace ("--", "-");
    while (b.has_prefix ("-")) b = b.substring (1);
    while (b.has_suffix ("-")) b = b.substring (0, b.length - 1);
    return b.length > 0 ? b : "council";
}

}
