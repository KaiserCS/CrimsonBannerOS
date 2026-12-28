// SPDX-License-Identifier: GPL-3.0-or-later
// Closing a period (PLAN.md 4): once a period's reports are all in, the planners close it. Its figures are sealed as
// they stood (the reports, the quota that stood and the one decided for the next period, what was delivered and is
// still owed), and nothing more is taken in for it: a recount, a decision or a need's figures for a closed period are
// refused. A close is revised only by reopening it with a correction (who and why), and closing it again records what
// changed. Closings and reopenings are kept in order, each sealed with the one before it, as the ledger is: a closed
// plan stays inspectable, and a record changed afterwards shows. No GTK.
namespace Planner {

/// A period closed, or reopened to correct it. Kept in order; a period's latest record says whether it's closed.
public class PeriodRecord : Object {
    /// "closed" or "reopened".
    public string kind = "closed";
    public int period;
    public string when = "";
    /// The council or committee that closed or reopened it: a group, as decisions name who decided.
    public string by = "";
    /// Reopened: why (the correction). Closed after a correction: the correction it answers.
    public string reason = "";
    /// Closed: how many ledger entries there were, and the last one's seal, when it closed.
    public int ledger_length;
    public string ledger_head = "";
    /// Closed: the period's figures as they stood, one per line (Closings.figures).
    public string figures = "";
    /// Closed after a correction: the seal of the closing it replaces, and what changed against it, one per line.
    public string revises = "";
    public string changes = "";
    public string previous = "";
    public string hash = "";

    public string seal () {
        return Ledger.sha256 (string.join ("|", kind, period.to_string (), when, by, reason, ledger_length.to_string (),
                                           ledger_head, figures, revises, changes, previous));
    }
}

namespace Closings {

    /// A period's latest record, or null when it's never been closed.
    public PeriodRecord? latest (Plan plan, int t) {
        for (int i = plan.closings.length - 1; i >= 0; i--) if (plan.closings[i].period == t) return plan.closings[i];
        return null;
    }

    /// The closing that stands for a period, or null when it's open.
    public PeriodRecord? standing (Plan plan, int t) {
        var r = latest (plan, t);
        return r != null && r.kind == "closed" ? r : null;
    }

    public bool is_closed (Plan plan, int t) { return standing (plan, t) != null; }

    /// The latest closed period, or 0.
    public int last_closed (Plan plan) {
        int last = 0;
        for (int i = 0; i < plan.closings.length; i++) if (is_closed (plan, plan.closings[i].period)) last = int.max (last, plan.closings[i].period);
        return last;
    }

    /// Why something for period t can't change now, or null when it can.
    public string? refused (Plan plan, int t) {
        var c = standing (plan, t);
        if (c == null) return null;
        return "Period %d was closed on %s by %s. Reopen it with a correction (Results) to change it.".printf (t, local_date (c.when), c.by);
    }

    // ── the figures sealed ──

    private string n (double? v) { return v == null ? "none" : Ledger.r ((double) v); }

    /// Read only a standing, intact close. An older plan may have no forecast to compare against.
    public HashTable<string, string> product_figures (Plan plan, int t) {
        var values = new HashTable<string, string> (str_hash, str_equal);
        var record = standing (plan, t);
        if (record == null || record.hash != record.seal ()) return values;
        foreach (var line in record.figures.split ("\n")) {
            if (!line.has_prefix ("product,")) continue;
            int cut = line.last_index_of_char (',');
            if (cut > 8) values.insert (line.substring (8, cut - 8), line.substring (cut + 1));
        }
        return values;
    }

