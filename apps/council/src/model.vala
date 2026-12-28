// SPDX-License-Identifier: GPL-3.0-or-later
// Council's records: an organisation's members, its adopted rules (each version kept), its meetings, proposals and
// amendments, votes, decisions, tasks, minutes and the audit history, and how they're kept as JSON (README.md, "The
// file"). Council records and checks; it holds no rules of its own: an organisation's rules are what it has adopted.
namespace Council {

// ── reading and writing JSON ──
namespace J {
    public string s (Json.Object o, string k, string fallback = "") {
        if (!o.has_member (k)) return fallback;
        var n = o.get_member (k);
        return n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string) ? n.get_string () : fallback;
    }

    public int i (Json.Object o, string k, int fallback = 0) {
        if (!o.has_member (k)) return fallback;
        var n = o.get_member (k);
        if (n.get_node_type () != Json.NodeType.VALUE) return fallback;
        if (n.get_value_type () == typeof (int64)) return (int) n.get_int ();
        if (n.get_value_type () == typeof (double)) return (int) n.get_double ();
        return fallback;
    }

    public double d (Json.Object o, string k, double fallback = 0) {
        if (!o.has_member (k)) return fallback;
        var n = o.get_member (k);
        if (n.get_node_type () != Json.NodeType.VALUE) return fallback;
        if (n.get_value_type () == typeof (double)) return n.get_double ();
        if (n.get_value_type () == typeof (int64)) return (double) n.get_int ();
        return fallback;
    }

    public bool b (Json.Object o, string k, bool fallback = false) {
        if (!o.has_member (k)) return fallback;
        var n = o.get_member (k);
        return n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (bool) ? n.get_boolean () : fallback;
    }

    public GenericArray<string> strs (Json.Object o, string k) {
        var list = new GenericArray<string> ();
        if (!o.has_member (k) || o.get_member (k).get_node_type () != Json.NodeType.ARRAY) return list;
        foreach (var n in o.get_array_member (k).get_elements ())
            if (n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string)) list.add (n.get_string ());
        return list;
    }

    public Json.Array? arr (Json.Object o, string k) {
        return o.has_member (k) && o.get_member (k).get_node_type () == Json.NodeType.ARRAY ? o.get_array_member (k) : null;
    }

    public Json.Object? obj (Json.Object o, string k) {
        return o.has_member (k) && o.get_member (k).get_node_type () == Json.NodeType.OBJECT ? o.get_object_member (k) : null;
    }

    public void put (Json.Builder b, string k, string? v) {
        b.set_member_name (k);
        if (v == null) b.add_null_value (); else b.add_string_value (v);
    }

    public void puti (Json.Builder b, string k, int v) { b.set_member_name (k); b.add_int_value (v); }
    public void putd (Json.Builder b, string k, double v) { b.set_member_name (k); b.add_double_value (v); }
    public void putb (Json.Builder b, string k, bool v) { b.set_member_name (k); b.add_boolean_value (v); }

    public void put_strs (Json.Builder b, string k, GenericArray<string> v) {
        b.set_member_name (k);
        b.begin_array ();
        for (int x = 0; x < v.length; x++) b.add_string_value (v[x]);
        b.end_array ();
    }

    public void put_map (Json.Builder b, string k, HashTable<string, string> v) {
        b.set_member_name (k);
        b.begin_object ();
        var keys = new GenericArray<string> ();
        foreach (var key in v.get_keys ()) keys.add (key);
        keys.sort (strcmp);
        for (int x = 0; x < keys.length; x++) { b.set_member_name (keys[x]); b.add_string_value (v.get (keys[x])); }
        b.end_object ();
    }

    public HashTable<string, string> map (Json.Object o, string k) {
        var m = new HashTable<string, string> (str_hash, str_equal);
        var inner = obj (o, k);
        if (inner == null) return m;
        foreach (var key in inner.get_members ()) {
            var n = inner.get_member (key);
            if (n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string)) m.insert (key, n.get_string ());
        }
        return m;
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
    return new DateTime.now_local ().format ("%Y-%m-%dT%H:%M:%S%:z");
}

