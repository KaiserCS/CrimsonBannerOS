// SPDX-License-Identifier: GPL-3.0-or-later
namespace Resources {

// Retrospective against today's policy. No record of an item yet is not a stockout.
public class StockTrend : Object {
    public int period;
    public double available;
    public double use;
    public double adjustment;
    public double target;
    public bool known;
    public bool shortfall;
    public bool surplus;
}

// End-of-day projection with constant net use and no assumed incoming stock.
public string reserve_forecast (Store s, Item item, GenericArray<StockTrend> rows, string now) {
    int n = 0;
    double used = 0;
    for (int i = rows.length - 1; i >= 0 && rows[i].known && n < 3; i--, n++) used += rows[i].use;
    if (n == 0) return "No completed use history for a forecast.";
    if (used <= 0) return "No positive net use in the recent periods. Depletion date unknown.";
    var last = s.periods[rows.length - 1];
    double rate = used / n;
    int days = days_between (last.start, last.end) + 1;
    if (days < 1) return "Check the calendar before projecting depletion.";
    double available = s.available (item.id, "", now);
    double target = double.max (item.floor, item.cover * rate);
    double breach = Math.floor ((available - target) / rate * days + 1e-9) + 1;
    double empty = Math.ceil (available / rate * days - 1e-9);
    int horizon = days_between (now, "9999-12-31");
    string below = "beyond calendar";
    if (target <= 0) below = "no target";
    else if (available < target) below = "already below";
    else if (breach <= horizon) below = add_days (now, (int) breach);
    string out_on = "beyond calendar";
    if (available <= 0) out_on = "already empty";
    else if (empty <= horizon) out_on = add_days (now, (int) empty);
    return "Below target · %s. Empty · %s. Estimate at %s %s per period over %d past periods, with steady use and no arrivals or releases.".printf (
        below, out_on, quantity_text (rate), item.unit, n);
}

public GenericArray<StockTrend> stock_history (Store store, Item item, string now) {
    var rows = new GenericArray<StockTrend> ();
    for (int i = 0; i < store.periods.length; i++) {
        var p = store.periods[i];
        if (p.end >= now) break;
        var r = new StockTrend ();
        r.period = p.number;
        rows.add (r);
    }
    if (rows.length == 0) return rows;
    // Movement numbers follow entry order, which may differ from effective dates.
    string first = "";
    for (int i = 0; i < store.movements.length; i++) {
        var m = store.movements[i];
        if (m.item != item.id) continue;
        if (first == "" || m.date < first) first = m.date;
        if (m.kind != "counted" && m.kind != "used" && m.kind != "handed-out") continue;
        for (int j = 0; j < rows.length; j++) {
            if (!store.periods[j].holds (m.date)) continue;
            // Count reversals already exchange the source and destination.
            if (m.kind == "counted") rows[j].adjustment += m.to == "" ? -m.quantity : m.quantity;
            else rows[j].use += m.sign () * m.quantity;
            break;
        }
    }
    for (int i = 0; i < rows.length; i++) {
        var r = rows[i];
        var end = store.periods[i].end;
        if (first == "" || first > end) continue;
        r.known = true;
        r.available = store.available (item.id, "", end);
        double sum = 0;
        int n = 0;
        for (int j = i; j >= 0 && n < 3 && rows[j].known; j--, n++) sum += rows[j].use;
        double rate = double.max (0, sum / n);
        r.target = double.max (item.floor, rate * item.cover);
        r.shortfall = r.available < r.target - 1e-9;
        r.surplus = !r.shortfall && item.cover > 0 && rate > 0 && r.available > rate * double.max (3 * item.cover, 2);
    }
    return rows;
}

}