    /// The period's figures, one per line: `product,steel,made,78`, `council,Ashford,reported,yes`,
    /// `need,Ashford/R-2026-004,delivered,75`. Lines are sorted, so the same figures read the same.
    public string figures (Plan plan, int t) {
        var lines = new GenericArray<string> ();
        var v = Results.period (plan, t);
        bool closed = is_closed (plan, t);
        var saved = product_figures (plan, t);
        double[] losses;
        double[]? forecast = null;
        if (!closed) forecast = Engine.forecast (plan, t, out losses);
        var councils = plan.councils ();
        for (int c = 0; c < councils.length; c++)
            lines.add ("council,%s,reported,%s".printf (councils[c].name, Engine.contains (v.councils_missing, councils[c].name) ? "no" : "yes"));
        for (int i = 0; i < v.rows.length; i++) {
            var r = v.rows[i];
            string id = r.product.id;
            lines.add ("product,%s,quota,%s".printf (id, n (r.quota)));
            lines.add ("product,%s,made,%s".printf (id, r.reported ? n (r.produced) : "none"));
            lines.add ("product,%s,handed-out,%s".printf (id, r.reported ? n (r.depleted) : "none"));
            lines.add ("product,%s,lost,%s".printf (id, r.reported ? n (r.lost) : "none"));
            lines.add ("product,%s,capacity,%s".printf (id, n (r.capacity)));
            lines.add ("product,%s,delivered,%s".printf (id, n (r.delivered)));
            lines.add ("product,%s,owed,%s".printf (id, n (r.outstanding)));
            // Keep historical forecasts independent of later settings and changes to "In usual use".
            if (closed) {
                foreach (var field in new string[] { "unit", "forecast", "planned-needs", "required" }) {
                    var value = saved.lookup (id + "," + field);
                    if (value != null) lines.add ("product,%s,%s,%s".printf (id, field, value));
                }
            } else {
                lines.add ("product,%s,unit,%s".printf (id, Uri.escape_string (r.product.unit)));
                lines.add ("product,%s,forecast,%s".printf (id, r.reported ? Ledger.r (forecast[i]) : "none"));
                lines.add ("product,%s,planned-needs,%s".printf (id, Ledger.r (Needs.added (plan, id, t))));
                lines.add ("product,%s,required,%s".printf (id, n (r.requests.actual)));
            }
            foreach (var change in r.comparisons ())
                if (change.reason != "") lines.add ("product,%s,reason-%s,%s".printf (id, change.measure, change.reason));
            var d = Decisions.find (plan, t, id);
            // (if/else: valac 0.56 miscompiles a nested ?: here)
            string decided = "none";
            if (d != null && d.status == DecisionStatus.REJECTED) decided = "rejected";
            else if (d != null) decided = n (d.value);
            lines.add ("product,%s,decided,%s".printf (id, decided));
        }
        for (int i = 0; i < plan.needs.length; i++) {
            var need = plan.needs[i];
            var at = need.at (t);
            if (at == null) continue;
            string key = "%s/%s".printf (need.council, need.id);
            lines.add ("need,%s,delivered,%s".printf (key, Ledger.r (at.delivered)));
            lines.add ("need,%s,cancelled,%s".printf (key, Ledger.r (at.cancelled)));
        }
        lines.sort (strcmp);
        var sb = new StringBuilder ();
        for (int i = 0; i < lines.length; i++) sb.append (lines[i]).append_c ('\n');
        return sb.str;
    }

    private string field_words (string f) {
        switch (f) {
        case "quota": return "quota that stood";
        case "handed-out": return "handed out";
        case "capacity": return "can make";
        case "owed": return "still owed";
        case "decided": return "quota decided";
        case "forecast": return "next period's expected handouts";
        case "planned-needs": return "extra requests planned for next period";
        case "required": return "extra requests required";
        case "reason-production": return "reason for production difference";
        case "reason-use": return "reason for handout difference";
        case "reason-requests": return "reason for request difference";
        default: return f;
        }
    }

    private string thing_words (Plan plan, string kind, string key) {
        if (kind == "product") { var p = plan.product (key); return p == null ? key : p.name; }
        if (kind == "need") return key.replace ("/", "'s ");
        return key;
    }

    /// What differs between two sets of figures, in words: "Steel, made: 78 → 80".
    public GenericArray<string> differences (Plan plan, string before, string after) {
        var was = new HashTable<string, string> (str_hash, str_equal);
        var now = new HashTable<string, string> (str_hash, str_equal);
        var keys = new GenericArray<string> ();
        foreach (var l in before.split ("\n")) {
            int cut = l.last_index_of_char (',');
            if (cut <= 0) continue;
            was.insert (l.substring (0, cut), l.substring (cut + 1));
            keys.add (l.substring (0, cut));
        }
        foreach (var l in after.split ("\n")) {
            int cut = l.last_index_of_char (',');
            if (cut <= 0) continue;
            now.insert (l.substring (0, cut), l.substring (cut + 1));
            if (!was.contains (l.substring (0, cut))) keys.add (l.substring (0, cut));
        }
        keys.sort (strcmp);
        var list = new GenericArray<string> ();
        for (int i = 0; i < keys.length; i++) {
            string a = was.lookup (keys[i]) ?? "none", b = now.lookup (keys[i]) ?? "none";
            if (a == b) continue;
            var parts = keys[i].split (",");
            if (parts.length < 3) continue;
            if (parts[2].has_prefix ("reason-")) {
                a = Results.reason_label (a);
                b = Results.reason_label (b);
            }
            list.add ("%s, %s: %s → %s".printf (thing_words (plan, parts[0], parts[1]), field_words (parts[2]), words (a), words (b)));
        }
        return list;
    }