public string today () {
    return new DateTime.now_local ().format ("%Y-%m-%d");
}

// ── members ──

/// The statuses a member can have; only active members take part in meetings.
public const string[] MEMBER_STATUSES = { "pending", "active", "inactive", "suspended", "former" };

public class Member : Object {
    public string id;
    public string name;
    public string status = "pending";
    /// Voting is a permission of its own, granted by the organisation's rules, apart from membership.
    public bool can_vote;
    public string joined = "";
    public string note = "";

    public Member (string id, string name) {
        this.id = id;
        this.name = name;
    }

    public bool active { get { return status == "active"; } }

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "id", id); J.put (b, "name", name); J.put (b, "status", status);
        J.putb (b, "can_vote", can_vote); J.put (b, "joined", joined); J.put (b, "note", note);
        b.end_object ();
    }

    public static Member read (Json.Object o) {
        var m = new Member (J.s (o, "id"), J.s (o, "name"));
        var st = J.s (o, "status", "pending");
        m.status = st in MEMBER_STATUSES ? st : "pending";
        m.can_vote = J.b (o, "can_vote");
        m.joined = J.s (o, "joined");
        m.note = J.s (o, "note");
        return m;
    }
}

// ── rules ──

/// One adopted version of an organisation's rules. Council enforces what's here and nothing else. Two modes:
/// "authority", where a named decision-maker decides and Council records it, without any pretence of a member
/// vote; and "voting", where decisions are put to votes under the thresholds below.
public class Ruleset : Object {
    public int version = 1;
    public string adopted_on = "";
    /// How it was adopted ("by the head of the committee", "by a two-thirds vote of the general meeting").
    public string adopted_how = "";
    public string mode = "authority";
    /// Who decides in authority mode: a person, an office or a body.
    public string authority = "";
    /// How chairs and secretaries are chosen (the organisation's words).
    public string officers = "";
    // voting
    /// "with-vote": active members granted the vote; "all-active": every active member.
    public string eligibility = "with-vote";
    /// "none", "count" (a number of eligible members present) or "fraction" (of the electorate).
    public string quorum_kind = "fraction";
    public int quorum_count = 0;
    public double quorum_fraction = 0.5;
    /// "simple": more for than against; "absolute": more than half the electorate; "super": at least
    /// super_fraction of the votes counted.
    public string threshold = "simple";
    public double super_fraction = 2.0 / 3.0;
    public bool abstentions_count = false;
    public bool secret_allowed = true;
    public bool proxies_allowed = false;
    /// "fails" (the default), "casting" (the chair's casting vote decides) or "revote" (it's voted again).
    public string tie = "fails";
    public string notes = "";

    public bool voting { get { return mode == "voting"; } }

    public void write (Json.Builder b) {
        b.begin_object ();
        J.puti (b, "version", version); J.put (b, "adopted_on", adopted_on); J.put (b, "adopted_how", adopted_how);
        J.put (b, "mode", mode); J.put (b, "authority", authority); J.put (b, "officers", officers);
        J.put (b, "eligibility", eligibility); J.put (b, "quorum_kind", quorum_kind); J.puti (b, "quorum_count", quorum_count);
        J.putd (b, "quorum_fraction", quorum_fraction); J.put (b, "threshold", threshold); J.putd (b, "super_fraction", super_fraction);
        J.putb (b, "abstentions_count", abstentions_count); J.putb (b, "secret_allowed", secret_allowed);
        J.putb (b, "proxies_allowed", proxies_allowed); J.put (b, "tie", tie); J.put (b, "notes", notes);
        b.end_object ();
    }

