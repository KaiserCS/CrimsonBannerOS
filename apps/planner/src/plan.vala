// SPDX-License-Identifier: GPL-3.0-or-later
// A plan: the economy's structure (products, what each takes of the others, the labour each takes), the councils that
// report and make, every report they've sent, the verification ledger over those reports, and every quota proposed
// and decided. Saved as one JSON file, the same file the earlier (C#) Planner wrote: plans made with it open here.
namespace Planner {

// ── reading and writing JSON ──
namespace J {
    public string s (Json.Object o, string k, string fallback = "") {
        if (!o.has_member (k)) return fallback;
        var n = o.get_member (k);
        return n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string) ? n.get_string () : fallback;
    }

    public double? dn (Json.Object o, string k) {
        if (!o.has_member (k)) return null;
        var n = o.get_member (k);
        if (n.get_node_type () != Json.NodeType.VALUE) return null;
        if (n.get_value_type () == typeof (double)) return n.get_double ();
        if (n.get_value_type () == typeof (int64)) return (double) n.get_int ();
        if (n.get_value_type () == typeof (string)) {        // "NaN", "Infinity" (named floating-point literals)
            var t = n.get_string ();
            if (t == "NaN") return double.NAN;
            if (t == "Infinity") return double.INFINITY;
            if (t == "-Infinity") return -double.INFINITY;
        }
        return null;
    }

    public double d (Json.Object o, string k, double fallback = 0) {
        var v = dn (o, k);
        return v != null ? (double) v : fallback;
    }

    public int i (Json.Object o, string k, int fallback = 0) {
        var v = dn (o, k);
        return v != null ? (int) (double) v : fallback;
    }

    public bool b (Json.Object o, string k, bool fallback = false) {
        if (!o.has_member (k)) return fallback;
        var n = o.get_member (k);
        return n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (bool) ? n.get_boolean () : fallback;
    }

    public Json.Array? arr (Json.Object o, string k) {
        return o.has_member (k) && o.get_member (k).get_node_type () == Json.NodeType.ARRAY ? o.get_array_member (k) : null;
    }

    public Json.Object? obj (Json.Object o, string k) {
        return o.has_member (k) && o.get_member (k).get_node_type () == Json.NodeType.OBJECT ? o.get_object_member (k) : null;
    }

    public void put (Json.Builder b, string k, string v) { b.set_member_name (k); b.add_string_value (v); }
    public void puti (Json.Builder b, string k, int v) { b.set_member_name (k); b.add_int_value (v); }
    public void putb (Json.Builder b, string k, bool v) { b.set_member_name (k); b.add_boolean_value (v); }

    public void putd (Json.Builder b, string k, double? v) {
        b.set_member_name (k);
        if (v == null) { b.add_null_value (); return; }
        double x = (double) v;
        if (x.is_nan ()) b.add_string_value ("NaN");
        else if (x.is_infinity () != 0) b.add_string_value (x > 0 ? "Infinity" : "-Infinity");
        else if (x == Math.floor (x) && Math.fabs (x) < 1e15) b.add_int_value ((int64) x);   // 20, not 20.0
        else b.add_double_value (x);
    }

    public string to_text (Json.Builder b) {
        var g = new Json.Generator ();
        g.pretty = true;
        g.indent = 2;
        g.set_root (b.get_root ());
        return g.to_data (null);
    }
}

public string now_iso () {
    return new DateTime.now_utc ().format ("%Y-%m-%dT%H:%M:%S.%fZ");
}

/// An ISO 8601 time as microseconds (0 when it can't be read), to order by.
public int64 time_of (string iso) {
    var t = new DateTime.from_iso8601 (iso, new TimeZone.utc ());
    return t != null ? t.to_unix () * 1000000 + t.get_microsecond () : 0;
}

/// An ISO time as the person's own: "4 Aug 2026" (with_time: "4 Aug 2026 09:00").
public string local_date (string iso, bool with_time = false) {
    var t = new DateTime.from_iso8601 (iso, new TimeZone.utc ());
    if (t == null) return iso;
    return t.to_local ().format (with_time ? "%-d %b %Y %H:%M" : "%-d %b %Y");
}

public errordomain PlanError { INVALID }

public class Product : Object {
    public string id = "";
    public string name = "";
    public string unit = "units";
    /// Hours of labour making one unit takes directly (its inputs' labour is counted through them).
    public double labour;
    /// How many periods of demand the shops and stores should hold in stock: its turnover's target is 1 / this.
    public double stock_cover = 0.5;
}