    private string words (string v) {
        double d;
        if (double.try_parse (v, out d)) return Engine.fmt (d);
        return v;
    }

    // ── closing ──

    public class Check : Object {
        public string text;
        public bool blocks;
        public Check (string text, bool blocks) { this.text = text; this.blocks = blocks; }
    }

    /// What stands in the way of closing period t, and what's worth knowing first.
    public GenericArray<Check> checks (Plan plan, int t) {
        var list = new GenericArray<Check> ();
        if (t < 1) { list.add (new Check ("Choose a period.", true)); return list; }
        var c = standing (plan, t);
        if (c != null) { list.add (new Check ("Period %d was closed on %s.".printf (t, local_date (c.when)), true)); return list; }
        bool any = false;
        for (int i = 0; i < plan.reports.length; i++) if (plan.reports[i].period == t) any = true;
        if (!any) { list.add (new Check ("Nothing's been reported for period %d yet.".printf (t), true)); return list; }
        // in order: from the first period anything was reported for
        for (int k = 1; k < t; k++) {
            bool reported = false;
            for (int i = 0; i < plan.reports.length; i++) if (plan.reports[i].period == k) reported = true;
            if (reported && !is_closed (plan, k)) { list.add (new Check ("Close period %d first: periods are closed in order.".printf (k), true)); break; }
        }
        var v = Results.period (plan, t);
        if (v.councils_missing.length > 0)
            list.add (new Check ("Still to report for period %d: %s. A missing report isn't nothing: take it in first.".printf (t, string.joinv (", ", v.councils_missing.data)), true));
        var check = Ledger.verify (plan);
        if (!check.ok) list.add (new Check (check.summary () + " Recount before closing.", true));
        var undecided = new GenericArray<string> ();
        for (int i = 0; i < plan.products.length; i++) if (Decisions.find (plan, t, plan.products[i].id) == null) undecided.add (plan.products[i].name);
        if (undecided.length > 0)
            list.add (new Check ("No quota was decided in period %d for %s: once it's closed, the last enacted quota stands for period %d.".printf (
                t, string.joinv (", ", undecided.data), t + 1), false));
        if (v.essential_short.length > 0)
            list.add (new Check ("%d essential need%s still owed; what's due by period %d is in its plan, once.".printf (
                v.essential_short.length, v.essential_short.length == 1 ? " is" : "s are", t + 1), false));
        return list;
    }

    public bool can_close (Plan plan, int t) {
        var list = checks (plan, t);
        for (int i = 0; i < list.length; i++) if (list[i].blocks) return false;
        return true;
    }

    private void seal_onto (Plan plan, PeriodRecord r) {
        r.previous = plan.closings.length == 0 ? Ledger.GENESIS : plan.closings[plan.closings.length - 1].hash;
        r.hash = r.seal ();
        plan.closings.add (r);
    }

    /// The closing a reopened period's next close revises, or null.
    public PeriodRecord? revising (Plan plan, int t) {
        var last = latest (plan, t);
        if (last == null || last.kind != "reopened") return null;
        for (int i = plan.closings.length - 1; i >= 0; i--)
            if (plan.closings[i].period == t && plan.closings[i].kind == "closed") return plan.closings[i];
        return null;
    }

    /// Closes period t: its figures are sealed as they stand, and nothing more is taken in for it.
    public PeriodRecord close (Plan plan, int t, string by, string when = "") throws Error {
        if (by.strip () == "") throw new IOError.INVALID_ARGUMENT ("Write which council or committee is closing the period.");
        var list = checks (plan, t);
        for (int i = 0; i < list.length; i++) if (list[i].blocks) throw new IOError.INVALID_DATA (list[i].text);
        var r = new PeriodRecord ();
        r.kind = "closed"; r.period = t; r.when = when == "" ? now_iso () : when; r.by = by.strip ();
        r.ledger_length = plan.ledger.length;
        r.ledger_head = plan.ledger.length > 0 ? plan.ledger[plan.ledger.length - 1].hash : Ledger.GENESIS;
        r.figures = figures (plan, t);
        var old = revising (plan, t);
        if (old != null) {
            r.revises = old.hash;
            r.reason = latest (plan, t).reason;
            r.changes = string.joinv ("\n", differences (plan, old.figures, r.figures).data);
        }
        seal_onto (plan, r);
        Results.clear_drafts (plan, t);
        return r;
    }

