// SPDX-License-Identifier: GPL-3.0-or-later
// Read-only previews for Planner and Resources. The review describes a private working copy. Only a confirmed
// review of the current document can replace it. Receipts belong to the local document, never to outgoing CSVs.
namespace Exchange {

public const string PLAN_FORMAT = "crimson-planner";
public const int PLAN_VERSION = 1;

/// Planner opens the full document and Resources reads its catalogue. Both
/// must recognise the same files before either can change a working record.
public Json.Object plan_document (string text) throws Crimson.Core.DocumentError {
    var parser = new Json.Parser ();
    try { parser.load_from_data (text, -1); }
    catch (Error e) { throw new Crimson.Core.DocumentError.INVALID_FORMAT ("This isn't a JSON plan file."); }
    var root = parser.get_root ();
    if (root == null || root.get_node_type () != Json.NodeType.OBJECT)
        throw new Crimson.Core.DocumentError.INVALID_FORMAT ("This isn't a Planner plan.");
    var o = root.get_object ();
    // Both the C# and early Vala writers omitted the entire header.
    if (o.has_member ("format") || o.has_member ("version")) {
        if (!o.has_member ("format") || o.get_member ("format").get_value_type () != typeof (string) ||
            o.get_string_member ("format") != PLAN_FORMAT)
            throw new Crimson.Core.DocumentError.INVALID_FORMAT ("This isn't a Planner plan.");
        Crimson.Core.document_version (o, "version", PLAN_VERSION);
    }
    if (!o.has_member ("products") || o.get_member ("products").get_node_type () != Json.NodeType.ARRAY)
        throw new Crimson.Core.DocumentError.INVALID_FORMAT ("The plan needs a product list.");
    return o;
}

/// Keep exactly the text that was checked. Selecting a detached signature explicitly must never fall back to
/// an unsigned import, even if the file disappears between opening the chooser and checking it.
public class ImportFile : Object {
    public string path { get; private set; }
    public string text { get; private set; }
    public string signer { get; private set; default = ""; }

    public ImportFile (string path, string text) {
        this.path = path;
        this.text = text;
    }

    public static async ImportFile load (string selected) throws Error {
        bool detached = selected.down ().has_suffix (".asc");
        var path = detached ? selected.substring (0, selected.length - 4) : selected;
        var file = new ImportFile (path, Crimson.Core.read_text (path));
        string? signature = detached ? selected : null;
        foreach (var suffix in new string[] { ".asc", ".ASC" }) {
            var sidecar = path + suffix;
            if (!FileUtils.test (sidecar, FileTest.EXISTS | FileTest.IS_SYMLINK)) continue;
            if (signature != null && signature != sidecar)
                throw new IOError.INVALID_DATA ("This file has more than one signature beside it. Check which one belongs with it.");
            signature = sidecar;
        }
        if (signature != null) file.signer = yield Signed.verify (file.text, Crimson.Core.read_text (signature));
        return file;
    }
}

/// The suite exchanges one record per line. Embedded quotes are written twice inside a quoted field.
public GenericArray<string> csv_fields (string line, out bool valid = null) {
    var fields = new GenericArray<string> ();
    var sb = new StringBuilder ();
    bool quoted = false, ended = false;
    valid = true;
    for (int i = 0; i < line.length; i++) {
        char c = line[i];
        if (quoted) {
            if (c == '"' && i + 1 < line.length && line[i + 1] == '"') { sb.append_c ('"'); i++; }
            else if (c == '"') { quoted = false; ended = true; }
            else sb.append_c (c);
        } else if (c == ',') {
            fields.add (sb.str);
            sb.truncate (0);
            ended = false;
        } else if (c == '"') {
            if (ended || sb.str.strip () != "") valid = false;
            quoted = true;
        } else {
            if (ended && !c.isspace ()) valid = false;
            sb.append_c (c);
        }
    }
    if (quoted) valid = false;
    fields.add (sb.str);
    return fields;
}

/// Check the layout before choosing a reader. In particular, never guess which of two amounts was intended.
public GenericArray<string> csv_columns (string text) throws Error {
    var names = new GenericArray<string> ();
    var lines = text.replace ("\r\n", "\n").split ("\n");
    for (int i = 0; i < lines.length; i++) {
        if (lines[i].strip () == "" || lines[i].chug ().has_prefix ("#")) continue;
        bool valid;
        var fields = csv_fields (lines[i], out valid);
        if (!valid || lines[i].contains ("\r")) throw new IOError.INVALID_DATA ("Line %d has a broken or misplaced quote or line break.".printf (i + 1));
        if (names.length == 0) {
            foreach (var field in fields) {
                var name = field.strip ().down ();
                if (names.find_with_equal_func (name, str_equal))
                    throw new IOError.INVALID_DATA ("The file has two columns called “%s”.".printf (name));
                names.add (name);
            }
        } else if (fields.length > names.length) {
            throw new IOError.INVALID_DATA ("Line %d has more fields than the heading.".printf (i + 1));
        }
    }
    return names;
}

/// The file identity and the effective figures are separate. A region's file can contain several records, and
/// the same figures can arrive again under another filename or in a different order.
public class ImportRecord : Object {
    public string kind;
    public int version;
    public string source;
    public string signer;
    public string file_hash;
    public string received;
    public string council;
    public int period;
    public string item;
    public string revision;
    public string prior;
}

public class ImportHistory : Object {
    public GenericArray<ImportRecord> entries = new GenericArray<ImportRecord> ();

