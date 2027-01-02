// SPDX-License-Identifier: GPL-3.0-or-later
// An organisation's whole record in one open JSON file, and every change to it as a named action: each one is added
// to the audit history, a chain in which every entry carries the SHA-256 of the one before, so an entry changed or
// removed afterwards shows.
namespace Council {

public class AuditEntry : Object {
    public int seq;
    public string time = "";
    public string actor = "";
    public string action = "";
    public string details = "";
    public string prev = "";
    public string hash = "";

    public string compute () {
        var c = new Checksum (ChecksumType.SHA256);
        var text = "%s\n%d\n%s\n%s\n%s\n%s".printf (prev, seq, time, actor, action, details);
        c.update (text.data, text.length);
        return c.get_string ();
    }

    public void write (Json.Builder b) {
        b.begin_object ();
        J.puti (b, "seq", seq); J.put (b, "time", time); J.put (b, "actor", actor); J.put (b, "action", action);
        J.put (b, "details", details); J.put (b, "prev", prev); J.put (b, "hash", hash);
        b.end_object ();
    }

    public static AuditEntry read (Json.Object o) {
        var e = new AuditEntry ();
        e.seq = J.i (o, "seq"); e.time = J.s (o, "time"); e.actor = J.s (o, "actor"); e.action = J.s (o, "action");
        e.details = J.s (o, "details"); e.prev = J.s (o, "prev"); e.hash = J.s (o, "hash");
        return e;
    }
}

public errordomain CouncilError { REFUSED }

public class Organization : Object {
    internal Crimson.Core.WorkingFile working = new Crimson.Core.WorkingFile ();
    public const string FORMAT = "crimson-council";
    public const int FORMAT_VERSION = 1;
    public string name = "";
    public string path = "";
    /// Who is recording: written with every audit entry.
    public string recorder = "";
    public GenericArray<Member> members = new GenericArray<Member> ();
    /// Every adopted version of the rules, oldest first; the last is in force.
    public GenericArray<Ruleset> rulesets = new GenericArray<Ruleset> ();
    public GenericArray<Meeting> meetings = new GenericArray<Meeting> ();
    public GenericArray<Proposal> proposals = new GenericArray<Proposal> ();
    public Exchange.ImportHistory imports = new Exchange.ImportHistory ();
    public GenericArray<Vote> votes = new GenericArray<Vote> ();
    public GenericArray<Decision> decisions = new GenericArray<Decision> ();
    public GenericArray<TaskItem> tasks = new GenericArray<TaskItem> ();
    public GenericArray<AuditEntry> audit = new GenericArray<AuditEntry> ();
    public HashTable<string, string> counters = new HashTable<string, string> (str_hash, str_equal);

    public Organization (string name) {
        this.name = name;
    }

    public Ruleset rules {
        owned get {
            if (rulesets.length == 0) {
                // nothing adopted yet: decisions wait until someone is named (Council doesn't assume who)
                var r = new Ruleset ();
                r.version = 0;
                return r;
            }
            return rulesets[rulesets.length - 1];
        }
    }

    public Ruleset? ruleset (int version) {
        for (int i = 0; i < rulesets.length; i++) if (rulesets[i].version == version) return rulesets[i];
        return null;
    }

    // ── numbers ──

    /// The next number of a kind: P-2026-001 for proposals, M-12 for meetings…
    public string next_id (string kind) {
        int n = 0;
        var cur = counters.get (kind);
        if (cur != null) int.try_parse (cur, out n);
        n++;
        counters.insert (kind, n.to_string ());
        if (kind == "P") return "P-%s-%03d".printf (new DateTime.now_local ().format ("%Y"), n);
        return "%s-%d".printf (kind, n);
    }

    // ── finding ──

    public Member? member (string id) {
        for (int i = 0; i < members.length; i++) if (members[i].id == id) return members[i];
        return null;
    }

    public string member_name (string id) {
        var m = member (id);
        return m != null ? m.name : id;
    }

    public Meeting? meeting (string id) {
        for (int i = 0; i < meetings.length; i++) if (meetings[i].id == id) return meetings[i];
        return null;
    }

    public Proposal? proposal (string id) {
        for (int i = 0; i < proposals.length; i++) if (proposals[i].id == id) return proposals[i];
        return null;
    }

    public Vote? vote (string id) {
        for (int i = 0; i < votes.length; i++) if (votes[i].id == id) return votes[i];
        return null;
    }

    public Decision? decision (string id) {
        for (int i = 0; i < decisions.length; i++) if (decisions[i].id == id) return decisions[i];
        return null;
    }

