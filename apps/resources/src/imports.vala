// SPDX-License-Identifier: GPL-3.0-or-later
// Preview catalogue, quota and Council files against a private copy. No import creates a stock movement.
namespace Resources {

public class ImportPreview : Exchange.ImportReview {
    private Store target;
    private Store candidate;

    private ImportPreview (Store store, string path, string text, string signer) throws Error {
        base (store.to_json (), path, text, signer);
        target = store;
        candidate = Store.from_json (store.to_json ());
        candidate.path = store.path;
    }

    public Store accept (Store active, bool persist = false) throws Error {
        if (target != active || active.path != candidate.path)
            throw new IOError.BUSY ("The council file changed. Review this file again.");
        check_current (active.to_json (), persist ? active.path : null);
        candidate.working = active.working.copy ();
        if (persist) candidate.save ();
        finish ();
        return candidate;
    }

    public static async ImportPreview decision (Store store, string path) throws Error {
        var text = Crimson.Core.read_text (path);
        var d = yield Exchange.Decision.verify (text);
        var preview = new ImportPreview (store, path, text, d.signer);
        preview.kind = "Council decision";
        preview.version = 1;
        preview.details.append (d.summary ()).append ("\nRequest   " + d.proposal);
        if (d.supersedes != "") preview.details.append ("\nReplaces   " + d.supersedes);
        try {
            var r = take_request_decision (preview.candidate, d, d.signer);
            preview.record (preview.candidate.imports, d.issuer, d.period, d.proposal, r.decision, d.supersedes);
            preview.details.append_printf ("\n\n%s   ·   %s\nOnly a recorded receipt changes the stock held.", r.number, request_words (preview.candidate, r));
        } catch (Error e) {
            bool duplicate = false;
            foreach (var r in store.requests) if (r.decision == d.reference ()) duplicate = true;
            if (duplicate) { preview.duplicates++; preview.details.append ("\n\n" + e.message); }
            else preview.reject (e.message);
        }
        return preview;
    }

    // Remember effective figures independent of the filename, row order, other councils and formatting.
    private static string digest (Json.Builder b) {
        var g = new Json.Generator ();
        g.set_root (b.get_root ());
        return Exchange.sha256 (g.to_data (null));
    }

    private static string quota_revision (int period, GenericArray<QuotaLine> lines) {
        if (lines.length == 0) return "";
        var ordered = new GenericArray<QuotaLine> ();
        foreach (var line in lines) ordered.add (line);
        ordered.sort ((a, b) => strcmp (a.product, b.product));
        var b = new Json.Builder ();
        b.begin_array ();
        b.add_int_value (period);
        foreach (var line in ordered) {
            b.add_string_value (line.product);
            b.add_string_value (line.unit);
            b.add_double_value (line.amount);
        }
        b.end_array ();
        return digest (b);
    }

    private bool already_seen (int period, string revision, string current) {
        if (current == revision) {
            duplicates++;
            details.append ("These figures are already held.\n");
            return true;
        }
        foreach (var e in target.imports.entries) {
            if (e.kind != kind || e.council != target.council || e.period != period) continue;
            if (e.prior == revision || e.revision == revision) {
                obsolete++;
                details.append ("These figures were replaced earlier. The current figures stand.\n");
                return true;
            }
        }
        return false;
    }

    public ImportPreview.quotas (Store store, Exchange.ImportFile file, string now = today ()) throws Error {
        this (store, file.path, file.text, file.signer);
        kind = "Quotas";
        int period = quota_period_from_name (source);
        if (period == 0) {
            period = int.max (store.current_period (now), 1);
            details.append_printf ("The filename gives no period. Check the suggested period %d before applying. To change it, use a name such as quotas-period-6.csv.\n\n", period);
        } else details.append_printf ("The filename gives period %d. Check this with the planners.\n", period);
        var date = store.period (period);
        details.append_printf ("%s   ·   period %d", store.council, period);
        if (date != null) details.append_printf ("   ·   %s to %s", date.start, date.end);
        details.append_c ('\n');
        if (period < latest_quota_period (store)) details.append ("A later period already has quotas. Those quotas stay in place.\n");
        if (store.is_closed (period)) details.append ("This period is closed. Its signed reports stay as sent.\n");
        try {
            var names = Exchange.csv_columns (file.text);
            if (!names.find_with_equal_func ("unit", str_equal))
                details.append ("This older file omits units. Check the local units shown below.\n");
        } catch (Error e) { reject (e.message); return; }
        var batch = read_quotas (store, file.text, period, source);
        if (batch.others > 0) details.append_printf ("Rows for other councils skipped   %d\n", batch.others);
        if (batch.repeated > 0) {
            duplicates += batch.repeated;
            details.append_printf ("Repeated rows counted once   %d\n", batch.repeated);
        }
        foreach (var problem in batch.problems) reject (problem);
        if (problems > 0) return;
        var held_lines = quotas_for (store, period);
        string revision = quota_revision (period, batch.lines), prior = quota_revision (period, held_lines);
        if (already_seen (period, revision, prior)) return;
        details.append ("\nQUOTAS\n");
        foreach (var l in batch.lines) {
            string old = "New";
            foreach (var existing in held_lines)
                if (existing.product == l.product) old = existing.amount.to_string () + " " + existing.unit;
            details.append_printf ("%s   ·   %s → %s %s\n", l.name, old, l.amount.to_string (), l.unit);
            var cap = capacity_for (store, l.product, period);
            details.append_printf ("    Held %s %s", quantity_text (held (store, l.product)), l.unit);
            if (cap < 0) details.append ("   ·   Capacity unstated");
            else {
                details.append_printf ("   ·   Capacity %s %s", quantity_text (cap), l.unit);
                if (cap < l.amount) details.append_printf ("   ·   Short by %s %s", quantity_text (l.amount - cap), l.unit);
            }
            details.append_c ('\n');
        }
        foreach (var old in held_lines) {
            bool found = false;
            foreach (var l in batch.lines) if (l.product == old.product) found = true;
            if (!found) reject ("The replacement omits %s (%s %s). Ask for the complete period's quotas.".printf (
                old.name, old.amount.to_string (), old.unit));
        }
        if (problems > 0) return;
        details.append ("\nOnly this period's quotas change. No stock is moved.");
        take_quotas (candidate, batch);
        record (candidate.imports, store.council, period, "", revision, prior);
    }

