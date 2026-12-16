// SPDX-License-Identifier: GPL-3.0-or-later
// Periods (RESOURCES-PLAN.md, "Periods" and step 4): the plan file's calendar and products followed, a period closed
// with Planner's report (version 2, with losses) and the council's capacity written as files Planner takes in, and
// Planner's quotas taken back in and set against capacity and stock. The files are signed in the window, with the
// person's own OpenPGP key (apps/exchange/signed.vala); nothing here needs a network.
namespace Resources {

public const string REPORT_HEADER = "council,period,product,produced,depleted,stock,lost";
public const string CAPACITY_HEADER = "council,period,product,capacity,basis,note";

/// A product of the plan, as its file names it: what an item can be linked to.
public class PlanProduct : Object {
    public string id = "";
    public string name = "";
    public string unit = "";
    /// Planner's stock cover: periods of use to hold.
    public double cover;

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "id", id); J.put (b, "name", name); J.put (b, "unit", unit); J.putd (b, "cover", cover);
        b.end_object ();
    }

    public static PlanProduct read (Json.Object o) {
        var x = new PlanProduct ();
        x.id = J.s (o, "id"); x.name = J.s (o, "name"); x.unit = J.s (o, "unit"); x.cover = J.d (o, "cover");
        return x;
    }
}

/// A period closed: when, by whom, and the report and capacity exactly as they were sent.
public class Closing : Object {
    public int period;
    public string date = "";
    public string handler = "";
    public string report = "";
    public string capacity = "";
    /// The fingerprint of the key that signed the files, or "" (not signed).
    public string signer = "";
    /// Where the files were written, or "" (the example writes none).
    public string folder = "";

    public string report_hash () { return Checksum.compute_for_string (ChecksumType.SHA256, report); }

    public void write (Json.Builder b) {
        b.begin_object ();
        J.puti (b, "period", period); J.put (b, "date", date); J.put (b, "handler", handler); J.put (b, "report", report);
        J.put (b, "capacity", capacity); J.put (b, "signer", signer); J.put (b, "folder", folder);
        b.end_object ();
    }

    public static Closing read (Json.Object o) {
        var x = new Closing ();
        x.period = J.i (o, "period"); x.date = J.s (o, "date"); x.handler = J.s (o, "handler"); x.report = J.s (o, "report");
        x.capacity = J.s (o, "capacity"); x.signer = J.s (o, "signer"); x.folder = J.s (o, "folder");
        return x;
    }
}

/// A quota from Planner for one product in a period, as its file gave it.
public class QuotaLine : Object {
    public int period;
    public string product = "";
    public string name = "";
    public string unit = "";
    public double amount;
    public string source = "";

    public void write (Json.Builder b) {
        b.begin_object ();
        J.puti (b, "period", period); J.put (b, "product", product); J.put (b, "name", name); J.put (b, "unit", unit);
        J.putd (b, "amount", amount); J.put (b, "source", source);
        b.end_object ();
    }

    public static QuotaLine read (Json.Object o) {
        var x = new QuotaLine ();
        x.period = J.i (o, "period"); x.product = J.s (o, "product"); x.name = J.s (o, "name"); x.unit = J.s (o, "unit");
        x.amount = J.d (o, "amount"); x.source = J.s (o, "source");
        return x;
    }
}

// ── the plan file ──

private static bool same (string a, string b) { return a.strip ().casefold () == b.strip ().casefold (); }

