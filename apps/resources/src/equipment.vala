// SPDX-License-Identifier: GPL-3.0-or-later
// Equipment, upkeep and capacity (RESOURCES-PLAN.md, "Capacity" and "Screens"). A machine is kept at a workplace and
// may make an item, so much a period at full use; its condition is working, needs repair, or out of service since a
// day; its upkeep falls due every so many days, or so many hours of running where it has a counter; its service log
// says what was done, with the parts used recorded as `used` movements in the ledger. Upkeep is due on a machine,
// never on a person: nothing here names who did the work (PRINCIPLES.md, 12).
//
// Capacity is stated by the council (the owner's answer 4); the equipment's figure is the guide beside it: each
// working machine's output in a period, less the share of the period its planned upkeep takes, summed by Planner
// product. A machine out of service counts nothing until it's back. No GTK here.
namespace Resources {

public const string[] CONDITIONS = { "working", "repair", "out" };

public string condition_words (string c) {
    switch (c) {
    case "repair": return "Needs repair";
    case "out": return "Out of service";
    default: return "Working";
    }
}

/// A line of a machine's service log.
public class ServiceEntry : Object {
    public string date = "";
    /// "upkeep", "fault" (needs repair), "out" (out of service), "back" (back in service), "reading" (the counter)
    public string kind = "";
    public string what = "";
    /// The counter's reading then, or less than nothing.
    public double hours = -1;
    /// The `used` movements that recorded the parts.
    public GenericArray<int> parts = new GenericArray<int> ();

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "date", date); J.put (b, "kind", kind); J.put (b, "what", what); J.putd (b, "hours", hours);
        b.set_member_name ("parts"); b.begin_array ();
        for (int i = 0; i < parts.length; i++) b.add_int_value (parts[i]);
        b.end_array ();
        b.end_object ();
    }

    public static ServiceEntry read (Json.Object o) {
        var e = new ServiceEntry ();
        e.date = J.s (o, "date"); e.kind = J.s (o, "kind"); e.what = J.s (o, "what"); e.hours = J.d (o, "hours", -1);
        if (o.has_member ("parts") && o.get_member ("parts").get_node_type () == Json.NodeType.ARRAY)
            foreach (var n in o.get_array_member ("parts").get_elements ())
                if (n.get_node_type () == Json.NodeType.VALUE) e.parts.add ((int) n.get_int ());
        return e;
    }
}

public class Machine : Object {
    public string id = "";
    public string name = "";
    public string kind = "";
    /// The workplace (or store) it's kept at.
    public string place = "";
    /// The item it makes, or "" (a forklift makes nothing).
    public string makes = "";
    /// How much of it in a period at full use.
    public double output;
    public string condition = "working";
    /// Since when it's needed repair or been out of service.
    public string since = "";
    /// Upkeep every so many days, or every so many hours of running (one or the other, or neither).
    public int every_days;
    public double every_hours;
    /// How many days an upkeep takes it out of use.
    public double takes_days;
    public string last_upkeep = "";
    /// Its counter, or less than nothing when it has none; and the counter at its last upkeep.
    public double hours = -1;
    public double hours_at_upkeep;
    public bool away;
    public GenericArray<ServiceEntry> log = new GenericArray<ServiceEntry> ();

    public bool has_counter () { return hours >= 0; }

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "id", id); J.put (b, "name", name); J.put (b, "kind", kind); J.put (b, "place", place);
        J.put (b, "makes", makes); J.putd (b, "output", output); J.put (b, "condition", condition); J.put (b, "since", since);
        J.puti (b, "every-days", every_days); J.putd (b, "every-hours", every_hours); J.putd (b, "takes-days", takes_days);
        J.put (b, "last-upkeep", last_upkeep); J.putd (b, "hours", hours); J.putd (b, "hours-at-upkeep", hours_at_upkeep);
        J.putb (b, "away", away);
        b.set_member_name ("log"); b.begin_array (); for (int i = 0; i < log.length; i++) log[i].write (b); b.end_array ();
        b.end_object ();
    }

    public static Machine read (Json.Object o) {
        var m = new Machine ();
        m.id = J.s (o, "id"); m.name = J.s (o, "name"); m.kind = J.s (o, "kind"); m.place = J.s (o, "place");
        m.makes = J.s (o, "makes"); m.output = J.d (o, "output"); m.condition = J.s (o, "condition", "working");
        m.since = J.s (o, "since"); m.every_days = J.i (o, "every-days"); m.every_hours = J.d (o, "every-hours");
        m.takes_days = J.d (o, "takes-days"); m.last_upkeep = J.s (o, "last-upkeep"); m.hours = J.d (o, "hours", -1);
        m.hours_at_upkeep = J.d (o, "hours-at-upkeep"); m.away = J.b (o, "away");
        J.each (o, "log", (x) => m.log.add (ServiceEntry.read (x)));
        return m;
    }
}

