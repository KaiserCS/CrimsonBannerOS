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

private async void save_comparison (PlannerWindow owner, Scenario scenario, string name, bool sign) {
    try {
        string data = scenario.brief (name);
        if (sign && !(yield Exchange.review (owner, "Sign this advisory comparison?",
            "Anyone with the file can read it. Uses your default GnuPG signing key.", data, "Sign"))) return;
        var d = new Gtk.FileDialog ();
        d.initial_name = "period-%d-%s%s".printf (scenario.base_case.period + 1, Ledger.sha256 (data).substring (0, 10),
            sign ? ".scenario" : ".txt");
        var file = yield d.save (owner, null);
        if (sign) data += yield Exchange.Signed.sign (data);
        var stream = yield file.create_async (FileCreateFlags.PRIVATE, Priority.DEFAULT, null);
        size_t written;
        yield stream.write_all_async (data.data, Priority.DEFAULT, null, out written);
        yield stream.close_async ();
    } catch (Error e) {
        if (!(e is Gtk.DialogError.DISMISSED)) yield Crimson.tell (owner, "Could not save comparison", e.message);
    }
}

private Gtk.Widget scenario_panel (PlannerWindow owner, Plan plan, int period) {
    var expand = new Gtk.Expander ("Compare a planning scenario");
    var box = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
    expand.child = box;
    box.append (PlannerWindow.muted ("Recalculate proposals for period %d using period %d reports and current settings. Save a named comparison separately. Decisions and the ledger stay unchanged.".printf (period + 1, period)));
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
    var shock = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
    string[] choices = {};
    foreach (var p in plan.products) choices += "%s (%s)".printf (p.name, p.unit);
    var product = new Gtk.DropDown.from_strings (choices);
    product.update_property (Gtk.AccessibleProperty.LABEL, "Product for output ceiling and demand", -1);
    var cap = assumption ("Output ceiling", "");
    var extra = assumption ("Additional demand", "0");
    shock.append (labelled ("Product", product));
    shock.append (labelled ("Output ceiling", cap));
    shock.append (labelled ("Additional demand", extra));
    box.append (wide (shock));
    box.append (PlannerWindow.muted ("Use a lower output ceiling to model a breakdown, poor harvest or energy shortage. Blank keeps stated capacity. Extra demand uses the selected unit."));
    var restore = Crimson.pill ("Open saved comparison…");
    restore.halign = Gtk.Align.START;
    box.append (restore);
    string saved_name = "";
    var output = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    box.append (output);
    Then clear = () => {
        while (output.get_first_child () != null) output.remove (output.get_first_child ());
    };
    cover.changed.connect (() => clear ());
    product.notify["selected"].connect (() => { cap.text = ""; extra.text = "0"; clear (); });
    cap.changed.connect (() => clear ());
    extra.changed.connect (() => clear ());
    hours.changed.connect (() => clear ());
    restore.clicked.connect (() => {
        var dialog = new Gtk.FileDialog ();
        dialog.open.begin (owner, null, (obj, res) => {
            try {
                var file = dialog.open.end (res);
                if (file.get_path () == null) throw new IOError.INVALID_DATA ("Choose a local comparison.");
                var fields = Scenario.restore (plan, period, Crimson.Core.read_text (file.get_path ()));
                product.selected = plan.index_of (fields[5]);
                cover.text = fields[3]; hours.text = fields[4]; cap.text = fields[6]; extra.text = fields[7];
                saved_name = fields[0];
                run.clicked ();
                saved_name = "";
            } catch (Error e) {
                if (!(e is Gtk.DialogError.DISMISSED)) { clear (); output.append (plain (e.message)); }
            }
        });
    });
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
            double maximum = 0, increase = 0;
            bool capped = cap.text.strip () != "";
            if (product.selected >= plan.products.length || !double.try_parse (extra.text.strip (), out increase)
                || (capped && !double.try_parse (cap.text.strip (), out maximum)))
                throw new IOError.INVALID_ARGUMENT ("Choose a product and enter numeric quantities.");
            var comparison = new Scenario (plan, period, percent, limited ? (double?) budget : null,
                plan.products[product.selected].id, capped ? (double?) maximum : null, increase);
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
            output.append (PlannerWindow.muted ("Essential coverage is a ceiling after inputs, expected losses and target reserves, before competing uses."));
            bool any = false;
            for (int i = 0; i < comparison.essential.length; i++) {
                if (comparison.essential[i] <= 0) continue;
                any = true;
                var p = a.products[i].product;
                output.append (plain ("%s · %s → %s of %s %s essential".printf (p.name,
                    Engine.fmt (comparison.baseline_coverage[i]), Engine.fmt (comparison.trial_coverage[i]),
                    Engine.fmt (comparison.essential[i]), p.unit)));
            }
            if (!any) output.append (plain ("No outstanding essential requests due by the next period."));
            var files = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            var name = new Gtk.Entry ();
            name.placeholder_text = "Scenario name";
            name.text = saved_name;
            name.update_property (Gtk.AccessibleProperty.LABEL, "Scenario name", -1);
            var save = Crimson.pill ("Save comparison");
            var sign = Crimson.pill ("Sign for Council");
            files.append (name);
            files.append (save);
            files.append (sign);
            unowned PlannerWindow parent = owner;
            save.clicked.connect (() => save_comparison.begin (parent, comparison, name.text, false));
            sign.clicked.connect (() => save_comparison.begin (parent, comparison, name.text, true));
            output.append (files);
        } catch (Error e) { output.append (plain (e.message)); }
    });
    return expand;
}

}
