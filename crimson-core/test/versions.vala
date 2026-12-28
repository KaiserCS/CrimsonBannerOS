// SPDX-License-Identifier: GPL-3.0-or-later
using Crimson.Core;

private int version (string text, int? legacy = null) throws Error {
    var parser = new Json.Parser ();
    parser.load_from_data (text);
    return document_version (parser.get_root ().get_object (), "v", 2, legacy);
}

int main () {
    try {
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