    /// Reopens the latest closed period to correct it, saying who and why. The closing stays on record; closing it
    /// again records what changed.
    public PeriodRecord reopen (Plan plan, int t, string by, string reason, string when = "") throws Error {
        if (!is_closed (plan, t)) throw new IOError.INVALID_DATA ("Period %d isn't closed.".printf (t));
        int last = last_closed (plan);
        if (last > t) throw new IOError.INVALID_DATA ("Reopen period %d first: periods are reopened from the latest closed.".printf (last));
        if (by.strip () == "") throw new IOError.INVALID_ARGUMENT ("Write which council or committee is reopening the period.");
        var why = reason.strip ();
        if (why == "") throw new IOError.INVALID_ARGUMENT ("Say what's being corrected: it's kept with the period.");
        if (why.length > 400 || why.contains ("\n")) throw new IOError.INVALID_ARGUMENT ("Keep the correction to a line or two, on one line.");
        var r = new PeriodRecord ();
        r.kind = "reopened"; r.period = t; r.when = when == "" ? now_iso () : when; r.by = by.strip (); r.reason = why;
        var review = Results.period (plan, t);
        for (int i = 0; i < review.rows.length; i++)
            foreach (var change in review.rows[i].comparisons ())
                if (change.reason != "") plan.variance_reasons.add (change);
        seal_onto (plan, r);
        return r;
    }

    // ── checking ──

    /// What doesn't hold together: a record changed or removed, or a report taken in for a period after it closed.
    public GenericArray<string> verify (Plan plan) {
        var list = new GenericArray<string> ();
        string prev = Ledger.GENESIS;
        for (int i = 0; i < plan.closings.length; i++) {
            var r = plan.closings[i];
            if (r.previous != prev || r.hash != r.seal ()) {
                list.add ("The record of closings is broken at entry %d: a closing or reopening was changed or removed.".printf (i + 1));
                break;
            }
            prev = r.hash;
        }
        var seen = new GenericArray<string> ();
        for (int i = 0; i < plan.closings.length; i++) {
            int t = plan.closings[i].period;
            if (Engine.contains (seen, t.to_string ())) continue;
            seen.add (t.to_string ());
            var c = standing (plan, t);
            if (c == null) continue;
            if (c.ledger_length > plan.ledger.length
                || (c.ledger_length > 0 && plan.ledger[c.ledger_length - 1].hash != c.ledger_head)) {
                list.add ("The ledger no longer holds what it held when period %d closed.".printf (t));
                continue;
            }
            for (int k = c.ledger_length; k < plan.ledger.length; k++)
                if (plan.ledger[k].period == t) {
                    list.add ("%s's report for period %d was taken in after the period closed.".printf (plan.ledger[k].council, t));
                    break;
                }
        }
        return list;
    }

    // ── the plan file ──

    public void write (Json.Builder b, Plan plan) {
        if (plan.closings.length == 0) return;
        b.set_member_name ("closings");
        b.begin_array ();
        for (int i = 0; i < plan.closings.length; i++) {
            var r = plan.closings[i];
            b.begin_object ();
            J.put (b, "kind", r.kind); J.puti (b, "period", r.period); J.put (b, "when", r.when); J.put (b, "by", r.by);
            J.put (b, "reason", r.reason); J.puti (b, "ledgerLength", r.ledger_length); J.put (b, "ledgerHead", r.ledger_head);
            J.put (b, "figures", r.figures); J.put (b, "revises", r.revises); J.put (b, "changes", r.changes);
            J.put (b, "previous", r.previous); J.put (b, "hash", r.hash);
            b.end_object ();
        }
        b.end_array ();
    }

    public void read_plan (Json.Object o, Plan plan) {
        var list = J.arr (o, "closings");
        if (list == null) return;
        foreach (var node in list.get_elements ()) {
            if (node.get_node_type () != Json.NodeType.OBJECT) continue;
            var ro = node.get_object ();
            var r = new PeriodRecord ();
            r.kind = J.s (ro, "kind", "closed"); r.period = J.i (ro, "period"); r.when = J.s (ro, "when"); r.by = J.s (ro, "by");
            r.reason = J.s (ro, "reason"); r.ledger_length = J.i (ro, "ledgerLength"); r.ledger_head = J.s (ro, "ledgerHead");
            r.figures = J.s (ro, "figures"); r.revises = J.s (ro, "revises"); r.changes = J.s (ro, "changes");
            r.previous = J.s (ro, "previous"); r.hash = J.s (ro, "hash");
            plan.closings.add (r);
        }
    }
}

}
