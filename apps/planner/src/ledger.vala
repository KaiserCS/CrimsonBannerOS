// SPDX-License-Identifier: GPL-3.0-or-later
// The verification ledger: every report is recorded as it's imported, each entry sealed with the one before it, as a
// distributed ledger is. A report changed afterwards no longer matches its entry, and an entry changed or removed
// breaks the chain from there on, so tampering shows without anyone checking by hand. The checksums are worked out
// exactly as the earlier (C#) Planner did, so its ledgers still check out.
namespace Planner {

/// A council and a period.
public class Which : Object {
    public string council;
    public int period;
    public Which (string council, int period) { this.council = council; this.period = period; }
}

public class Check : Object {
    public bool ok;
    public int broken_at = -1;
    public GenericArray<Which> altered = new GenericArray<Which> ();
    public GenericArray<Which> unrecorded = new GenericArray<Which> ();

    public bool is_altered (string council, int period) { return Ledger.has (altered, council, period); }
    public bool is_unrecorded (string council, int period) { return Ledger.has (unrecorded, council, period); }

    public string summary () {
        if (ok) return "Every report matches the ledger, and the chain is whole.";
        if (broken_at >= 0) return "The chain is broken at entry %d: an entry was changed or removed.".printf (broken_at + 1);
        if (altered.length > 0)
            return "%d report%s changed since being imported: %s.".printf (altered.length, altered.length == 1 ? " has" : "s have", Ledger.list (altered));
        return "%d report%s in the ledger: %s.".printf (unrecorded.length, unrecorded.length == 1 ? " isn't" : "s aren't", Ledger.list (unrecorded));
    }
}

namespace Ledger {
    public const string GENESIS = "0000000000000000000000000000000000000000000000000000000000000000";

    public string sha256 (string text) {
        return Checksum.compute_for_string (ChecksumType.SHA256, text);
    }

    /// A number the shortest way that reads back exactly (as .NET's "R" format writes it: 5200.5, 1E+16, 1E-05).
    public string r (double v) {
        char[] buf = new char[double.DTOSTR_BUF_SIZE];
        string s = "";
        for (int p = 15; p <= 17; p++) {
            s = v.format (buf, "%." + p.to_string () + "g");
            if (double.parse (s) == v) break;
        }
        return s.replace ("e", "E");
    }

    /// A report's figures in one fixed form (sorted, invariant numbers), so the same figures hash the same.
    public string canonical (Report rep) {
        var sb = new StringBuilder ();
        sb.append (rep.council).append_c ('\n').append (rep.period.to_string ()).append_c ('\n');
        var lines = new GenericArray<ReportLine> ();
        for (int i = 0; i < rep.lines.length; i++) lines.add (rep.lines[i]);
        lines.sort ((x, y) => strcmp (x.product, y.product));
        for (int i = 0; i < lines.length; i++) {
            var l = lines[i];
            sb.append (l.product).append_c (',').append (r (l.produced)).append_c (',')
              .append (r (l.depleted)).append_c (',').append (r (l.stock));
            // version 2's losses, only where there are any: version 1 reports already in a ledger still check out
            if (l.lost != 0) sb.append_c (',').append (r (l.lost));
            if (l.reserved != null) sb.append (",reserved=").append (r ((double) l.reserved));
            sb.append_c ('\n');
        }
        return sb.str;
    }

    public string entry_hash (LedgerEntry e) {
        return sha256 ("%d|%s|%d|%s|%s".printf (e.index, e.council, e.period, e.report, e.previous));
    }

    /// Records a report: it replaces any earlier report of the same council and period, and is sealed.
    public LedgerEntry record (Plan plan, Report report) {
        for (int i = plan.reports.length - 1; i >= 0; i--)
            if (plan.reports[i].council == report.council && plan.reports[i].period == report.period) plan.reports.remove_index (i);
        plan.reports.add (report);
        var e = new LedgerEntry ();
        e.index = plan.ledger.length;
        e.council = report.council;
        e.period = report.period;
        e.report = sha256 (canonical (report));
        e.previous = plan.ledger.length == 0 ? GENESIS : plan.ledger[plan.ledger.length - 1].hash;
        e.when = report.imported;
        e.hash = entry_hash (e);
        plan.ledger.add (e);
        return e;
    }

    /// Checks the chain, and every report against the latest entry recorded for it.
    public Check verify (Plan plan) {
        var c = new Check ();
        string prev = GENESIS;
        for (int i = 0; i < plan.ledger.length; i++) {
            var e = plan.ledger[i];
            if (e.index != i || e.previous != prev || e.hash != entry_hash (e)) { c.broken_at = i; break; }
            prev = e.hash;
        }
        for (int i = 0; i < plan.reports.length; i++) {
            var rep = plan.reports[i];
            LedgerEntry? last = null;
            for (int k = plan.ledger.length - 1; k >= 0; k--)
                if (plan.ledger[k].council == rep.council && plan.ledger[k].period == rep.period) { last = plan.ledger[k]; break; }
            if (last == null) c.unrecorded.add (new Which (rep.council, rep.period));
            else if (last.report != sha256 (canonical (rep))) c.altered.add (new Which (rep.council, rep.period));
        }
        c.ok = c.broken_at < 0 && c.altered.length == 0 && c.unrecorded.length == 0;
        return c;
    }

    public bool has (GenericArray<Which> list, string council, int period) {
        for (int i = 0; i < list.length; i++) if (list[i].council == council && list[i].period == period) return true;
        return false;
    }

    public string list (GenericArray<Which> list) {
        var sb = new StringBuilder ();
        for (int i = 0; i < list.length; i++) {
            if (i > 0) sb.append (", ");
            sb.append ("%s (period %d)".printf (list[i].council, list[i].period));
        }
        return sb.str;
    }
}

}