    // Reports and allocations replace a particular period. A capacity or request update follows the last period.
    public ImportRecord? latest (string kind, string council, int period, string item, string? revision = null) {
        for (int i = entries.length - 1; i >= 0; i--) {
            var e = entries[i];
            if (e.kind != kind || e.council != council || e.item != item) continue;
            if (kind != "Capacity" && kind != "Needs" && e.period != period) continue;
            if (revision == null || e.revision == revision) return e;
        }
        return null;
    }

    public void write (Json.Builder b) {
        if (entries.length == 0) return;
        b.set_member_name ("imports");
        b.begin_array ();
        for (int i = 0; i < entries.length; i++) {
            var e = entries[i];
            b.begin_object ();
            b.set_member_name ("kind"); b.add_string_value (e.kind);
            b.set_member_name ("version"); b.add_int_value (e.version);
            b.set_member_name ("source"); b.add_string_value (e.source);
            b.set_member_name ("signer"); b.add_string_value (e.signer);
            b.set_member_name ("fileHash"); b.add_string_value (e.file_hash);
            b.set_member_name ("received"); b.add_string_value (e.received);
            b.set_member_name ("council"); b.add_string_value (e.council);
            b.set_member_name ("period"); b.add_int_value (e.period);
            b.set_member_name ("item"); b.add_string_value (e.item);
            b.set_member_name ("revision"); b.add_string_value (e.revision);
            b.set_member_name ("prior"); b.add_string_value (e.prior);
            b.end_object ();
        }
        b.end_array ();
    }

    public void read (Json.Object o) throws Error {
        if (!o.has_member ("imports")) return;
        if (o.get_member ("imports").get_node_type () != Json.NodeType.ARRAY)
            throw new IOError.INVALID_DATA ("The import history is not a list.");
        foreach (var node in o.get_array_member ("imports").get_elements ()) {
            if (node.get_node_type () != Json.NodeType.OBJECT)
                throw new IOError.INVALID_DATA ("An entry in the import history is missing.");
            var obj = node.get_object ();
            var e = new ImportRecord ();
            e.kind = obj.get_string_member_with_default ("kind", "");
            e.version = (int) obj.get_int_member_with_default ("version", 0);
            e.source = obj.get_string_member_with_default ("source", "");
            e.signer = obj.get_string_member_with_default ("signer", "");
            e.file_hash = obj.get_string_member_with_default ("fileHash", "");
            e.received = obj.get_string_member_with_default ("received", "");
            e.council = obj.get_string_member_with_default ("council", "");
            e.period = (int) obj.get_int_member_with_default ("period", 0);
            e.item = obj.get_string_member_with_default ("item", "");
            e.revision = obj.get_string_member_with_default ("revision", "");
            e.prior = obj.get_string_member_with_default ("prior", "");
            if (e.kind == "" || !is_ref (e.file_hash) || !is_ref (e.revision) || (e.prior != "" && !is_ref (e.prior)))
                throw new IOError.INVALID_DATA ("An entry in the import history has an invalid reference.");
            entries.add (e);
        }
    }