    public static Ruleset read (Json.Object o) {
        var r = new Ruleset ();
        r.version = J.i (o, "version", 1);
        r.adopted_on = J.s (o, "adopted_on"); r.adopted_how = J.s (o, "adopted_how");
        r.mode = J.s (o, "mode", "authority") == "voting" ? "voting" : "authority";
        r.authority = J.s (o, "authority"); r.officers = J.s (o, "officers");
        r.eligibility = J.s (o, "eligibility", "with-vote") == "all-active" ? "all-active" : "with-vote";
        var qk = J.s (o, "quorum_kind", "fraction");
        r.quorum_kind = qk in new string[] { "none", "count", "fraction" } ? qk : "fraction";
        r.quorum_count = J.i (o, "quorum_count");
        r.quorum_fraction = J.d (o, "quorum_fraction", 0.5);
        var th = J.s (o, "threshold", "simple");
        r.threshold = th in new string[] { "simple", "absolute", "super" } ? th : "simple";
        r.super_fraction = J.d (o, "super_fraction", 2.0 / 3.0);
        r.abstentions_count = J.b (o, "abstentions_count");
        r.secret_allowed = J.b (o, "secret_allowed", true);
        r.proxies_allowed = J.b (o, "proxies_allowed");
        var t = J.s (o, "tie", "fails");
        r.tie = t in new string[] { "fails", "casting", "revote" } ? t : "fails";
        r.notes = J.s (o, "notes");
        return r;
    }

    public Ruleset copy () {
        var b = new Json.Builder ();
        write (b);
        return read (b.get_root ().get_object ());
    }

    /// The rules in a sentence or two, for the minutes and the Rules page.
    public string describe () {
        if (!voting)
            return "Version %d: decisions are made by %s. Proposals and discussion are recorded; no member vote is held.".printf (
                version, authority.length > 0 ? authority : "(no one named yet)");
        // if/else, not nested ?: — Vala frees a printf result mixed with literals in a nested conditional too early
        string q, t;
        if (quorum_kind == "none") q = "no quorum";
        else if (quorum_kind == "count") q = "a quorum of %d eligible members present".printf (quorum_count);
        else q = "a quorum of %s of the electorate present".printf (percent (quorum_fraction));
        if (threshold == "simple") t = "a simple majority (more for than against)";
        else if (threshold == "absolute") t = "an absolute majority (more than half the electorate)";
        else t = "a supermajority of %s".printf (percent (super_fraction));
        string tie_s = tie == "fails" ? "a tie fails" : tie == "casting" ? "a tie goes to the chair's casting vote" : "a tie is voted again";
        return "Version %d: decided by vote, with %s and %s; abstentions %s; %s; ballots open%s%s.".printf (
            version, q, t, abstentions_count ? "count toward the total" : "don't count", tie_s,
            secret_allowed ? " or secret" : " only", proxies_allowed ? "; proxies allowed" : "");
    }
}

public string percent (double f) {
    if ((f - 2.0 / 3.0).abs () < 0.001) return "two thirds";
    if ((f - 0.5).abs () < 0.001) return "half";
    if ((f - 0.75).abs () < 0.001) return "three quarters";
    return "%d%%".printf ((int) (f * 100 + 0.5));
}

// ── proposals ──

public const string[] PROPOSAL_STATUSES = { "draft", "submitted", "under discussion", "amended", "adopted", "rejected", "withdrawn", "deferred" };

public class HistoryEntry : Object {
    public string time;
    public string text;

    public HistoryEntry (string time, string text) {
        this.time = time;
        this.text = text;
    }
}

/// A change proposed to a motion's wording: the whole wording as amended, decided on its own before the motion.
public class Amendment : Object {
    public string id;
    public string author = "";
    public string wording = "";
    public string reason = "";
    /// "proposed", "adopted", "rejected" or "withdrawn".
    public string status = "proposed";
    public string vote_id = "";
    public string decision_id = "";
    /// For a motion from another app (Planner's quota, a Resources request): the amount as amended, in the
    /// motion's unit; −1 for a wording-only amendment. A binding amount is never read out of the wording.
    public double amount = -1;

    public Amendment (string id) {
        this.id = id;
    }

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "id", id); J.put (b, "author", author); J.put (b, "wording", wording); J.put (b, "reason", reason);
        J.put (b, "status", status); J.put (b, "vote_id", vote_id); J.put (b, "decision_id", decision_id);
        if (amount >= 0) J.putd (b, "amount", amount);
        b.end_object ();
    }

    public static Amendment read (Json.Object o) {
        var a = new Amendment (J.s (o, "id"));
        a.author = J.s (o, "author"); a.wording = J.s (o, "wording"); a.reason = J.s (o, "reason");
        a.status = J.s (o, "status", "proposed"); a.vote_id = J.s (o, "vote_id"); a.decision_id = J.s (o, "decision_id");
        a.amount = J.d (o, "amount", -1);
        return a;
    }
}

