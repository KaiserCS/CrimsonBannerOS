// SPDX-License-Identifier: GPL-3.0-or-later
// Council's help from a model on this computer (LOCAL-AI-PLAN.md, "Council"), the part without GTK: what the model is
// given of a motion, and what Council does with what it writes. It's given the title, the resolution as it stands, the
// explanation and the amendments still to decide: never who moved them, a vote, the attendance, the discussion, the
// minutes, a signature or an attached document. A registered member's full name written in that text goes as "a
// member". Nothing it writes reaches the record until a person adds it, and it has no part in a decision.
namespace Council {

namespace Local {

    /// Models' helper's own limits (apps/models/helper.py).
    public const int MAX_CHARS = 12000;
    public const int MAX_AMENDMENTS = 10;
    public const int MAX_MOTIONS = 8;
    public const int MAX_TITLE = 90;
    /// Bytes. Qwen3.5 0.8B (0.8 GB) made up part of a motion when it was tried; Gemma 4 E2B (3.3 GB) didn't.
    public const int64 SMALL_MODEL = 2500000000;

    /// The text with every registered member's full name taken out. A first name alone, a nickname or someone who
    /// isn't in the register can't be recognised, so the person sees the text before it's given.
    public string without_names (Organization org, string text) {
        string[] names = {};
        for (int i = 0; i < org.members.length; i++) {
            var n = org.members[i].name.strip ();
            if (n.length > 0) names += Regex.escape_string (n);
        }
        if (names.length == 0) return text;
        // the longest first, so "Ana Ruiz" doesn't leave "Ruiz" of "Ana Ruiz Vega"
        for (int i = 1; i < names.length; i++)
            for (int j = i; j > 0 && names[j].length > names[j - 1].length; j--) {
                var t = names[j];
                names[j] = names[j - 1];
                names[j - 1] = t;
            }
        try {
            return new Regex ("(?<![\\p{L}\\p{N}])(?:%s)(?![\\p{L}\\p{N}])".printf (string.joinv ("|", names)), RegexCompileFlags.CASELESS)
                .replace_literal (text, -1, 0, "a member");
        } catch (RegexError e) {
            critical ("council: names: %s", e.message);
            return "";      // never the text with the names in
        }
    }

    /// One motion as the model is given it.
    public class Motion : Object {
        public string id;
        public string title;
        public string resolution;
        public string explanation;
        /// The amendments still to decide: their numbers, wordings and reasons.
        public string[] amendment_ids = {};
        public string[] wordings = {};
        public string[] reasons = {};

        public Motion (Organization org, Proposal p) {
            id = p.id;
            title = without_names (org, p.title);
            resolution = without_names (org, p.resolution);
            // a motion another app sent has only its record's reference there, which explains nothing
            explanation = p.source != null ? "" : without_names (org, p.explanation);
            string[] ids = {}, texts = {}, whys = {};
            for (int i = 0; i < p.amendments.length; i++) {
                var a = p.amendments[i];
                if (a.status != "proposed") continue;
                ids += a.id;
                texts += without_names (org, a.wording);
                whys += without_names (org, a.reason);
            }
            amendment_ids = ids;
            wordings = texts;
            reasons = whys;
        }

        public Json.Object facts () {
            var o = new Json.Object ();
            o.set_string_member ("title", title);
            o.set_string_member ("resolution", resolution);
            o.set_string_member ("explanation", explanation);
            var list = new Json.Array ();
            for (int i = 0; i < wordings.length; i++) {
                var a = new Json.Object ();
                a.set_string_member ("wording", wordings[i]);
                a.set_string_member ("reason", reasons[i]);
                list.add_object_element (a);
            }
            o.set_array_member ("amendments", list);
            return o;
        }

        /// The same as a person reads it, under "What the model is given".
        public string text () {
            var b = new StringBuilder ("Title: %s\nResolution: %s".printf (title, resolution));
            if (explanation.strip () != "") b.append ("\nExplanation: " + explanation);
            for (int i = 0; i < wordings.length; i++) {
                b.append ("\nAmendment %s: %s".printf (amendment_ids[i], wordings[i]));
                if (reasons[i].strip () != "") b.append ("\nIts reason: " + reasons[i]);
            }
            return b.str;
        }

