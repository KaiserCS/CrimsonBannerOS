// SPDX-License-Identifier: GPL-3.0-or-later
// A commitment restricts what can be taken from one place. It never changes the movement ledger.
namespace Resources {

public const string[] HOLD_KINDS = { "reserved", "emergency", "quarantined", "damaged" };
public const string[] HOLD_LABELS = { "Reserved", "Emergency", "Quarantined", "Damaged" };

public class Commitment : Object {
    public int number;
    public string item;
    public string place;
    public string date;
    public string kind;
    public double quantity;
    /// Zero for a new commitment, otherwise the number being released.
    public int releases;
    public string hash;

    public string label () {
        for (int i = 0; i < HOLD_KINDS.length; i++) if (kind == HOLD_KINDS[i]) return HOLD_LABELS[i];
        return kind;
    }

    public string seal (string previous) {
        return Exchange.sha256 (string.join ("\n", previous, number.to_string (), item, place, date,
            kind, quantity.to_string (), releases.to_string ()));
    }

    public void write (Json.Builder b) {
        b.begin_object ();
        J.puti (b, "number", number); J.put (b, "item", item); J.put (b, "place", place);
        J.put (b, "date", date); J.put (b, "kind", kind); J.putd (b, "quantity", quantity);
        J.puti (b, "releases", releases); J.put (b, "hash", hash);
        b.end_object ();
    }
}

public class Commitments : Object {
    public GenericArray<Commitment> entries = new GenericArray<Commitment> ();

    public double remaining (Commitment h) {
        double left = h.quantity;
        foreach (var e in entries) if (e.releases == h.number) left -= e.quantity;
        return left < 1e-9 ? 0 : left;
    }

    public double total (string item, string place = "", string upto = "") {
        double sum = 0;
        foreach (var e in entries) {
            if (e.item != item || (place != "" && e.place != place) || (upto != "" && e.date > upto)) continue;
            sum += e.releases == 0 ? e.quantity : -e.quantity;
        }
        return Math.fabs (sum) < 1e-9 ? 0 : sum;
    }

    // A backdated withdrawal must also leave enough for every later commitment, even one since released.
    public double minimum (Store s, string item, string place, string date) {
        var changes = new HashTable<string, double?> (str_hash, str_equal);
        foreach (var m in s.movements) {
            if (m.item != item || m.date <= date || (m.from != place && m.to != place)) continue;
            changes[m.date] = (changes[m.date] ?? 0.0) + (m.to == place ? m.quantity : -m.quantity);
        }
        foreach (var h in entries) {
            if (h.item != item || h.place != place || h.date <= date) continue;
            changes[h.date] = (changes[h.date] ?? 0.0) + (h.releases == 0 ? -h.quantity : h.quantity);
        }
        double balance = s.available (item, place, date), low = balance;
        var dates = changes.get_keys ();
        dates.sort (strcmp);
        foreach (var day in dates) {
            balance += changes[day];
            low = double.min (low, balance);
        }
        return low;
    }

    private void append (Commitment e) {
        e.number = entries.length + 1;
        e.hash = e.seal (entries.length == 0 ? "" : entries[entries.length - 1].hash);
        entries.add (e);
    }

    private void check (Store s, string date, double quantity) throws StoreError {
        if (s.commitments != this) throw new StoreError.REFUSED ("Use the open council's commitments.");
        if (!is_date (date) || date > today ()) throw new StoreError.REFUSED ("Check the commitment date.");
        if (!quantity.is_finite () || quantity < 1e-9) throw new StoreError.REFUSED ("Enter a positive amount.");
        if (s.is_closed (s.period_of (date))) throw new StoreError.REFUSED ("That period is closed.");
        if (s.broken_at () != 0) throw new StoreError.REFUSED ("Check the movement ledger first.");
    }

    public Commitment reserve (Store s, string item, string place, string kind, double quantity, string date = today ()) throws StoreError {
        check (s, date, quantity);
        var it = s.item (item);
        var at = s.place (place);
        if (it == null || it.away || at == null || at.away || !(kind in HOLD_KINDS))
            throw new StoreError.REFUSED ("Choose an active item, place and commitment type.");
        var free = minimum (s, item, place, date);
        if (free <= 0 || quantity - free >= 1e-9)
            throw new StoreError.REFUSED ("There isn't enough available at this place. Check other commitments and movements.");
        var h = new Commitment ();
        h.item = item; h.place = place; h.date = date; h.kind = kind; h.quantity = quantity;
        append (h);
        return h;
    }

    public void release (Store s, Commitment h, double quantity, string date = today ()) throws StoreError {
        check (s, date, quantity);
        if (h.number < 1 || h.number > entries.length || entries[h.number - 1] != h || h.releases != 0 ||
            date < h.date || remaining (h) == 0 || quantity - remaining (h) >= 1e-9)
            throw new StoreError.REFUSED ("Check the commitment, date and amount still set aside.");
        var e = new Commitment ();
        e.item = h.item; e.place = h.place; e.kind = h.kind; e.date = date; e.quantity = quantity; e.releases = h.number;
        append (e);
    }

    public void read (Store s, Json.Object o) throws StoreError {
        if (!o.has_member ("commitments") || o.get_member ("commitments").get_node_type () != Json.NodeType.ARRAY)
            throw new StoreError.REFUSED ("The commitment history is missing.");
        J.each (o, "commitments", (obj) => {
            var h = new Commitment ();
            h.number = J.i (obj, "number"); h.date = J.s (obj, "date"); h.item = J.s (obj, "item");
            h.place = J.s (obj, "place"); h.kind = J.s (obj, "kind"); h.quantity = J.d (obj, "quantity");
            h.releases = J.i (obj, "releases"); h.hash = J.s (obj, "hash");
            entries.add (h);
        });
        if (entries.length == 0 || entries.length != o.get_array_member ("commitments").get_length ())
            throw new StoreError.REFUSED ("The commitment history is incomplete.");
        string previous = "";
        for (int i = 0; i < entries.length; i++) {
            var h = entries[i];
            if (h.number != i + 1 || h.releases < 0 || h.releases > i || !is_date (h.date) ||
                !(h.kind in HOLD_KINDS) || s.item (h.item) == null || s.place (h.place) == null ||
                !h.quantity.is_finite () || h.quantity <= 0 || h.hash != h.seal (previous))
                throw new StoreError.REFUSED ("Check commitment entry %d. Its details or seal are invalid.".printf (i + 1));
            previous = h.hash;
        }
        if (previous != J.s (o, "commitment-head"))
            throw new StoreError.REFUSED ("The end of the commitment history doesn't match the saved reference.");
    }
}
}