/// The capacity a council states for a Planner product, from a period on, until it states another.
public class Statement : Object {
    public string product = "";
    public int period;
    public double amount;
    public string reason = "";
    public string date = "";

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "product", product); J.puti (b, "period", period); J.putd (b, "amount", amount);
        J.put (b, "reason", reason); J.put (b, "date", date);
        b.end_object ();
    }

    public static Statement read (Json.Object o) {
        var x = new Statement ();
        x.product = J.s (o, "product"); x.period = J.i (o, "period"); x.amount = J.d (o, "amount");
        x.reason = J.s (o, "reason"); x.date = J.s (o, "date");
        return x;
    }
}

/// A part used in an upkeep: so much of an item, from a place.
public class PartUse : Object {
    public string item = "";
    public double quantity;
    public string from = "";

    public PartUse (string item, double quantity, string from) { this.item = item; this.quantity = quantity; this.from = from; }
}

public Machine? machine (Store s, string id) {
    for (int i = 0; i < s.machines.length; i++) if (s.machines[i].id == id) return s.machines[i];
    return null;
}

public GenericArray<Machine> active_machines (Store s) {
    var list = new GenericArray<Machine> ();
    for (int i = 0; i < s.machines.length; i++) if (!s.machines[i].away) list.add (s.machines[i]);
    return list;
}

private void check_day (string date) throws StoreError {
    if (!is_date (date)) throw new StoreError.REFUSED ("Give the date as 2026-12-15.");
    if (date > add_days (today (), 1)) throw new StoreError.REFUSED ("That date is still to come. Record it when it's happened.");
}

public Machine add_machine (Store s, string name, string place, string kind = "", string makes = "", double output = 0,
                            int every_days = 0, double every_hours = 0, double takes_days = 0, double hours = -1) throws StoreError {
    var n = name.strip ();
    if (n.length == 0) throw new StoreError.REFUSED ("Give the machine a name: Lathe 2, Spinning frame 1…");
    for (int i = 0; i < s.machines.length; i++)
        if (s.machines[i].name.casefold () == n.casefold ()) throw new StoreError.REFUSED ("There's already a machine called %s.".printf (s.machines[i].name));
    if (s.place (place) == null) throw new StoreError.REFUSED ("Say where it's kept.");
    if (makes.length > 0 && s.item (makes) == null) throw new StoreError.REFUSED ("That item isn't in this file.");
    if (output < 0 || every_days < 0 || every_hours < 0 || takes_days < 0) throw new StoreError.REFUSED ("These can't be less than nothing.");
    if (makes.length > 0 && output <= 0) throw new StoreError.REFUSED ("Say how much it makes in a period at full use.");
    if (every_days > 0 && every_hours > 0) throw new StoreError.REFUSED ("Upkeep is every so many days, or every so many hours of running: choose one.");
    if (every_hours > 0 && hours < 0) hours = 0;
    var m = new Machine ();
    for (int k = s.machines.length + 1; ; k++) if (machine (s, "E%d".printf (k)) == null) { m.id = "E%d".printf (k); break; }
    m.name = n;
    m.place = place;
    m.kind = kind.strip ();
    m.makes = makes;
    m.output = makes.length > 0 ? output : 0;
    m.every_days = every_days;
    m.every_hours = every_hours;
    m.takes_days = takes_days;
    m.hours = hours;
    m.hours_at_upkeep = hours > 0 ? hours : 0;
    s.machines.add (m);
    return m;
}

/// Working, needs repair, or out of service since a day; each change goes into the machine's log with what's wrong.
public void set_condition (Store s, Machine m, string condition, string date, string note) throws StoreError {
    if (!(condition in CONDITIONS)) throw new StoreError.REFUSED ("Choose working, needs repair or out of service.");
    if (condition == m.condition) throw new StoreError.REFUSED ("%s is already: %s.".printf (m.name, condition_words (condition).down ()));
    check_day (date);
    if (condition != "working" && note.strip ().length == 0)
        throw new StoreError.REFUSED ("Say what's wrong with %s.".printf (m.name));
    var e = new ServiceEntry ();
    e.date = date;
    e.kind = condition == "working" ? "back" : condition == "repair" ? "fault" : "out";
    e.what = note.strip ();
    m.log.add (e);
    m.condition = condition;
    m.since = condition == "working" ? "" : date;
}

