// SPDX-License-Identifier: GPL-3.0-or-later
// A meeting's minutes, written from its record: who was there, the agenda, the exact wording of every motion and
// amendment, the votes (each voter's choice on an open ballot; only the count on a secret one), the decisions and
// who does what by when. And the exports: Markdown, PDF (drawn with cairo and Pango, which GTK already brings) and
// the meeting's records as JSON.
namespace Council {

namespace Minutes {

    private string time_of (string iso) {
        // 2026-11-29T19:05:00-05:00 → 19:05
        return iso.length >= 16 ? iso.substring (11, 5) : iso;
    }

    private string quote (string text) {
        var sb = new StringBuilder ();
        foreach (var line in text.split ("\n")) sb.append ("> " + line + "\n");
        return sb.str;
    }

    public string markdown (Organization org, Meeting m) {
        var r = org.ruleset (m.ruleset_version) ?? org.rules;
        var sb = new StringBuilder ();
        sb.append ("# %s: %s\n\n".printf (org.name, m.title.length > 0 ? m.title : m.id));
        sb.append ("Meeting %s, %s".printf (m.id, m.date));
        if (m.opened.length > 0) sb.append (", opened %s".printf (time_of (m.opened)));
        if (m.closed.length > 0) sb.append (", closed %s".printf (time_of (m.closed)));
        sb.append (".\n\n");
        sb.append ("- Chair: %s\n- Secretary: %s\n".printf (m.chair.length > 0 ? m.chair : "(not recorded)", m.secretary.length > 0 ? m.secretary : "(not recorded)"));
        sb.append ("- Rules: %s\n\n".printf (r.describe ()));

        sb.append ("## Attendance\n\n");
        var names = new GenericArray<string> ();
        for (int i = 0; i < m.present.length; i++) names.add (org.member_name (m.present[i]));
        sb.append ("Present: %s.\n\n".printf (names.length > 0 ? join (names) : "no one recorded"));
        if (m.guests.length > 0) sb.append ("Guests and observers (no vote): %s.\n\n".printf (join (m.guests)));
        if (m.proxies.size () > 0) {
            var px = new GenericArray<string> ();
            foreach (var holder in m.proxies.get_keys ()) px.add ("%s for %s".printf (org.member_name (holder), org.member_name (m.proxies.get (holder))));
            sb.append ("Proxies: %s.\n\n".printf (join (px)));
        }
        string q;
        org.quorate (m, out q);
        sb.append (q + "\n\n");

        sb.append ("## The previous meeting's minutes\n\n");
        sb.append (m.previous_meeting_id.length == 0 ? "There was no earlier meeting.\n\n"
            : "%s's minutes: %s.\n\n".printf (m.previous_meeting_id,
                m.previous_minutes == "" ? "not reviewed" : m.previous_minutes == "corrected" ? "approved with corrections" : m.previous_minutes));

        sb.append ("## Agenda\n\n");
        if (m.agenda.length == 0) sb.append ("No items.\n\n");
        for (int i = 0; i < m.agenda.length; i++) {
            var it = m.agenda[i];
            sb.append ("### %d. %s\n\n".printf (i + 1, it.title));
            if (it.background.length > 0) sb.append ("%s\n\n".printf (it.background));
            if (it.attachments.length > 0) {
                sb.append ("Attachments:\n");
                for (int k = 0; k < it.attachments.length; k++) sb.append ("- %s\n".printf (Path.get_basename (it.attachments[k])));
                sb.append ("\n");
            }
            var p = it.proposal_id.length > 0 ? org.proposal (it.proposal_id) : null;
            if (p != null) {
                sb.append ("**Proposal %s: %s**, by %s.\n\n".printf (p.id, p.title, p.author));
                sb.append ("As submitted:\n\n%s\n".printf (quote (p.original)));
                if (p.explanation.length > 0) sb.append ("%s\n\n".printf (p.explanation));
                for (int k = 0; k < p.amendments.length; k++) {
                    var a = p.amendments[k];
                    sb.append ("Amendment %s, moved by %s (%s):\n\n%s\n".printf (a.id, a.author, a.status, quote (a.wording)));
                    vote_lines (org, sb, a.id, m.id);
                }
                if (p.resolution != p.original) sb.append ("The motion as amended:\n\n%s\n".printf (quote (p.resolution)));
                vote_lines (org, sb, p.id, m.id);
            }
            if (it.discussion.length > 0) sb.append ("Discussion: %s\n\n".printf (it.discussion));
            if (it.decision.length > 0) sb.append ("Outcome: %s\n\n".printf (it.decision));
        }

        sb.append ("## Decisions\n\n");
        int nd = 0;
        for (int i = 0; i < org.decisions.length; i++) {
            var d = org.decisions[i];
            if (d.meeting_id != m.id) continue;
            nd++;
            sb.append ("- %s: %s %s, %s (rules version %d).%s\n\n%s\n".printf (d.id, d.motion_id, d.outcome,
                d.how == "vote" ? "by " + d.by : "decided by %s; no member vote was held".printf (d.by),
                d.ruleset_version, d.note.length > 0 ? " " + d.note : "", quote (d.motion_text)));
        }
        if (nd == 0) sb.append ("None.\n");
        sb.append ("\n## Tasks\n\n");
        int nt = 0;
        for (int i = 0; i < org.tasks.length; i++) {
            var t = org.tasks[i];
            if (t.meeting_id != m.id) continue;
            nt++;
            sb.append ("- %s: %s. %s, by %s.\n".printf (t.id, t.text, t.person.length > 0 ? t.person : "(no one named)", t.deadline.length > 0 ? t.deadline : "no date set"));
        }
        if (nt == 0) sb.append ("None.\n");
        sb.append ("\n---\nRecorded with Council (Crimson Banner OS). The record and its audit history are in %s.\n".printf (Path.get_basename (org.path.length > 0 ? org.path : "the organisation's file")));
        return sb.str;
    }