/// Where a motion came from when another app sent it, signed: its terms as figures, so the decision can go back as
/// figures, matched to that exact record.
public class MotionSource : Object {
    /// Exchange.Decision.PLANNER or Exchange.Decision.RESOURCES.
    public string kind = "";
    /// The SHA-256 of the signed record (its reference), and who signed it.
    public string reference = "";
    public string signer = "";
    /// The exact signed file retained privately on submission. Older motions keep their original metadata only.
    public string signed_record = "";
    /// The plan's name, or the council that sent the request: who the decision goes back to.
    public string issuer = "";
    /// The request's own number (R-2026-001), or "" for a quota.
    public string number = "";
    public int period;
    public string item = "";
    public string name = "";
    public string unit = "";
    public double amount;
    /// The references of the decision records signed and sent back, oldest first.
    public GenericArray<string> returned = new GenericArray<string> ();

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "kind", kind); J.put (b, "reference", reference); J.put (b, "signer", signer); J.put (b, "issuer", issuer);
        if (signed_record != "") J.put (b, "signedRecord", signed_record);
        J.put (b, "number", number); J.puti (b, "period", period); J.put (b, "item", item); J.put (b, "name", name);
        J.put (b, "unit", unit); J.putd (b, "amount", amount); J.put_strs (b, "returned", returned);
        b.end_object ();
    }

    public static MotionSource read (Json.Object o) {
        var s = new MotionSource ();
        s.kind = J.s (o, "kind"); s.reference = J.s (o, "reference"); s.signer = J.s (o, "signer"); s.issuer = J.s (o, "issuer");
        s.signed_record = J.s (o, "signedRecord");
        s.number = J.s (o, "number"); s.period = J.i (o, "period"); s.item = J.s (o, "item"); s.name = J.s (o, "name");
        s.unit = J.s (o, "unit"); s.amount = J.d (o, "amount"); s.returned = J.strs (o, "returned");
        return s;
    }
}

public class Proposal : Object {
    public string id;
    public string title = "";
    public string author = "";
    /// The exact resolution proposed (as amended, once amendments are adopted).
    public string resolution = "";
    /// The wording first submitted, kept as it was.
    public string original = "";
    public string explanation = "";
    public GenericArray<string> documents = new GenericArray<string> ();
    public string status = "draft";
    public GenericArray<Amendment> amendments = new GenericArray<Amendment> ();
    public GenericArray<HistoryEntry> history = new GenericArray<HistoryEntry> ();
    public string vote_id = "";
    public string decision_id = "";
    /// Set when another app sent the motion (signed); null for one typed in, or imported before step 5.
    public MotionSource? source = null;

    public Proposal (string id) {
        this.id = id;
    }

    public bool open {
        get { return !(status in new string[] { "adopted", "rejected", "withdrawn" }); }
    }

    public Amendment? amendment (string aid) {
        for (int x = 0; x < amendments.length; x++) if (amendments[x].id == aid) return amendments[x];
        return null;
    }

    /// The amount the motion stands at: as proposed, or as the last adopted amendment with an amount made it.
    public double amount_now () {
        if (source == null) return -1;
        double v = source.amount;
        for (int x = 0; x < amendments.length; x++) if (amendments[x].status == "adopted" && amendments[x].amount >= 0) v = amendments[x].amount;
        return v;
    }

    /// Amendments still to decide: the motion itself waits for them.
    public int pending_amendments () {
        int n = 0;
        for (int x = 0; x < amendments.length; x++) if (amendments[x].status == "proposed") n++;
        return n;
    }

