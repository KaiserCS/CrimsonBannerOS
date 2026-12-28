// SPDX-License-Identifier: GPL-3.0-or-later
// Work on a separate plan until the whole file has been checked and the planner accepts the figures.
namespace Planner {

public class ImportPreview : Exchange.ImportReview {
    private Plan target;
    private Plan candidate;
    public int period { get; private set; }

    private ImportPreview.stage (Plan plan, string path, string text, string signer) throws Error {
        base (plan.to_json (), path, text, signer);
        target = plan;
        candidate = Plan.from_json (plan.to_json ());
    }

    public ImportPreview (Plan plan, Exchange.ImportFile file, int selected = 0) throws Error {
        this.stage (plan, file.path, file.text, file.signer);
        period = selected > 0 ? selected : plan.latest_period ();
        kind = "Council figures";
        if (plan.settings.trusted_keys.length > 0 && (signer == "" || !Exchange.Signed.trusted (signer, plan.settings.trusted_keys))) {
            reject (signer == "" ? "This plan only takes files signed by its trusted keys (Economy)."
                                 : "The signing key isn't one of this plan's trusted keys (Economy).");
            return;
        }
        var from = source + " · unsigned";
        if (signer != "") from = "%s · signed by …%s".printf (source, signer.substring (signer.length - 8));
        try {
            var head = Exchange.csv_columns (file.text);
            bool needs = PlanCsv.col (head, "request") >= 0;
            bool capacity = PlanCsv.col (head, "capacity") >= 0;
            if ((needs && capacity) || ((needs || capacity) && PlanCsv.col (head, "depleted") >= 0)) {
                reject ("Choose a file containing just one kind of council figures.");
                return;
            }
            if (needs) preview_needs (file.text, from);
            else if (capacity) preview_capacity (file.text);
            else preview_reports (file.text, from, PlanCsv.col (head, "reserved") >= 0 ? 3 : PlanCsv.col (head, "lost") >= 0 ? 2 : 1);
            if (applicable) compare_proposals (selected);
            else if (problems == 0 && duplicates + obsolete == 0) reject ("There are no figures in the file.");
        } catch (Error e) { reject (e.message); }
    }

    public static async ImportPreview decision (Plan plan, string path) throws Error {
        var text = Crimson.Core.read_text (path);
        var d = yield Exchange.Decision.verify (text);
        var preview = new ImportPreview.stage (plan, path, text, d.signer);
        preview.kind = "Council decision";
        preview.version = 1;
        preview.details.append (d.summary ()).append ("\nProposal   " + d.proposal);
        if (d.supersedes != "") preview.details.append ("\nReplaces   " + d.supersedes);
        try {
            var a = Decisions.take_answer (preview.candidate, d, d.signer);
            preview.period = a.period;
            if (Decisions.latest_export (plan, a.period, a.product) != a.proposal) {
                preview.obsolete++;
                preview.details.append ("\n\nThis answers an earlier proposal. It will be kept for the history and cannot count towards the current decision.");
            }
            preview.record (preview.candidate.imports, a.council, a.period, a.proposal, a.reference, d.supersedes);
            preview.details.append ("\n\nThis keeps the answer beside the proposal. Only recording a decision in Plan can change the quota.");
        } catch (IOError.EXISTS e) {
            preview.duplicates++;
            preview.details.append ("\n\n" + e.message);
        } catch (Error e) { preview.reject (e.message); }
        return preview;
    }

    /// Save before replacing the open plan. A failed write leaves both the window and the previous plan intact.
    public Plan accept (Plan active, string? path = null) throws Error {
        if (target != active) throw new IOError.BUSY ("The open plan changed. Review the file again.");
        check_current (active.to_json (), path);
        candidate.working = active.working.copy ();
        if (path != null) candidate.save (path);
        finish ();
        return candidate;
    }

    private void repeated_rows (int count) {
        if (count == 0) return;
        duplicates += count;
        details.append_printf ("%d identical repeated row%s in the file, counted once.\n\n", count, count == 1 ? "" : "s");
    }

