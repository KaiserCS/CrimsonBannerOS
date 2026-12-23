// SPDX-License-Identifier: GPL-3.0-or-later
// Writer's revisions (revisemodel.vala): the draft read, the words that change, the formatting kept, the figures.
using Utility;

string shown (string before, string after) {
    var s = new StringBuilder ();
    foreach (var e in revision_edits (before, after))
        s.append ("[%s|%s]".printf (before.substring (e.start, e.end - e.start), e.with));
    // whatever the changes are, making them gives the draft
    var p = new WPara.of_text (before);
    revision_apply (p, 0, revision_edits (before, after));
    assert_cmpstr (p.text (), CompareOperator.EQ, after);
    return s.str;
}

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/revise/parse", () => {
        var two = revision_parse ("""{"paragraphs":[" One. ","Two\r\nlines."]}""", 2);
        assert (two != null && two[0] == "One." && two[1] == "Two\nlines.");
        // cut off, another number of paragraphs, or not text: never offered
        foreach (var bad in new string[] { "", "{", "[]", """{"paragraphs":["One.","Tw""", """{"paragraphs":["One."]}""",
                                           """{"paragraphs":["One.",""]}""", """{"paragraphs":["One.",2]}""",
                                           """{"paragraphs":"One."}""", """{"text":[]}""" })
            assert (revision_parse (bad, 2) == null);
    });

    Test.add_func ("/revise/edits", () => {
        assert_cmpstr (shown ("The same.", "The same."), CompareOperator.EQ, "");
        assert_cmpstr (shown ("the housing commitee of the city", "the housing committee of the city"), CompareOperator.EQ, "[commitee|committee]");
        assert_cmpstr (shown ("We will meet.", "We will meet soon."), CompareOperator.EQ, "[| soon]");
        assert_cmpstr (shown ("It is very good.", "It is good."), CompareOperator.EQ, "[very |]");
        // neighbours change together
        assert_cmpstr (shown ("They made a decision today", "They decided it today"), CompareOperator.EQ, "[made a decision|decided it]");
        assert_cmpstr (shown ("Café naïve", "Cafés naïve"), CompareOperator.EQ, "[Café|Cafés]");
        assert_cmpstr (shown ("one", "two"), CompareOperator.EQ, "[one|two]");
        shown ("a b c d e f", "f e d c b a");
        shown ("Don’t stop; go on.", "Do not stop. Go on, then!");
        var words = new StringBuilder ();
        for (int i = 0; i < 3000; i++) words.append ("w%d ".printf (i));
        shown (words.str + "end", "start " + words.str);
    });

    Test.add_func ("/revise/formatting", () => {
        // "£2,140" is bold and "spring" a link: both keep it when other words change
        var p = new WPara.of_text ("The fund stand at £2,140, raised since the spring");
        var t = p.text ();
        p.format (t.index_of ("£"), "£2,140".length, (r) => { r.bold = true; });
        p.format (t.index_of ("spring"), 6, (r) => { r.link = "https://example.org"; });
        var after = "The fund stands at £2,140, collected since spring";
        revision_apply (p, 0, revision_edits (t, after));
        assert_cmpstr (p.text (), CompareOperator.EQ, after);
        int s = after.index_of ("£");
        assert (p.all_have (s, s + "£2,140".length, "bold"));
        assert (!p.run_at (after.index_of ("stands")).bold);
        assert (p.run_at (after.index_of ("spring")).link == "https://example.org");
        // part of a paragraph: what's before and after it stays
        var q = new WPara.of_text ("Keep this. chnage this. Keep that.");
        revision_apply (q, 11, revision_edits ("chnage this.", "Change this."));
        assert_cmpstr (q.text (), CompareOperator.EQ, "Keep this. Change this. Keep that.");
    });

    Test.add_func ("/revise/markup", () => {
        var m = revision_markup ("A <b> & old", revision_edits ("A <b> & old", "A <b> & new"));
        assert (m.has_prefix ("A &lt;b&gt; &amp; <span strikethrough"));
        assert (m.contains (">old</span>") && m.contains (">new</span>"));
        string plain;
        try { Pango.parse_markup (m, -1, 0, null, out plain, null); } catch (Error e) { error ("%s", e.message); }
        assert_cmpstr (plain, CompareOperator.EQ, "A <b> & oldnew");
    });

    Test.add_func ("/revise/figures", () => {
        assert_cmpstr (revision_figures_note ("£2,140 on 1 December, 19:00.", "On 1 December at 19:00: £2,140"), CompareOperator.EQ, "");
        assert_cmpstr (revision_figures_note ("£2,140 from 42 homes", "£2,410 from homes"), CompareOperator.EQ,
            "Check the figures: the draft leaves out 2,140, 42 and has 2,410, which your text doesn't.");
        assert_cmpstr (revision_figures_note ("5 and 5", "5"), CompareOperator.EQ, "Check the figures: the draft leaves out 5.");
    });
    return Test.run ();
}
