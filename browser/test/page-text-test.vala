// SPDX-License-Identifier: GPL-3.0-or-later
// A page's paragraphs for a model, and what's made of its answers.
using Online;

private PageText page (string[] paragraphs) {
    var a = new Json.Array (), h = new Json.Array ();
    foreach (var p in paragraphs) { a.add_string_element (p); h.add_boolean_element (p.has_prefix ("#")); }
    var o = new Json.Object ();
    o.set_array_member ("paragraphs", a);
    o.set_array_member ("heads", h);
    o.set_boolean_member ("chosen", false);
    var n = new Json.Node (Json.NodeType.OBJECT);
    n.set_object (o);
    try { return new PageText.from_json (Json.to_string (n, false)); } catch (Error e) { error (e.message); }
}
private void eq (string got, string wanted) { if (got != wanted) error ("got «%s», not «%s»", got, wanted); }
private string sizes (PageText t) {
    var s = new StringBuilder ();
    foreach (var p in t.pieces ()) {
        s.append (s.len > 0 ? "|" : "");
        for (int i = 0; i < p.texts.length; i++) s.append ("%s%d:%d".printf (i > 0 ? " " : "", p.of[i], p.texts[i].char_count ()));
    }
    return s.str;
}

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/explained", () => {
        int known, unknown;
        eq (PageText.explained ("Bread <rises> {S2}. And {S1, S3}.", 3, out known, out unknown),
            "Bread &lt;rises&gt; <a href=\"paragraph:1\">¶2</a>. And <a href=\"paragraph:0\">¶1</a> <a href=\"paragraph:2\">¶3</a>.");
        assert (known == 3 && unknown == 0);
        // to nothing it was given: taken out, never linked. Markup of its own stays words
        eq (PageText.explained ("So {S7}. <a href=\"http://bad/\">x</a> {S0}", 3, out known, out unknown), "So. &lt;a href=&quot;http://bad/&quot;&gt;x&lt;/a&gt;");
        assert (known == 0 && unknown == 2);
        eq (PageText.explained ("Half {S", 3, out known, out unknown), "Half {S");
    });

    Test.add_func ("/to-explain", () => {
        assert (page ({ "a", "b" }).to_explain ().length == 2);
        assert (page ({ string.nfill (7000, 'x'), string.nfill (5000, 'y'), "z" }).to_explain ().length == 2);
        var one = page ({ "é" + string.nfill (13000, 'x'), "z" }).to_explain ();
        assert (one.length == 1 && one[0].char_count () == 12000 && one[0].validate ());
        string[] many = {};
        for (int i = 0; i < 70; i++) many += "x";
        assert (page (many).to_explain ().length == 60);
        assert (page ({}).to_explain ().length == 0);
    });

    Test.add_func ("/pieces", () => {
        eq (sizes (page ({ "aaa", "bb" })), "0:3 1:2");
        eq (sizes (page ({ string.nfill (2000, 'x'), string.nfill (500, 'y'), "z" })), "0:2000|1:500 2:1");
        // after a sentence, or a space, or where it has to be; never inside a letter
        eq (sizes (page ({ string.nfill (1500, 'x') + ". " + string.nfill (1500, 'y') + " z" })), "0:1501|0:1502");
        eq (sizes (page ({ string.nfill (1500, 'x') + " " + string.nfill (1500, 'y') })), "0:1500|0:1500");
        eq (sizes (page ({ string.nfill (5000, 'x') })), "0:2400|0:2400|0:200");
        var wide = new StringBuilder ();
        for (int i = 0; i < 3000; i++) wide.append (i == 1999 ? "。" : "字");
        eq (sizes (page ({ wide.str })), "0:2000|0:1000");
        assert (page ({}).pieces ().length == 0);
    });

    Test.add_func ("/translated", () => {
        eq (string.joinv ("|", PageText.translated ("{\"paragraphs\": [\"Pan\", \"y \\\"agua\\\"\"]}", true)), "Pan|y \"agua\"");
        // as it comes
        eq (string.joinv ("|", PageText.translated ("{\"paragraphs\": [\"Pan\", \"y ag", false)), "Pan|y ag");
        eq (string.joinv ("|", PageText.translated ("{\"paragraphs\": [\"Pan\"", false)), "Pan");
        assert (PageText.translated ("{\"para", false).length == 0);
        assert (PageText.translated ("", false).length == 0);
        assert (PageText.translated ("{\"paragraphs\": [\"Pan\", \"y ag", true).length == 0);
        assert (PageText.translated ("{\"paragraphs\": [5]}", true).length == 0);
        assert (PageText.translated ("[]", true).length == 0);
    });

    Test.add_func ("/markup", () => {
        var t = page ({ "# Bread", "One. Two.", "Three" });
        eq (t.markup ({ "Pan & sal", "Uno.", "Dos.", "Tres" }, { 0, 1, 1, 2 }),
            "<b>Pan &amp; sal</b> <a href=\"paragraph:0\">¶1</a>\n\nUno. Dos. <a href=\"paragraph:1\">¶2</a>\n\nTres <a href=\"paragraph:2\">¶3</a>");
        eq (t.markup ({}, {}), "");
    });

    Test.add_func ("/languages", () => {
        assert (Languages.CODES.length == Languages.NAMES.length);
        eq (Languages.CODES[Languages.preferred ({ "pt_BR.UTF-8", "pt_BR", "pt", "C" })], "pt");
        eq (Languages.CODES[Languages.preferred ({ "zh_TW" })], "zh-Hant");
        eq (Languages.CODES[Languages.preferred ({ "zh_CN" })], "zh");
        eq (Languages.CODES[Languages.preferred ({ "C" })], "en");
        eq (Languages.CODES[Languages.preferred ({ "eo", "sv_SE", "en" })], "sv");
        // the helper writes in the same ones
        string helper;
        try { FileUtils.get_contents (Path.build_filename (Environment.get_variable ("TREE"), "apps/models/helper.py"), out helper); } catch (Error e) { error (e.message); }
        int from = helper.index_of ("LANGUAGES = {"), to = helper.index_of ("}", from), n = 0;
        var list = helper.substring (from, to - from);
        foreach (var code in Languages.CODES) if (list.contains ("\"%s\": ".printf (code))) n++; else error ("the helper has no %s", code);
        assert (list.split ("\": ").length - 1 == n);
    });

    return Test.run ();
}