/// Records an upkeep: what was done, the counter's reading, and the parts used (each a `used` movement for the
/// machine's workplace). Everything is checked before anything is recorded. `fixed` puts it back in service.
public ServiceEntry record_upkeep (Store s, Machine m, string date, string what, GenericArray<PartUse> parts,
                                  double hours = -1, string handler = "", bool fixed = false) throws StoreError {
    check_day (date);
    if (what.strip ().length == 0) throw new StoreError.REFUSED ("Say what was done to %s.".printf (m.name));
    if (hours >= 0 && m.has_counter () && hours < m.hours)
        throw new StoreError.REFUSED ("The counter can't go back: %s read %s hours last time.".printf (m.name, quantity_text (m.hours)));
    // the parts, added up by item and place, against what's there
    for (int i = 0; i < parts.length; i++) {
        var p = parts[i];
        var it = s.item (p.item);
        if (it == null) throw new StoreError.REFUSED ("Choose the part used.");
        if (!(p.quantity > 0)) throw new StoreError.REFUSED ("Say how much %s was used.".printf (it.name));
        if (s.place (p.from) == null) throw new StoreError.REFUSED ("Say where the %s came from.".printf (it.name));
        double wanted = 0;
        for (int k = 0; k < parts.length; k++) if (parts[k].item == p.item && parts[k].from == p.from) wanted += parts[k].quantity;
        double there = s.on_hand (p.item, p.from, date);
        if (wanted > there + 1e-9)
            throw new StoreError.REFUSED ("There's only %s %s of %s at %s.".printf (quantity_text (there), it.unit, it.name, s.place_name (p.from)));
    }
    var e = new ServiceEntry ();
    e.date = date;
    e.kind = "upkeep";
    e.what = what.strip ();
    e.hours = hours;
    var batch = new GenericArray<Entry> ();
    for (int i = 0; i < parts.length; i++) {
        var en = new Entry ();
        en.date = date;
        en.kind = "used";
        en.item = parts[i].item;
        en.quantity = parts[i].quantity;
        en.from = parts[i].from;
        en.workplace = s.place (m.place) != null ? m.place : "";
        en.purpose = m.name;
        en.handler = handler;
        en.note = "Upkeep of %s: %s".printf (m.name, e.what);
        batch.add (en);
    }
    foreach (var movement in s.record_batch (batch)) e.parts.add (movement.number);
    m.log.add (e);
    if (m.last_upkeep.length == 0 || date >= m.last_upkeep) m.last_upkeep = date;
    if (hours >= 0) { m.hours = hours; m.hours_at_upkeep = hours; }
    else if (m.has_counter ()) m.hours_at_upkeep = m.hours;
    if (fixed && m.condition != "working") {
        m.condition = "working";
        m.since = "";
    }
    return e;
}

/// A reading of the counter, so upkeep by hours of running falls due when it should.
public void record_reading (Store s, Machine m, double hours, string date) throws StoreError {
    check_day (date);
    if (!m.has_counter ()) throw new StoreError.REFUSED ("%s has no counter.".printf (m.name));
    if (hours < m.hours) throw new StoreError.REFUSED ("The counter can't go back: %s read %s hours last time.".printf (m.name, quantity_text (m.hours)));
    var e = new ServiceEntry ();
    e.date = date;
    e.kind = "reading";
    e.what = "Counter read";
    e.hours = hours;
    m.log.add (e);
    m.hours = hours;
}

/// Where a machine's upkeep stands: due (or past due), soon, and in words.
public class Upkeep : Object {
    public bool due;
    public bool soon;
    public string text = "";
}

public Upkeep upkeep (Machine m, string now = today ()) {
    var u = new Upkeep ();
    if (m.every_days > 0) {
        if (m.last_upkeep.length == 0) { u.due = true; u.text = "upkeep due: none recorded yet"; return u; }
        string next = add_days (m.last_upkeep, m.every_days);
        int d = days_between (now, next);
        if (d < 0) { u.due = true; u.text = d == -1 ? "upkeep overdue by 1 day" : "upkeep overdue by %d days".printf (-d); }
        else if (d == 0) { u.due = true; u.text = "upkeep due today"; }
        else if (d <= 7) { u.soon = true; u.text = d == 1 ? "upkeep due tomorrow" : "upkeep due in %d days".printf (d); }
        else u.text = "next upkeep in %d days, on %s".printf (d, day_text (next, now));
    } else if (m.every_hours > 0) {
        double run = m.hours - m.hours_at_upkeep;
        double left = m.every_hours - run;
        if (left <= 0) { u.due = true; u.text = "upkeep due: %s hours run since the last".printf (quantity_text (Math.rint (run))); }
        else if (left <= m.every_hours * 0.1) { u.soon = true; u.text = "upkeep due in %s hours of running".printf (quantity_text (Math.rint (left))); }
        else u.text = "next upkeep in %s hours of running".printf (quantity_text (Math.rint (left)));
    } else {
        u.text = "no upkeep schedule";
    }
    return u;
}