public class Council : Object {
    public string name = "";
    /// How much of each product (by id) the council's workplaces can make in a period. Missing: not known.
    public HashTable<string, double?> capacity = new HashTable<string, double?> (str_hash, str_equal);

    public HashTable<string, int> capacity_period = new HashTable<string, int> (str_hash, str_equal);

    public bool has (string id) { return capacity.contains (id); }
    public double cap (string id) { var v = capacity.get (id); return v != null ? (double) v : 0; }
}

public class Region : Object {
    public string name = "";
    public GenericArray<Council> councils = new GenericArray<Council> ();
}

public class ReportLine : Object {
    public string product = "";
    /// Made in the period.
    public double produced;
    /// Taken out of stock by people in the period (sold or handed out): the period's final demand.
    public double depleted;
    /// Left in stock at the end of the period.
    public double stock;
    // In a split report stock is available. Legacy reports have no known split.
    public double? reserved;
    /// Lost, spoilt or broken in the period (report version 2; version 1 reports have none).
    public double lost;
}

/// One council's figures for one period, from its shops, stores and workplaces.
public class Report : Object {
    public string council = "";
    public int period;
    public GenericArray<ReportLine> lines = new GenericArray<ReportLine> ();
    public string imported = "";
    /// Where it came from (a file name), as told.
    public string source = "";

    public ReportLine? line (string product_id) {
        for (int i = 0; i < lines.length; i++) if (lines[i].product == product_id) return lines[i];
        return null;
    }
}

/// One report taken in, chained to the one before it.
public class LedgerEntry : Object {
    public int index;
    public string council = "";
    public int period;
    /// SHA-256 of the report's figures, as imported.
    public string report = "";
    /// The entry before's hash (the first: 64 zeros).
    public string previous = "";
    /// SHA-256 of this entry: its place, council, period, report and the entry before.
    public string hash = "";
    public string when = "";
}

public enum DecisionStatus {
    PROPOSED, RATIFIED, AMENDED, REJECTED;

    public string word () {
        switch (this) {
        case RATIFIED: return "ratified";
        case AMENDED: return "amended";
        case REJECTED: return "rejected";
        default: return "proposed";
        }
    }

    public static DecisionStatus from_word (string w) {
        switch (w.down ()) {
        case "ratified": return RATIFIED;
        case "amended": return AMENDED;
        case "rejected": return REJECTED;
        default: return PROPOSED;
        }
    }
}

/// A council's decision on one proposed quota: the plan advises, councils decide.
public class QuotaDecision : Object {
    public int period;
    public string product = "";
    public double proposed;
    public DecisionStatus status;
    /// The quota enacted: the proposal (ratified), the council's figure (amended), or none (rejected).
    public double? value;
    public string decided_by = "";
    public bool major;
    public int votes_for;
    public int votes_against;
    public int quorum;
    public string note = "";
    public string when = "";
}

/// A signed proposal this plan sent to councils: what a returned decision has to answer.
public class ExportedProposal : Object {
    public string reference = "";
    public int period;
    public string product = "";
    public double amount;
    public string when = "";
}

/// A council's signed decision on one of the plan's proposals (apps/exchange/records.vala), as it was taken in.
/// One council's decision counts as one council, however its members voted.
public class CouncilAnswer : Object {
    public string reference = "";
    public string proposal = "";
    public string council = "";
    public string motion = "";
    public string decision_id = "";
    public int period;
    public string product = "";
    public string outcome = "";
    public double amount;
    public double proposed;
    public string how = "";
    public int rules_version;
    public string signer = "";
    public string date = "";
    public string taken = "";
    /// The reference of the answer that replaced this one, or "".
    public string superseded_by = "";
}

public class PlanSettings : Object {
    /// How much a new period's figures count against what came before (exponential smoothing, 0–1).
    public double smoothing = 0.5;
    /// Turnover within this fraction of its target counts as normal.
    public double turnover_band = 0.25;
    /// Over how many periods a stock shortfall or surplus is made up.
    public double correction_periods = 2;
    /// A quota changing by more than this fraction from the last one enacted is a major shift: it needs a quorum.
    public double major_shift = 0.10;
    /// Councils' votes a major shift needs.
    public int quorum = 3;
    /// A report this many robust deviations from its council's history, or from its peers, is flagged for a recount.
    public double anomaly_threshold = 3.5;
    /// Hours of labour there are in a period, if known.
    public double? labour_available = null;
    /// The OpenPGP fingerprints whose signed reports and capacity files this plan takes in. Empty: any valid
    /// signature, or none, is taken (and shown as it is).
    public GenericArray<string> trusted_keys = new GenericArray<string> ();
}