    /// The proposal a motion id belongs to (an amendment's id is its proposal's, then /A1…).
    public Proposal? proposal_of (string motion_id) {
        var slash = motion_id.index_of ("/");
        return proposal (slash > 0 ? motion_id.substring (0, slash) : motion_id);
    }

    // ── the audit history ──

    public void record (string action, string details) {
        var e = new AuditEntry ();
        e.seq = audit.length + 1;
        e.time = now_iso ();
        e.actor = recorder.length > 0 ? recorder : Environment.get_user_name ();
        e.action = action;
        e.details = details;
        e.prev = audit.length > 0 ? audit[audit.length - 1].hash : "";
        e.hash = e.compute ();
        audit.add (e);
    }

    /// The first entry that doesn't match the chain (changed, removed or reordered), or 0 if all hold.
    public int broken_at () {
        string prev = "";
        for (int i = 0; i < audit.length; i++) {
            var e = audit[i];
            if (e.seq != i + 1 || e.prev != prev || e.compute () != e.hash) return i + 1;
            prev = e.hash;
        }
        return 0;
    }

    // ── members ──

    public Member add_member (string name, string status = "pending", bool can_vote = false) {
        var m = new Member (next_id ("U"), name.strip ());
        m.status = status in MEMBER_STATUSES ? status : "pending";
        m.can_vote = can_vote;
        m.joined = today ();
        members.add (m);
        record ("member added", "%s (%s): %s%s".printf (m.name, m.id, m.status, can_vote ? ", may vote" : ""));
        return m;
    }

    public void set_status (Member m, string status, string why = "") {
        if (m.status == status || !(status in MEMBER_STATUSES)) return;
        var was = m.status;
        m.status = status;
        record ("membership changed", "%s (%s): %s → %s%s".printf (m.name, m.id, was, status, why.length > 0 ? " (" + why + ")" : ""));
    }

    public void set_can_vote (Member m, bool can) {
        if (m.can_vote == can) return;
        m.can_vote = can;
        record ("voting permission", "%s (%s): %s".printf (m.name, m.id, can ? "may vote" : "may not vote"));
    }

    // ── rules ──

    /// A new version of the rules, adopted as the organisation adopted it; earlier versions are kept, and meetings,
    /// votes and decisions keep the version they were held under.
    public Ruleset adopt (Ruleset draft, string how) {
        var r = draft.copy ();
        r.version = rulesets.length > 0 ? rulesets[rulesets.length - 1].version + 1 : 1;
        r.adopted_on = today ();
        r.adopted_how = how;
        rulesets.add (r);
        record ("rules adopted", "Version %d, %s: %s".printf (r.version, how, r.describe ()));
        return r;
    }

    // ── meetings ──

    public Meeting new_meeting (string title, string date) {
        var m = new Meeting (next_id ("M"));
        m.title = title;
        m.date = date;
        m.ruleset_version = rules.version;
        // the last closed meeting, whose minutes this one reviews
        for (int i = meetings.length - 1; i >= 0; i--)
            if (meetings[i].state == "closed") { m.previous_meeting_id = meetings[i].id; break; }
        meetings.add (m);
        record ("meeting planned", "%s: %s on %s".printf (m.id, title, date));
        return m;
    }

    public void open_meeting (Meeting m, string chair, string secretary) throws CouncilError {
        if (m.state != "planned") throw new CouncilError.REFUSED ("This meeting has already been opened.");
        if (chair.strip ().length == 0 || secretary.strip ().length == 0)
            throw new CouncilError.REFUSED ("Name the chair and the secretary first.");
        m.chair = chair.strip ();
        m.secretary = secretary.strip ();
        m.opened = now_iso ();
        m.state = "open";
        m.ruleset_version = rules.version;
        record ("meeting opened", "%s: chair %s, secretary %s, rules version %d".printf (m.id, m.chair, m.secretary, m.ruleset_version));
    }

    /// Eligible members present at a meeting under its rules (and votes through present members' proxies).
    public int present_eligible (Meeting m) {
        var r = ruleset (m.ruleset_version) ?? rules;
        var el = Rules.electorate (r, members);
        int n = 0;
        for (int i = 0; i < m.present.length; i++) if (in_list (el, m.present[i])) n++;
        if (r.proxies_allowed)
            foreach (var who in m.proxies.get_values ()) if (in_list (el, who) && !in_list (m.present, who)) n++;
        return n;
    }

    /// Whether a meeting is quorate under its rules, and in words.
    public bool quorate (Meeting m, out string said) {
        var r = ruleset (m.ruleset_version) ?? rules;
        if (!r.voting) {
            said = "Under the current rules, decisions are made by %s; there's no quorum to reach.".printf (r.authority.length > 0 ? r.authority : "(no one named yet)");
            return true;
        }
        int el = Rules.electorate (r, members).length;
        int need = Rules.quorum_needed (r, el);
        int here = present_eligible (m);
        bool ok = here >= need && (r.quorum_kind == "none" || here > 0);
        said = "%d of %d eligible members present; %d needed for quorum: %s.".printf (here, el, need, ok ? "quorate" : "not quorate");
        return ok;
    }