    public void log (string text) {
        history.add (new HistoryEntry (now_iso (), text));
    }

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "id", id); J.put (b, "title", title); J.put (b, "author", author); J.put (b, "resolution", resolution);
        J.put (b, "original", original); J.put (b, "explanation", explanation); J.put_strs (b, "documents", documents);
        J.put (b, "status", status); J.put (b, "vote_id", vote_id); J.put (b, "decision_id", decision_id);
        if (source != null) { b.set_member_name ("source"); source.write (b); }
        b.set_member_name ("amendments");
        b.begin_array ();
        for (int x = 0; x < amendments.length; x++) amendments[x].write (b);
        b.end_array ();
        b.set_member_name ("history");
        b.begin_array ();
        for (int x = 0; x < history.length; x++) {
            b.begin_object (); J.put (b, "time", history[x].time); J.put (b, "text", history[x].text); b.end_object ();
        }
        b.end_array ();
        b.end_object ();
    }

    public static Proposal read (Json.Object o) {
        var p = new Proposal (J.s (o, "id"));
        p.title = J.s (o, "title"); p.author = J.s (o, "author"); p.resolution = J.s (o, "resolution");
        p.original = J.s (o, "original", p.resolution); p.explanation = J.s (o, "explanation");
        p.documents = J.strs (o, "documents");
        var st = J.s (o, "status", "draft");
        p.status = st in PROPOSAL_STATUSES ? st : "draft";
        p.vote_id = J.s (o, "vote_id"); p.decision_id = J.s (o, "decision_id");
        var so = J.obj (o, "source");
        if (so != null) p.source = MotionSource.read (so);
        var am = J.arr (o, "amendments");
        if (am != null) foreach (var n in am.get_elements ()) if (n.get_node_type () == Json.NodeType.OBJECT) p.amendments.add (Amendment.read (n.get_object ()));
        var h = J.arr (o, "history");
        if (h != null) foreach (var n in h.get_elements ()) if (n.get_node_type () == Json.NodeType.OBJECT)
            p.history.add (new HistoryEntry (J.s (n.get_object (), "time"), J.s (n.get_object (), "text")));
        return p;
    }
}

// ── votes ──

/// What a closed vote came to.
public class Outcome : Object {
    public bool quorum;
    public int quorum_needed;
    public int present;
    public int electorate;
    public int votes_for;
    public int against;
    public int abstain;
    /// What the share is taken of: votes counted (with or without abstentions) or the electorate.
    public int denominator;
    public int needed;
    /// "adopted", "rejected", "tie-fails", "tie-casting" (waiting for the chair's casting vote), "tie-revote" or
    /// "no-quorum".
    public string result = "rejected";
    public bool binding;
    public string explanation = "";

    public bool adopted { get { return binding && result == "adopted"; } }

    public void write (Json.Builder b) {
        b.begin_object ();
        J.putb (b, "quorum", quorum); J.puti (b, "quorum_needed", quorum_needed); J.puti (b, "present", present);
        J.puti (b, "electorate", electorate); J.puti (b, "for", votes_for); J.puti (b, "against", against);
        J.puti (b, "abstain", abstain); J.puti (b, "denominator", denominator); J.puti (b, "needed", needed);
        J.put (b, "result", result); J.putb (b, "binding", binding); J.put (b, "explanation", explanation);
        b.end_object ();
    }

    public static Outcome read (Json.Object o) {
        var r = new Outcome ();
        r.quorum = J.b (o, "quorum"); r.quorum_needed = J.i (o, "quorum_needed"); r.present = J.i (o, "present");
        r.electorate = J.i (o, "electorate"); r.votes_for = J.i (o, "for"); r.against = J.i (o, "against");
        r.abstain = J.i (o, "abstain"); r.denominator = J.i (o, "denominator"); r.needed = J.i (o, "needed");
        r.result = J.s (o, "result", "rejected"); r.binding = J.b (o, "binding"); r.explanation = J.s (o, "explanation");
        return r;
    }
}

