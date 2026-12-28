// SPDX-License-Identifier: GPL-3.0-or-later
namespace Resources {

internal class CommitmentPanel : Gtk.Box {
    public signal void recorded ();
    private Store store;
    private Item item;
    private Gtk.Label status = new Gtk.Label ("");

    public CommitmentPanel (Store s, Item it) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 8);
        store = s;
        item = it;
        add_css_class ("panel");
        var held = s.commitments.total (it.id);
        append (Crimson.kicker ("Available to allocate"));
        var balance = new Gtk.Label ("%s %s available   ·   %s %s set aside".printf (
            quantity_text (s.available (it.id)), it.unit, quantity_text (held), it.unit));
        balance.xalign = 0;
        balance.wrap = true;
        append (balance);
        append (Crimson.muted ("Setting stock aside keeps it on hand. Release it here before recording its use, transfer or loss."));
        var places = s.where (it.id);
        string[] labels = {};
        foreach (var p in places)
            labels += "%s   ·   %s %s available".printf (p.name, quantity_text (s.available (it.id, p.id)), it.unit);
        if (places.length > 0) {
            var place = new Gtk.DropDown.from_strings (labels);
            place.update_property (Gtk.AccessibleProperty.LABEL, "Place holding " + it.name, -1);
            append (place);
            var form = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            // GTK expects a null-terminated vector. Vala's fixed-size constant has no sentinel.
            string[] kinds = {};
            foreach (var label in HOLD_LABELS) kinds += label;
            var kind = new Gtk.DropDown.from_strings (kinds);
            kind.update_property (Gtk.AccessibleProperty.LABEL, "Reason for setting stock aside", -1);
            form.append (kind);
            var amount = quantity ("Set aside");
            form.append (amount);
            var add = Crimson.pill ("Set aside", true);
            add.clicked.connect (() => {
                try {
                    if (place.selected >= places.length || kind.selected >= HOLD_KINDS.length) return;
                    store.commitments.reserve (store, item.id, places[place.selected].id,
                        HOLD_KINDS[kind.selected], read_quantity (amount));
                    recorded ();
                } catch (StoreError e) { status.label = e.message; }
            });
            amount.activate.connect (() => add.clicked ());
            form.append (add);
            append (form);
            if (s.commitments.entries.length == 0)
                append (Crimson.muted ("The first commitment saves this council in Resources file version 2. Older copies of Resources cannot open it."));
        }
        status.wrap = true;
        status.visible = false;
        status.notify["label"].connect (() => { status.visible = status.label != ""; });
        status.xalign = 0;
        status.add_css_class ("error");
        append (status);
        var history = new StringBuilder ();
        foreach (var h in s.commitments.entries) {
            if (h.item != it.id) continue;
            string line = "%s   ·   #%d   ·   %s at %s".printf (h.date, h.number, h.label (), s.place_name (h.place));
            if (h.releases > 0) line = "%s   ·   Released from #%d".printf (h.date, h.releases);
            history.append_printf ("%s   ·   %s %s\n", line, h.quantity.to_string (), it.unit);
            if (h.releases == 0 && s.commitments.remaining (h) > 0) active_row (h, line);
        }
        if (history.len > 0) {
            var reveal = new Gtk.Expander ("Commitment history");
            var text = new Gtk.Label (history.str.strip ());
            text.xalign = 0;
            text.wrap = true;
            text.selectable = true;
            reveal.child = text;
            append (reveal);
        }
    }

    private Gtk.Entry quantity (string label) {
        var e = new Gtk.Entry ();
        e.width_chars = 10;
        e.placeholder_text = "Amount (" + item.unit + ")";
        e.update_property (Gtk.AccessibleProperty.LABEL, label + " in " + item.unit, -1);
        return e;
    }

    private double read_quantity (Gtk.Entry field) throws StoreError {
        double n;
        if (!parse_quantity (field.text, out n)) throw new StoreError.REFUSED ("Enter an amount in " + item.unit + ".");
        return n;
    }

    private void active_row (Commitment h, string label) {
        var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var name = new Gtk.Label (label + "   ·   " + store.commitments.remaining (h).to_string () + " " + item.unit);
        name.wrap = true;
        name.xalign = 0;
        name.hexpand = true;
        line.append (name);
        var qty = quantity ("Release from commitment %d".printf (h.number));
        line.append (qty);
        var release = Crimson.pill ("Release");
        release.update_property (Gtk.AccessibleProperty.LABEL, "Release from commitment %d".printf (h.number), -1);
        release.clicked.connect (() => {
            try {
                store.commitments.release (store, h, read_quantity (qty));
                recorded ();
            } catch (StoreError e) { status.label = e.message; }
        });
        qty.activate.connect (() => release.clicked ());
        line.append (release);
        append (line);
    }
}
}