    public void set_attendance (Meeting m, string member_id, bool here) {
        bool was = in_list (m.present, member_id);
        if (was == here) return;
        if (here) m.present.add (member_id);
        else for (int i = 0; i < m.present.length; i++) if (m.present[i] == member_id) { m.present.remove_index (i); break; }
        record ("attendance", "%s: %s %s".printf (m.id, member_name (member_id), here ? "present" : "not present"));
    }

    public void previous_minutes (Meeting m, string verdict, string corrected_text = "") {
        var prev = meeting (m.previous_meeting_id);
        m.previous_minutes = verdict;
        if (prev != null && prev.latest_minutes () != null) {
            var cur = prev.latest_minutes ();
            if (verdict == "corrected" && corrected_text.length > 0) {
                cur.state = "superseded";
                var rev = new MinutesRevision ();
                rev.number = cur.number + 1;
                rev.written = now_iso ();
                rev.text = corrected_text;
                rev.state = "approved";
                rev.approved_at = m.id;
                rev.note = "Corrected and approved at %s".printf (m.id);
                prev.minutes.add (rev);
            } else if (verdict == "approved") {
                cur.state = "approved";
                cur.approved_at = m.id;
            }
        }
        record ("minutes reviewed", "%s reviewed %s's minutes: %s".printf (m.id, m.previous_meeting_id.length > 0 ? m.previous_meeting_id : "(none)", verdict));
    }

    // ── proposals and amendments ──

    public Proposal submit_quota (Exchange.Quota q) throws Error {
        if (!q.verified ()) throw new IOError.INVALID_DATA ("Verify the Planner signature first.");
        if (broken_at () != 0) throw new IOError.INVALID_DATA ("Check the organisation's audit history first.");
        var reference = q.reference ();
        string ref_line = "Planner quota " + reference;
        foreach (var p in proposals)
            if ((p.source != null && p.source.reference == reference) || p.explanation.has_prefix (ref_line + "\n"))
                throw new IOError.EXISTS ("This proposal is already recorded as " + p.id + ".");
        var motion = propose ("Period %d · %s".printf (q.period, q.name), "OpenPGP " + q.signer,
                              q.resolution (), ref_line + "\nLedger " + q.ledger);
        var s = new MotionSource ();
        s.kind = Exchange.Decision.PLANNER; s.reference = reference; s.signer = q.signer; s.issuer = q.plan;
        s.period = q.period; s.item = q.product; s.name = q.name; s.unit = q.unit; s.amount = q.amount;
        motion.source = s;
        record ("Planner quota submitted", motion.id + " " + ref_line + " signed by " + q.signer);
        return motion;
    }

    /// A council's signed request from Resources, as a motion; decided under the organisation's rules like any other.
    public Proposal submit_request (Exchange.Request r) throws Error {
        if (!r.verified ()) throw new IOError.INVALID_DATA ("Verify the request's signature first.");
        if (broken_at () != 0) throw new IOError.INVALID_DATA ("Check the organisation's audit history first.");
        var reference = r.reference ();
        foreach (var p in proposals)
            if (p.source != null && p.source.reference == reference)
                throw new IOError.EXISTS ("This request is already recorded as " + p.id + ".");
        var motion = propose ("%s · %s %s".printf (r.number, r.council, r.name), "OpenPGP " + r.signer, r.resolution (),
                              "Resources request " + reference);
        var s = new MotionSource ();
        s.kind = Exchange.Decision.RESOURCES; s.reference = reference; s.signer = r.signer; s.issuer = r.council;
        s.number = r.number; s.period = r.period; s.item = r.item; s.name = r.name; s.unit = r.unit; s.amount = r.quantity;
        motion.source = s;
        record ("Resources request submitted", "%s %s from %s, reference %s, signed by %s".printf (motion.id, r.number, r.council, reference, r.signer));
        return motion;
    }

    /// An amendment to the amount of a motion another app sent: its wording is written from the figure, and the
    /// figure itself is kept, so the decision goes back as a number, never read out of words.
    public Amendment amend_amount (Proposal p, string author, double amount, string reason) throws CouncilError {
        if (p.source == null) throw new CouncilError.REFUSED ("Only a motion sent by Planner or Resources has an amount to amend.");
        if (amount < 0 || amount.is_nan () || amount.is_infinity () != 0) throw new CouncilError.REFUSED ("The amount has to be a number, 0 or more.");
        if (amount == p.amount_now ()) throw new CouncilError.REFUSED ("The motion already stands at %s %s.".printf (amount.to_string (), p.source.unit));
        var wording = "%s\nAs amended: %s %s (%s %s proposed)".printf (p.original, amount.to_string (), p.source.unit,
                                                                        p.source.amount.to_string (), p.source.unit);
        var a = amend_wording (p, author, wording, reason);
        a.amount = amount;
        return a;
    }