public class Vote : Object {
    public string id;
    public string meeting_id = "";
    /// The proposal or amendment voted on, and its wording as it stood when the vote began.
    public string motion_id = "";
    public string motion_text = "";
    /// "open" (each choice kept with the voter) or "secret" (only the tally, and who was given a ballot).
    public string ballot = "open";
    /// The rules and the electorate as they were when the vote began: later changes don't touch them.
    public Ruleset rules = new Ruleset ();
    public GenericArray<string> electorate = new GenericArray<string> ();
    public GenericArray<string> present = new GenericArray<string> ();
    /// Proxies at the start: holder id → the absent member they vote for.
    public HashTable<string, string> proxies = new HashTable<string, string> (str_hash, str_equal);
    /// Open ballot: member id → "for", "against" or "abstain".
    public HashTable<string, string> choices = new HashTable<string, string> (str_hash, str_equal);
    /// Secret ballot: the counts, and the members given a ballot (never what they chose).
    public int secret_for;
    public int secret_against;
    public int secret_abstain;
    public GenericArray<string> ballots_issued = new GenericArray<string> ();
    /// The chair's casting vote on a tie, where the rules provide one: "for" or "against".
    public string casting = "";
    public string state = "open";
    public string started = "";
    public string closed = "";
    public Outcome? outcome;
    /// Recounts and challenges, in order.
    public GenericArray<HistoryEntry> events = new GenericArray<HistoryEntry> ();

    public Vote (string id) {
        this.id = id;
    }

    public void tally (out int f, out int a, out int ab) {
        if (ballot == "secret") { f = secret_for; a = secret_against; ab = secret_abstain; return; }
        f = 0; a = 0; ab = 0;
        foreach (var c in choices.get_values ()) {
            if (c == "for") f++;
            else if (c == "against") a++;
            else if (c == "abstain") ab++;
        }
    }

    /// Eligible members present, and those voting through a present member's proxy (where the rules allow).
    public int present_with_proxies () {
        int n = 0;
        for (int x = 0; x < present.length; x++) if (in_list (electorate, present[x])) n++;
        if (rules.proxies_allowed)
            foreach (var who in proxies.get_values ()) if (in_list (electorate, who) && !in_list (present, who)) n++;
        return n;
    }

    public Outcome count () {
        int f, a, ab;
        tally (out f, out a, out ab);
        return Rules.count (rules, electorate.length, present_with_proxies (), f, a, ab, casting);
    }

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "id", id); J.put (b, "meeting_id", meeting_id); J.put (b, "motion_id", motion_id);
        J.put (b, "motion_text", motion_text); J.put (b, "ballot", ballot);
        b.set_member_name ("rules"); rules.write (b);
        J.put_strs (b, "electorate", electorate); J.put_strs (b, "present", present);
        J.put_map (b, "proxies", proxies);
        if (ballot == "open") J.put_map (b, "choices", choices);
        J.puti (b, "secret_for", secret_for); J.puti (b, "secret_against", secret_against); J.puti (b, "secret_abstain", secret_abstain);
        J.put_strs (b, "ballots_issued", ballots_issued);
        J.put (b, "casting", casting); J.put (b, "state", state); J.put (b, "started", started); J.put (b, "closed", closed);
        if (outcome != null) { b.set_member_name ("outcome"); outcome.write (b); }
        b.set_member_name ("events");
        b.begin_array ();
        for (int x = 0; x < events.length; x++) { b.begin_object (); J.put (b, "time", events[x].time); J.put (b, "text", events[x].text); b.end_object (); }
        b.end_array ();
        b.end_object ();
    }

    public static Vote read (Json.Object o) {
        var v = new Vote (J.s (o, "id"));
        v.meeting_id = J.s (o, "meeting_id"); v.motion_id = J.s (o, "motion_id"); v.motion_text = J.s (o, "motion_text");
        v.ballot = J.s (o, "ballot", "open") == "secret" ? "secret" : "open";
        var r = J.obj (o, "rules");
        if (r != null) v.rules = Ruleset.read (r);
        v.electorate = J.strs (o, "electorate"); v.present = J.strs (o, "present");
        v.proxies = J.map (o, "proxies");
        if (v.ballot == "open") v.choices = J.map (o, "choices");
        v.secret_for = J.i (o, "secret_for"); v.secret_against = J.i (o, "secret_against"); v.secret_abstain = J.i (o, "secret_abstain");
        v.ballots_issued = J.strs (o, "ballots_issued");
        v.casting = J.s (o, "casting"); v.state = J.s (o, "state", "open"); v.started = J.s (o, "started"); v.closed = J.s (o, "closed");
        var out_o = J.obj (o, "outcome");
        if (out_o != null) v.outcome = Outcome.read (out_o);
        var ev = J.arr (o, "events");
        if (ev != null) foreach (var n in ev.get_elements ()) if (n.get_node_type () == Json.NodeType.OBJECT)
            v.events.add (new HistoryEntry (J.s (n.get_object (), "time"), J.s (n.get_object (), "text")));
        return v;
    }
}

