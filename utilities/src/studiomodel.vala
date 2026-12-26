// SPDX-License-Identifier: GPL-3.0-or-later
// Studio's model: which files are the office suite's (Writer's documents, Sheets' spreadsheets, Slides'
// presentations), and the recent ones from the shell's settings when the shell can't be asked.
namespace Utility {

public const string[] OFFICE_EXTENSIONS = { ".cbdoc", ".odt", ".docx", ".txt", ".md", ".html", ".htm", ".xlsx", ".ods", ".csv", ".tsv", ".cbslides", ".rsslides", ".odp", ".pptx" };

private string office_ext (string path) {
    var name = Path.get_basename (path);
    int dot = name.last_index_of_char ('.');
    return dot > 0 ? name.substring (dot).down () : "";
}

public bool office_file (string path) {
    var x = office_ext (path);
    foreach (var e in OFFICE_EXTENSIONS) if (e == x) return true;
    return false;
}

/// The office app a file opens in: "writer", "sheets" or "slides".
public string office_app (string path) {
    switch (office_ext (path)) {
    case ".xlsx": case ".ods": case ".csv": case ".tsv": return "sheets";
    case ".cbslides": case ".rsslides": case ".odp": case ".pptx": return "slides";
    default: return "writer";
    }
}

public string office_kind (string path) {
    switch (office_app (path)) {
    case "sheets": return "Spreadsheet";
    case "slides": return "Presentation";
    default: return "Document";
    }
}

/// The recent documents in the shell's settings.json ("RecentFiles") and the old Writer's recent.json: the office
/// suite's, newest first, each once, at most `max`. `exists` leaves out what's gone (the tests pass false).
public string[] recent_from_settings (string settings_json, string? writer_json, int max, bool exists = true) {
    string[] found = {};
    var seen = new GenericSet<string> (str_hash, str_equal);
    string?[] sources = { settings_json, writer_json };
    for (int s = 0; s < sources.length; s++) {
        if (sources[s] == null) continue;
        var p = new Json.Parser ();
        try { p.load_from_file (sources[s]); } catch (Error e) { continue; }
        var root = p.get_root ();
        if (root == null) continue;
        Json.Array? list = null;
        if (s == 0 && root.get_node_type () == Json.NodeType.OBJECT && root.get_object ().has_member ("RecentFiles")
            && root.get_object ().get_member ("RecentFiles").get_node_type () == Json.NodeType.ARRAY)
            list = root.get_object ().get_array_member ("RecentFiles");
        else if (s == 1 && root.get_node_type () == Json.NodeType.ARRAY) list = root.get_array ();
        if (list == null) continue;
        foreach (var n in list.get_elements ()) {
            if (n.get_value_type () != typeof (string)) continue;
            var path = n.get_string ();
            if (path == "" || seen.contains (path) || !office_file (path)) continue;
            if (exists && !FileUtils.test (path, FileTest.EXISTS)) continue;
            seen.add (path);
            found += path;
            if (found.length >= max) return found;
        }
    }
    return found;
}

}
