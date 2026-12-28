// SPDX-License-Identifier: GPL-3.0-or-later
using Crimson.Core;

private int version (string text, int? legacy = null) throws Error {
    var parser = new Json.Parser ();
    parser.load_from_data (text);
    return document_version (parser.get_root ().get_object (), "v", 2, legacy);
}

private void recent_documents () throws Error {
    var root = DirUtils.make_tmp ("recent-XXXXXX");
    Environment.set_variable ("XDG_CONFIG_HOME", root, true);
    var history = new RecentDocuments ("app", 2, true);
    var first = Path.build_filename (root, " $Δ\n ");
    var second = Path.build_filename (root, "two");
    var third = Path.build_filename (root, "three");
    foreach (var file in new string[] { first, second, third }) save_private (file, "original");
    assert (history.write ("recent.json", "[null, 5, {}, \"relative\"]"));
    assert (!history.has_history ());
    assert (history.write ("recent.json", "{") && history.available ().length == 0);
    assert (history.remember_document (first) && history.remember_document (second));
    assert (history.remember_document (first) && history.last_document () == first);
    var paths = new RecentDocuments ("app").available ();
    assert (paths.length == 2 && paths[0] == first && paths[1] == second);
    assert (history.remember_document (third));
    assert (FileUtils.remove (third) == 0);
    assert (history.available ().length == 1 && history.available ()[0] == first);
    history.enabled = false;
    assert (!history.remember_document (second) && !history.clear_history () && !history.has_history ());
    history.enabled = true;
    assert (history.clear_history () && !history.has_history () && history.last_document () == null);
    assert (read_text (first) == "original" && read_text (second) == "original");
    var dir = Path.build_filename (root, "app");
    foreach (var file in new string[] { first, second, Path.build_filename (dir, "last"),
                                      Path.build_filename (dir, "recent.json") })
        assert (FileUtils.remove (file) == 0);
    assert (DirUtils.remove (dir) == 0 && DirUtils.remove (root) == 0);
}

int main () {
    try {
        recent_documents ();
        var fields = changed_fields ("""{"history":[1,2],"old":true,"same":5}""",
                                     """{"same":5,"history":[1,3],"new":true}""");
        assert (string.joinv (",", fields) == "history,old,new");
        assert (changed_fields ("""{"a":1,"b":2}""", """{ "b":2, "a":1 }""").length == 0);
        try { changed_fields ("[]", "{}"); assert_not_reached (); } catch (DocumentError.INVALID_FORMAT e) {}
        assert (version ("{}", 1) == 1);
        assert (version ("{\"v\":2}", 1) == 2);
        try { version ("{}"); assert_not_reached (); } catch (DocumentError.INVALID_VERSION e) {}
        foreach (var value in new string[] { "0", "-1", "1.5", "null", "true", "\"1\"", "[]", "{}" }) {
            try { version ("{\"v\":" + value + "}", 1); assert_not_reached (); }
            catch (DocumentError.INVALID_VERSION e) {}
        }
        foreach (var value in new string[] { "3", "4294967297" }) {
            try { version ("{\"v\":" + value + "}", 1); assert_not_reached (); }
            catch (DocumentError.NEWER_VERSION e) {}
        }
    } catch (Error e) { error ("%s", e.message); }
    return 0;
}
