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