/// Follows a Planner plan file: its products, its period calendar and the council's region. Gives what changed, in
/// words. A calendar that would move a closed period is refused.
public string follow_plan (Store s, string text, string path, string now = today ()) throws StoreError {
    var parser = new Json.Parser ();
    try { parser.load_from_data (text, -1); }
    catch (Error e) { throw new StoreError.REFUSED ("This isn't a Planner plan file: it isn't JSON."); }
    var root = parser.get_root ();
    if (root == null || root.get_node_type () != Json.NodeType.OBJECT || !root.get_object ().has_member ("products"))
        throw new StoreError.REFUSED ("This isn't a Planner plan file: it has no products.");
    var o = root.get_object ();
    var said = new GenericArray<string> ();

    var products = new GenericArray<PlanProduct> ();
    J.each (o, "products", (x) => {
        var p = new PlanProduct ();
        p.id = J.s (x, "id"); p.name = J.s (x, "name"); p.unit = J.s (x, "unit"); p.cover = J.d (x, "stockCover", 0.5);
        if (p.id.length > 0) products.add (p);
    });
    if (products.length == 0) throw new StoreError.REFUSED ("The plan file has no products yet. Ask the planners to add them (Planner, Economy).");

    // the calendar first: if it's refused, nothing else has changed
    bool calendar = false;
    if (o.has_member ("calendar") && o.get_member ("calendar").get_node_type () == Json.NodeType.OBJECT) {
        var c = o.get_object_member ("calendar");
        var start = J.s (c, "start");
        int days = J.i (c, "days", 30);
        if (is_date (start) && days >= 1) {
            int upto = days_between (start, now) / days + 2;         // today's period and the next
            for (int i = 0; i < s.closings.length; i++) upto = int.max (upto, s.closings[i].period);
            s.set_calendar (start, days, int.max (upto, 1));
            calendar = true;
            said.add ("Periods of %d days from %s.".printf (days, day_text (start)));
        }
    }
    if (!calendar) said.add ("The plan has no period calendar yet: ask the planners to set one (Planner, Economy).");

    s.plan_products = products;
    s.plan_file = path;
    said.add ("%d products.".printf (products.length));
    // linked items hold the plan's stock cover
    for (int i = 0; i < s.items.length; i++) {
        var it = s.items[i];
        if (it.product.length == 0) continue;
        var p = plan_product (s, it.product);
        if (p != null) it.cover = p.cover;
        else said.add ("%s is linked to %s, which the plan doesn't have.".printf (it.name, it.product));
    }
    // the council's region, from the plan's regions
    bool found = false;
    J.each (o, "regions", (r) => {
        J.each (r, "councils", (c) => {
            if (!found && same (J.s (c, "name"), s.council)) { found = true; s.region = J.s (r, "name"); }
        });
    });
    if (!found) said.add ("%s isn't one of the plan's councils yet: ask the planners to add it, or its reports won't be taken in.".printf (s.council));
    return string.joinv (" ", said.data);
}

public PlanProduct? plan_product (Store s, string id_or_name) {
    for (int i = 0; i < s.plan_products.length; i++) if (s.plan_products[i].id == id_or_name) return s.plan_products[i];
    for (int i = 0; i < s.plan_products.length; i++) if (same (s.plan_products[i].name, id_or_name)) return s.plan_products[i];
    return null;
}

// ── closing a period ──

/// A thing to know before closing: `blocks` keeps the period open until it's dealt with.
public class Check : Object {
    public string text;
    public bool blocks;
    public Check (string text, bool blocks) { this.text = text; this.blocks = blocks; }
}