    private static string catalogue_revision (Store s) {
        if (s.plan_products.length == 0) return "";
        var b = new Json.Builder ();
        b.begin_array ();
        b.add_string_value (s.region);
        if (s.periods.length > 0) {
            b.add_string_value (s.periods[0].start);
            b.add_string_value (s.periods[0].end);
        }
        var products = new GenericArray<PlanProduct> ();
        foreach (var p in s.plan_products) products.add (p);
        products.sort ((a, b) => strcmp (a.id, b.id));
        foreach (var p in products) p.write (b);
        b.end_array ();
        return digest (b);
    }

    public ImportPreview.plan (Store store, Exchange.ImportFile file, string now = today ()) throws Error {
        this (store, file.path, file.text, file.signer);
        kind = "Plan catalogue";
        try { details.append (follow_plan (candidate, file.text, file.path, now) + "\n\n"); }
        catch (Error e) { reject (e.message); return; }
        details.append_printf ("%s   ·   region %s\n", store.council, candidate.region == "" ? "unspecified" : candidate.region);
        if (store.region != candidate.region && store.region != "") details.append ("Previously   " + store.region + "\n");
        bool changed_dates = compare_calendar ();
        details.append ("\nPRODUCTS AND LINKS\n");
        bool cover_changed = false;
        foreach (var p in candidate.plan_products) {
            var was = plan_product (store, p.id);
            details.append_printf ("%s   ·   %s (%s)   ·   cover %s periods\n", p.id, p.name, p.unit, quantity_text (p.cover));
            if (was != null && (was.name != p.name || was.unit != p.unit || was.cover != p.cover))
                details.append_printf ("    Previously %s (%s), cover %s\n", was.name, was.unit, quantity_text (was.cover));
            if (was != null && was.unit != p.unit)
                reject ("%s changes unit from %s to %s. Resolve the unit with the planners before following the plan.".printf (p.name, was.unit, p.unit));
        }
        foreach (var old in store.plan_products) {
            var replacement = plan_product (candidate, old.id);
            if (replacement == null || replacement.id != old.id) details.append_printf ("Removed   ·   %s (%s)\n", old.name, old.id);
        }
        foreach (var it in store.items) {
            if (it.product == "") { details.append_printf ("%s   ·   unlinked\n", it.name); continue; }
            var product = plan_product (candidate, it.product);
            if (product == null || product.id != it.product) {
                reject ("%s is linked to %s, which is missing in this plan. Resolve the link in Items first.".printf (it.name, it.product));
                continue;
            }
            if (it.unit != product.unit)
                reject ("%s is held in %s and the plan uses %s. Check this link before following the plan.".printf (it.name, it.unit, product.unit));
            details.append_printf ("%s → %s   ·   cover %s → %s\n", it.name, product.name, quantity_text (it.cover), quantity_text (product.cover));
            if (it.cover != product.cover) cover_changed = true;
        }
        if (problems > 0) return;
        string prior = catalogue_revision (store), revision = catalogue_revision (candidate);
        if (revision != prior || (!changed_dates && !cover_changed && store.plan_file != ""))
            if (already_seen (0, revision, prior)) return;
        record (candidate.imports, store.council, 0, "", revision, prior);
    }

    private bool compare_calendar () {
        details.append ("\nPERIOD CALENDAR\n");
        int changed = 0;
        foreach (var period in candidate.periods) {
            var old = target.period (period.number);
            if (old != null && old.start == period.start && old.end == period.end) continue;
            changed++;
            details.append_printf ("%d   ·   ", period.number);
            if (old != null) details.append_printf ("%s – %s → ", old.start, old.end);
            details.append_printf ("%s – %s\n", period.start, period.end);
        }
        foreach (var old in target.periods) {
            if (candidate.period (old.number) != null) continue;
            changed++;
            details.append_printf ("%d   ·   %s – %s → outside the new calendar\n", old.number, old.start, old.end);
        }
        if (changed == 0) details.append ("No dates change.\n");
        else {
            int moved = 0;
            foreach (var m in target.movements) {
                int from = target.period_of (m.date), to = candidate.period_of (m.date);
                if (from == to) continue;
                if (from != 0)
                    reject ("Movement %d dated %s belongs to period %d. This calendar would move it. Check the dates first.".printf (m.number, m.date, from));
                else moved++;
            }
            if (moved > 0) details.append_printf ("Movements now covered by the calendar   %d. The original ledger stays sealed.\n", moved);
        }
        return changed > 0;
    }
}

}