    /// The decision on a motion another app sent, as the record that goes back to it; signing is the window's.
    /// Only a final outcome goes back: adopted, rejected or withdrawn.
    public Exchange.Decision decision_record (Proposal p, string date) throws Error {
        if (p.source == null)
            throw new CouncilError.REFUSED ("%s wasn't sent by Planner or Resources with its figures (or was imported before decisions could go back): tell them the outcome by hand.".printf (p.id));
        if (!(p.status in new string[] { "adopted", "rejected", "withdrawn" }))
            throw new CouncilError.REFUSED ("%s is %s: only an adoption, a rejection or a withdrawal goes back.".printf (p.id, p.status));
        var d = new Exchange.Decision ();
        d.issuer = name; d.answers = p.source.kind; d.recipient = p.source.issuer; d.proposal = p.source.reference;
        d.motion = p.id; d.period = p.source.period; d.item = p.source.item; d.name = p.source.name; d.unit = p.source.unit;
        d.outcome = p.status; d.proposed = p.source.amount; d.date = date;
        d.amount = p.status == "adopted" ? p.amount_now () : p.source.amount;
        var dec = decision (p.decision_id);
        if (p.status != "withdrawn") {
            if (dec == null) throw new CouncilError.REFUSED ("%s has no recorded decision.".printf (p.id));
            d.decision_id = dec.id; d.how = dec.how; d.rules_version = dec.ruleset_version;
        } else d.rules_version = rules.version;
        // a different record on the same motion replaces the last one sent
        // (the same record again, if nothing changed since it was signed)
        int n = p.source.returned.length;
        if (n > 0) {
            var last = p.source.returned[n - 1];
            d.supersedes = n > 1 ? p.source.returned[n - 2] : "";
            if (d.reference () != last) d.supersedes = last;
        }
        d.body ();
        return d;
    }

    /// A signed decision record went back: kept with the motion and in the audit history.
    public void decision_returned (Proposal p, Exchange.Decision d) throws Error {
        var reference = d.reference ();
        if (p.source == null) return;
        for (int i = 0; i < p.source.returned.length; i++) if (p.source.returned[i] == reference) return;
        p.source.returned.add (reference);
        p.log ("Decision record signed for %s: %s".printf (p.source.issuer, d.outcome));
        record ("decision returned", "%s: %s to %s, reference %s".printf (p.id, d.outcome, p.source.issuer, reference));
    }

    public Proposal propose (string title, string author, string resolution, string explanation) {
        var p = new Proposal (next_id ("P"));
        p.title = title.strip ();
        p.author = author.strip ();
        p.resolution = resolution.strip ();
        p.original = p.resolution;
        p.explanation = explanation.strip ();
        p.status = "submitted";
        p.log ("Submitted by %s".printf (p.author));
        proposals.add (p);
        record ("proposal submitted", "%s: %s, by %s".printf (p.id, p.title, p.author));
        return p;
    }

    public void set_proposal_status (Proposal p, string status, string why = "") {
        if (p.status == status || !(status in PROPOSAL_STATUSES)) return;
        var was = p.status;
        p.status = status;
        p.log ("%s → %s%s".printf (was, status, why.length > 0 ? " (" + why + ")" : ""));
        record ("proposal status", "%s: %s → %s%s".printf (p.id, was, status, why.length > 0 ? " (" + why + ")" : ""));
    }

    public Amendment amend (Proposal p, string author, string wording, string reason) throws CouncilError {
        if (p.source != null)
            throw new CouncilError.REFUSED ("%s came from %s with its figures: amend its amount, so the decision goes back as a number.".printf (
                p.id, p.source.kind == Exchange.Decision.PLANNER ? "Planner" : "Resources"));
        return amend_wording (p, author, wording, reason);
    }

    private Amendment amend_wording (Proposal p, string author, string wording, string reason) throws CouncilError {
        if (!p.open) throw new CouncilError.REFUSED ("%s is %s: it can't be amended.".printf (p.id, p.status));
        if (wording.strip ().length == 0) throw new CouncilError.REFUSED ("An amendment needs the motion's wording as amended.");
        var a = new Amendment ("%s/A%d".printf (p.id, p.amendments.length + 1));
        a.author = author.strip ();
        a.wording = wording.strip ();
        a.reason = reason.strip ();
        p.amendments.add (a);
        p.log ("Amendment %s moved by %s".printf (a.id, a.author));
        record ("amendment moved", "%s by %s: %s".printf (a.id, a.author, a.wording));
        if (p.status == "submitted") set_proposal_status (p, "under discussion");
        return a;
    }

