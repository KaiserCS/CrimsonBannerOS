// SPDX-License-Identifier: GPL-3.0-or-later
namespace Planner {
using Ui;

private Gtk.Entry assumption (string name, string value) {
    var e = new Gtk.Entry ();
    e.text = value;
    e.width_chars = 12;
    e.input_purpose = Gtk.InputPurpose.NUMBER;
    e.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
    return e;
}

private string limits_text (PlanResult r) {
    return "%s of %s required hours used. %s".printf (Engine.fmt (r.labour_proposed),
        Engine.fmt (r.labour_required), r.fits ? "No binding limit." : "Limited by " + PlannerWindow.join (r.limits) + ".");
}

private string pair_text (double before, double after) {
    return Engine.fmt (before) + "\n" + Engine.fmt (after);
}

private Gtk.Widget scenario_panel (Plan plan, int period) {
    var expand = new Gtk.Expander ("Compare a planning scenario");
    var box = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
    expand.child = box;
    box.append (PlannerWindow.muted ("Recalculate proposals for period %d using period %d reports and current settings. This temporary comparison leaves decisions and saved records unchanged.".printf (period + 1, period)));
    box.append (PlannerWindow.muted ("100% keeps each product’s reserve cover. Leave hours blank for no labour limit."));
    var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
    var cover = assumption ("Reserve cover (%)", "100");
    var hours = assumption ("Available labour hours", plan.settings.labour_available == null ? "" : ((double) plan.settings.labour_available).to_string ());
    row.append (labelled ("Reserve cover (%)", cover));
    row.append (labelled ("Available labour hours", hours));
    var run = Crimson.pill ("Compare", true);
    run.valign = Gtk.Align.END;
    row.append (run);
    box.append (row);
    var output = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    box.append (output);
    Then clear = () => {
        while (output.get_first_child () != null) output.remove (output.get_first_child ());
    };
    cover.changed.connect (() => clear ());
    hours.changed.connect (() => clear ());
    run.clicked.connect (() => {
        clear ();
        double percent, budget = 0;
        bool limited = hours.text.strip () != "";
        if (!double.try_parse (cover.text.strip (), out percent) ||
            (limited && !double.try_parse (hours.text.strip (), out budget))) {
            output.append (plain ("Enter a reserve percentage and optional labour hours as numbers."));
            return;
        }
        try {
            var comparison = new Scenario (plan, period, percent, limited ? (double?) budget : null);
            var a = comparison.base_case;
            var b = comparison.alternative;
            if (a.councils_missing.length > 0)
                output.append (plain ("Both calculations lack reports from " + PlannerWindow.join (a.councils_missing) + "."));
            output.append (plain ("Current settings · " + limits_text (a)));
            output.append (plain ("Alternative · " + limits_text (b)));
            output.append (PlannerWindow.muted ("Each pair shows the current calculation above the alternative. Gap is required gross output less proposed output, including production inputs."));
            var g = table ("Product,Case,Target stock,Required,Proposed,Gap");
            for (int i = 0; i < a.products.length; i++) {
                var x = a.products[i];
                var y = b.products[i];
                cells (g, i + 1, { cell (x.product.name + "\n" + x.product.unit), cell ("Current\nAlternative"),
                    cell (pair_text (x.target_stock, y.target_stock), true),
                    cell (pair_text (x.gross_output, y.gross_output), true),
                    cell (pair_text (x.proposed, y.proposed), true),
                    cell (pair_text (double.max (0, x.gross_output - x.proposed), double.max (0, y.gross_output - y.proposed)), true) });
            }
            output.append (wide (g));
        } catch (Error e) { output.append (plain (e.message)); }
    });
    return expand;
}

}