    private static string figures (ReportLine line) {
        return "made %s, handed out %s, stock %s, lost %s".printf (Ledger.r (line.produced),
            Ledger.r (line.depleted), Ledger.r (line.stock), Ledger.r (line.lost)) + (line.reserved == null ? " (reservation status unknown)" :
                " (available stock, %s reserved, %s physical)".printf (Ledger.r ((double) line.reserved),
                Ledger.r (line.stock + (double) line.reserved)));
    }

    private void preview_reports (string text, string from, int report_version) {
        kind = "Reports";
        version = report_version;
        var check = Ledger.verify (target);
        if (check.broken_at >= 0) { reject (check.summary ()); return; }
        var batch = PlanCsv.inspect_reports (target, text, from);
        foreach (var problem in batch.problems) reject (problem);
        repeated_rows (batch.repeated);
        foreach (var r in batch.reports) {
            Report? held = null;
            foreach (var old in target.reports)
                if (old.council == r.council && old.period == r.period) held = old;
            string revision = Ledger.sha256 (Ledger.canonical (r));
            string prior = "";
            bool seen = false;
            foreach (var entry in target.ledger) {
                if (entry.council != r.council || entry.period != r.period) continue;
                prior = entry.report;
                if (prior == revision) seen = true;
            }
            details.append_printf ("%s   ·   period %d   ·   ", r.council, r.period);
            if (held != null && prior == revision && !check.is_altered (r.council, r.period)) {
                duplicates++;
                details.append ("Already held\n\n");
                continue;
            }
            if (seen && prior != revision) {
                obsolete++;
                details.append ("Earlier report already replaced. The latest figures stand.\n\n");
                continue;
            }
            var closed = Closings.refused (target, r.period);
            if (closed != null) { reject (closed); details.append ("Closed\n\n"); continue; }
            if (held == null) details.append ("New report\n");
            else {
                details.append ("Replace report\n");
                if (check.is_altered (r.council, r.period))
                    details.append ("The current figures differ from their ledger entry. Check the original before replacing them.\n");
                foreach (var line in held.lines) {
                    if (r.line (line.product) != null) continue;
                    reject ("%s, period %d. The replacement omits %s. Ask for the complete report.".printf (
                        r.council, r.period, line.product));
                }
            }
            foreach (var line in r.lines) {
                var product = target.product (line.product);
                details.append_printf ("%s (%s)\n", product.name, product.unit);
                var old = held == null ? null : held.line (line.product);
                if (old != null) details.append ("    Held      " + figures (old) + "\n");
                details.append ("    File         " + figures (line) + "\n");
            }
            details.append_c ('\n');
            Ledger.record (candidate, r);
            record (candidate.imports, r.council, r.period, "", revision, prior);
            period = int.max (period, r.period);
        }
    }

    private void preview_capacity (string text) {
        kind = "Capacity";
        var batch = PlanCsv.read_capacity (target, text);
        foreach (var problem in batch.problems) reject (problem);
        repeated_rows (batch.repeated);
        var newer = new PlanCsv.CapacityResult ();
        foreach (var line in batch.lines) {
            var c = target.council_named (line.council);
            var p = target.product (line.product);
            var label = "%s   ·   period %d   ·   %s".printf (c.name, line.period, p.name);
            details.append (label + "\n");
            switch (PlanCsv.capacity_state (c, line, batch)) {
            case PlanCsv.CapacityState.DUPLICATE:
                duplicates++;
                details.append ("Already held\n\n");
                break;
            case PlanCsv.CapacityState.CONFLICT:
                reject ("%s. The file says %s %s and the council already reported %s %s for that period.".printf (
                    label, Ledger.r (line.capacity), p.unit, Ledger.r (c.cap (p.id)), p.unit));
                break;
            case PlanCsv.CapacityState.OBSOLETE:
            case PlanCsv.CapacityState.EARLIER_IN_FILE:
                obsolete++;
                details.append ("Older than the latest capacity. Skipped.\n\n");
                break;
            case PlanCsv.CapacityState.NEWER:
                string old = "Not stated";
                if (c.has (p.id)) old = Ledger.r (c.cap (p.id)) + " " + p.unit;
                details.append_printf ("%s → %s %s\n\n", old, Ledger.r (line.capacity), p.unit);
                newer.lines.add (line);
                record (candidate.imports, c.name, line.period, p.id, Exchange.sha256 (string.join ("\n",
                    c.name, line.period.to_string (), p.id, p.unit, Ledger.r (line.capacity))));
                break;
            }
        }
        PlanCsv.apply_capacity (candidate, newer);
    }