public bool in_list (GenericArray<string> list, string item) {
    for (int x = 0; x < list.length; x++) if (list[x] == item) return true;
    return false;
}

// ── decisions, tasks, meetings ──

/// What was decided, how and under which rules: by vote, or by the named authority (no vote is claimed then).
public class Decision : Object {
    public string id;
    public string meeting_id = "";
    public string motion_id = "";
    public string motion_text = "";
    /// "vote" or "authority".
    public string how = "authority";
    public string by = "";
    /// "adopted", "rejected" or "deferred".
    public string outcome = "adopted";
    public string note = "";
    public int ruleset_version = 1;
    public string vote_id = "";
    public string time = "";

    public Decision (string id) {
        this.id = id;
    }

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "id", id); J.put (b, "meeting_id", meeting_id); J.put (b, "motion_id", motion_id);
        J.put (b, "motion_text", motion_text); J.put (b, "how", how); J.put (b, "by", by); J.put (b, "outcome", outcome);
        J.put (b, "note", note); J.puti (b, "ruleset_version", ruleset_version); J.put (b, "vote_id", vote_id); J.put (b, "time", time);
        b.end_object ();
    }

    public static Decision read (Json.Object o) {
        var d = new Decision (J.s (o, "id"));
        d.meeting_id = J.s (o, "meeting_id"); d.motion_id = J.s (o, "motion_id"); d.motion_text = J.s (o, "motion_text");
        d.how = J.s (o, "how", "authority"); d.by = J.s (o, "by"); d.outcome = J.s (o, "outcome", "adopted");
        d.note = J.s (o, "note"); d.ruleset_version = J.i (o, "ruleset_version", 1); d.vote_id = J.s (o, "vote_id"); d.time = J.s (o, "time");
        return d;
    }
}

public class TaskItem : Object {
    public string id;
    public string text = "";
    public string person = "";
    public string deadline = "";
    /// "open", "done" or "dropped".
    public string status = "open";
    public string meeting_id = "";
    public string decision_id = "";

    public TaskItem (string id) {
        this.id = id;
    }

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "id", id); J.put (b, "text", text); J.put (b, "person", person); J.put (b, "deadline", deadline);
        J.put (b, "status", status); J.put (b, "meeting_id", meeting_id); J.put (b, "decision_id", decision_id);
        b.end_object ();
    }

    public static TaskItem read (Json.Object o) {
        var t = new TaskItem (J.s (o, "id"));
        t.text = J.s (o, "text"); t.person = J.s (o, "person"); t.deadline = J.s (o, "deadline");
        t.status = J.s (o, "status", "open"); t.meeting_id = J.s (o, "meeting_id"); t.decision_id = J.s (o, "decision_id");
        return t;
    }
}

public class AgendaItem : Object {
    public string title = "";
    public string background = "";
    public GenericArray<string> attachments = new GenericArray<string> ();
    public string proposal_id = "";
    public string discussion = "";
    public string decision = "";

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "title", title); J.put (b, "background", background); J.put_strs (b, "attachments", attachments);
        J.put (b, "proposal_id", proposal_id); J.put (b, "discussion", discussion); J.put (b, "decision", decision);
        b.end_object ();
    }

    public static AgendaItem read (Json.Object o) {
        var a = new AgendaItem ();
        a.title = J.s (o, "title"); a.background = J.s (o, "background"); a.attachments = J.strs (o, "attachments");
        a.proposal_id = J.s (o, "proposal_id"); a.discussion = J.s (o, "discussion"); a.decision = J.s (o, "decision");
        return a;
    }
}