        public int size () {
            int n = title.char_count () + resolution.char_count () + explanation.char_count ();
            for (int i = 0; i < wordings.length; i++) n += wordings[i].char_count () + reasons[i].char_count ();
            return n;
        }

        /// Why it can't be given to a model; "" when it can.
        public string problem () {
            if (resolution.strip () == "") return "The motion has no resolution to read.";
            if (wordings.length > MAX_AMENDMENTS) return "It has more than %d amendments to decide, which is more than a model here can read at once.".printf (MAX_AMENDMENTS);
            if (size () > MAX_CHARS) return "It's longer than %d characters, which is more than a model here can read at once.".printf (MAX_CHARS);
            return "";
        }
    }

    // ── a motion explained ──

    /// What the model wrote about a motion, its references named.
    public class Explained : Object {
        public string markup = "";
        /// References to parts of the motion, and to parts it doesn't have (taken out).
        public int known;
        public int unknown;
        /// A warning about figures the motion doesn't have; "" when there are none.
        public string figures = "";
    }

    /// {R}, {E} and {A1} become "[resolution]", "[explanation]" and "[amendment A1]".
    public Explained explained (Motion m, string answer) {
        var r = new Explained ();
        var s = new StringBuilder ();
        var words = new StringBuilder ();
        int at = 0;
        try {
            MatchInfo found;
            // models also write {R, A1}
            new Regex ("[ \\t]*\\{([^{}]*)\\}").match (answer, 0, out found);
            while (found.matches ()) {
                int from, to;
                found.fetch_pos (0, out from, out to);
                var before = answer.substring (at, from - at);
                s.append (Markup.escape_text (before));
                words.append (before + " ");
                foreach (var part in found.fetch (1).split (",")) {
                    var name = part_name (m, part.strip ());
                    if (name == null) { r.unknown++; continue; }
                    r.known++;
                    s.append (" <span size=\"small\" alpha=\"75%%\">[%s]</span>".printf (Markup.escape_text (name)));
                }
                at = to;
                found.next ();
            }
        } catch (RegexError e) { }
        // a reference still being written is held back
        var rest = answer.substring (at);
        int open = rest.index_of_char ('{');
        if (open >= 0) rest = rest.substring (0, open);
        s.append (Markup.escape_text (rest));
        words.append (rest);
        r.markup = s.str.strip ();
        r.figures = figures_note (m.text (), words.str);
        return r;
    }

    private string? part_name (Motion m, string reference) {
        // as a model may write an amendment's reason: {A1's reason}
        if (reference.has_suffix ("'s reason")) return part_name (m, reference.substring (0, reference.length - "'s reason".length));
        if (reference == "R") return "resolution";
        if (reference == "E") return m.explanation.strip () == "" ? null : "explanation";
        if (!reference.has_prefix ("A")) return null;
        int n = int.parse (reference.substring (1));
        if ("A%d".printf (n) != reference || n < 1 || n > m.amendment_ids.length) return null;
        var id = m.amendment_ids[n - 1];
        return "amendment " + id.substring (id.last_index_of_char ('/') + 1);
    }

    private GenericArray<string> figures_in (string text) {
        var list = new GenericArray<string> ();
        try {
            MatchInfo m;
            new Regex ("\\d+(?:[.,:/-]\\d+)*").match (text, 0, out m);
            while (m.matches ()) { list.add (m.fetch (0)); m.next (); }
        } catch (RegexError e) { }
        return list;
    }

    /// Names the figures written that the text given doesn't have, or "".
    public string figures_note (string given, string written) {
        var had = figures_in (given);
        var strange = new GenericArray<string> ();
        var now = figures_in (written);
        for (int i = 0; i < now.length; i++)
            if (!in_list (had, now[i]) && !in_list (strange, now[i])) strange.add (now[i]);
        return strange.length == 0 ? "" : "Check the figures: it has %s, which the text it was given doesn't.".printf (string.joinv (", ", strange.data));
    }