/// The plan's period calendar, so every council's period 5 is the same weeks (Resources follows it): period 1 begins
/// on `start`, and each period is `days` long.
public class Calendar : Object {
    public string start = "";
    public int days = 30;

    public bool is_set () { return start.length == 10; }

    private static DateTime? day (string iso) {
        if (iso.length != 10) return null;
        return new DateTime.utc (int.parse (iso.substring (0, 4)), int.parse (iso.substring (5, 2)), int.parse (iso.substring (8, 2)), 0, 0, 0);
    }

    public string period_start (int n) {
        var d = day (start);
        return d == null ? "" : d.add_days ((n - 1) * days).format ("%Y-%m-%d");
    }

    public string period_end (int n) {
        var d = day (start);
        return d == null ? "" : d.add_days (n * days - 1).format ("%Y-%m-%d");
    }

    /// The period a day falls in (0 before period 1, or without a calendar).
    public int period_of (string iso) {
        var d = day (iso);
        var s = day (start);
        if (d == null || s == null || days < 1) return 0;
        var diff = (int) (d.difference (s) / TimeSpan.DAY);
        return diff < 0 ? 0 : diff / days + 1;
    }
}

public class Plan : Object {
    internal Crimson.Core.WorkingFile working = new Crimson.Core.WorkingFile ();
    public string name = "New plan";
    public GenericArray<Product> products = new GenericArray<Product> ();
    /// inputs[i][j]: how much of product i making one unit of product j uses up (technical coefficients).
    public GenericArray<GenericArray<double?>> inputs = new GenericArray<GenericArray<double?>> ();
    public GenericArray<Region> regions = new GenericArray<Region> ();
    public GenericArray<Report> reports = new GenericArray<Report> ();
    public Exchange.ImportHistory imports = new Exchange.ImportHistory ();
    public GenericArray<LedgerEntry> ledger = new GenericArray<LedgerEntry> ();
    public GenericArray<QuotaDecision> decisions = new GenericArray<QuotaDecision> ();
    public GenericArray<ExportedProposal> exports = new GenericArray<ExportedProposal> ();
    public GenericArray<CouncilAnswer> answers = new GenericArray<CouncilAnswer> ();
    /// What councils have asked for that isn't met yet (needs.vala).
    public GenericArray<Need> needs = new GenericArray<Need> ();
    /// Explanations for open periods only. Closing moves them into the sealed figures.
    public GenericArray<Results.Comparison> variance_reasons = new GenericArray<Results.Comparison> ();
    /// Periods closed and reopened, in order (closing.vala).
    public GenericArray<PeriodRecord> closings = new GenericArray<PeriodRecord> ();
    public PlanSettings settings = new PlanSettings ();
    public Calendar calendar = new Calendar ();

    public double a (int i, int j) { var v = inputs[i][j]; return v != null ? (double) v : 0; }
    public void set_a (int i, int j, double v) { inputs[i][j] = v; }

    /// Every council, region by region.
    public GenericArray<Council> councils () {
        var list = new GenericArray<Council> ();
        for (int r = 0; r < regions.length; r++)
            for (int c = 0; c < regions[r].councils.length; c++) list.add (regions[r].councils[c]);
        return list;
    }

    public Council? council_named (string name, bool any_case = false) {
        var all = councils ();
        for (int i = 0; i < all.length; i++)
            if (all[i].name == name || (any_case && all[i].name.casefold () == name.casefold ())) return all[i];
        return null;
    }

    public int latest_period () {
        int t = 0;
        for (int i = 0; i < reports.length; i++) if (reports[i].period > t) t = reports[i].period;
        return t;
    }

    /// The periods reported, newest first.
    public int[] periods () {
        var seen = new GenericArray<int?> ();
        for (int i = 0; i < reports.length; i++) {
            bool have = false;
            for (int k = 0; k < seen.length; k++) if (seen[k] == reports[i].period) have = true;
            if (!have) seen.add (reports[i].period);
        }
        seen.sort ((x, y) => (int) y - (int) x);
        int[] list = new int[seen.length];
        for (int k = 0; k < seen.length; k++) list[k] = seen[k];
        return list;
    }