    public string describe () {
        var text = new StringBuilder ();
        for (int i = entries.length - 1; i >= 0; i--) {
            var e = entries[i];
            text.append_printf ("%s   ·   %s   ·   %s", e.received, e.council, e.kind);
            if (e.version > 0) text.append_printf (" v%d", e.version);
            if (e.period > 0) text.append_printf ("   ·   period %d", e.period);
            if (e.item != "") text.append ("   ·   " + e.item);
            text.append ("\n" + e.source + "   ·   ");
            text.append (e.signer == "" ? "Unsigned" : "Signed by " + Signed.spaced (e.signer));
            text.append ("\nFile SHA-256   " + e.file_hash + "\nRecord   " + e.revision);
            if (e.prior != "") text.append ("\nPrevious   " + e.prior);
            text.append ("\n\n");
        }
        return text.str.strip ();
    }
}

public abstract class ImportReview : Object {
    public string kind { get; protected set; default = ""; }
    public int version { get; protected set; }
    public string source { get; private set; }
    public string signer { get; private set; }
    public int changes { get; protected set; }
    public int duplicates { get; protected set; }
    public int obsolete { get; protected set; }
    public int problems { get; private set; }
    public bool applicable { get { return changes > 0 && problems == 0 && !accepted; } }
    public StringBuilder details = new StringBuilder ();
    private StringBuilder issues = new StringBuilder ();
    private string file_hash;
    private string received;
    private string original;
    private string? destination;
    private string? on_disk;
    private bool accepted;

    protected ImportReview (string snapshot, string path, string text, string signer = "") {
        original = sha256 (snapshot);
        source = Path.get_basename (path);
        this.signer = signer;
        file_hash = sha256 (text);
        received = new DateTime.now_utc ().format_iso8601 ();
    }

    protected void reject (string why) {
        problems++;
        issues.append (why).append_c ('\n');
    }

    /// The in-memory document may still be current when another open window has saved over the file.
    public void watch (string path) throws Error {
        destination = path;
        on_disk = Crimson.Core.WorkingFile.disk_hash (path);
    }

    protected void check_current (string snapshot, string? path) throws Error {
        if (!applicable) throw new IOError.INVALID_DATA ("There are no reviewed changes to apply.");
        if (sha256 (snapshot) != original)
            throw new IOError.BUSY ("The working document changed during review. Review this file again.");
        if (destination != null && (path != destination || on_disk != Crimson.Core.WorkingFile.disk_hash (destination)))
            throw new IOError.BUSY ("The file on disk changed during review. Reopen it and check the changes before importing.");
    }

    protected void finish () { accepted = true; }

    protected void record (ImportHistory history, string council, int period, string item, string revision, string prior = "") {
        var e = new ImportRecord ();
        e.kind = kind; e.version = version; e.source = source; e.signer = signer;
        e.file_hash = file_hash; e.received = received;
        e.council = council; e.period = period; e.item = item; e.revision = revision;
        var last = history.latest (kind, council, period, item);
        e.prior = prior != "" || last == null ? prior : last.revision;
        history.entries.add (e);
        changes++;
    }

    public string summary () {
        string what = version > 0 ? "%s v%d".printf (kind, version) : kind;
        if (problems > 0)
            return "%s   ·   %d problem%s. No changes will be applied.".printf (what, problems, problems == 1 ? "" : "s");
        var result = new StringBuilder (what);
        if (changes > 0) result.append_printf ("   ·   %d change%s", changes, changes == 1 ? "" : "s");
        else result.append ("   ·   No changes");
        if (duplicates > 0) result.append_printf ("   ·   %d duplicate%s", duplicates, duplicates == 1 ? "" : "s");
        if (obsolete > 0) result.append_printf ("   ·   %d older", obsolete);
        return result.str;
    }

    public string body () {
        var b = new StringBuilder (source + "\n");
        if (signer == "") b.append (applicable ? "Unsigned file. Confirm the source before applying any changes." : "Unsigned file.");
        else b.append ("Signature verified   " + Signed.spaced (signer));
        if (problems > 0) b.append ("\n\n" + issues.str.strip ());
        if (details.len > 0) b.append ("\n\n" + details.str.strip ());
        return b.str;
    }
}

}