    private void preview_needs (string text, string from) {
        kind = "Needs";
        version = 1;
        var batch = Needs.read (target, text, from);
        foreach (var problem in batch.problems) reject (problem);
        duplicates = batch.duplicates.length;
        obsolete = batch.obsolete.length;
        foreach (var l in batch.duplicates) details.append_printf ("%s   ·   %s   ·   period %d   ·   Already held\n", l.council, l.id, l.period);
        foreach (var l in batch.obsolete) details.append_printf ("%s   ·   %s   ·   period %d   ·   Older figures skipped\n", l.council, l.id, l.period);
        foreach (var l in batch.added) show_need (l);
        foreach (var l in batch.updated) show_need (l);
        Needs.apply (candidate, batch);
    }

    private void show_need (Needs.Line l) {
        var p = target.product (l.product);
        var held = Needs.find (target, l.council, l.id);
        details.append_printf ("%s   ·   %s   ·   period %d   ·   %s\n", l.council, l.id, l.period, p.name);
        details.append_printf ("Asked for %s %s by period %d. Delivered %s, cancelled %s.\n",
            Ledger.r (l.amount), p.unit, l.due, Ledger.r (l.delivered), Ledger.r (l.cancelled));
        string old = "New request";
        if (held != null) old = Ledger.r (held.outstanding (l.period)) + " " + p.unit;
        details.append_printf ("Outstanding   %s → %s %s\n\n", old, Ledger.r (double.max (0, l.amount - l.delivered - l.cancelled)), p.unit);
        record (candidate.imports, l.council, l.period, l.id, Exchange.sha256 (string.join ("\n", l.council, l.id,
            l.period.to_string (), p.id, p.unit, Ledger.r (l.amount), l.due.to_string (), Ledger.r (l.delivered), Ledger.r (l.cancelled))));
    }

    // Engine.run normalises its input, so use a private copy on both sides of the comparison.
    private void compare_proposals (int selected) throws Error {
        var before = Plan.from_json (target.to_json ());
        var periods = new HashTable<int, bool> (direct_hash, direct_equal);
        if (period > 0) periods[period] = true;
        if (selected > 0) periods[selected] = true;
        if (candidate.latest_period () > 0) periods[candidate.latest_period ()] = true;
        foreach (var sent in target.exports)
            if (Decisions.find (target, sent.period, sent.product) == null && !Closings.is_closed (target, sent.period))
                periods[sent.period] = true;
        if (periods.size () == 0) return;
        details.append ("PROPOSALS\n");
        var keys = periods.get_keys ();
        keys.sort ((a, b) => a - b);
        foreach (int t in keys) {
            var old = Engine.run (before, t);
            var next = Engine.run (candidate, t);
            details.append_printf ("From period %d for period %d\n", t, t + 1);
            if (!old.productive || !next.productive) {
                details.append ((next.problem ?? old.problem ?? "The plan cannot be calculated.") + "\n");
                continue;
            }
            if (next.councils_missing.length > 0)
                details.append_printf ("Reports still missing from %d councils.\n", next.councils_missing.length);
            int count = 0;
            foreach (var p in next.products) {
                var prev = old.find (p.product.id);
                if (prev.proposed == p.proposed) continue;
                count++;
                string from = Engine.fmt (prev.proposed), to = Engine.fmt (p.proposed);
                if (from == to) { from = Ledger.r (prev.proposed); to = Ledger.r (p.proposed); }
                details.append_printf ("%s   %s → %s %s", p.product.name, from, to, p.product.unit);
                if (Decisions.find (target, t, p.product.id) != null) details.append ("   ·   decision already recorded");
                else foreach (var sent in target.exports) {
                    if (sent.period == t && sent.product == p.product.id) { details.append ("   ·   review the proposal already sent"); break; }
                }
                details.append_c ('\n');
            }
            if (count == 0) details.append ("No amounts change.\n");
        }
        details.append ("Recorded decisions and proposals already sent stay as they are.");
    }
}

}