    // ── an agenda drafted ──

    /// One agenda item drafted for a motion. The secretary edits it, then adds it or not.
    public class Draft : Object {
        public string proposal_id = "";
        public string title = "";
        public string background = "";
        public string figures = "";
    }

    /// The motions an agenda can be drafted for: open, and not on this agenda yet.
    public GenericArray<Proposal> choices (Organization org, Meeting m) {
        var list = new GenericArray<Proposal> ();
        for (int i = 0; i < org.proposals.length; i++) {
            var p = org.proposals[i];
            if (p.open && !on_agenda (m, p.id)) list.add (p);
        }
        return list;
    }

    public bool on_agenda (Meeting m, string proposal_id) {
        for (int i = 0; i < m.agenda.length; i++) if (m.agenda[i].proposal_id == proposal_id) return true;
        return false;
    }

    /// Why these can't be given together; "" when they can.
    public string agenda_problem (GenericArray<Motion> motions) {
        if (motions.length == 0) return "Choose the proposals to draft items for.";
        if (motions.length > MAX_MOTIONS) return "Choose up to %d proposals at a time.".printf (MAX_MOTIONS);
        int n = 0;
        for (int i = 0; i < motions.length; i++) {
            var p = motions[i].problem ();
            if (p != "") return "%s: %s".printf (motions[i].id, p);
            n += motions[i].size ();
        }
        return n > MAX_CHARS ? "Together they're longer than %d characters. Choose fewer.".printf (MAX_CHARS) : "";
    }

    /// The drafts in the model's answer, one for each motion in order; null unless that's what it is, so a cut-off or
    /// muddled draft is never offered.
    public GenericArray<Draft>? agenda_parse (string json, GenericArray<Motion> motions) {
        var parser = new Json.Parser ();
        try { parser.load_from_data (json); } catch (Error e) { return null; }
        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return null;
        var items = J.arr (root.get_object (), "items");
        if (items == null || items.get_length () != motions.length) return null;
        var list = new GenericArray<Draft> ();
        for (int i = 0; i < motions.length; i++) {
            var n = items.get_element (i);
            if (n.get_node_type () != Json.NodeType.OBJECT) return null;
            var d = new Draft ();
            d.proposal_id = motions[i].id;
            d.title = J.s (n.get_object (), "title").replace ("\n", " ").strip ();
            d.background = J.s (n.get_object (), "background").strip ();
            if (d.title == "" || d.title.char_count () > MAX_TITLE || d.background == "") return null;
            d.figures = figures_note (motions[i].text (), d.title + "\n" + d.background);
            list.add (d);
        }
        return list;
    }

    /// Puts an item a person has read, and edited or not, on the agenda. given: the motion as the model was given it;
    /// one that has changed since, been decided or is on the agenda already is refused.
    public AgendaItem add_to_agenda (Organization org, Meeting m, Motion given, string title, string background) throws CouncilError {
        if (m.state != "open") throw new CouncilError.REFUSED ("The meeting isn't open, so its agenda can't change.");
        if (title.strip () == "") throw new CouncilError.REFUSED ("Give the item a title.");
        var p = org.proposal (given.id);
        if (p == null || !p.open) throw new CouncilError.REFUSED ("%s has been decided or withdrawn since this was drafted.".printf (given.id));
        if (on_agenda (m, p.id)) throw new CouncilError.REFUSED ("%s is on the agenda already.".printf (p.id));
        if (new Motion (org, p).text () != given.text ())
            throw new CouncilError.REFUSED ("%s has changed since this was drafted. Draft its item again.".printf (p.id));
        var it = new AgendaItem ();
        it.proposal_id = p.id;
        it.title = title.strip ();
        it.background = background.strip ();
        m.agenda.add (it);
        org.record ("agenda", "%s: item %d, %s (%s), drafted with a local model".printf (m.id, m.agenda.length, it.title, p.id));
        return it;
    }
}

}