    private void vote_lines (Organization org, StringBuilder sb, string motion_id, string meeting_id) {
        for (int i = 0; i < org.votes.length; i++) {
            var v = org.votes[i];
            if (v.motion_id != motion_id || v.meeting_id != meeting_id) continue;
            var o = v.outcome ?? v.count ();
            sb.append ("Vote %s (%s ballot, electorate %d, %d present): %d for, %d against, %d abstaining. %s.\n\n".printf (
                v.id, v.ballot, o.electorate, o.present, o.votes_for, o.against, o.abstain, Rules.said (o.result)));
            if (o.explanation.length > 0) sb.append ("%s\n\n".printf (o.explanation));
            if (v.ballot == "open" && v.choices.size () > 0) {
                var keys = new GenericArray<string> ();
                foreach (var k in v.choices.get_keys ()) keys.add (k);
                keys.sort (strcmp);
                for (int k = 0; k < keys.length; k++) sb.append ("- %s: %s\n".printf (org.member_name (keys[k]), v.choices.get (keys[k])));
                sb.append ("\n");
            }
            for (int k = 0; k < v.events.length; k++) sb.append ("- %s\n".printf (v.events[k].text));
            if (v.events.length > 0) sb.append ("\n");
        }
    }

    private string join (GenericArray<string> list) {
        var sb = new StringBuilder ();
        for (int i = 0; i < list.length; i++) {
            if (i > 0) sb.append (i == list.length - 1 ? " and " : ", ");
            sb.append (list[i]);
        }
        return sb.str;
    }

    /// The minutes as a PDF, A4, drawn from the Markdown: headings larger, quotes indented, lists as they are.
    public void pdf (string markdown_text, string file) throws Error {
        const double W = 595.28, H = 841.89, MARGIN = 56;
        var surface = new Cairo.PdfSurface (file, W, H);
        var cr = new Cairo.Context (surface);
        double y = MARGIN;
        foreach (var raw in markdown_text.split ("\n")) {
            string line = raw;
            string font = "Sans 10";
            double indent = 0;
            double gap = 3;
            if (line.has_prefix ("# ")) { line = line.substring (2); font = "Sans Bold 17"; gap = 8; }
            else if (line.has_prefix ("## ")) { line = line.substring (3); font = "Sans Bold 13"; gap = 10; }
            else if (line.has_prefix ("### ")) { line = line.substring (4); font = "Sans Bold 11"; gap = 6; }
            else if (line.has_prefix ("> ")) { line = line.substring (2); indent = 16; font = "Serif Italic 10"; }
            else if (line == "---") { line = ""; gap = 8; }
            line = line.replace ("**", "");
            var layout = Pango.cairo_create_layout (cr);
            layout.set_font_description (Pango.FontDescription.from_string (font));
            layout.set_width ((int) ((W - 2 * MARGIN - indent) * Pango.SCALE));
            layout.set_wrap (Pango.WrapMode.WORD_CHAR);
            layout.set_text (line.length > 0 ? line : " ", -1);
            int lw, lh;
            layout.get_pixel_size (out lw, out lh);
            if (y + lh > H - MARGIN) { cr.show_page (); y = MARGIN; }
            cr.move_to (MARGIN + indent, y);
            cr.set_source_rgb (0.1, 0.1, 0.12);
            Pango.cairo_show_layout (cr, layout);
            y += lh + (line.length > 0 ? gap : 2);
        }
        cr.show_page ();
        surface.finish ();
        if (surface.status () != Cairo.Status.SUCCESS) throw new CouncilError.REFUSED ("The PDF couldn't be written: %s".printf (surface.status ().to_string ()));
    }

    /// A meeting's records as JSON: the meeting, and the proposals, votes, decisions and tasks it dealt with.
    public string meeting_json (Organization org, Meeting m) {
        var b = new Json.Builder ();
        b.begin_object ();
        J.put (b, "format", "crimson-council-meeting");
        J.puti (b, "format_version", 1);
        J.put (b, "organisation", org.name);
        b.set_member_name ("rules");
        (org.ruleset (m.ruleset_version) ?? org.rules).write (b);
        b.set_member_name ("meeting");
        m.write (b);
        var seen = new GenericSet<string> (str_hash, str_equal);
        b.set_member_name ("proposals");
        b.begin_array ();
        for (int i = 0; i < m.agenda.length; i++) {
            var p = org.proposal (m.agenda[i].proposal_id);
            if (p != null && !seen.contains (p.id)) { seen.add (p.id); p.write (b); }
        }
        b.end_array ();
        b.set_member_name ("votes");
        b.begin_array ();
        for (int i = 0; i < org.votes.length; i++) if (org.votes[i].meeting_id == m.id) org.votes[i].write (b);
        b.end_array ();
        b.set_member_name ("decisions");
        b.begin_array ();
        for (int i = 0; i < org.decisions.length; i++) if (org.decisions[i].meeting_id == m.id) org.decisions[i].write (b);
        b.end_array ();
        b.set_member_name ("tasks");
        b.begin_array ();
        for (int i = 0; i < org.tasks.length; i++) if (org.tasks[i].meeting_id == m.id) org.tasks[i].write (b);
        b.end_array ();
        b.end_object ();
        return J.to_text (b);
    }
}

}