    public int index_of (string product_id) {
        for (int i = 0; i < products.length; i++) if (products[i].id == product_id) return i;
        return -1;
    }

    public Product? product (string id) {
        int i = index_of (id);
        return i >= 0 ? products[i] : null;
    }

    public Product add_product (string name, string unit, double labour) {
        var p = new Product ();
        p.id = unique_id (name);
        p.name = name;
        p.unit = unit;
        p.labour = labour;
        products.add (p);
        for (int r = 0; r < inputs.length; r++) inputs[r].add (0.0);
        var row = new GenericArray<double?> ();
        for (int k = 0; k < products.length; k++) row.add (0.0);
        inputs.add (row);
        return p;
    }

    public void remove_product (int i) {
        var id = products[i].id;
        products.remove_index (i);
        inputs.remove_index (i);
        for (int r = 0; r < inputs.length; r++) inputs[r].remove_index (i);
        var all = councils ();
        for (int c = 0; c < all.length; c++) {
            all[c].capacity.remove (id);
            all[c].capacity_period.remove (id);
        }
    }

    /// Keeps the inputs square and as large as the product list (after loading a file written by hand).
    public void normalise () {
        int n = products.length;
        while (inputs.length < n) inputs.add (new GenericArray<double?> ());
        while (inputs.length > n) inputs.remove_index (inputs.length - 1);
        for (int r = 0; r < inputs.length; r++) {
            while (inputs[r].length < n) inputs[r].add (0.0);
            while (inputs[r].length > n) inputs[r].remove_index (inputs[r].length - 1);
            for (int k = 0; k < n; k++) if (inputs[r][k] == null) inputs[r][k] = 0.0;
        }
        for (int i = 0; i < n; i++) if (products[i].id.strip () == "") products[i].id = unique_id (products[i].name);
    }

    public string unique_id (string name) {
        var sb = new StringBuilder ();
        int at = 0;
        unichar c;
        while (name.down ().get_next_char (ref at, out c)) sb.append_unichar (c.isalnum () ? c : '-');
        string b = sb.str;
        while (b.has_prefix ("-")) b = b.substring (1);
        while (b.has_suffix ("-")) b = b.substring (0, b.length - 1);
        while (b.contains ("--")) b = b.replace ("--", "-");
        if (b.length == 0) b = "product";
        string id = b;
        for (int k = 2; index_of (id) >= 0; k++) id = "%s-%d".printf (b, k);
        return id;
    }

    // ── the file ──

    // Scenario revisions and import previews use the historical representation.
    // Adding metadata to that snapshot would invalidate saved comparisons.
    public string to_json () { return serialize (false); }