    /// What's put to the vote: an amendment's wording, or the motion as it stands.
    public string motion_text (string motion_id) {
        var p = proposal_of (motion_id);
        if (p == null) return "";
        if (motion_id.contains ("/")) { var a = p.amendment (motion_id); return a != null ? a.wording : ""; }
        return p.resolution;
    }

    /// Amendments are decided before the motion they amend.
    private void check_order (string motion_id) throws CouncilError {
        var p = proposal_of (motion_id);
        if (p == null) throw new CouncilError.REFUSED ("There's no motion %s.".printf (motion_id));
        if (!p.open) throw new CouncilError.REFUSED ("%s is already %s.".printf (p.id, p.status));
        if (motion_id.contains ("/")) {
            var a = p.amendment (motion_id);
            if (a == null || a.status != "proposed") throw new CouncilError.REFUSED ("That amendment isn't waiting to be decided.");
        } else if (p.pending_amendments () > 0) {
            throw new CouncilError.REFUSED ("Decide its %d amendment%s first: amendments come before the motion.".printf (
                p.pending_amendments (), p.pending_amendments () == 1 ? "" : "s"));
        }
    }

    // ── decisions under current authority ──

    /// A decision by the named authority (rules in authority mode). It's recorded as theirs: no vote is claimed.
    public Decision decide_by_authority (Meeting? m, string motion_id, string outcome, string note) throws CouncilError {
        var r = m != null ? (ruleset (m.ruleset_version) ?? rules) : rules;
        if (r.voting) throw new CouncilError.REFUSED ("The rules in force decide by vote: put it to a vote.");
        if (r.authority.strip ().length == 0) throw new CouncilError.REFUSED ("The rules don't name who decides yet: adopt rules that do (Rules).");
        if (!(outcome in new string[] { "adopted", "rejected", "deferred" })) throw new CouncilError.REFUSED ("Adopted, rejected or deferred.");
        if (outcome != "deferred") check_order (motion_id);
        var d = new Decision (next_id ("D"));
        d.meeting_id = m != null ? m.id : "";
        d.motion_id = motion_id;
        d.motion_text = motion_text (motion_id);
        d.how = "authority";
        d.by = r.authority;
        d.outcome = outcome;
        d.note = note.strip ();
        d.ruleset_version = r.version;
        d.time = now_iso ();
        decisions.add (d);
        apply (d);
        record ("decision", "%s: %s %s by %s under rules version %d (no member vote)".printf (d.id, motion_id, outcome, d.by, d.ruleset_version));
        return d;
    }

    /// A decision's effect on its motion: an adopted amendment becomes the motion's wording.
    private void apply (Decision d) {
        var p = proposal_of (d.motion_id);
        if (p == null) return;
        if (d.motion_id.contains ("/")) {
            var a = p.amendment (d.motion_id);
            if (a == null || d.outcome == "deferred") return;
            a.status = d.outcome;
            a.decision_id = d.id;
            if (d.outcome == "adopted") {
                p.resolution = a.wording;
                p.log ("Amendment %s adopted: the motion now reads as amended".printf (a.id));
                set_proposal_status (p, "amended");
            } else {
                p.log ("Amendment %s rejected".printf (a.id));
            }
        } else {
            p.decision_id = d.id;
            set_proposal_status (p, d.outcome);
        }
    }

    // ── votes ──

    /// A formal vote begins: the rules and the electorate are copied as they stand, so a later change to either
    /// doesn't alter it.
    public Vote start_vote (Meeting m, string motion_id, string ballot) throws CouncilError {
        var r = ruleset (m.ruleset_version) ?? rules;
        if (!r.voting) throw new CouncilError.REFUSED ("The rules in force don't decide by vote: %s decides. Record their decision instead.".printf (r.authority.length > 0 ? r.authority : "the named authority"));
        if (m.state != "open") throw new CouncilError.REFUSED ("Votes are held in an open meeting.");
        if (ballot == "secret" && !r.secret_allowed) throw new CouncilError.REFUSED ("The rules don't provide for secret ballots.");
        check_order (motion_id);
        for (int i = 0; i < votes.length; i++)
            if (votes[i].motion_id == motion_id && votes[i].state == "open") throw new CouncilError.REFUSED ("A vote on this is already open.");
        var v = new Vote (next_id ("V"));
        v.meeting_id = m.id;
        v.motion_id = motion_id;
        v.motion_text = motion_text (motion_id);
        v.ballot = ballot == "secret" ? "secret" : "open";
        v.rules = r.copy ();
        v.electorate = Rules.electorate (r, members);
        for (int i = 0; i < m.present.length; i++) v.present.add (m.present[i]);
        if (r.proxies_allowed) foreach (var k in m.proxies.get_keys ()) v.proxies.insert (k, m.proxies.get (k));
        v.started = now_iso ();
        votes.add (v);
        var p = proposal_of (motion_id);
        if (p != null && p.status == "submitted") set_proposal_status (p, "under discussion");
        record ("vote opened", "%s on %s: %s ballot, electorate of %d, %d present, rules version %d".printf (
            v.id, motion_id, v.ballot, v.electorate.length, v.present_with_proxies (), r.version));
        return v;
    }

