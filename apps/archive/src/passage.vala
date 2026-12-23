// SPDX-License-Identifier: GPL-3.0-or-later
// A passage a reader selected, as a model on this computer is given it (LOCAL-AI-PLAN.md, "People's Archive"): its
// paragraphs numbered S1, S2 and on, and the summary's references to them checked and turned into links. No GTK.
namespace PeoplesArchive {

public class Passage : Object {
    /// Models' helper's own limits (apps/models/helper.py).
    public const int MAX_CHARS = 12000;
    public const int MAX_PARAGRAPHS = 60;

    /// The paragraphs with words in, and each one's line in the chapter (from 0).
    public string[] paragraphs = {};
    public int[] lines = {};

    /// text: what's selected, one paragraph a line; first_line: the line it starts on.
    public Passage (string text, int first_line) {
        string[] kept = {};
        int[] at = {};
        int n = first_line;
        foreach (var line in text.split ("\n")) {
            // a picture is an object character in the text
            var words = line.replace ("\xef\xbf\xbc", "").strip ();
            if (words != "" && words != "⁂") { kept += words; at += n; }
            n++;
        }
        paragraphs = kept;
        lines = at;
    }

    /// Why it can't be summarised; "" when it can.
    public string problem () {
        if (paragraphs.length == 0) return "Select a passage in the book, then choose Summarise.";
        int chars = 0;
        foreach (var p in paragraphs) chars += p.char_count ();
        if (chars > MAX_CHARS || paragraphs.length > MAX_PARAGRAPHS)
            return "That's too much at once. Select up to %d characters in up to %d paragraphs, about four pages, then choose Summarise.".printf (MAX_CHARS, MAX_PARAGRAPHS);
        return "";
    }

    /// The summary as Pango markup, each {S2} a link ("line:14") that shows the paragraph's number in the chapter.
    /// known counts the references to paragraphs of the passage; unknown, those to none, which are taken out.
    public string markup (string answer, out int known, out int unknown) {
        known = unknown = 0;
        var s = new StringBuilder ();
        int at = 0;
        try {
            MatchInfo m;
            // {S2}, and as models also write it: {S1, S3}, {S1}{S2}
            new Regex ("\\s*\\{\\s*(S\\d+(?:\\s*,\\s*S\\d+)*)\\s*\\}").match (answer, 0, out m);
            while (m.matches ()) {
                int from, to;
                m.fetch_pos (0, out from, out to);
                s.append (Markup.escape_text (answer.substring (at, from - at)));
                foreach (var r in m.fetch (1).split (",")) {
                    int n = int.parse (r.strip ().substring (1));
                    if (n < 1 || n > lines.length) { unknown++; continue; }
                    known++;
                    s.append (" <a href=\"line:%d\">¶%d</a>".printf (lines[n - 1], lines[n - 1] + 1));
                }
                at = to;
                m.next ();
            }
        } catch (RegexError e) { }
        s.append (Markup.escape_text (answer.substring (at)));
        return s.str.strip ();
    }
}

}
