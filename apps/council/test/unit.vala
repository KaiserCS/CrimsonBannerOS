// SPDX-License-Identifier: GPL-3.0-or-later
// Council's rules, tested: counting under every threshold, quorum, abstentions and ties; the electorate and rules
// fixed when a vote begins; open and secret ballots and proxies; amendments before their motion; decisions under
// current authority (never passed off as a vote); recounts; minutes and their revisions; the audit chain; the file.
using Council;

Ruleset voting_rules () {
    var r = new Ruleset ();
    r.mode = "voting";
    r.quorum_kind = "fraction";
    r.quorum_fraction = 0.5;
    r.threshold = "simple";
    return r;
}

/// An organisation of five voting members and one without the vote, voting rules adopted, a meeting open with all
/// present.
Organization committee (out Meeting m) {
    var org = new Organization ("Test committee");
    org.recorder = "secretary";
    foreach (var n in new string[] { "Ana", "Ben", "Cai", "Dee", "Eli" }) org.add_member (n, "active", true);
    org.add_member ("Fay", "active", false);
    org.adopt (voting_rules (), "by the founding meeting");
    m = org.new_meeting ("General meeting", "2026-11-29");
    try { org.open_meeting (m, "Ana", "Ben"); } catch (Error e) { error ("%s", e.message); }
    for (int i = 0; i < org.members.length; i++) org.set_attendance (m, org.members[i].id, true);
    return org;
}

string id_of (Organization org, string name) {
    for (int i = 0; i < org.members.length; i++) if (org.members[i].name == name) return org.members[i].id;
    return "";
}