    /// An open ballot's choice, for an eligible member present or voted for by proxy.
    public void cast (Vote v, string member_id, string choice) throws CouncilError {
        if (v.state != "open") throw new CouncilError.REFUSED ("This vote is closed.");
        if (v.ballot != "open") throw new CouncilError.REFUSED ("A secret ballot records only the count.");
        if (!in_list (v.electorate, member_id)) throw new CouncilError.REFUSED ("%s isn't eligible to vote on this.".printf (member_name (member_id)));
        bool by_proxy = false;
        if (!in_list (v.present, member_id)) {
            foreach (var holder in v.proxies.get_keys ()) if (v.proxies.get (holder) == member_id && in_list (v.present, holder)) by_proxy = true;
            if (!by_proxy) throw new CouncilError.REFUSED ("%s isn't present (or represented by a proxy).".printf (member_name (member_id)));
        }
        if (choice == "") { v.choices.remove (member_id); return; }
        if (!(choice in new string[] { "for", "against", "abstain" })) throw new CouncilError.REFUSED ("For, against or abstain.");
        v.choices.insert (member_id, choice);
    }

    /// A secret ballot's count, and how many ballots were given out (it can't count more votes than ballots).
    public void set_secret_count (Vote v, int f, int a, int ab, int ballots) throws CouncilError {
        if (v.ballot != "secret") throw new CouncilError.REFUSED ("This is an open ballot.");
        if (f < 0 || a < 0 || ab < 0) throw new CouncilError.REFUSED ("Counts can't be negative.");
        if (f + a + ab > ballots) throw new CouncilError.REFUSED ("%d votes counted, but only %d ballots were given out.".printf (f + a + ab, ballots));
        if (ballots > v.present_with_proxies ()) throw new CouncilError.REFUSED ("More ballots than eligible members present.");
        v.secret_for = f;
        v.secret_against = a;
        v.secret_abstain = ab;
        // who was given a ballot is known only as a number here: the ballots themselves are paper
        v.ballots_issued = new GenericArray<string> ();
        for (int i = 0; i < ballots; i++) v.ballots_issued.add ("ballot %d".printf (i + 1));
    }

    /// The vote is closed and counted under its own rules; a binding result is a decision.
    public Outcome close_vote (Vote v) throws CouncilError {
        if (v.state != "open") throw new CouncilError.REFUSED ("This vote is already closed.");
        var o = v.count ();
        v.outcome = o;
        v.closed = now_iso ();
        v.state = o.result == "tie-casting" ? "awaiting casting vote" : "closed";
        record ("vote closed", "%s on %s: %d for, %d against, %d abstaining; %s".printf (v.id, v.motion_id, o.votes_for, o.against, o.abstain, Rules.said (o.result)));
        if (o.binding) decide_by_vote (v);
        else note_unbinding (v);
        return o;
    }

    /// The chair's casting vote on a tie, where the rules adopted one.
    public Outcome casting_vote (Vote v, string choice) throws CouncilError {
        if (v.state != "awaiting casting vote") throw new CouncilError.REFUSED ("There's no tie waiting for a casting vote.");
        if (!(choice in new string[] { "for", "against" })) throw new CouncilError.REFUSED ("For or against.");
        v.casting = choice;
        var o = v.count ();
        v.outcome = o;
        v.state = "closed";
        record ("casting vote", "%s: the chair's casting vote %s; %s".printf (v.id, choice, Rules.said (o.result)));
        decide_by_vote (v);
        return o;
    }

    private void note_unbinding (Vote v) {
        var p = proposal_of (v.motion_id);
        if (p != null) p.log ("Vote %s: %s".printf (v.id, Rules.said (v.outcome.result)));
    }