/// What stands in the way of closing a period, and what's worth knowing first.
public GenericArray<Check> period_checks (Store s, int n, string now = today ()) {
    var list = new GenericArray<Check> ();
    var p = s.period (n);
    if (p == null) { list.add (new Check ("There's no period %d in the calendar. Follow the plan file to get its calendar.".printf (n), true)); return list; }
    if (s.is_closed (n)) { list.add (new Check ("Period %d was closed on %s.".printf (n, day_text (s.closing (n).date)), true)); return list; }
    if (now <= p.end) list.add (new Check ("Period %d runs until %s. It can be closed from %s.".printf (n, day_text (p.end), day_text (add_days (p.end, 1))), true));
    // the periods before must be closed first, from the first with any movement
    string first = s.movements.length > 0 ? s.movements[0].date : "";
    for (int k = 1; k < n; k++) {
        var q = s.period (k);
        if (q == null || s.is_closed (k) || first.length == 0 || q.end < first) continue;
        list.add (new Check ("Close period %d first: periods are sent in order.".printf (k), true));
        break;
    }
    int broken = s.broken_at ();
    if (broken > 0) list.add (new Check ("The ledger doesn't hold together from movement %d. Restore the file from a backup before sending figures.".printf (broken), true));
    bool linked = false;
    for (int i = 0; i < s.items.length; i++) if (s.items[i].product.length > 0) linked = true;
    if (!linked) list.add (new Check ("No item counts towards a Planner product, so the report would be empty. Link items in Places and items.", true));
    if (s.plan_file.length == 0 && s.plan_products.length == 0)
        list.add (new Check ("No plan file is followed, so the products can't be checked against the plan.", false));
    else
        for (int i = 0; i < s.items.length; i++) {
            var it = s.items[i];
            if (it.product.length > 0 && plan_product (s, it.product) == null)
                list.add (new Check ("%s counts towards %s, which isn't in the plan: Planner will leave that line out.".printf (it.name, it.product), false));
        }
    bool counted = false;
    for (int i = 0; i < s.stocktakes.length; i++) if (p.holds (s.stocktakes[i].date)) counted = true;
    if (!counted) list.add (new Check ("Nothing was counted in period %d, so the stock is what's recorded, not what's on the shelves.".printf (n), false));
    if (capacity_products (s).length == 0)
        list.add (new Check ("No capacity is stated or worked out from equipment, so Planner shares quotas without it.", false));
    return list;
}

public bool can_close (Store s, int n, string now = today ()) {
    var checks = period_checks (s, n, now);
    for (int i = 0; i < checks.length; i++) if (checks[i].blocks) return false;
    return true;
}

/// The oldest period that can be closed now, or 0.
public int next_to_close (Store s, string now = today ()) {
    for (int i = 0; i < s.periods.length; i++) {
        int n = s.periods[i].number;
        if (!s.is_closed (n) && s.periods[i].end < now && can_close (s, n, now)) return n;
    }
    return 0;
}

/// A number as Planner reads it: no more digits than it needs (to the millionth, as movements are sealed).
public string plain_number (double v) {
    v = Math.rint (v * 1e6) / 1e6;
    if (v == 0) return "0";
    if (v == Math.rint (v) && Math.fabs (v) < 1e15) return "%.0f".printf (v);
    var buf = new char[double.DTOSTR_BUF_SIZE];
    for (int p = 1; p <= 17; p++) {
        unowned string t = v.format (buf, "%." + p.to_string () + "g");
        if (double.parse (t) == v) return t;
    }
    return v.to_string ();
}

private string cell (string s) {
    return s.contains (",") || s.contains ("\"") || s.contains ("\n") ? "\"" + s.replace ("\"", "\"\"") + "\"" : s;
}

/// Planner's report for a period (version 2: with losses), one line per linked product.
public string report_csv (Store s, int n) {
    var sb = new StringBuilder (REPORT_HEADER);
    sb.append_c ('\n');
    var f = s.figures (n);
    f.sort ((a, b) => strcmp (a.product, b.product));
    for (int i = 0; i < f.length; i++)
        sb.append ("%s,%d,%s,%s,%s,%s,%s\n".printf (cell (s.council), n, cell (f[i].product), plain_number (f[i].produced),
            plain_number (f[i].depleted), plain_number (f[i].stock), plain_number (f[i].lost)));
    return sb.str;
}

/// What the council can make, product by product, as it goes into the next period: the capacity stated, or else
/// what the working equipment can make.
public string capacity_csv (Store s, int n) {
    var sb = new StringBuilder (CAPACITY_HEADER);
    sb.append_c ('\n');
    var products = capacity_products (s);
    products.sort (strcmp);
    for (int i = 0; i < products.length; i++) {
        var st = stated (s, products[i], n + 1);
        double amount = st != null ? st.amount : equipment_capacity (s, products[i]);
        sb.append ("%s,%d,%s,%s,%s,%s\n".printf (cell (s.council), n, cell (products[i]), plain_number (Math.rint (amount * 1000) / 1000),
            st != null ? "stated" : "equipment", cell (st != null ? st.reason : "")));
    }
    return sb.str;
}