/// One version of a meeting's minutes. A correction is a new revision; the earlier one stays, marked superseded.
public class MinutesRevision : Object {
    public int number = 1;
    public string written = "";
    public string text = "";
    /// "draft", "approved" or "superseded".
    public string state = "draft";
    public string approved_at = "";
    public string note = "";

    public void write (Json.Builder b) {
        b.begin_object ();
        J.puti (b, "number", number); J.put (b, "written", written); J.put (b, "text", text); J.put (b, "state", state);
        J.put (b, "approved_at", approved_at); J.put (b, "note", note);
        b.end_object ();
    }

    public static MinutesRevision read (Json.Object o) {
        var m = new MinutesRevision ();
        m.number = J.i (o, "number", 1); m.written = J.s (o, "written"); m.text = J.s (o, "text");
        m.state = J.s (o, "state", "draft"); m.approved_at = J.s (o, "approved_at"); m.note = J.s (o, "note");
        return m;
    }
}

public class Meeting : Object {
    public string id;
    public string title = "";
    public string date = "";
    public string opened = "";
    public string closed = "";
    public string chair = "";
    public string secretary = "";
    /// Member ids present, and guests and observers by name (they don't vote).
    public GenericArray<string> present = new GenericArray<string> ();
    public GenericArray<string> guests = new GenericArray<string> ();
    public HashTable<string, string> proxies = new HashTable<string, string> (str_hash, str_equal);
    public int ruleset_version = 1;
    /// "planned", "open" or "closed".
    public string state = "planned";
    /// The previous meeting's minutes: "", "approved", "corrected" (approved with corrections) or "not approved".
    public string previous_minutes = "";
    public string previous_meeting_id = "";
    public GenericArray<AgendaItem> agenda = new GenericArray<AgendaItem> ();
    public GenericArray<MinutesRevision> minutes = new GenericArray<MinutesRevision> ();

    public Meeting (string id) {
        this.id = id;
    }

    public MinutesRevision? latest_minutes () {
        return minutes.length > 0 ? minutes[minutes.length - 1] : null;
    }

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "id", id); J.put (b, "title", title); J.put (b, "date", date); J.put (b, "opened", opened);
        J.put (b, "closed", closed); J.put (b, "chair", chair); J.put (b, "secretary", secretary);
        J.put_strs (b, "present", present); J.put_strs (b, "guests", guests); J.put_map (b, "proxies", proxies);
        J.puti (b, "ruleset_version", ruleset_version); J.put (b, "state", state);
        J.put (b, "previous_minutes", previous_minutes); J.put (b, "previous_meeting_id", previous_meeting_id);
        b.set_member_name ("agenda");
        b.begin_array ();
        for (int x = 0; x < agenda.length; x++) agenda[x].write (b);
        b.end_array ();
        b.set_member_name ("minutes");
        b.begin_array ();
        for (int x = 0; x < minutes.length; x++) minutes[x].write (b);
        b.end_array ();
        b.end_object ();
    }

    public static Meeting read (Json.Object o) {
        var m = new Meeting (J.s (o, "id"));
        m.title = J.s (o, "title"); m.date = J.s (o, "date"); m.opened = J.s (o, "opened"); m.closed = J.s (o, "closed");
        m.chair = J.s (o, "chair"); m.secretary = J.s (o, "secretary");
        m.present = J.strs (o, "present"); m.guests = J.strs (o, "guests"); m.proxies = J.map (o, "proxies");
        m.ruleset_version = J.i (o, "ruleset_version", 1); m.state = J.s (o, "state", "planned");
        m.previous_minutes = J.s (o, "previous_minutes"); m.previous_meeting_id = J.s (o, "previous_meeting_id");
        var ag = J.arr (o, "agenda");
        if (ag != null) foreach (var n in ag.get_elements ()) if (n.get_node_type () == Json.NodeType.OBJECT) m.agenda.add (AgendaItem.read (n.get_object ()));
        var mi = J.arr (o, "minutes");
        if (mi != null) foreach (var n in mi.get_elements ()) if (n.get_node_type () == Json.NodeType.OBJECT) m.minutes.add (MinutesRevision.read (n.get_object ()));
        return m;
    }
}

}