    private void decide_by_vote (Vote v) {
        var d = new Decision (next_id ("D"));
        d.meeting_id = v.meeting_id;
        d.motion_id = v.motion_id;
        d.motion_text = v.motion_text;
        d.how = "vote";
        d.by = "vote %s".printf (v.id);
        d.outcome = v.outcome.adopted ? "adopted" : "rejected";
        d.note = v.outcome.explanation;
        d.ruleset_version = v.rules.version;
        d.vote_id = v.id;
        d.time = now_iso ();
        decisions.add (d);
        var p = proposal_of (v.motion_id);
        if (p != null) {
            if (v.motion_id.contains ("/")) { var a = p.amendment (v.motion_id); if (a != null) a.vote_id = v.id; }
            else p.vote_id = v.id;
        }
        apply (d);
        record ("decision", "%s: %s %s by vote %s under rules version %d".printf (d.id, v.motion_id, d.outcome, v.id, d.ruleset_version));
    }

    /// A recount of a secret ballot, or a challenge to a result: recorded, never overwriting what was there. A
    /// recount that changes the result replaces the decision (the old one is kept, marked replaced).
    public void recount (Vote v, int f, int a, int ab, string why) throws CouncilError {
        if (v.state == "open") throw new CouncilError.REFUSED ("Close the vote before a recount.");
        if (v.ballot != "secret") throw new CouncilError.REFUSED ("An open ballot's choices are on record: correct a choice by challenge instead.");
        var before = "%d–%d–%d".printf (v.secret_for, v.secret_against, v.secret_abstain);
        var was = v.outcome != null ? v.outcome.result : "";
        int ballots = v.ballots_issued.length;
        if (f + a + ab > ballots) throw new CouncilError.REFUSED ("%d votes counted, but only %d ballots were given out.".printf (f + a + ab, ballots));
        v.secret_for = f; v.secret_against = a; v.secret_abstain = ab;
        v.outcome = v.count ();
        v.events.add (new HistoryEntry (now_iso (), "Recount (%s): %s became %d–%d–%d; %s".printf (why, before, f, a, ab, Rules.said (v.outcome.result))));
        record ("recount", "%s: %s → %d–%d–%d (%s); %s".printf (v.id, before, f, a, ab, why, Rules.said (v.outcome.result)));
        if (v.outcome.result != was) {
            for (int i = 0; i < decisions.length; i++)
                if (decisions[i].vote_id == v.id && !decisions[i].note.has_prefix ("Replaced"))
                    decisions[i].note = "Replaced after the recount of " + now_iso () + ". " + decisions[i].note;
            if (v.outcome.binding) decide_by_vote (v);
        }
    }

    public void challenge (Vote v, string text, string resolution) {
        v.events.add (new HistoryEntry (now_iso (), "Challenge: %s. Resolved: %s".printf (text, resolution.length > 0 ? resolution : "(pending)")));
        record ("challenge", "%s: %s; %s".printf (v.id, text, resolution.length > 0 ? resolution : "pending"));
    }

    // ── tasks ──

    public TaskItem assign (Meeting? m, string text, string person, string deadline, string decision_id = "") {
        var t = new TaskItem (next_id ("T"));
        t.text = text.strip ();
        t.person = person.strip ();
        t.deadline = deadline.strip ();
        t.meeting_id = m != null ? m.id : "";
        t.decision_id = decision_id;
        tasks.add (t);
        record ("task assigned", "%s: %s, to %s by %s".printf (t.id, t.text, t.person, t.deadline.length > 0 ? t.deadline : "no date"));
        return t;
    }

    public void set_task_status (TaskItem t, string status) {
        if (t.status == status) return;
        t.status = status;
        record ("task", "%s: %s".printf (t.id, status));
    }

    // ── closing ──

    public void close_meeting (Meeting m) throws CouncilError {
        if (m.state != "open") throw new CouncilError.REFUSED ("Only an open meeting can be closed.");
        for (int i = 0; i < votes.length; i++)
            if (votes[i].meeting_id == m.id && votes[i].state != "closed")
                throw new CouncilError.REFUSED ("Vote %s isn't finished: close it first.".printf (votes[i].id));
        m.closed = now_iso ();
        m.state = "closed";
        var rev = new MinutesRevision ();
        rev.number = 1;
        rev.written = now_iso ();
        rev.text = Minutes.markdown (this, m);
        rev.state = "draft";
        rev.note = "Written when the meeting closed; to be approved at the next meeting.";
        m.minutes.add (rev);
        record ("meeting closed", "%s: minutes revision 1 written (draft)".printf (m.id));
    }

