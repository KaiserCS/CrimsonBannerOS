// SPDX-License-Identifier: GPL-3.0-or-later
// The Overview's words (RESOURCES-PLAN.md, "Screens"): the sentence that says how a council stands, where it is in the
// period, and what needs attention, each with its own next step. No GTK here.
namespace Resources {

/// Something that needs attention, and what it's about.
public class Attention : Object {
    /// "chain", "close", "short", "out", "repair", "upkeep", "capacity", "quota", "request", "ask", "count", "surplus"
    public string kind = "";
    public string item = "";
    public string text = "";

    public Attention (string kind, string item, string text) { this.kind = kind; this.item = item; this.text = text; }
}

/// Whole days from one date to another (negative when `to` is earlier).
public int days_between (string from, string to) {
    if (!is_date (from) || !is_date (to)) return 0;
    var a = Date ();
    a.set_dmy ((DateDay) int.parse (from.substring (8, 2)), int.parse (from.substring (5, 2)), (DateYear) int.parse (from.substring (0, 4)));
    var b = Date ();
    b.set_dmy ((DateDay) int.parse (to.substring (8, 2)), int.parse (to.substring (5, 2)), (DateYear) int.parse (to.substring (0, 4)));
    return (int) b.get_julian () - (int) a.get_julian ();
}

/// "today", "yesterday", "3 days ago".
public string ago_words (string date, string now = today ()) {
    int d = days_between (date, now);
    if (d <= 0) return "today";
    if (d == 1) return "yesterday";
    return "%d days ago".printf (d);
}

/// "Ashford holds 12 kinds of things. 2 are short and 1 is more than it needs."
public string summary (Store s, string now = today ()) {
    var items = s.active_items ();
    int shorts = 0, surplus = 0;
    for (int i = 0; i < items.length; i++) {
        var st = s.standing (items[i], now);
        if (st == Standing.SHORT) shorts++;
        else if (st == Standing.SURPLUS) surplus++;
    }
    var sb = new StringBuilder ();
    if (items.length == 1) sb.append ("%s holds 1 kind of thing.".printf (s.council));
    else sb.append ("%s holds %d kinds of things.".printf (s.council, items.length));
    if (shorts == 1) sb.append (" 1 is short");
    else if (shorts > 1) sb.append (" %d are short".printf (shorts));
    if (shorts > 0 && surplus > 0) sb.append (" and");
    if (surplus == 1) sb.append (" 1 is more than it needs");
    else if (surplus > 1) sb.append (" %d are more than they need".printf (surplus));
    if (shorts > 0 || surplus > 0) sb.append (".");
    int due = upkeep_due (s, now).length;
    if (due == 1) sb.append (" Upkeep is due on 1 machine.");
    else if (due > 1) sb.append (" Upkeep is due on %d machines.".printf (due));
    return sb.str;
}

/// The machines whose upkeep is due or past due.
public GenericArray<Machine> upkeep_due (Store s, string now = today ()) {
    var list = new GenericArray<Machine> ();
    var ms = active_machines (s);
    for (int i = 0; i < ms.length; i++) if (upkeep (ms[i], now).due) list.add (ms[i]);
    return list;
}

/// "Period 6 · 12 days left · last counted 20 days ago", from what's known.
public string period_line (Store s, string now = today ()) {
    var parts = new GenericArray<string> ();
    int cur = s.period_of (now);
    var p = s.period (cur);
    if (p != null) {
        parts.add ("Period %d".printf (cur));
        int left = days_between (now, p.end);
        if (left <= 0) parts.add ("its last day");
        else if (left == 1) parts.add ("1 day left");
        else parts.add ("%d days left".printf (left));
    } else if (s.periods.length > 0) {
        parts.add ("Past the last period of the calendar");
    }
    var last = last_count (s);
    parts.add (last != null ? "last counted %s".printf (ago_words (last.date, now)) : "not counted yet");
    var sb = new StringBuilder ();
    for (int i = 0; i < parts.length; i++) sb.append ((i > 0 ? " · " : "") + parts[i]);
    var line = sb.str;
    return line.substring (0, 1).up () + line.substring (1);
}

/// Whether the stores have been counted this period (or, with no calendar, in the last 30 days).
public bool counted_lately (Store s, string now = today ()) {
    var last = last_count (s);
    if (last == null) return false;
    var p = s.period (s.period_of (now));
    if (p != null) return last.date >= p.start;
    return days_between (last.date, now) <= 30;
}

/// What needs attention, the most pressing first: a broken ledger, a period ready to close, what's short, equipment out of service or needing
/// repair, upkeep due, capacity stated above what's working, quotas above capacity, agreed requests still to come and
/// requests not sent, a count that's due, then surpluses.
public GenericArray<Attention> attention (Store s, string now = today ()) {
    var list = new GenericArray<Attention> ();
    int broken = s.broken_at ();
    if (broken > 0)
        list.add (new Attention ("chain", "", "The ledger was changed after it was recorded, at movement %d".printf (broken)));
    int closable = next_to_close (s, now);
    if (closable > 0)
        list.add (new Attention ("close", "%d".printf (closable), "Period %d ended on %s: close it to send its report and capacity to Planner".printf (
            closable, day_text (s.period (closable).end, now))));
    var items = s.active_items ();
    for (int i = 0; i < items.length; i++) {
        var it = items[i];
        if (s.standing (it, now) != Standing.SHORT) continue;
        double have = s.available (it.id, "", now);
        string why;
        if (it.floor > 0 && have < it.floor)
            why = "below its floor of %s %s".printf (quantity_text (it.floor), it.unit);
        else
            why = "lasts %s; it should hold %s".printf (lasts_text (s.lasts (it.id, now)), periods_words (it.cover));
        list.add (new Attention ("short", it.id, "%s: %s %s%s, %s".printf (it.name, quantity_text (have), it.unit, s.commitments.total (it.id, "", now) > 0 ? " available" : "", why)));
    }
    // the equipment: out of service, needing repair, upkeep due; then capacity stated above what's working
    var ms = active_machines (s);
    for (int i = 0; i < ms.length; i++) {
        var m = ms[i];
        if (m.condition != "out") continue;
        string lost = "";
        if (m.makes.length > 0) {
            var it = s.item (m.makes);
            double share = m.output * (1 - upkeep_share (m));
            lost = ": %s %s of %s a period less".printf (quantity_text (Math.rint (share)), it != null ? it.unit : "", it != null ? it.name : "");
        }
        list.add (new Attention ("out", m.id, "%s has been out of service since %s%s".printf (m.name, day_text (m.since, now), lost)));
    }
    for (int i = 0; i < ms.length; i++) {
        var m = ms[i];
        if (m.condition != "repair") continue;
        string what = "";
        for (int k = m.log.length - 1; k >= 0 && what == ""; k--) if (m.log[k].kind == "fault") what = m.log[k].what;
        list.add (new Attention ("repair", m.id, "%s needs repair%s".printf (m.name, what.length > 0 ? ". " + what : "")));
    }
    for (int i = 0; i < ms.length; i++) {
        var u = upkeep (ms[i], now);
        if (u.due) list.add (new Attention ("upkeep", ms[i].id, "%s: %s".printf (ms[i].name, u.text)));
    }
    int period = s.current_period (now);
    var products = capacity_products (s);
    for (int i = 0; i < products.length; i++) {
        var st = stated (s, products[i], period);
        if (st == null || machines_for (s, products[i]).length == 0) continue;
        double can = equipment_capacity (s, products[i]);
        if (st.amount <= can * 1.001) continue;
        var unit = product_unit (s, products[i]);
        list.add (new Attention ("capacity", products[i], "%s: stated %s %s a period, but the working equipment can make about %s %s".printf (
            product_name (s, products[i]), quantity_text (st.amount), unit, quantity_text (Math.rint (can)), unit)));
    }
    // Planner's quotas for this period or the next, above what the council can make
    int qp = latest_quota_period (s);
    if (qp >= period && qp > 0) {
        var qs = quotas_for (s, qp);
        for (int i = 0; i < qs.length; i++) {
            double can = capacity_for (s, qs[i].product, qp);
            if (can < 0 || qs[i].amount <= can * 1.001) continue;
            var unit = product_unit (s, qs[i].product);
            list.add (new Attention ("quota", qs[i].product, "%s: Planner's quota for period %d is %s %s, more than the %s %s the council can make".printf (
                qs[i].name, qp, quantity_text (qs[i].amount), unit, quantity_text (Math.rint (can)), unit)));
        }
    }
    // requests: agreed and still to come, then asked and not sent
    for (int i = 0; i < s.requests.length; i++) {
        var r = s.requests[i];
        double due = outstanding (s, r);
        if (due <= 0) continue;
        var it = s.item (r.item);
        list.add (new Attention ("request", r.number, "%s: Council agreed %s %s of %s; %s %s still to come".printf (
            r.number, quantity_text (r.agreed), it != null ? it.unit : "", s.item_name (r.item), quantity_text (due), it != null ? it.unit : "")));
    }
    for (int i = 0; i < s.requests.length; i++) {
        var r = s.requests[i];
        if (r.state != "asked") continue;
        list.add (new Attention ("ask", r.number, "%s, for %s %s of %s, hasn't been sent to Council".printf (
            r.number, quantity_text (r.quantity), s.item (r.item) != null ? s.item (r.item).unit : "", s.item_name (r.item))));
    }
    if (items.length > 0 && s.movements.length > 0 && !counted_lately (s, now)) {
        int cur = s.period_of (now);
        var last = last_count (s);
        string when = last != null ? "; last counted %s".printf (ago_words (last.date, now)) : "";
        list.add (new Attention ("count", "", (cur > 0 ? "Stock hasn't been counted in period %d".printf (cur)
                                                       : "Stock hasn't been counted for a month") + when));
    }
    for (int i = 0; i < items.length; i++) {
        var it = items[i];
        if (s.standing (it, now) != Standing.SURPLUS) continue;
        list.add (new Attention ("surplus", it.id, "%s: %s %s%s, %s' worth; it should hold %s".printf (
            it.name, quantity_text (s.available (it.id, "", now)), it.unit, s.commitments.total (it.id, "", now) > 0 ? " available" : "", lasts_text (s.lasts (it.id, now)), periods_words (it.cover))));
    }
    return list;
}

/// "1 period", "half a period", "2 periods", "0.3 periods".
public string periods_words (double n) {
    if (Math.fabs (n - 1) < 1e-9) return "1 period";
    if (Math.fabs (n - 0.5) < 1e-9) return "half a period";
    return "%s periods".printf (quantity_text (n));
}

}