void cast_all (Organization org, Vote v, string[] names, string choice) throws Error {
    foreach (var n in names) org.cast (v, id_of (org, n), choice);
}

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/count/simple-majority", () => {
        var r = voting_rules ();
        assert (Rules.count (r, 5, 5, 3, 2, 0).result == "adopted");
        assert (Rules.count (r, 5, 5, 2, 3, 0).result == "rejected");
        // abstentions left out: 2 for, 1 against, 2 abstaining passes
        assert (Rules.count (r, 5, 5, 2, 1, 2).result == "adopted");
        // counted in: the same fails (2 is not more than half of 5)
        r.abstentions_count = true;
        assert (Rules.count (r, 5, 5, 2, 1, 2).result == "rejected");
        assert (Rules.count (r, 5, 5, 3, 1, 1).result == "adopted");
    });

    Test.add_func ("/count/absolute-and-super", () => {
        var r = voting_rules ();
        r.threshold = "absolute";
        // more than half of the electorate of 9: 5 needed, whatever the turnout
        assert (Rules.count (r, 9, 6, 4, 1, 1).result == "rejected");
        assert (Rules.count (r, 9, 6, 5, 1, 0).result == "adopted");
        r.threshold = "super";
        r.super_fraction = 2.0 / 3.0;
        assert (Rules.count (r, 9, 9, 6, 3, 0).result == "adopted");   // exactly two thirds
        assert (Rules.count (r, 9, 9, 5, 4, 0).result == "rejected");
        assert (Rules.count (r, 9, 9, 6, 3, 0).needed == 6);
    });

    Test.add_func ("/count/quorum", () => {
        var r = voting_rules ();
        var o = Rules.count (r, 10, 4, 4, 0, 0);
        assert (!o.quorum && !o.binding && o.result == "no-quorum");   // unanimous, but no quorum: nothing decided
        assert (Rules.count (r, 10, 5, 4, 1, 0).result == "adopted");
        r.quorum_kind = "count";
        r.quorum_count = 7;
        assert (Rules.count (r, 10, 6, 6, 0, 0).result == "no-quorum");
        r.quorum_kind = "none";
        assert (Rules.count (r, 10, 1, 1, 0, 0).result == "adopted");
    });

    Test.add_func ("/count/ties", () => {
        var r = voting_rules ();
        var o = Rules.count (r, 6, 6, 3, 3, 0);
        assert (o.result == "tie-fails" && o.binding && !o.adopted);   // a tie fails unless the rules say otherwise
        r.tie = "casting";
        o = Rules.count (r, 6, 6, 3, 3, 0);
        assert (o.result == "tie-casting" && !o.binding);
        assert (Rules.count (r, 6, 6, 3, 3, 0, "for").adopted);
        assert (Rules.count (r, 6, 6, 3, 3, 0, "against").result == "rejected");
        r.tie = "revote";
        assert (Rules.count (r, 6, 6, 3, 3, 0).result == "tie-revote");
    });

    Test.add_func ("/vote/snapshot", () => {
        try {
            Meeting m;
            var org = committee (out m);
            var p = org.propose ("Buy a printer", "Ana", "The committee buys a printer.", "");
            var v = org.start_vote (m, p.id, "open");
            assert (v.electorate.length == 5);          // Fay has no vote
            // a change of membership and of rules after the vote began changes nothing in it
            org.set_can_vote (org.member (id_of (org, "Fay")), true);
            org.set_status (org.member (id_of (org, "Eli")), "suspended");
            var stricter = org.rules.copy ();
            stricter.threshold = "super";
            org.adopt (stricter, "by vote");
            assert (v.electorate.length == 5 && v.rules.threshold == "simple" && v.rules.version == 1);
            cast_all (org, v, { "Ana", "Ben", "Cai" }, "for");
            cast_all (org, v, { "Dee", "Eli" }, "against");
            assert (org.close_vote (v).adopted);         // 3 of 5: adopted under the rules it began with
            var d = org.decision (p.decision_id);
            assert (d != null && d.how == "vote" && d.ruleset_version == 1 && p.status == "adopted");
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/vote/who-may-cast", () => {
        try {
            Meeting m;
            var org = committee (out m);
            var p = org.propose ("X", "Ana", "X.", "");
            var v = org.start_vote (m, p.id, "open");
            try { org.cast (v, id_of (org, "Fay"), "for"); assert_not_reached (); } catch (CouncilError e) { }   // no vote
            org.close_vote (v);
            // proxies, where adopted rules allow them: Ana holds absent Dee's
            var r = org.rules.copy ();
            r.proxies_allowed = true;
            org.adopt (r, "by vote");
            var m2 = org.new_meeting ("Second", "2026-11-30");
            org.open_meeting (m2, "Ana", "Ben");
            foreach (var n in new string[] { "Ana", "Ben", "Cai" }) org.set_attendance (m2, id_of (org, n), true);
            m2.proxies.insert (id_of (org, "Ana"), id_of (org, "Dee"));
            var p2 = org.propose ("Y", "Ana", "Y.", "");
            var v2 = org.start_vote (m2, p2.id, "open");
            assert (v2.present_with_proxies () == 4);
            org.cast (v2, id_of (org, "Dee"), "for");                                                   // by proxy
            try { org.cast (v2, id_of (org, "Eli"), "for"); assert_not_reached (); } catch (CouncilError e) { }   // absent
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/vote/secret", () => {
        try {
            Meeting m;
            var org = committee (out m);
            var p = org.propose ("Elect a treasurer", "Ben", "Cai is treasurer.", "");
            var v = org.start_vote (m, p.id, "secret");
            try { org.cast (v, id_of (org, "Ana"), "for"); assert_not_reached (); } catch (CouncilError e) { }
            try { org.set_secret_count (v, 4, 2, 0, 5); assert_not_reached (); } catch (CouncilError e) { }   // 6 votes, 5 ballots
            org.set_secret_count (v, 3, 1, 1, 5);
            org.close_vote (v);
            var json = org.to_json ();
            assert (!json.contains ("\"choices\"") || !json.contains (id_of (org, "Ana") + "\" : \"for"));
            assert (v.outcome.adopted);
            // a recount that turns the result is recorded, and replaces the decision
            org.recount (v, 2, 2, 1, "two ballots misread");
            assert (v.events.length == 1 && v.outcome.result == "tie-fails");
            assert (p.status == "rejected");
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/amendments-first", () => {
        try {
            Meeting m;
            var org = committee (out m);
            var p = org.propose ("Hours", "Ana", "The office opens at 9.", "");
            var a = org.amend (p, "Ben", "The office opens at 8.", "Earlier buses");
            try { org.start_vote (m, p.id, "open"); assert_not_reached (); } catch (CouncilError e) { }   // the amendment first
            var va = org.start_vote (m, a.id, "open");
            cast_all (org, va, { "Ana", "Ben", "Cai" }, "for");
            org.close_vote (va);
            assert (a.status == "adopted" && p.resolution == "The office opens at 8." && p.status == "amended");
            assert (p.original == "The office opens at 9.");
            assert (va.outcome != null && a.vote_id == va.id);                      // its own outcome
            var vm = org.start_vote (m, p.id, "open");
            assert (vm.motion_text == "The office opens at 8.");
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/figures-back", () => {
        // the suite's exercise: a proposal of 90 t amended to 85 t, the amendment decided first and on its own
        try {
            Meeting m;
            var org = committee (out m);
            var p = org.propose ("Period 6 · Steel", "OpenPGP ABCD", "Plan “West”, period 6\nProduct “Steel” (steel)\nProposed quota: 90 t", "");
            try { org.decision_record (p, "2026-12-16"); assert_not_reached (); } catch (Error e) { }     // typed in: no figures to send
            var s = new MotionSource ();
            s.kind = Exchange.Decision.PLANNER; s.reference = string.nfill (64, 'a'); s.issuer = "West"; s.period = 6;
            s.item = "steel"; s.name = "Steel"; s.unit = "t"; s.amount = 90;
            p.source = s;
            try { org.amend (p, "Ben", "85 t instead", ""); assert_not_reached (); } catch (CouncilError e) { assert (e.message.contains ("amount")); }
            var a = org.amend_amount (p, "Ben", 85, "The mill is down a shift");
            assert (a.amount == 85 && a.wording.has_suffix ("As amended: 85 t (90 t proposed)"));
            try { org.decision_record (p, "2026-12-16"); assert_not_reached (); } catch (Error e) { }     // still open
            var va = org.start_vote (m, a.id, "open");
            cast_all (org, va, { "Ana", "Ben", "Cai" }, "for");
            org.close_vote (va);
            assert (p.amount_now () == 85 && p.open);                                    // the amendment alone adopts nothing
            try { org.decision_record (p, "2026-12-16"); assert_not_reached (); } catch (Error e) { }
            var vm = org.start_vote (m, p.id, "open");
            cast_all (org, vm, { "Ana", "Ben", "Cai", "Dee" }, "for");
            org.close_vote (vm);
            var d = org.decision_record (p, "2026-12-16");
            assert (d.outcome == "adopted" && d.amount == 85 && d.proposed == 90 && d.amended && d.how == "vote");
            assert (d.recipient == "West" && d.proposal == s.reference && d.motion == p.id && d.supersedes == "");
            var text = d.body ();
            assert (!text.contains ("Ana") && !text.contains ("Ben"));                   // no names, no ballots
            org.decision_returned (p, d);
            org.decision_returned (p, d);
            assert (s.returned.length == 1 && org.decision_record (p, "2026-12-16").supersedes == "");   // the same record again
            assert (org.decision_record (p, "2026-12-17").supersedes == s.returned[0]);                 // a different one replaces it
            var again = Organization.from_json (org.to_json ());
            var rp = again.proposal (p.id);
            assert (rp.source != null && rp.source.returned.length == 1 && rp.amount_now () == 85 && rp.amendments[0].amount == 85);
            assert (again.broken_at () == 0);
            // rejected: goes back with the amount proposed
            var q = org.propose ("Period 6 · Bread", "OpenPGP ABCD", "x", "");
            var qs = new MotionSource ();
            qs.kind = Exchange.Decision.RESOURCES; qs.reference = string.nfill (64, 'b'); qs.issuer = "Ashford"; qs.number = "R-2026-001";
            qs.item = "I3"; qs.name = "Bread"; qs.unit = "t"; qs.amount = 4;
            q.source = qs;
            var vq = org.start_vote (m, q.id, "open");
            cast_all (org, vq, { "Ana", "Ben", "Cai" }, "against");
            org.close_vote (vq);
            var dq = org.decision_record (q, "2026-12-16");
            assert (dq.outcome == "rejected" && dq.amount == 4 && dq.answers == Exchange.Decision.RESOURCES);
            // a recount that changes the result goes back as a new record, naming the one it replaces
            var w = org.propose ("Period 6 · Bricks", "OpenPGP ABCD", "y", "");
            var ws = new MotionSource ();
            ws.kind = Exchange.Decision.PLANNER; ws.reference = string.nfill (64, 'c'); ws.issuer = "West"; ws.period = 6;
            ws.item = "bricks"; ws.name = "Bricks"; ws.unit = "t"; ws.amount = 12;
            w.source = ws;
            var vs = org.start_vote (m, w.id, "secret");
            org.set_secret_count (vs, 3, 1, 1, 5);
            org.close_vote (vs);
            var first = org.decision_record (w, "2026-12-16");
            assert (first.outcome == "adopted" && first.how == "vote");
            org.decision_returned (w, first);
            org.recount (vs, 1, 3, 1, "two ballots misread");
            var second = org.decision_record (w, "2026-12-16");
            assert (w.status == "rejected" && second.outcome == "rejected" && second.supersedes == first.reference ());
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/authority", () => {
        try {
            var org = new Organization ("Digital Infrastructure Committee");
            org.add_member ("Head", "active", false);
            var m = org.new_meeting ("Weekly", "2026-11-29");
            var p = org.propose ("Adopt Vala", "Head", "The shell moves to Vala and GTK 4.", "");
            // nothing adopted yet: no one is assumed to decide
            try { org.decide_by_authority (m, p.id, "adopted", ""); assert_not_reached (); } catch (CouncilError e) { }
            var r = new Ruleset ();
            r.mode = "authority";
            r.authority = "the head of the Digital Infrastructure Committee";
            org.adopt (r, "as PRINCIPLES.md, 8, sets out");
            org.open_meeting (m, "Head", "Head");
            try { org.start_vote (m, p.id, "open"); assert_not_reached (); } catch (CouncilError e) { }       // no vote to pretend
            var d = org.decide_by_authority (m, p.id, "adopted", "Recorded at the meeting");
            assert (d.how == "authority" && d.by == "the head of the Digital Infrastructure Committee" && d.vote_id == "");
            assert (p.status == "adopted");
            org.close_meeting (m);
            var text = m.latest_minutes ().text;
            assert (text.contains ("no member vote was held") && text.contains ("The shell moves to Vala and GTK 4."));
            assert (!text.contains ("Vote V-"));
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/minutes", () => {
        try {
            Meeting m;
            var org = committee (out m);
            var it = new AgendaItem ();
            var p = org.propose ("Buy a printer", "Ana", "The committee buys a printer.", "");
            it.title = "Printing";
            it.proposal_id = p.id;
            m.agenda.add (it);
            var v = org.start_vote (m, p.id, "open");
            cast_all (org, v, { "Ana", "Ben", "Cai" }, "for");
            org.cast (v, id_of (org, "Dee"), "abstain");
            org.close_vote (v);
            org.assign (m, "Order the printer", "Cai", "2026-12-15");
            org.close_meeting (m);
            var r1 = m.latest_minutes ();
            assert (r1.number == 1 && r1.state == "draft");
            assert (r1.text.contains ("> The committee buys a printer.") && r1.text.contains ("3 for, 0 against, 1 abstaining"));
            assert (r1.text.contains ("- Dee: abstain") && r1.text.contains ("Order the printer. Cai, by 2026-12-15"));
            // corrections make a new revision; the first stays, superseded
            var r2 = org.correct_minutes (m, r1.text.replace ("Printing", "Printing and paper"), "the item's name");
            assert (m.minutes.length == 2 && r1.state == "superseded" && r2.number == 2);
            // the next meeting approves them
            var next = org.new_meeting ("Next", "2026-12-06");
            assert (next.previous_meeting_id == m.id);
            org.previous_minutes (next, "approved");
            assert (m.latest_minutes ().state == "approved" && m.latest_minutes ().approved_at == next.id);
            // a meeting with a vote still open can't close
            org.open_meeting (next, "Ana", "Ben");
            var p2 = org.propose ("Z", "Ana", "Z.", "");
            org.start_vote (next, p2.id, "open");
            try { org.close_meeting (next); assert_not_reached (); } catch (CouncilError e) { }
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/audit-and-file", () => {
        try {
            Meeting m;
            var org = committee (out m);
            assert (org.audit.length > 5 && org.broken_at () == 0);
            var parser = new Json.Parser ();
            parser.load_from_data (org.to_json ());
            var root = parser.get_root ();
            root.get_object ().remove_member ("format_version");
            var legacy = Organization.from_json (Json.to_string (root, false));
            assert (legacy.broken_at () == 0 && legacy.to_json () == org.to_json ());
            var back = Organization.from_json (org.to_json ());
            assert (back.broken_at () == 0 && back.audit.length == org.audit.length);
            assert (back.members.length == 6 && back.rulesets.length == 1 && back.meetings[0].present.length == 6);
            // an entry changed afterwards breaks the chain from there
            back.audit[2].details = back.audit[2].details + " (edited)";
            assert (back.broken_at () == 3);
            // a removed entry too
            var again = Organization.from_json (org.to_json ());
            again.audit.remove_index (1);
            assert (again.broken_at () == 2);
            try { Organization.from_json ("{\"format\":\"something else\"}"); assert_not_reached (); } catch (Error e) { }
            // as Council's first version wrote it: opening leaves it alone, and the next save keeps the same record
            var dir = DirUtils.make_tmp ("council-file-XXXXXX");
            var file = Path.build_filename (dir, "first.council.json");
            var first = """{"format":"crimson-council","format_version":1,"name":"First","recorder":"","counters":{},"members":[],"rulesets":[],"meetings":[],"proposals":[],"votes":[],"decisions":[],"tasks":[],"audit":[]}""";
            FileUtils.set_contents (file, first);
            var early = Organization.load (file);
            assert (early.name == "First" && Crimson.Core.read_text (file) == first);
            early.save ();
            early.save ();
            assert (Organization.load (file).to_json () == early.to_json ());
            // a damaged member list is refused and kept, never opened as an empty one that a save would write back
            foreach (var members in new string[] { "", "\"members\":null,", "\"members\":{},", "\"members\":[null]," }) {
                var damaged = first.replace ("\"members\":[],", members);
                FileUtils.set_contents (file, damaged);
                try { Organization.load (file); assert_not_reached (); }
                catch (Crimson.Core.DocumentError.INVALID_FORMAT e) { }
                assert (Crimson.Core.read_text (file) == damaged);
            }
            FileUtils.remove (file);
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/exports", () => {
        try {
            Meeting m;
            var org = committee (out m);
            org.close_meeting (m);
            var dir = DirUtils.make_tmp ("council-XXXXXX");
            var pdf = Path.build_filename (dir, "minutes.pdf");
            Minutes.pdf (m.latest_minutes ().text, pdf);
            uint8[] head;
            FileUtils.get_data (pdf, out head);
            assert (head.length > 500 && head[0] == (uint8) '%' && head[1] == (uint8) 'P' && head[2] == (uint8) 'D' && head[3] == (uint8) 'F');
            var json = Minutes.meeting_json (org, m);
            var p = new Json.Parser ();
            p.load_from_data (json, -1);
            assert (p.get_root ().get_object ().get_string_member ("format") == "crimson-council-meeting");
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/example", () => {
        // the example the window offers: built through the same actions, so its record holds and survives the file
        var org = example ();
        assert (org.broken_at () == 0 && org.meetings.length == 2 && org.rules.voting);
        assert (org.meetings[0].state == "closed" && org.meetings[0].latest_minutes ().state == "approved");
        assert (org.meetings[1].state == "open" && org.proposals[1].pending_amendments () == 1);
        assert (org.proposals[0].status == "adopted" && org.decisions.length == 1);
        try {
            var back = Organization.from_json (org.to_json ());
            assert (back.broken_at () == 0 && back.meetings[1].agenda.length == 2);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/local-given", () => {
        // what a model is given of a motion: its text, and no one's name
        try {
            Meeting m;
            var org = committee (out m);
            org.add_member ("Ana Ruiz", "active", true);
            org.add_member ("Ana Ruiz Vega", "former", false);
            org.add_member ("J. (Jo) Å", "active", true);
            assert (Local.without_names (org, "Ask ana ruiz vega, Ana Ruiz's sister, J. (Jo) Å and Anabel.") ==
                    "Ask a member, a member's sister, a member and Anabel.");
            assert (Local.without_names (new Organization ("Empty"), "Ask Ana.") == "Ask Ana.");

            var p = org.propose ("Heating", "Dee", "Write to the landlord by 2026-12-01. Ben sends it.", "Eleven flats are cold.");
            org.amend (p, "Cai", "Write to the landlord and the city by 2026-12-01. Ben sends it.", "Eli says letters are ignored");
            var withdrawn = org.amend (p, "Eli", "Write nothing.", "");
            withdrawn.status = "withdrawn";
            m.present.add ("x");
            var given = new Local.Motion (org, p);
            assert (given.problem () == "" && given.wordings.length == 1);
            var g = new Json.Generator ();
            var node = new Json.Node (Json.NodeType.OBJECT);
            node.set_object (given.facts ());
            g.set_root (node);
            var sent = g.to_data (null);
            foreach (var name in new string[] { "Ana", "Ben", "Cai", "Dee", "Eli", "Write nothing" }) assert (!sent.contains (name) && !given.text ().contains (name));
            assert (sent.contains ("a member sends it") && given.text ().contains ("a member says letters"));
            var facts = given.facts ();      // held: its members' names are its own
            foreach (var key in facts.get_members ()) assert (key == "title" || key == "resolution" || key == "explanation" || key == "amendments");

            p.resolution = string.nfill (Local.MAX_CHARS + 1, 'x');
            assert (new Local.Motion (org, p).problem () != "");
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/local-explained", () => {
        try {
            Meeting m;
            var org = committee (out m);
            var p = org.propose ("Fund", "Dee", "Keep a fund of 300 a month.", "Three repairs waited.");
            org.amend (p, "Cai", "Keep a fund of 250 a month.", "");
            var given = new Local.Motion (org, p);
            var e = Local.explained (given, "It keeps <300> a month {R}. The change makes it 250 {A1, R}. Why {E}?");
            assert (e.known == 4 && e.unknown == 0 && e.figures == "");
            assert (e.markup.contains ("&lt;300&gt;") && e.markup.contains ("[resolution]") && e.markup.contains ("[explanation]"));
            assert (e.markup.contains ("[amendment A1]") && !e.markup.contains ("{"));
            // parts it doesn't have are taken out and counted; figures it doesn't have are named
            e = Local.explained (given, "It costs 3,600 a year {A2}{A01}{B}, or 300 {R}.");
            assert (e.known == 1 && e.unknown == 3 && e.figures.contains ("3,600") && !e.figures.contains ("300 "));
            e = Local.explained (given, "Costs rose {A1's reason}.");
            assert (e.known == 1 && e.unknown == 0 && e.markup.contains ("[amendment A1]"));
            // while it's being written, half a reference isn't shown
            assert (Local.explained (given, "It keeps a fund {R").markup == "It keeps a fund");
            assert (Local.explained (given, "").known == 0);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/local-agenda", () => {
        try {
            Meeting m;
            var org = committee (out m);
            var p = org.propose ("Fund", "Dee", "Keep a fund of 300 a month.", "");
            var q = org.propose ("Garden", "Eli", "Plant the garden in April.", "");
            assert (Local.choices (org, m).length == 2);
            var motions = new GenericArray<Local.Motion> ();
            assert (Local.agenda_problem (motions) != "");
            motions.add (new Local.Motion (org, p));
            motions.add (new Local.Motion (org, q));
            assert (Local.agenda_problem (motions) == "");
            var d = Local.agenda_parse ("""{"items": [{"title": " The fund ", "background": "Whether to keep 400 a month."},
                                                     {"title": "The garden", "background": "Whether to plant it."}]}""", motions);
            assert (d != null && d.length == 2 && d[0].proposal_id == p.id && d[0].title == "The fund");
            assert (d[0].figures.contains ("400") && d[1].figures == "");
            // a draft that isn't one item a motion is never offered
            foreach (var bad in new string[] { "", "not json", "[]", "{}", "{\"items\": []}", "{\"items\": [{\"title\": \"One\", \"background\": \"x\"}]}",
                                               "{\"items\": [5, 6]}", "{\"items\": [{\"title\": \"\", \"background\": \"x\"}, {\"title\": \"b\", \"background\": \"y\"}]}" })
                assert (Local.agenda_parse (bad, motions) == null);

            // drafting alone changed nothing; adding one does, as the person edited it, and the history says how
            assert (m.agenda.length == 0);
            var it = Local.add_to_agenda (org, m, motions[0], " The repair fund ", d[0].background.replace ("400", "300"));
            assert (m.agenda.length == 1 && it.title == "The repair fund" && it.background.contains ("300") && it.proposal_id == p.id);
            assert (it.decision == "" && it.discussion == "" && p.status == "submitted");
            assert (org.audit[org.audit.length - 1].details.contains ("local model") && org.broken_at () == 0);
            assert (Local.choices (org, m).length == 1);

            // refused: on the agenda already, changed since, decided since, no title, or the meeting is over
            int refused = 0;
            try { Local.add_to_agenda (org, m, motions[0], "Again", ""); } catch (CouncilError e) { refused++; }
            try { Local.add_to_agenda (org, m, motions[1], " ", ""); } catch (CouncilError e) { refused++; }
            org.amend (q, "Ana", "Plant the garden in May.", "");
            try { Local.add_to_agenda (org, m, motions[1], "Garden", ""); } catch (CouncilError e) { refused++; }
            motions[1] = new Local.Motion (org, q);
            org.set_proposal_status (q, "withdrawn");
            try { Local.add_to_agenda (org, m, motions[1], "Garden", ""); } catch (CouncilError e) { refused++; }
            m.state = "closed";
            try { Local.add_to_agenda (org, m, motions[1], "Garden", ""); } catch (CouncilError e) { refused++; }
            assert (refused == 5 && m.agenda.length == 1);
        } catch (Error e) { error ("%s", e.message); }
    });

    return Test.run ();
}