    /// A correction to minutes: a new revision; the one before stays, superseded.
    public MinutesRevision correct_minutes (Meeting m, string text, string why) throws CouncilError {
        var cur = m.latest_minutes ();
        if (cur == null) throw new CouncilError.REFUSED ("These minutes haven't been written yet.");
        cur.state = "superseded";
        var rev = new MinutesRevision ();
        rev.number = cur.number + 1;
        rev.written = now_iso ();
        rev.text = text;
        rev.state = "draft";
        rev.note = why;
        m.minutes.add (rev);
        record ("minutes corrected", "%s: revision %d (%s)".printf (m.id, rev.number, why));
        return rev;
    }

    // ── the file ──

    public string to_json () {
        var b = new Json.Builder ();
        b.begin_object ();
        J.put (b, "format", FORMAT);
        J.puti (b, "format_version", FORMAT_VERSION);
        J.put (b, "name", name);
        J.put (b, "recorder", recorder);
        J.put_map (b, "counters", counters);
        b.set_member_name ("members"); b.begin_array (); for (int i = 0; i < members.length; i++) members[i].write (b); b.end_array ();
        b.set_member_name ("rulesets"); b.begin_array (); for (int i = 0; i < rulesets.length; i++) rulesets[i].write (b); b.end_array ();
        b.set_member_name ("meetings"); b.begin_array (); for (int i = 0; i < meetings.length; i++) meetings[i].write (b); b.end_array ();
        b.set_member_name ("proposals"); b.begin_array (); for (int i = 0; i < proposals.length; i++) proposals[i].write (b); b.end_array ();
        imports.write (b);
        b.set_member_name ("votes"); b.begin_array (); for (int i = 0; i < votes.length; i++) votes[i].write (b); b.end_array ();
        b.set_member_name ("decisions"); b.begin_array (); for (int i = 0; i < decisions.length; i++) decisions[i].write (b); b.end_array ();
        b.set_member_name ("tasks"); b.begin_array (); for (int i = 0; i < tasks.length; i++) tasks[i].write (b); b.end_array ();
        b.set_member_name ("audit"); b.begin_array (); for (int i = 0; i < audit.length; i++) audit[i].write (b); b.end_array ();
        b.end_object ();
        return J.to_text (b);
    }

    public static Organization from_json (string text) throws Error {
        var p = new Json.Parser ();
        p.load_from_data (text, -1);
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) throw new CouncilError.REFUSED ("This isn't a Council file.");
        var o = root.get_object ();
        if (J.s (o, "format") != FORMAT) throw new CouncilError.REFUSED ("This isn't a Council file.");
        Crimson.Core.document_version (o, "format_version", FORMAT_VERSION, 1);
        // A damaged list is refused. Opened as an empty one, the next save would write the loss back.
        bool whole = o.has_member ("members") && o.get_member ("members").get_node_type () == Json.NodeType.ARRAY;
        if (whole) foreach (var n in o.get_array_member ("members").get_elements ())
            whole = whole && n.get_node_type () == Json.NodeType.OBJECT;
        if (!whole) throw new Crimson.Core.DocumentError.INVALID_FORMAT ("The member list is missing or damaged.");
        var org = new Organization (J.s (o, "name", "Organisation"));
        org.recorder = J.s (o, "recorder");
        org.counters = J.map (o, "counters");
        each (o, "members", (n) => org.members.add (Member.read (n)));
        each (o, "rulesets", (n) => org.rulesets.add (Ruleset.read (n)));
        each (o, "meetings", (n) => org.meetings.add (Meeting.read (n)));
        each (o, "proposals", (n) => org.proposals.add (Proposal.read (n)));
        org.imports.read (o);
        each (o, "votes", (n) => org.votes.add (Vote.read (n)));
        each (o, "decisions", (n) => org.decisions.add (Decision.read (n)));
        each (o, "tasks", (n) => org.tasks.add (TaskItem.read (n)));
        each (o, "audit", (n) => org.audit.add (AuditEntry.read (n)));
        return org;
    }

    private delegate void EachObject (Json.Object o);

    private static void each (Json.Object o, string key, EachObject f) {
        var a = J.arr (o, key);
        if (a == null) return;
        foreach (var n in a.get_elements ()) if (n.get_node_type () == Json.NodeType.OBJECT) f (n.get_object ());
    }

    public void save (Crimson.Core.Recovery? recovery = null) throws Error {
        if (path.length == 0) throw new CouncilError.REFUSED ("No file to save to.");
        working.save (path, to_json (), recovery);
    }

    internal void save_copy (string folder) throws Error {
        path = working.save_copy (folder, ".council.json", to_json ());
    }

    public static Organization load (string path) throws Error {
        var text = Crimson.Core.read_text (path);
        var org = from_json (text);
        org.working = new Crimson.Core.WorkingFile.loaded (path, text);
        org.path = path;
        return org;
    }
}

}