/// Closes a period: its report and capacity are fixed as they are now, and nothing more can be recorded in it.
public Closing close_period (Store s, int n, string handler, string now = today ()) throws StoreError {
    var checks = period_checks (s, n, now);
    for (int i = 0; i < checks.length; i++) if (checks[i].blocks) throw new StoreError.REFUSED (checks[i].text);
    var c = new Closing ();
    c.period = n;
    c.date = now;
    c.handler = handler.strip ().length > 0 ? handler.strip () : (s.handlers.length > 0 ? s.handlers[0] : DEFAULT_HANDLER);
    c.report = report_csv (s, n);
    c.capacity = capacity_csv (s, n);
    s.closings.add (c);
    return c;
}

/// The files a closed period is sent as: "ashford-period-5.report.csv" and "ashford-period-5.capacity.csv".
public string report_file (Store s, Closing c) { return "%s-period-%d.report.csv".printf (file_stem (s.council), c.period); }
public string capacity_file (Store s, Closing c) { return "%s-period-%d.capacity.csv".printf (file_stem (s.council), c.period); }

/// Writes a closed period's files into a folder; gives their paths (report first).
public string[] write_period_files (Store s, Closing c, string folder) throws Error {
    DirUtils.create_with_parents (folder, 0755);
    var report = Path.build_filename (folder, report_file (s, c));
    var cap = Path.build_filename (folder, capacity_file (s, c));
    FileUtils.set_contents (report, c.report);
    FileUtils.set_contents (cap, c.capacity);
    c.folder = folder;
    return { report, cap };
}

/// A period in a few words: "Closed 28 Nov, signed", "Ready to close", "Open · 12 days left".
public string period_status (Store s, int n, string now = today ()) {
    var p = s.period (n);
    if (p == null) return "";
    var c = s.closing (n);
    if (c != null) return "Closed %s%s".printf (day_text (c.date), c.signer.length > 0 ? ", signed" : c.folder.length > 0 ? ", not signed" : "");
    if (now < p.start) return "To come";
    if (now <= p.end) {
        int left = days_between (now, p.end);
        return left == 0 ? "Open · last day" : "Open · %d day%s left".printf (left, left == 1 ? "" : "s");
    }
    return can_close (s, n, now) ? "Ready to close" : "Waiting to close";
}

// ── quotas in ──

public class QuotaResult : Object {
    public GenericArray<QuotaLine> lines = new GenericArray<QuotaLine> ();
    public GenericArray<string> problems = new GenericArray<string> ();
    /// Lines for other councils, left out.
    public int others;
}

/// The period a quota file is for, from Planner's name for it ("quotas-period-6.csv"), or 0.
public int quota_period_from_name (string name) {
    MatchInfo mi;
    if (/period-([0-9]+)/.match (name, 0, out mi)) return int.parse (mi.fetch (1));
    return 0;
}

private string field (GenericArray<string> f, int c) { return c >= 0 && c < f.length ? f[c].strip () : ""; }