    private string serialize (bool file_header) {
        var b = new Json.Builder ();
        b.begin_object ();
        if (file_header) {
            J.put (b, "format", Exchange.PLAN_FORMAT);
            J.puti (b, "version", Exchange.PLAN_VERSION);
        }
        J.put (b, "name", name);
        b.set_member_name ("products");
        b.begin_array ();
        for (int i = 0; i < products.length; i++) {
            var p = products[i];
            b.begin_object ();
            J.put (b, "id", p.id); J.put (b, "name", p.name); J.put (b, "unit", p.unit);
            J.putd (b, "labour", p.labour); J.putd (b, "stockCover", p.stock_cover);
            b.end_object ();
        }
        b.end_array ();
        b.set_member_name ("inputs");
        b.begin_array ();
        for (int i = 0; i < inputs.length; i++) {
            b.begin_array ();
            for (int j = 0; j < inputs[i].length; j++) {
                double x = a (i, j);
                if (x == Math.floor (x) && Math.fabs (x) < 1e15) b.add_int_value ((int64) x); else b.add_double_value (x);
            }
            b.end_array ();
        }
        b.end_array ();
        b.set_member_name ("regions");
        b.begin_array ();
        for (int r = 0; r < regions.length; r++) {
            b.begin_object ();
            J.put (b, "name", regions[r].name);
            b.set_member_name ("councils");
            b.begin_array ();
            for (int c = 0; c < regions[r].councils.length; c++) {
                var co = regions[r].councils[c];
                b.begin_object ();
                J.put (b, "name", co.name);
                b.set_member_name ("capacity");
                b.begin_object ();
                var keys = new GenericArray<string> ();
                foreach (var k in co.capacity.get_keys ()) keys.add (k);
                // in the products' order, then any others
                var ordered = new GenericArray<string> ();
                for (int p = 0; p < products.length; p++) if (co.has (products[p].id)) ordered.add (products[p].id);
                keys.sort (strcmp);
                for (int k = 0; k < keys.length; k++) if (index_of (keys[k]) < 0) ordered.add (keys[k]);
                for (int k = 0; k < ordered.length; k++) J.putd (b, ordered[k], co.cap (ordered[k]));
                b.end_object ();
                if (co.capacity_period.size () > 0) {
                    b.set_member_name ("capacityPeriods");
                    b.begin_object ();
                    for (int k = 0; k < ordered.length; k++) {
                        int period = co.capacity_period.get (ordered[k]);
                        if (period > 0) J.puti (b, ordered[k], period);
                    }
                    b.end_object ();
                }
                b.end_object ();
            }
            b.end_array ();
            b.end_object ();
        }
        b.end_array ();
        b.set_member_name ("reports");
        b.begin_array ();
        for (int i = 0; i < reports.length; i++) {
            var r = reports[i];
            b.begin_object ();
            J.put (b, "council", r.council);
            J.puti (b, "period", r.period);
            b.set_member_name ("lines");
            b.begin_array ();
            for (int k = 0; k < r.lines.length; k++) {
                var l = r.lines[k];
                b.begin_object ();
                J.put (b, "product", l.product);
                J.putd (b, "produced", l.produced); J.putd (b, "depleted", l.depleted); J.putd (b, "stock", l.stock);
                if (l.reserved != null) J.putd (b, "reserved", l.reserved);
                if (l.lost != 0) J.putd (b, "lost", l.lost);
                b.end_object ();
            }
            b.end_array ();
            J.put (b, "imported", r.imported);
            J.put (b, "source", r.source);
            b.end_object ();
        }
        b.end_array ();
        b.set_member_name ("ledger");
        b.begin_array ();
        for (int i = 0; i < ledger.length; i++) {
            var e = ledger[i];
            b.begin_object ();
            J.puti (b, "index", e.index); J.put (b, "council", e.council); J.puti (b, "period", e.period);
            J.put (b, "report", e.report); J.put (b, "previous", e.previous); J.put (b, "hash", e.hash); J.put (b, "when", e.when);
            b.end_object ();
        }
        b.end_array ();
        b.set_member_name ("decisions");
        b.begin_array ();
        for (int i = 0; i < decisions.length; i++) {
            var d = decisions[i];
            b.begin_object ();
            J.puti (b, "period", d.period); J.put (b, "product", d.product); J.putd (b, "proposed", d.proposed);
            J.put (b, "status", d.status.word ()); J.putd (b, "value", d.value); J.put (b, "decidedBy", d.decided_by);
            J.putb (b, "major", d.major); J.puti (b, "votesFor", d.votes_for); J.puti (b, "votesAgainst", d.votes_against);
            J.puti (b, "quorum", d.quorum); J.put (b, "note", d.note); J.put (b, "when", d.when);
            b.end_object ();
        }
        b.end_array ();
        if (exports.length > 0) {
            b.set_member_name ("exports");
            b.begin_array ();
            for (int i = 0; i < exports.length; i++) {
                var x = exports[i];
                b.begin_object ();
                J.put (b, "reference", x.reference); J.puti (b, "period", x.period); J.put (b, "product", x.product);
                J.putd (b, "amount", x.amount); J.put (b, "when", x.when);
                b.end_object ();
            }
            b.end_array ();
        }
        if (answers.length > 0) {
            b.set_member_name ("answers");
            b.begin_array ();
            for (int i = 0; i < answers.length; i++) {
                var a = answers[i];
                b.begin_object ();
                J.put (b, "reference", a.reference); J.put (b, "proposal", a.proposal); J.put (b, "council", a.council);
                J.put (b, "motion", a.motion); J.put (b, "decision", a.decision_id); J.puti (b, "period", a.period);
                J.put (b, "product", a.product); J.put (b, "outcome", a.outcome); J.putd (b, "amount", a.amount);
                J.putd (b, "proposed", a.proposed); J.put (b, "how", a.how); J.puti (b, "rulesVersion", a.rules_version);
                J.put (b, "signer", a.signer); J.put (b, "date", a.date); J.put (b, "taken", a.taken);
                J.put (b, "supersededBy", a.superseded_by);
                b.end_object ();
            }
            b.end_array ();
        }
        Needs.write (b, this);
        imports.write (b);
        Results.write (b, this);
        Closings.write (b, this);
        var s = settings;
        b.set_member_name ("settings");
        b.begin_object ();
        J.putd (b, "smoothing", s.smoothing); J.putd (b, "turnoverBand", s.turnover_band);
        J.putd (b, "correctionPeriods", s.correction_periods); J.putd (b, "majorShift", s.major_shift);
        J.puti (b, "quorum", s.quorum); J.putd (b, "anomalyThreshold", s.anomaly_threshold);
        J.putd (b, "labourAvailable", s.labour_available);
        if (s.trusted_keys.length > 0) {
            b.set_member_name ("trustedKeys");
            b.begin_array ();
            for (int i = 0; i < s.trusted_keys.length; i++) b.add_string_value (s.trusted_keys[i]);
            b.end_array ();
        }
        b.end_object ();
        if (calendar.is_set ()) {
            b.set_member_name ("calendar");
            b.begin_object ();
            J.put (b, "start", calendar.start);
            J.puti (b, "days", calendar.days);
            b.end_object ();
        }
        b.end_object ();
        return J.to_text (b);
    }