/// How many days a period has (from Planner's calendar; 30 without one).
public int period_days (Store s, int period) {
    var p = s.period (period);
    return p != null ? days_between (p.start, p.end) + 1 : 30;
}

/// The share of a period a machine's planned upkeep takes: the days an upkeep takes, over the days between upkeeps
/// (by hours of running, as if it ran around the clock: the most upkeep it could need).
public double upkeep_share (Machine m) {
    if (m.takes_days <= 0) return 0;
    if (m.every_days > 0) return double.min (1, m.takes_days / m.every_days);
    if (m.every_hours > 0) return double.min (1, m.takes_days * 24 / m.every_hours);
    return 0;
}

/// What a machine can make in a period: its output less its upkeep's share; nothing while out of service.
public double machine_capacity (Machine m) {
    if (m.away || m.condition == "out" || m.makes.length == 0) return 0;
    return m.output * (1 - upkeep_share (m));
}

/// The Planner products that are made here: linked items that a machine makes, or that have a statement.
public GenericArray<string> capacity_products (Store s) {
    var list = new GenericArray<string> ();
    for (int i = 0; i < s.items.length; i++) {
        var it = s.items[i];
        if (it.product.length == 0 || it.away) continue;
        bool made = stated (s, it.product, int.MAX) != null;
        for (int k = 0; k < s.machines.length && !made; k++) if (s.machines[k].makes == it.id && !s.machines[k].away) made = true;
        bool seen = false;
        for (int k = 0; k < list.length; k++) if (list[k] == it.product) seen = true;
        if (made && !seen) list.add (it.product);
    }
    return list;
}

/// The machines that make a Planner product (through the items linked to it).
public GenericArray<Machine> machines_for (Store s, string product) {
    var list = new GenericArray<Machine> ();
    for (int i = 0; i < s.machines.length; i++) {
        var m = s.machines[i];
        if (m.away || m.makes.length == 0) continue;
        var it = s.item (m.makes);
        if (it != null && it.product == product) list.add (m);
    }
    return list;
}

/// The equipment's figure for a product: what the working machines can make in a period.
public double equipment_capacity (Store s, string product) {
    double t = 0;
    var ms = machines_for (s, product);
    for (int i = 0; i < ms.length; i++) t += machine_capacity (ms[i]);
    return t;
}

/// The statement in force for a product in a period: the latest from that period or before.
public Statement? stated (Store s, string product, int period) {
    Statement? best = null;
    for (int i = 0; i < s.capacity.length; i++) {
        var c = s.capacity[i];
        if (c.product != product || c.period > period) continue;
        if (best == null || c.period >= best.period) best = c;
    }
    return best;
}

/// The council states its capacity for a product from a period on. A figure more than a tenth from the equipment's
/// needs its reason (many limits aren't machines: land, a season, a skill).
public Statement state_capacity (Store s, string product, int period, double amount, string reason, string date = today ()) throws StoreError {
    if (product.strip ().length == 0) throw new StoreError.REFUSED ("Choose the product.");
    if (amount < 0 || !amount.is_finite ()) throw new StoreError.REFUSED ("Capacity can't be less than nothing.");
    double guide = equipment_capacity (s, product);
    if (guide > 0 && Math.fabs (amount - guide) > guide * 0.1 && reason.strip ().length == 0)
        throw new StoreError.REFUSED ("Say why it differs from what the equipment can make (%s): the harvest, a season, a skill…".printf (
            quantity_text (Math.rint (guide))));
    for (int i = 0; i < s.capacity.length; i++)
        if (s.capacity[i].product == product && s.capacity[i].period == period) s.capacity.remove_index (i--);
    var c = new Statement ();
    c.product = product;
    c.period = period;
    c.amount = amount;
    c.reason = reason.strip ();
    c.date = date;
    s.capacity.add (c);
    return c;
}

/// A product's name and unit as the items linked to it give them ("Steel", "t").
public string product_name (Store s, string product) {
    for (int i = 0; i < s.items.length; i++) if (s.items[i].product == product) return s.items[i].name;
    return product;
}

public string product_unit (Store s, string product) {
    for (int i = 0; i < s.items.length; i++) if (s.items[i].product == product) return s.items[i].unit;
    return "";
}

}