/// Reads Planner's quotas (region,council,product,unit,quota) for this council, for a period. Products are matched by
/// the plan's names (or the items linked to them); what can't be matched is listed, not guessed at.
public QuotaResult read_quotas (Store s, string text, int period, string source) {
    var res = new QuotaResult ();
    var lines = text.replace ("\r\n", "\n").split ("\n");
    int start = 0;
    while (start < lines.length && (lines[start].strip () == "" || lines[start].chug ().has_prefix ("#"))) start++;
    if (start >= lines.length) { res.problems.add ("The file is empty."); return res; }
    var head = csv_split (lines[start]);
    int c_c = -1, c_p = -1, c_u = -1, c_q = -1;
    for (int i = 0; i < head.length; i++) {
        var h = head[i].strip ().down ();
        if (h == "council") c_c = i; else if (h == "product") c_p = i; else if (h == "unit") c_u = i; else if (h == "quota") c_q = i;
    }
    if (c_c < 0 || c_p < 0 || c_q < 0) { res.problems.add ("This isn't a Planner quota file: its first line has to name council, product and quota."); return res; }
    if (period < 1) { res.problems.add ("Choose the period the quotas are for."); return res; }
    for (int i = start + 1; i < lines.length; i++) {
        if (lines[i].strip () == "" || lines[i].chug ().has_prefix ("#")) continue;
        var f = csv_split (lines[i]);
        if (!same (field (f, c_c), s.council)) { res.others++; continue; }
        var name = field (f, c_p);
        string id = "";
        var pp = plan_product (s, name);
        if (pp != null) id = pp.id;
        else for (int k = 0; k < s.items.length; k++)
            if (s.items[k].product.length > 0 && (same (s.items[k].name, name) || same (s.items[k].product, name))) { id = s.items[k].product; break; }
        if (id.length == 0) { res.problems.add ("Line %d: no product called \"%s\". Follow the plan file again to get its products.".printf (i + 1, name)); continue; }
        double q = 0;
        if (!double.try_parse (field (f, c_q), out q) || q < 0 || !q.is_finite ()) { res.problems.add ("Line %d: the quota isn't a number.".printf (i + 1)); continue; }
        var l = new QuotaLine ();
        l.period = period; l.product = id; l.name = pp != null ? pp.name : name; l.unit = field (f, c_u); l.amount = q; l.source = source;
        res.lines.add (l);
    }
    if (res.lines.length == 0 && res.problems.length == 0)
        res.problems.add ("There are no quotas for %s in this file.".printf (s.council));
    return res;
}

/// Puts quotas in, in place of any for the same period.
public void take_quotas (Store s, QuotaResult res) {
    if (res.lines.length == 0) return;
    int period = res.lines[0].period;
    for (int i = s.quotas.length - 1; i >= 0; i--) if (s.quotas[i].period == period) s.quotas.remove_index (i);
    for (int i = 0; i < res.lines.length; i++) s.quotas.add (res.lines[i]);
}

public GenericArray<QuotaLine> quotas_for (Store s, int period) {
    var list = new GenericArray<QuotaLine> ();
    for (int i = 0; i < s.quotas.length; i++) if (s.quotas[i].period == period) list.add (s.quotas[i]);
    list.sort ((a, b) => strcmp (a.name.casefold (), b.name.casefold ()));
    return list;
}

/// The latest period with quotas, or 0.
public int latest_quota_period (Store s) {
    int p = 0;
    for (int i = 0; i < s.quotas.length; i++) p = int.max (p, s.quotas[i].period);
    return p;
}

/// The capacity a quota is set against: stated for that period, else what the equipment can make; −1 when neither.
public double capacity_for (Store s, string product, int period) {
    var st = stated (s, product, period);
    if (st != null) return st.amount;
    return machines_for (s, product).length > 0 ? equipment_capacity (s, product) : -1;
}

/// How much of a product is held, over its linked items.
public double held (Store s, string product) {
    double t = 0;
    for (int i = 0; i < s.items.length; i++) if (s.items[i].product == product) t += s.on_hand (s.items[i].id);
    return t;
}

/// One CSV line into its fields (quotes, and doubled quotes inside them).
public GenericArray<string> csv_split (string line) {
    var fields = new GenericArray<string> ();
    var sb = new StringBuilder ();
    bool quoted = false;
    for (int i = 0; i < line.length; i++) {
        char c = line[i];
        if (quoted) {
            if (c == '"' && i + 1 < line.length && line[i + 1] == '"') { sb.append_c ('"'); i++; }
            else if (c == '"') quoted = false;
            else sb.append_c (c);
        }
        else if (c == '"') quoted = true;
        else if (c == ',') { fields.add (sb.str); sb.truncate (0); }
        else sb.append_c (c);
    }
    fields.add (sb.str);
    return fields;
}

}