    public static Plan from_json (string text) throws Error {
        var o = Exchange.plan_document (text);
        var plan = new Plan ();
        plan.name = J.s (o, "name", "New plan");
        var ps = J.arr (o, "products");
        if (ps != null) foreach (var n in ps.get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var po = n.get_object ();
            var p = new Product ();
            p.id = J.s (po, "id"); p.name = J.s (po, "name"); p.unit = J.s (po, "unit", "units");
            p.labour = J.d (po, "labour"); p.stock_cover = J.d (po, "stockCover", 0.5);
            plan.products.add (p);
        }
        var ins = J.arr (o, "inputs");
        if (ins != null) foreach (var rn in ins.get_elements ()) {
            var row = new GenericArray<double?> ();
            if (rn.get_node_type () == Json.NodeType.ARRAY)
                foreach (var cn in rn.get_array ().get_elements ())
                    row.add (cn.get_node_type () == Json.NodeType.VALUE && (cn.get_value_type () == typeof (double) || cn.get_value_type () == typeof (int64)) ? cn.get_double () : 0.0);
            plan.inputs.add (row);
        }
        var rs = J.arr (o, "regions");
        if (rs != null) foreach (var rn in rs.get_elements ()) {
            if (rn.get_node_type () != Json.NodeType.OBJECT) continue;
            var ro = rn.get_object ();
            var region = new Region ();
            region.name = J.s (ro, "name");
            var cs = J.arr (ro, "councils");
            if (cs != null) foreach (var cn in cs.get_elements ()) {
                if (cn.get_node_type () != Json.NodeType.OBJECT) continue;
                var co = cn.get_object ();
                var c = new Council ();
                c.name = J.s (co, "name");
                var cap = J.obj (co, "capacity");
                var periods = J.obj (co, "capacityPeriods");
                if (cap != null) foreach (var k in cap.get_members ()) {
                    var v = J.dn (cap, k);
                    if (v == null) continue;
                    c.capacity.insert (k, v);
                    int period = periods == null ? 0 : J.i (periods, k);
                    if (period > 0) c.capacity_period.insert (k, period);
                }
                region.councils.add (c);
            }
            plan.regions.add (region);
        }
        var reps = J.arr (o, "reports");
        if (reps != null) foreach (var n in reps.get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var ro = n.get_object ();
            var r = new Report ();
            r.council = J.s (ro, "council"); r.period = J.i (ro, "period");
            r.imported = J.s (ro, "imported"); r.source = J.s (ro, "source");
            var ls = J.arr (ro, "lines");
            if (ls != null) foreach (var ln in ls.get_elements ()) {
                if (ln.get_node_type () != Json.NodeType.OBJECT) continue;
                var lo = ln.get_object ();
                var l = new ReportLine ();
                l.product = J.s (lo, "product"); l.produced = J.d (lo, "produced"); l.depleted = J.d (lo, "depleted"); l.stock = J.d (lo, "stock");
                l.lost = J.d (lo, "lost");
                l.reserved = J.dn (lo, "reserved");
                r.lines.add (l);
            }
            plan.reports.add (r);
        }
        var led = J.arr (o, "ledger");
        if (led != null) foreach (var n in led.get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var eo = n.get_object ();
            var e = new LedgerEntry ();
            e.index = J.i (eo, "index"); e.council = J.s (eo, "council"); e.period = J.i (eo, "period");
            e.report = J.s (eo, "report"); e.previous = J.s (eo, "previous"); e.hash = J.s (eo, "hash"); e.when = J.s (eo, "when");
            plan.ledger.add (e);
        }
        var decs = J.arr (o, "decisions");
        if (decs != null) foreach (var n in decs.get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var dobj = n.get_object ();
            var d = new QuotaDecision ();
            d.period = J.i (dobj, "period"); d.product = J.s (dobj, "product"); d.proposed = J.d (dobj, "proposed");
            d.status = DecisionStatus.from_word (J.s (dobj, "status", "proposed")); d.value = J.dn (dobj, "value");
            d.decided_by = J.s (dobj, "decidedBy"); d.major = J.b (dobj, "major");
            d.votes_for = J.i (dobj, "votesFor"); d.votes_against = J.i (dobj, "votesAgainst"); d.quorum = J.i (dobj, "quorum");
            d.note = J.s (dobj, "note"); d.when = J.s (dobj, "when");
            plan.decisions.add (d);
        }
        var xs = J.arr (o, "exports");
        if (xs != null) foreach (var n in xs.get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var xo = n.get_object ();
            var x = new ExportedProposal ();
            x.reference = J.s (xo, "reference"); x.period = J.i (xo, "period"); x.product = J.s (xo, "product");
            x.amount = J.d (xo, "amount"); x.when = J.s (xo, "when");
            plan.exports.add (x);
        }
        var ans = J.arr (o, "answers");
        if (ans != null) foreach (var n in ans.get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var ao = n.get_object ();
            var a = new CouncilAnswer ();
            a.reference = J.s (ao, "reference"); a.proposal = J.s (ao, "proposal"); a.council = J.s (ao, "council");
            a.motion = J.s (ao, "motion"); a.decision_id = J.s (ao, "decision"); a.period = J.i (ao, "period");
            a.product = J.s (ao, "product"); a.outcome = J.s (ao, "outcome"); a.amount = J.d (ao, "amount");
            a.proposed = J.d (ao, "proposed"); a.how = J.s (ao, "how"); a.rules_version = J.i (ao, "rulesVersion");
            a.signer = J.s (ao, "signer"); a.date = J.s (ao, "date"); a.taken = J.s (ao, "taken"); a.superseded_by = J.s (ao, "supersededBy");
            plan.answers.add (a);
        }
        Needs.read_plan (o, plan);
        plan.imports.read (o);
        Closings.read_plan (o, plan);
        Results.read_plan (o, plan);
        var so = J.obj (o, "settings");
        if (so != null) {
            var s = plan.settings;
            s.smoothing = J.d (so, "smoothing", 0.5); s.turnover_band = J.d (so, "turnoverBand", 0.25);
            s.correction_periods = J.d (so, "correctionPeriods", 2); s.major_shift = J.d (so, "majorShift", 0.10);
            s.quorum = J.i (so, "quorum", 3); s.anomaly_threshold = J.d (so, "anomalyThreshold", 3.5);
            s.labour_available = J.dn (so, "labourAvailable");
            var keys = J.arr (so, "trustedKeys");
            if (keys != null) foreach (var kn in keys.get_elements ())
                if (kn.get_node_type () == Json.NodeType.VALUE && kn.get_value_type () == typeof (string)) s.trusted_keys.add (kn.get_string ());
        }
        var co = J.obj (o, "calendar");
        if (co != null) { plan.calendar.start = J.s (co, "start"); plan.calendar.days = int.max (J.i (co, "days", 30), 1); }
        plan.normalise ();
        return plan;
    }

    internal string file_text () { return serialize (true); }

    public void save (string path, Crimson.Core.Recovery? recovery = null) throws Error {
        working.save (path, file_text (), recovery);
    }

    internal string save_copy (string folder) throws Error {
        return working.save_copy (folder, ".plan.json", file_text ());
    }

    public static Plan load (string path) throws Error {
        var text = Crimson.Core.read_text (path);
        var plan = from_json (text);
        plan.working = new Crimson.Core.WorkingFile.loaded (path, text);
        return plan;
    }
}

}
