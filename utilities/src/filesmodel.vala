// SPDX-License-Identifier: GPL-3.0-or-later
// Files' model, without the window: what a file is (its kind, and its size and dates as Files shows them), folders
// listed and sorted, names that don't clash, paths as crumbs, archives (bsdtar, from libarchive), the Trash (the
// freedesktop.org one that GLib's g_file_trash fills), copying and moving with progress, undoing, searching below a
// folder, renaming many at once, earlier versions of documents, the pinned folders (GTK's bookmarks, so GTK's own
// file choosers show them too) and what Files remembers (~/.config/redstaros/files.json).
namespace Utility {

public enum FileKind { FOLDER, DOCUMENT, SPREADSHEET, PRESENTATION, PDF, PICTURE, AUDIO, VIDEO, ARCHIVE, CODE, TEXT, PROGRAM, OTHER }

/// The groups the buttons above the files narrow them to.
public enum KindGroup { ALL, FOLDERS, DOCUMENTS, PICTURES, AUDIO, VIDEOS, ARCHIVES, OTHER, TAGGED }

public const int KIND_GROUPS = 9;

private const string[] MULTI_EXT = { ".tar.gz", ".tar.xz", ".tar.bz2", ".tar.zst", ".tar.lz", ".tar.lzma" };
private const string[] ARCHIVE_EXT = { ".zip", ".tar", ".tgz", ".txz", ".tbz2", ".tbz", ".tzst", ".7z", ".rar", ".jar", ".cbz", ".cbr" };

/// The file that typing `typed` jumps to: the first whose name begins with it, from `at` on and round to the start.
/// The same letter again and again goes through the names that begin with it.
public uint jump_to (ListModel files, string typed, uint at) {
    uint n = files.get_n_items ();
    if (n == 0 || typed == "") return uint.MAX;
    var want = typed.casefold ();
    unichar first = want.get_char (0);
    bool same = true;
    int i = 0;
    unichar c;
    while (want.get_next_char (ref i, out c)) if (c != first) same = false;
    if (at >= n) at = 0;
    for (uint k = 0; k < n; k++) {
        uint p = (at + k) % n;
        if (((Entry) files.get_item (p)).name.casefold ().has_prefix (want)) return p;
    }
    if (!same || want.char_count () == 1) return uint.MAX;
    var letter = first.to_string ();
    for (uint k = 1; k <= n; k++) {
        uint p = (at + k) % n;
        if (((Entry) files.get_item (p)).name.casefold ().has_prefix (letter)) return p;
    }
    return uint.MAX;
}

/// Something at the path, a broken link included.
public bool exists (string path) {
    return FileUtils.test (path, FileTest.EXISTS | FileTest.IS_SYMLINK);
}

/// "Budget 2027.ods" → "Budget 2027" and ".ods"; "photos.tar.gz" → "photos" and ".tar.gz"; ".bashrc" has no extension.
public void split_name (string name, out string stem, out string ext) {
    var lower = name.down ();
    foreach (var m in MULTI_EXT) {
        if (lower.has_suffix (m) && name.length > m.length) {
            stem = name.substring (0, name.length - m.length);
            ext = name.substring (name.length - m.length);
            return;
        }
    }
    int dot = name.last_index_of_char ('.');
    if (dot > 0) { stem = name.substring (0, dot); ext = name.substring (dot); }
    else { stem = name; ext = ""; }
}

public bool is_archive (string name) {
    var n = name.down ();
    foreach (var e in MULTI_EXT) if (n.has_suffix (e)) return true;
    foreach (var e in ARCHIVE_EXT) if (n.has_suffix (e)) return true;
    return false;
}

/// "photos.tar.gz" → "photos".
public string archive_base (string name) {
    var n = name.down ();
    foreach (var e in MULTI_EXT) if (n.has_suffix (e)) return name.substring (0, name.length - e.length);
    foreach (var e in ARCHIVE_EXT) if (n.has_suffix (e)) return name.substring (0, name.length - e.length);
    string s, x;
    split_name (name, out s, out x);
    return s;
}

public FileKind kind_of (string name, bool is_dir, string? content_type = null) {
    if (is_dir) return FileKind.FOLDER;
    if (is_archive (name)) return FileKind.ARCHIVE;
    int dot = name.last_index_of_char ('.');
    var x = dot > 0 ? name.substring (dot + 1).down () : "";
    switch (x) {
    case "odt": case "doc": case "docx": case "rtf": case "fodt": case "epub": case "pages": case "abw": case "cbdoc":
        return FileKind.DOCUMENT;
    case "ods": case "xls": case "xlsx": case "csv": case "tsv": case "fods":
        return FileKind.SPREADSHEET;
    case "odp": case "ppt": case "pptx": case "fodp": case "key": case "rsslides":
        return FileKind.PRESENTATION;
    case "pdf":
        return FileKind.PDF;
    case "png": case "jpg": case "jpeg": case "gif": case "bmp": case "webp": case "svg": case "tif": case "tiff":
    case "heic": case "avif": case "ico": case "xcf": case "kra": case "ora": case "jxl":
        return FileKind.PICTURE;
    case "mp3": case "ogg": case "oga": case "opus": case "flac": case "wav": case "m4a": case "aac": case "wma":
    case "mid": case "midi":
        return FileKind.AUDIO;
    case "mp4": case "mkv": case "webm": case "avi": case "mov": case "ogv": case "m4v": case "wmv": case "mpg": case "mpeg":
        return FileKind.VIDEO;
    case "c": case "h": case "vala": case "vapi": case "cs": case "py": case "js": case "ts": case "rs": case "go":
    case "java": case "sh": case "json": case "xml": case "html": case "htm": case "css": case "toml": case "yaml":
    case "yml": case "ini": case "cpp": case "hpp": case "cc": case "rb": case "pl": case "lua": case "sql": case "axaml":
        return FileKind.CODE;
    case "txt": case "md": case "log": case "nfo": case "rst": case "tex":
        return FileKind.TEXT;
    case "appimage": case "run": case "exe": case "desktop": case "flatpakref":
        return FileKind.PROGRAM;
    default:
        break;
    }
    if (content_type != null) {
        if (content_type.has_prefix ("image/")) return FileKind.PICTURE;
        if (content_type.has_prefix ("audio/")) return FileKind.AUDIO;
        if (content_type.has_prefix ("video/")) return FileKind.VIDEO;
        if (content_type.has_prefix ("text/")) return FileKind.TEXT;
        if (content_type == "application/x-executable" || content_type == "application/x-pie-executable") return FileKind.PROGRAM;
    }
    return FileKind.OTHER;
}

public string kind_name (FileKind k) {
    switch (k) {
    case FileKind.FOLDER: return "Folder";
    case FileKind.DOCUMENT: return "Document";
    case FileKind.SPREADSHEET: return "Spreadsheet";
    case FileKind.PRESENTATION: return "Presentation";
    case FileKind.PDF: return "PDF";
    case FileKind.PICTURE: return "Picture";
    case FileKind.AUDIO: return "Audio";
    case FileKind.VIDEO: return "Video";
    case FileKind.ARCHIVE: return "Archive";
    case FileKind.CODE: return "Code";
    case FileKind.TEXT: return "Text";
    case FileKind.PROGRAM: return "Program";
    default: return "File";
    }
}

public KindGroup group_of (FileKind k) {
    switch (k) {
    case FileKind.FOLDER: return KindGroup.FOLDERS;
    case FileKind.DOCUMENT: case FileKind.SPREADSHEET: case FileKind.PRESENTATION: case FileKind.PDF: case FileKind.TEXT:
        return KindGroup.DOCUMENTS;
    case FileKind.PICTURE: return KindGroup.PICTURES;
    case FileKind.AUDIO: return KindGroup.AUDIO;
    case FileKind.VIDEO: return KindGroup.VIDEOS;
    case FileKind.ARCHIVE: return KindGroup.ARCHIVES;
    default: return KindGroup.OTHER;
    }
}

public string group_name (KindGroup g) {
    switch (g) {
    case KindGroup.FOLDERS: return "Folders";
    case KindGroup.DOCUMENTS: return "Documents";
    case KindGroup.PICTURES: return "Pictures";
    case KindGroup.AUDIO: return "Audio";
    case KindGroup.VIDEOS: return "Videos";
    case KindGroup.ARCHIVES: return "Archives";
    case KindGroup.OTHER: return "Other";
    case KindGroup.TAGGED: return "Tagged";
    default: return "All";
    }
}

/// The picture a kind is drawn with (a symbolic icon in the text's colour: kinds differ by shape, DESIGN.md).
public string kind_icon (FileKind k) {
    switch (k) {
    case FileKind.FOLDER: return "folder-symbolic";
    case FileKind.DOCUMENT: case FileKind.PDF: return "x-office-document-symbolic";
    case FileKind.SPREADSHEET: return "x-office-spreadsheet-symbolic";
    case FileKind.PRESENTATION: return "x-office-presentation-symbolic";
    case FileKind.PICTURE: return "image-x-generic-symbolic";
    case FileKind.AUDIO: return "audio-x-generic-symbolic";
    case FileKind.VIDEO: return "video-x-generic-symbolic";
    case FileKind.ARCHIVE: return "package-x-generic-symbolic";
    case FileKind.CODE: return "text-x-script-symbolic";
    case FileKind.PROGRAM: return "application-x-executable-symbolic";
    default: return "text-x-generic-symbolic";
    }
}

/// How bright a colour looks, 0 to 1 (WCAG's relative luminance), from its red, green and blue, 0 to 1.
private double luminance (double[] rgb) {
    double[] l = {};
    foreach (var c in rgb) l += c <= 0.04045 ? c / 12.92 : Math.pow ((c + 0.055) / 1.055, 2.4);
    return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2];
}

/// An accent, #RRGGBB, as lit digits on the display's black glass: its hue at full brightness, then paler until it
/// reads at 4.5:1. Null for what isn't such a colour.
public string? lit_digits (string accent) {
    uint64 v = 0;
    if (accent.length != 7 || accent[0] != '#' || !uint64.try_parse (accent.substring (1), out v, null, 16)) return null;
    double[] rgb = { ((v >> 16) & 255) / 255.0, ((v >> 8) & 255) / 255.0, (v & 255) / 255.0 };
    double most = double.max (rgb[0], double.max (rgb[1], rgb[2]));
    for (int i = 0; i < 3; i++) rgb[i] = most > 0 ? rgb[i] / most * 0.94 : 0.94;
    double glass = luminance ({ 12 / 255.0, 12 / 255.0, 14 / 255.0 });     // lcd_glass, #0C0C0E
    while ((luminance (rgb) + 0.05) / (glass + 0.05) < 4.6) for (int i = 0; i < 3; i++) rgb[i] += (1 - rgb[i]) * 0.05;
    return "#%02X%02X%02X".printf ((uint) Math.round (rgb[0] * 255), (uint) Math.round (rgb[1] * 255), (uint) Math.round (rgb[2] * 255));
}

/// The full picture of a folder shown large, as on the desktop, first choice first: the usual folders have their own
/// mark. The line icon is for an icon theme that has no pictures.
public string[] folder_pictures (string path, string home) {
    if (path == home) return { "user-home", "folder", "folder-symbolic" };
    UserDirectory[] dirs = { UserDirectory.DOCUMENTS, UserDirectory.DOWNLOAD, UserDirectory.PICTURES, UserDirectory.MUSIC, UserDirectory.VIDEOS };
    string[] names = { "Documents", "Downloads", "Pictures", "Music", "Videos" };
    string[] icons = { "folder-documents", "folder-download", "folder-pictures", "folder-music", "folder-videos" };
    for (int i = 0; i < dirs.length; i++) {
        if (path == Path.build_filename (home, names[i]) || path == Environment.get_user_special_dir (dirs[i])) return { icons[i], "folder", "folder-symbolic" };
    }
    return { "folder", "folder-symbolic" };
}

public string kind_class (FileKind k) {
    switch (k) {
    case FileKind.FOLDER: return "k-folder";
    case FileKind.DOCUMENT: case FileKind.TEXT: return "k-doc";
    case FileKind.SPREADSHEET: return "k-sheet";
    case FileKind.PRESENTATION: return "k-slides";
    case FileKind.PDF: return "k-pdf";
    case FileKind.PICTURE: return "k-picture";
    case FileKind.AUDIO: return "k-audio";
    case FileKind.VIDEO: return "k-video";
    case FileKind.CODE: return "k-code";
    default: return "k-other";
    }
}

// ── sizes and dates, as Files shows them ──

/// 512 B, 84 KB, 2.4 MB (in 1024s, a figure after the point only when it isn't 0).
public string file_size_text (int64 bytes) {
    string[] units = { "B", "KB", "MB", "GB", "TB" };
    double v = bytes;
    int i = 0;
    while (v >= 1024 && i < units.length - 1) { v /= 1024; i++; }
    if (i == 0) return bytes.to_string () + " B";
    int64 tenths = (int64) Math.round (v * 10);
    if (tenths % 10 == 0) return "%s %s".printf ((tenths / 10).to_string (), units[i]);
    return "%s.%s %s".printf ((tenths / 10).to_string (), (tenths % 10).to_string (), units[i]);
}

public string items_text (int n) {
    return n == 1 ? "1 item" : "%d items".printf (n);
}

/// Today 10:41, Yesterday 17:20, Thu 26 Nov (this week), 14 Jan (this year), 14 Jan 2025.
public string when_text (int64 seconds, DateTime? now = null) {
    if (seconds <= 0) return "";
    var n = now ?? new DateTime.now_local ();
    var t = new DateTime.from_unix_local (seconds);
    var dn = new DateTime.local (n.get_year (), n.get_month (), n.get_day_of_month (), 0, 0, 0);
    var dt = new DateTime.local (t.get_year (), t.get_month (), t.get_day_of_month (), 0, 0, 0);
    int64 days = (int64) Math.round ((double) dn.difference (dt) / TimeSpan.DAY);
    if (days == 0) return "Today " + t.format ("%H:%M");
    if (days == 1) return "Yesterday " + t.format ("%H:%M");
    if (days > 1 && days < 7) return t.format ("%a %-d %b");
    if (t.get_year () == n.get_year ()) return t.format ("%-d %b");
    return t.format ("%-d %b %Y");
}

/// "1:05" left, "0:41"; hours when it's that long.
public string left_text (int seconds) {
    if (seconds < 0) return "–";
    if (seconds >= 3600) return "%d:%02d:%02d".printf (seconds / 3600, (seconds / 60) % 60, seconds % 60);
    return "%d:%02d".printf (seconds / 60, seconds % 60);
}

// ── a file ──

/// One file or folder as Files lists it.
public class Entry : Object {
    public string name = "";              // as shown
    public string path = "";
    public bool is_dir;
    public bool is_link;
    public bool hidden;
    public int64 size = -1;                // bytes; -1 for a folder
    public int items = -1;                 // a folder's items, once counted
    public int64 modified;                 // unix seconds (the Trash's: when it was deleted)
    public string? content_type;
    public FileKind kind;
    public string sort_key = "";
    public bool writable = true;
    public string? place;                  // the Trash's: where it was; a search's: the folder it's in
    public string? trash_name;             // the Trash's: the file itself, in the Trash of the drive it was on
    public Object? thumb;                  // its picture, once one is made (a Gdk.Texture)
    public signal void changed ();

    public Entry (string path, string name, bool is_dir) {
        this.path = path;
        this.name = name;
        this.is_dir = is_dir;
        kind = kind_of (name, is_dir);
        sort_key = name.casefold ().collate_key_for_filename ();
        hidden = name.has_prefix (".") || name.has_suffix ("~");
    }

    public static Entry for_path (string path) {
        var name = Path.get_basename (path);
        var e = new Entry (path, name, FileUtils.test (path, FileTest.IS_DIR));
        try {
            var info = File.new_for_path (path).query_info (LIST_ATTRS, FileQueryInfoFlags.NONE);
            e = entry_from_info (Path.get_dirname (path), info);
        } catch (Error err) { }
        return e;
    }
}

public const string LIST_ATTRS = "standard::name,standard::display-name,standard::type,standard::size,standard::content-type," +
    "standard::fast-content-type,standard::is-hidden,standard::is-backup,standard::is-symlink,time::modified,access::can-write";

public Entry entry_from_info (string dir, FileInfo info) {
    var raw = info.get_name ();
    bool d = info.get_file_type () == FileType.DIRECTORY;
    var shown = info.get_display_name () ?? raw;
    var e = new Entry (Path.build_filename (dir, raw), shown, d);
    e.is_link = info.get_is_symlink ();
    e.hidden = info.get_is_hidden () || info.get_is_backup () || shown.has_prefix (".");
    e.size = d ? -1 : info.get_size ();
    var t = info.get_modification_date_time ();
    e.modified = t != null ? t.to_unix () : 0;
    e.content_type = info.get_content_type () ?? info.get_attribute_string (FileAttribute.STANDARD_FAST_CONTENT_TYPE);
    e.kind = kind_of (shown, d, e.content_type);
    if (info.has_attribute (FileAttribute.ACCESS_CAN_WRITE)) e.writable = info.get_attribute_boolean (FileAttribute.ACCESS_CAN_WRITE);
    return e;
}

/// A folder's files, unsorted.
public async GenericArray<Entry> list_folder (string dir, Cancellable? cancel = null) throws Error {
    var all = new GenericArray<Entry> ();
    var en = yield File.new_for_path (dir).enumerate_children_async (LIST_ATTRS, FileQueryInfoFlags.NONE, Priority.DEFAULT, cancel);
    while (true) {
        var batch = yield en.next_files_async (200, Priority.DEFAULT, cancel);
        if (batch == null) break;
        foreach (var info in batch) all.add (entry_from_info (dir, info));
    }
    return all;
}

/// Whether two readings of the same file show the same.
public bool same_entry (Entry a, Entry b) {
    return a.path == b.path && a.name == b.name && a.is_dir == b.is_dir && a.is_link == b.is_link && a.hidden == b.hidden &&
        a.size == b.size && a.modified == b.modified && a.writable == b.writable && a.content_type == b.content_type && a.place == b.place;
}

/// Brings a list of entries up to date by changing only what's different, so the view on it keeps its place. In the
/// order of `now` when `in_order`; otherwise what's new goes last (for a list that's sorted on top).
public void update_entries (GLib.ListStore list, GenericArray<Entry> now, bool in_order) {
    if (in_order) {
        int had = (int) list.get_n_items (), start = 0, end = 0;
        while (start < had && start < now.length && same_entry ((Entry) list.get_item (start), now[start])) start++;
        while (end < had - start && end < now.length - start && same_entry ((Entry) list.get_item (had - 1 - end), now[now.length - 1 - end])) end++;
        var middle = new Object[now.length - start - end];
        for (int i = 0; i < middle.length; i++) middle[i] = now[start + i];
        if (middle.length > 0 || had - start - end > 0) list.splice (start, had - start - end, middle);
        return;
    }
    var by_path = new HashTable<string, Entry> (str_hash, str_equal);
    foreach (var e in now) by_path.insert (e.path, e);
    var kept = new GenericSet<string> (str_hash, str_equal);
    for (int i = (int) list.get_n_items () - 1; i >= 0; i--) {
        var old = (Entry) list.get_item (i);
        var e = by_path.lookup (old.path);
        if (e != null && same_entry (old, e)) { kept.add (old.path); continue; }
        // gone or changed, with any beside it
        int first = i;
        while (first > 0) {
            var before = (Entry) list.get_item (first - 1);
            var b = by_path.lookup (before.path);
            if (b != null && same_entry (before, b)) break;
            first--;
        }
        list.splice (first, i - first + 1, new Object[0]);
        i = first;
    }
    Object[] added = {};
    foreach (var e in now) if (!kept.contains (e.path)) added += e;
    if (added.length > 0) list.splice (list.get_n_items (), 0, added);
}

/// How many things a folder holds (hidden ones not counted unless asked).
public async int count_items (string dir, bool hidden, Cancellable? cancel = null) {
    int n = 0;
    try {
        var en = yield File.new_for_path (dir).enumerate_children_async ("standard::name,standard::is-hidden", FileQueryInfoFlags.NONE, Priority.LOW, cancel);
        while (n < 100000) {
            var batch = yield en.next_files_async (200, Priority.LOW, cancel);
            if (batch == null) break;
            foreach (var info in batch) if (hidden || !(info.get_is_hidden () || info.get_name ().has_prefix ("."))) n++;
        }
    } catch (Error e) { return -1; }
    return n;
}

/// How much a file or a folder and everything in it takes, in bytes.
public async int64 size_of (File f, Cancellable? cancel = null) throws Error {
    var info = yield f.query_info_async ("standard::type,standard::size", FileQueryInfoFlags.NOFOLLOW_SYMLINKS, Priority.LOW, cancel);
    if (info.get_file_type () != FileType.DIRECTORY) return info.get_size ();
    int64 total = 0;
    // the folder's names read first and the folder closed, then each child counted: only one folder is open at a
    // time however deep it goes
    var names = new GenericArray<string> ();
    var en = yield f.enumerate_children_async ("standard::name", FileQueryInfoFlags.NOFOLLOW_SYMLINKS, Priority.LOW, cancel);
    Error? failed = null;
    try {
        while (true) {
            var batch = yield en.next_files_async (200, Priority.LOW, cancel);
            if (batch == null) break;
            foreach (var i in batch) names.add (i.get_name ());
        }
    } catch (Error e) { failed = e.copy (); }
    try { yield en.close_async (Priority.LOW, null); } catch (Error e) { }
    if (failed != null) throw failed.copy ();
    foreach (var n in names) {
        try { total += yield size_of (f.get_child (n), cancel); }
        catch (IOError.CANCELLED e) { throw e; }
        catch (Error e) { }
    }
    return total;
}

/// Files newer than `since` (unix seconds) in a folder: the "new" by Downloads.
public async int count_newer (string dir, int64 since) {
    int n = 0;
    try {
        var list = yield list_folder (dir);
        foreach (var e in list) if (!e.hidden && e.modified > since) n++;
    } catch (Error err) { }
    return n;
}

public enum SortBy { NAME, KIND, SIZE, MODIFIED }

public string sort_id (SortBy s) {
    switch (s) {
    case SortBy.KIND: return "kind";
    case SortBy.SIZE: return "size";
    case SortBy.MODIFIED: return "modified";
    default: return "name";
    }
}

public SortBy sort_from_id (string id) {
    switch (id) {
    case "kind": return SortBy.KIND;
    case "size": return SortBy.SIZE;
    case "modified": return SortBy.MODIFIED;
    default: return SortBy.NAME;
    }
}

/// Folders before files, whatever the order.
public int folders_first (Entry a, Entry b) {
    return a.is_dir == b.is_dir ? 0 : (a.is_dir ? -1 : 1);
}

/// By name as people read them (2 before 10), else by kind, size or date, then name.
public int compare_entries (Entry a, Entry b, SortBy by) {
    int r = 0;
    switch (by) {
    case SortBy.KIND: r = strcmp (kind_name (a.kind), kind_name (b.kind)); break;
    case SortBy.SIZE:
        if (a.is_dir && b.is_dir) r = a.items - b.items;
        else r = a.size < b.size ? -1 : (a.size > b.size ? 1 : 0);
        break;
    case SortBy.MODIFIED: r = a.modified < b.modified ? -1 : (a.modified > b.modified ? 1 : 0); break;
    default: break;
    }
    if (r == 0) r = strcmp (a.sort_key, b.sort_key);
    return r;
}

/// A name nothing in `dir` has: the name itself, else "stem (copy).ext", "stem (copy 2).ext" (a copy), or "Name 2",
/// "Name 3" (something new).
public string free_name (string dir, string name, bool copy = true) {
    if (!exists (Path.build_filename (dir, name))) return name;
    string stem, ext;
    if (FileUtils.test (Path.build_filename (dir, name), FileTest.IS_DIR)) { stem = name; ext = ""; }
    else split_name (name, out stem, out ext);
    int i = copy ? 1 : 2;
    while (true) {
        string c = copy ? "%s (copy%s)%s".printf (stem, i > 1 ? " %d".printf (i) : "", ext) : "%s %d%s".printf (stem, i, ext);
        if (!exists (Path.build_filename (dir, c))) return c;
        i++;
    }
}

/// A part of a path, as the path bar shows it.
public class Crumb {
    public string label;
    public string path;
    public Crumb (string label, string path) { this.label = label; this.path = path; }
}

/// /home/ana/Documents/Committee → Home, Documents, Committee; /etc/pacman.d → This computer, etc, pacman.d.
public GenericArray<Crumb> crumbs (string path, string home) {
    var list = new GenericArray<Crumb> ();
    string rest;
    if (path == home || path.has_prefix (home + "/")) { list.add (new Crumb ("Home", home)); rest = path.substring (home.length); }
    else { list.add (new Crumb ("This computer", "/")); rest = path; }
    var at = list[0].path;
    foreach (var part in rest.split ("/")) {
        if (part == "") continue;
        at = at == "/" ? "/" + part : at + "/" + part;
        list.add (new Crumb (part, at));
    }
    return list;
}

/// "Home › Documents › Committee".
public string place_text (string path, string home) {
    var parts = crumbs (path, home);
    var b = new StringBuilder ();
    for (int i = 0; i < parts.length; i++) {
        if (i > 0) b.append (" › ");
        b.append (parts[i].label);
    }
    return b.str;
}

/// All of the words, in any case, somewhere in the name.
public bool name_matches (string name, string[] words) {
    var n = name.casefold ();
    foreach (var w in words) if (w != "" && !n.contains (w)) return false;
    return true;
}

public string[] search_words (string query) {
    string[] words = {};
    foreach (var w in query.casefold ().split_set (" \t")) if (w != "") words += w;
    return words;
}

public enum SearchAge { ANY, TODAY, WEEK, MONTH, YEAR }
public enum SearchSize { ANY, SMALL, MEDIUM, LARGE }

/// When files found by a search were changed, and how big they are. Folders have no size, so asking for one leaves
/// them out.
public class SearchLimits {
    public SearchAge age = SearchAge.ANY;
    public SearchSize size = SearchSize.ANY;

    public bool any { get { return age == SearchAge.ANY && size == SearchSize.ANY; } }

    /// The time files must have been changed since; 0 for any.
    public int64 since (DateTime now) {
        var today = new DateTime.local (now.get_year (), now.get_month (), now.get_day_of_month (), 0, 0, 0);
        switch (age) {
        case SearchAge.TODAY: return today.to_unix ();
        case SearchAge.WEEK: return today.add_days (-7).to_unix ();
        case SearchAge.MONTH: return today.add_months (-1).to_unix ();
        case SearchAge.YEAR: return today.add_years (-1).to_unix ();
        default: return 0;
        }
    }

    public bool allow (Entry e, DateTime? now = null) {
        if (age != SearchAge.ANY && e.modified < since (now ?? new DateTime.now_local ())) return false;
        const int64 MB = 1000 * 1000;
        switch (size) {
        case SearchSize.SMALL: return !e.is_dir && e.size < MB;
        case SearchSize.MEDIUM: return !e.is_dir && e.size >= MB && e.size <= 100 * MB;
        case SearchSize.LARGE: return !e.is_dir && e.size > 100 * MB;
        default: return true;
        }
    }
}

/// What's called `query` below `root`, nearest first (its own files before its folders' files), at most `max`.
public async GenericArray<Entry> search_below (string root, string query, bool hidden, int max, Cancellable? cancel, SearchLimits? limits = null) throws Error {
    var words = search_words (query);
    var found = new GenericArray<Entry> ();
    var queue = new Queue<string> ();
    queue.push_tail (root);
    int dirs = 0;
    while (!queue.is_empty () && found.length < max && dirs < 20000) {
        var dir = queue.pop_head ();
        dirs++;
        GenericArray<Entry> list;
        try { list = yield list_folder (dir, cancel); }
        catch (IOError.CANCELLED err) { throw err; }
        catch (Error err) { continue; }
        list.sort_with_data ((a, b) => compare_entries (a, b, SortBy.NAME));
        foreach (var e in list) {
            if (e.hidden && !hidden) continue;
            if (name_matches (e.name, words) && (limits == null || limits.allow (e))) { e.place = dir; found.add (e); if (found.length >= max) break; }
            if (e.is_dir && !e.is_link) queue.push_tail (e.path);
        }
    }
    return found;
}

// ── programs Files runs ──

public string? which (string program) { return Environment.find_program_in_path (program); }

/// Runs a program to its end; what it said when it failed, as the error.
public async void run_tool (string[] argv, string? cwd, Cancellable? cancel) throws Error {
    var l = new SubprocessLauncher (SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_PIPE);
    if (cwd != null) l.set_cwd (cwd);
    var p = l.spawnv (argv);
    string? outs, errs;
    yield p.communicate_utf8_async (null, cancel, out outs, out errs);
    if (!p.get_if_exited () || p.get_exit_status () != 0) {
        var said = (errs ?? "").strip ();
        var lines = said.split ("\n");
        throw new IOError.FAILED (lines.length > 0 && lines[lines.length - 1] != "" ? lines[lines.length - 1] : "%s stopped with an error".printf (Path.get_basename (argv[0])));
    }
}

// ── archives ──

/// What unpacks an archive into `dest`: bsdtar (libarchive) for every kind, else tar, unzip, 7z or unrar. bsdtar and
/// tar strip leading slashes and refuse "..", so nothing lands outside `dest`.
public string[]? extract_argv (string archive, string dest) {
    var n = archive.down ();
    var bsd = which ("bsdtar");
    if (bsd != null) return { bsd, "-xf", archive, "-C", dest };
    if (n.has_suffix (".zip") || n.has_suffix (".jar") || n.has_suffix (".cbz")) {
        var u = which ("unzip");
        if (u != null) return { u, "-q", "-n", archive, "-d", dest };
    } else if (n.has_suffix (".7z")) {
        var s = which ("7z") ?? which ("7za") ?? which ("7zz");
        if (s != null) return { s, "x", "-y", "-o" + dest, archive };
    } else if (n.has_suffix (".rar") || n.has_suffix (".cbr")) {
        var r = which ("unrar");
        if (r != null) return { r, "x", "-o-", "-y", archive, dest + "/" };
    } else {
        var t = which ("tar");
        if (t != null) return { t, "-xf", archive, "-C", dest, "--no-same-owner" };
    }
    return null;
}

public string archive_missing (string archive) {
    return "Unpacking “%s” needs bsdtar (Arch's libarchive package).".printf (Path.get_basename (archive));
}

/// The formats Files packs into.
public const string[] PACK_FORMATS = { ".zip", ".tar.gz", ".tar.xz", ".7z" };

/// What packs `names` (in `dir`) into `target`: bsdtar picks the format from the name.
public string[]? compress_argv (string dir, string[] names, string target) {
    string[] argv = {};
    var bsd = which ("bsdtar");
    if (bsd != null) argv = { bsd, "-a", "-cf", target, "-C", dir };
    else if (target.has_suffix (".zip") && which ("zip") != null) argv = { which ("zip"), "-qr", target };
    else if (target.has_suffix (".tar.gz") || target.has_suffix (".tar.xz")) {
        var t = which ("tar");
        if (t == null) return null;
        argv = { t, "-caf", target, "-C", dir };
    } else return null;
    foreach (var n in names) argv += "./" + n;
    return argv;
}

// Keep the archiver away from the final name until it succeeds.
public async void pack_new (string dir, string[] names, string target) throws Error {
    var staging = File.new_for_path (dir).get_child (".packing-" + Uuid.string_random ());
    var result = staging.get_child (Path.get_basename (target));
    var argv = compress_argv (dir, names, result.get_path ());
    if (argv == null) throw new IOError.NOT_SUPPORTED ("Compressing needs bsdtar (Arch's libarchive package).");
    staging.make_directory ();
    try {
        yield run_tool (argv, dir, null);
        result.move (File.new_for_path (target), FileCopyFlags.NO_FALLBACK_FOR_MOVE);
    } finally {
        FileUtils.remove (result.get_path ());
        DirUtils.remove (staging.get_path ());
    }
}

/// Unpacks an archive into the folder `into`: one thing inside lands as it is, several get a folder named after the
/// archive. What was made.
public async string extract (string archive, string into, Cancellable? cancel = null) throws Error {
    var tmp = Path.build_filename (into, free_name (into, ".%s-unpacking".printf (archive_base (Path.get_basename (archive))), false));
    File.new_for_path (tmp).make_directory ();
    var argv = extract_argv (archive, tmp);
    if (argv == null) { DirUtils.remove (tmp); throw new IOError.NOT_SUPPORTED (archive_missing (archive)); }
    try { yield run_tool (argv, null, cancel); }
    catch (Error e) {
        try { yield delete_tree (File.new_for_path (tmp), null); } catch (Error e2) { }
        throw e;
    }
    var inside = yield list_folder (tmp, cancel);
    string made;
    if (inside.length == 1) {
        made = Path.build_filename (into, free_name (into, Path.get_basename (inside[0].path), false));
        File.new_for_path (inside[0].path).move (File.new_for_path (made), FileCopyFlags.NOFOLLOW_SYMLINKS);
        DirUtils.remove (tmp);
    } else {
        made = Path.build_filename (into, free_name (into, archive_base (Path.get_basename (archive)), false));
        File.new_for_path (tmp).move (File.new_for_path (made), FileCopyFlags.NOFOLLOW_SYMLINKS);
    }
    return made;
}

/// Where archives are unpacked to look inside (~/.cache/redstaros/archives).
public string archives_cache () { return Path.build_filename (Environment.get_user_cache_dir (), "redstaros", "archives"); }

/// Unpacks an archive once to look inside it (again only when it has changed); the folder.
public async string browse_archive (string archive, Cancellable? cancel = null) throws Error {
    var info = File.new_for_path (archive).query_info ("time::modified,standard::size", FileQueryInfoFlags.NONE);
    var t = info.get_modification_date_time ();
    var key = Checksum.compute_for_string (ChecksumType.MD5, "%s:%s:%s".printf (archive, t != null ? t.to_unix ().to_string () : "0", info.get_size ().to_string ()));
    var root = archives_cache ();
    var dir = Path.build_filename (root, key);
    if (FileUtils.test (dir, FileTest.IS_DIR)) return dir;
    DirUtils.create_with_parents (root, 0700);
    var tmp = dir + ".part";
    if (exists (tmp)) { try { yield delete_tree (File.new_for_path (tmp), null); } catch (Error e) { } }
    DirUtils.create_with_parents (tmp, 0700);
    var argv = extract_argv (archive, tmp);
    if (argv == null) throw new IOError.NOT_SUPPORTED (archive_missing (archive));
    yield run_tool (argv, null, cancel);
    FileUtils.set_contents (dir + ".source", archive);
    FileUtils.rename (tmp, dir);
    return dir;
}

/// The archive a folder in the archives' cache was unpacked from, and that folder; null outside it.
public string? archive_source (string path, out string? top) {
    top = null;
    var root = archives_cache () + "/";
    if (!path.has_prefix (root)) return null;
    var rest = path.substring (root.length);
    int slash = rest.index_of_char ('/');
    var key = slash < 0 ? rest : rest.substring (0, slash);
    top = root + key;
    string text;
    try { FileUtils.get_contents (top + ".source", out text); } catch (Error e) { return null; }
    return text.strip ();
}

// ── the Trash ──

/// The samples' own Trash, instead of the person's.
public string? trash_override = null;

public string trash_home () { return trash_override ?? Path.build_filename (Environment.get_user_data_dir (), "Trash"); }

/// The drives' own Trash folders, for the tests.
public string[]? trash_drives_override = null;

/// Where drives are open, from the kernel's list of mounts. Only what's on a drive: asking a server that has gone
/// away would hold everything up, and GLib puts nothing in a Trash on the system's own (proc, tmpfs).
public string[] drive_mounts (string mounts) {
    string[] tops = {};
    foreach (var l in mounts.split ("\n")) {
        var f = l.split (" ");
        if (f.length < 3 || f[1] == "/" || !(f[0].has_prefix ("/dev/") || f[2] == "zfs")) continue;
        var top = f[1].compress ();             // a space is written \040
        if (!(top in tops)) tops += top;
    }
    return tops;
}

private bool real_folder (string path) {
    return FileUtils.test (path, FileTest.IS_DIR) && !FileUtils.test (path, FileTest.IS_SYMLINK);
}

/// Every Trash there is now: the home folder's, then each open drive's own (.Trash-1000, or .Trash/1000 where the
/// drive has a shared one). What's deleted on a USB stick waits on the stick.
public string[] trash_dirs () {
    string[] dirs = { trash_home () };
    if (trash_drives_override != null) { foreach (var d in trash_drives_override) dirs += d; return dirs; }
    if (trash_override != null) return dirs;
    string text;
    try { FileUtils.get_contents ("/proc/self/mounts", out text); } catch (Error e) { return dirs; }
    var uid = ((uint) Posix.getuid ()).to_string ();
    foreach (var top in drive_mounts (text)) {
        var shared = Path.build_filename (top, ".Trash");
        var mine = Path.build_filename (shared, uid);
        if (real_folder (shared) && real_folder (mine)) dirs += mine;
        mine = Path.build_filename (top, ".Trash-" + uid);
        if (real_folder (mine)) dirs += mine;
    }
    return dirs;
}

/// The Trash folder something in it is in: /media/stick/.Trash-1000/files/a.txt → /media/stick/.Trash-1000.
private string trash_of (string stored) { return Path.get_dirname (Path.get_dirname (stored)); }

private string trash_info_path (string stored) {
    return Path.build_filename (trash_of (stored), "info", Path.get_basename (stored) + ".trashinfo");
}

/// Where something in the Trash came from, and when it was deleted. A drive's own Trash writes the place from the
/// top of the drive; one that points outside the drive isn't believed.
public bool read_trashinfo (string stored, out string? origin, out int64 deleted) {
    origin = null;
    deleted = 0;
    string text;
    try { FileUtils.get_contents (trash_info_path (stored), out text); } catch (Error e) { return false; }
    if (!parse_trashinfo (text, out origin, out deleted)) return false;
    if (Path.is_absolute (origin)) return true;
    var trash = trash_of (stored);
    if (trash == trash_home () || ".." in origin.split ("/")) { origin = null; return false; }
    var top = Path.get_dirname (trash);
    if (Path.get_basename (top) == ".Trash") top = Path.get_dirname (top);
    origin = Path.build_filename (top, origin);
    return true;
}

/// A .trashinfo file: where it came from, and when it was deleted.
public bool parse_trashinfo (string text, out string? origin, out int64 deleted) {
    origin = null;
    deleted = 0;
    bool ours = false;
    foreach (var raw in text.split ("\n")) {
        var line = raw.strip ();
        if (line.has_prefix ("[")) { ours = line == "[Trash Info]"; continue; }
        if (!ours) continue;
        if (line.has_prefix ("Path=")) origin = Uri.unescape_string (line.substring (5));
        else if (line.has_prefix ("DeletionDate=")) {
            var t = new DateTime.from_iso8601 (line.substring (13), new TimeZone.local ());
            if (t != null) deleted = t.to_unix ();
        }
    }
    return origin != null;
}

/// The Trash's files, the drives' too, each with where it came from (`place`) and when it was deleted (`modified`).
public async GenericArray<Entry> list_trash () {
    var all = new GenericArray<Entry> ();
    foreach (var trash in trash_dirs ()) yield list_one_trash (trash, all);
    return all;
}

private async void list_one_trash (string trash, GenericArray<Entry> all) {
    GenericArray<Entry> list;
    try { list = yield list_folder (Path.build_filename (trash, "files")); } catch (Error e) { return; }
    foreach (var e in list) {
        string? origin;
        int64 when;
        read_trashinfo (e.path, out origin, out when);
        e.trash_name = e.path;
        if (origin != null) {
            e.name = Path.get_basename (origin);
            e.place = Path.get_dirname (origin);
            e.sort_key = e.name.casefold ().collate_key_for_filename ();
            e.kind = kind_of (e.name, e.is_dir, e.content_type);
        }
        e.hidden = false;
        if (when > 0) e.modified = when;
        all.add (e);
    }
}

public int trash_count () {
    int n = 0;
    foreach (var trash in trash_dirs ()) {
        try {
            var d = Dir.open (Path.build_filename (trash, "files"));
            while (d.read_name () != null) n++;
        } catch (Error e) { }
    }
    return n;
}

/// Puts something back where it was (beside what's there now, when that place is taken); where it went.
public async string restore_from_trash (string stored) throws Error {
    string? origin;
    int64 when;
    if (!read_trashinfo (stored, out origin, out when)) throw new IOError.FAILED ("Where it came from isn't recorded.");
    var dir = Path.get_dirname (origin);
    DirUtils.create_with_parents (dir, 0755);
    var t = new Transfer ({ stored }, dir, true);
    t.rename_to = Path.get_basename (origin);
    yield t.run ();
    if (t.errors.length > 0) throw new IOError.FAILED (t.errors[0]);
    FileUtils.remove (trash_info_path (stored));
    return t.made_to.length > 0 ? t.made_to[0] : origin;
}

/// The most recently trashed thing that came from `origin`, in whichever Trash it went to.
public string? find_trashed (string origin) {
    string? best = null;
    int64 newest = -1;
    // a drive's Trash writes real places, so a folder reached through a link is looked for by both
    var real = Posix.realpath (Path.get_dirname (origin));
    var other = real != null ? Path.build_filename (real, Path.get_basename (origin)) : origin;
    foreach (var trash in trash_dirs ()) {
        try {
            var d = Dir.open (Path.build_filename (trash, "info"));
            string? n;
            while ((n = d.read_name ()) != null) {
                if (!n.has_suffix (".trashinfo")) continue;
                var stored = Path.build_filename (trash, "files", n.substring (0, n.length - 10));
                string? o;
                int64 when;
                if (read_trashinfo (stored, out o, out when) && (o == origin || o == other) && when >= newest && exists (stored)) {
                    newest = when;
                    best = stored;
                }
            }
        } catch (Error e) { }
    }
    return best;
}

public async void delete_from_trash (string stored) throws Error {
    yield delete_tree (File.new_for_path (stored), null);
    FileUtils.remove (trash_info_path (stored));
}

/// How many couldn't be deleted (on a drive that can't be written to, say).
public async int empty_trash () {
    var all = yield list_trash ();
    int left = 0;
    foreach (var e in all) {
        try { yield delete_from_trash (e.trash_name); } catch (Error err) { left++; }
    }
    return left;
}

/// Deletes for good: a folder with everything in it.
public async void delete_tree (File f, Cancellable? cancel = null) throws Error {
    var info = yield f.query_info_async (FileAttribute.STANDARD_TYPE, FileQueryInfoFlags.NOFOLLOW_SYMLINKS, Priority.DEFAULT, cancel);
    if (info.get_file_type () == FileType.DIRECTORY) {
        var en = yield f.enumerate_children_async (FileAttribute.STANDARD_NAME, FileQueryInfoFlags.NOFOLLOW_SYMLINKS, Priority.DEFAULT, cancel);
        while (true) {
            var batch = yield en.next_files_async (100, Priority.DEFAULT, cancel);
            if (batch == null) break;
            foreach (var i in batch) yield delete_tree (f.get_child (i.get_name ()), cancel);
        }
    }
    yield f.delete_async (Priority.DEFAULT, cancel);
}

// ── copying and moving ──

/// What to do when something of the same name is already there.
public enum Clash { REPLACE, KEEP_BOTH, SKIP }

/// The names among `sources` that something in `dest` already has (not counting copies into their own folder).
public string[] clashes (string[] sources, string dest) {
    string[] found = {};
    foreach (var s in sources) {
        if (Path.get_dirname (s) == dest) continue;
        if (exists (Path.build_filename (dest, Path.get_basename (s)))) found += Path.get_basename (s);
    }
    return found;
}

/// Copies or moves things into a folder, keeping count of the bytes, so the window can show how far it's got.
/// Moving within a filesystem renames; across filesystems it copies, then deletes what was copied. Replacing puts
/// what was there in the Trash (and, for a document, keeps it as an earlier version first).
public class Transfer : Object {
    public string[] sources;
    public string dest;
    public bool move;
    public Clash clash = Clash.KEEP_BOTH;
    public bool keep_versions;
    public string? rename_to;             // one source, given a name of its own
    public bool from_shelf;               // gathered on the Shelf: what doesn't go is put back there
    public string label = "";            // what it's doing, in words ("Copying 3 items to Committee")
    public int64 total_bytes;
    public int64 done_bytes;
    public int total_items;
    public int done_items;
    public string current = "";
    public int64 started;
    public bool finished;
    public Cancellable cancel = new Cancellable ();
    public GenericArray<string> errors = new GenericArray<string> ();
    public GenericArray<string> made_from = new GenericArray<string> ();
    public GenericArray<string> made_to = new GenericArray<string> ();
    public GenericArray<string> replaced = new GenericArray<string> ();
    public signal void progress ();

    public Transfer (string[] sources, string dest, bool move) {
        this.sources = sources;
        this.dest = dest;
        this.move = move;
        total_items = sources.length;
    }

    public double fraction {
        get {
            if (total_bytes > 0) return double.min (1, (double) done_bytes / total_bytes);
            return total_items > 0 ? (double) done_items / total_items : 0;
        }
    }

    /// Bytes a second, once it's been going long enough to tell.
    public double speed {
        get {
            double s = (get_monotonic_time () - started) / 1e6;
            return s > 0.5 ? done_bytes / s : 0;
        }
    }

    public int seconds_left {
        get {
            var sp = speed;
            return sp > 0 ? (int) ((total_bytes - done_bytes) / sp) : -1;
        }
    }

    public async void run () {
        started = get_monotonic_time ();
        int64[] sizes = new int64[sources.length];
        for (int i = 0; i < sources.length; i++) {
            try { sizes[i] = yield size_of (File.new_for_path (sources[i]), cancel); } catch (Error e) { sizes[i] = 0; }
            total_bytes += sizes[i];
        }
        progress ();
        for (int i = 0; i < sources.length; i++) {
            if (cancel.is_cancelled ()) break;
            int64 before = done_bytes;
            try { yield one (sources[i]); }
            catch (Error e) {
                if (!(e is IOError.CANCELLED)) errors.add ("%s: %s".printf (Path.get_basename (sources[i]), e.message));
            }
            done_bytes = before + sizes[i];
            done_items++;
            progress ();
        }
        finished = true;
        progress ();
    }

    private HashTable<string,string> approvals = new HashTable<string,string> (str_hash, str_equal);

    // Capture only the conflicts shown in the dialog. Each approval is single-use.
    public void remember_conflicts (string[] names) {
        foreach (var name in names) {
            var f = File.new_for_path (Path.build_filename (dest, name));
            try { approvals[f.get_path ()] = stamp (f); } catch (Error e) { }
        }
    }

    private string stamp (File f) throws Error {
        var info = f.query_info ("id::file,etag::value,standard::type", FileQueryInfoFlags.NOFOLLOW_SYMLINKS, cancel);
        var id = info.get_attribute_string ("id::file");
        if (id == null || info.get_etag () == null)
            throw new IOError.NOT_SUPPORTED ("Can't verify this file. Keep both copies.");
        return id + "/" + info.get_etag ();
    }

    [CCode (cname = "realpath", cheader_filename = "stdlib.h")]
    private static extern string? resolve (string path, void* buffer = null);

    private async void one (string s) throws Error {
        var name = rename_to ?? Path.get_basename (s);
        current = name;
        var src = File.new_for_path (s);
        var folder = File.new_for_path (dest);
        bool same_place = src.get_parent () != null && src.get_parent ().equal (folder) && rename_to == null;
        if (same_place && move) return;
        var target = Path.build_filename (dest, name);
        if (same_place) target = Path.build_filename (dest, free_name (dest, name));
        else if (exists (target)) {
            if (rename_to != null || clash == Clash.KEEP_BOTH) target = Path.build_filename (dest, free_name (dest, name));
            else if (clash == Clash.SKIP) return;
        }
        var dst = File.new_for_path (target);
        var parent = resolve (dest);
        var source_dir = resolve (Path.get_dirname (s));
        if (parent == null || source_dir == null)
            throw new IOError.NOT_FOUND ("Check that both folders are still accessible.");
        var physical_src = File.new_for_path (source_dir).get_child (src.get_basename ());
        var physical_dst = File.new_for_path (parent).get_child (dst.get_basename ());
        if (physical_src.equal (physical_dst) || physical_dst.has_prefix (physical_src) || physical_src.has_prefix (physical_dst))
            throw new IOError.INVALID_ARGUMENT ("The source and destination overlap.");
        if (src.equal (dst) || dst.has_prefix (src) || src.has_prefix (dst))
            throw new IOError.INVALID_ARGUMENT ("A folder can't go inside itself.");
        if (exists (target)) {
            if (clash != Clash.REPLACE || approvals[dst.get_path ()] != stamp (dst) || stamp (src) == stamp (dst))
                throw new IOError.EXISTS ("The destination changed. Check it and try again.");
            if (keep_versions) yield keep_version (target);
            if (approvals[dst.get_path ()] != stamp (dst))
                throw new IOError.EXISTS ("The destination changed. Check it and try again.");
            approvals.remove (dst.get_path ());
            yield dst.trash_async (Priority.DEFAULT, cancel);
            replaced.add (target);
        }
        if (move) yield move_any (src, dst);
        else yield copy_tree (src, dst);
        made_from.add (s);
        made_to.add (target);
    }

    private async void move_any (File src, File dst) throws Error {
        try {
            src.move (dst, FileCopyFlags.NOFOLLOW_SYMLINKS | FileCopyFlags.NO_FALLBACK_FOR_MOVE, cancel);
            return;
        }
        catch (IOError.NOT_SUPPORTED e) { }
        catch (IOError.WOULD_RECURSE e) { }
        catch (IOError.WOULD_MERGE e) { }
        yield checked_move (src, dst);
    }

    private class Copied : Object {
        public File src;
        public File dst;
        public string before;
        public string after;
        public FileType kind;
    }
    private GenericArray<Copied>? copied;

    private async string digest (File f) throws Error {
        var stream = yield f.read_async (Priority.DEFAULT, cancel);
        var hash = new Checksum (ChecksumType.SHA256);
        uint8[] buf = new uint8[262144];
        ssize_t n;
        while ((n = yield stream.read_async (buf, Priority.DEFAULT, cancel)) > 0)
            hash.update (buf, n);
        yield stream.close_async (Priority.DEFAULT, cancel);
        return hash.get_string ();
    }

    // Cross-device fallback. Verify the entire copy before removing anything.
    // Never enumerate the source again for deletion: new arrivals must survive.
    public async void checked_move (File src, File dst) throws Error {
        copied = new GenericArray<Copied> ();
        yield copy_tree (src, dst);
        foreach (var entry in copied) {
            bool ok = entry.before == stamp (entry.src) && entry.after == stamp (entry.dst);
            if (ok && entry.kind == FileType.REGULAR) {
                var original = yield digest (entry.src);
                ok = original == (yield digest (entry.dst));
            } else if (ok && entry.kind == FileType.SYMBOLIC_LINK)
                ok = FileUtils.read_link (entry.src.get_path ()) == FileUtils.read_link (entry.dst.get_path ());
            if (!ok || entry.before != stamp (entry.src) || entry.after != stamp (entry.dst))
                throw new IOError.FAILED ("Copy verification failed. The source was kept. Check the destination before retrying.");
        }
        foreach (var entry in copied) {
            // Removing children changes the source directory's modification time.
            if (entry.after != stamp (entry.dst) || (entry.kind != FileType.DIRECTORY && entry.before != stamp (entry.src)))
                throw new IOError.FAILED ("A file changed during the move. Check both folders.");
            yield entry.src.delete_async (Priority.DEFAULT, cancel);
        }
        copied = null;
    }

    private async void copy_tree (File src, File dst) throws Error {
        var info = yield src.query_info_async ("standard::type,standard::size", FileQueryInfoFlags.NOFOLLOW_SYMLINKS, Priority.DEFAULT, cancel);
        Copied? entry = null;
        if (copied != null) {
            var kind = info.get_file_type ();
            if (kind != FileType.DIRECTORY && kind != FileType.REGULAR && kind != FileType.SYMBOLIC_LINK)
                throw new IOError.NOT_SUPPORTED ("Can't verify a special file across drives.");
            entry = new Copied ();
            entry.src = src;
            entry.dst = dst;
            entry.kind = kind;
            entry.before = stamp (src);
        }
        if (info.get_file_type () == FileType.DIRECTORY) {
            yield dst.make_directory_async (Priority.DEFAULT, cancel);
            var en = yield src.enumerate_children_async ("standard::name", FileQueryInfoFlags.NOFOLLOW_SYMLINKS, Priority.DEFAULT, cancel);
            while (true) {
                var batch = yield en.next_files_async (100, Priority.DEFAULT, cancel);
                if (batch == null) break;
                foreach (var i in batch) yield copy_tree (src.get_child (i.get_name ()), dst.get_child (i.get_name ()));
            }
            if (entry != null) { entry.after = stamp (dst); copied.add (entry); }
            return;
        }
        current = src.get_basename ();
        int64 before = done_bytes;
        yield src.copy_async (dst, FileCopyFlags.NOFOLLOW_SYMLINKS, Priority.DEFAULT, cancel, (now, all) => {
            done_bytes = before + now;
            progress ();
        });
        done_bytes = before + info.get_size ();
        if (entry != null) { entry.after = stamp (dst); copied.add (entry); }
    }
}

// ── undo ──

public enum Did { MOVED, COPIED, RENAMED, TRASHED, MADE }

/// One thing Files did that it can undo.
public class Step : Object {
    public Did did;
    public string label;
    public string[] from = {};
    public string[] to = {};

    public Step (Did did, string label) { this.did = did; this.label = label; }
}

/// What can be undone, newest last (thirty at most), and what was undone and can be done again.
public class History : Object {
    private GenericArray<Step> steps = new GenericArray<Step> ();
    private GenericArray<Step> undone = new GenericArray<Step> ();
    public signal void changed ();
    /// Undoing or redoing put these somewhere else: what's kept by path (stars, tags, pins, versions) follows.
    public signal void moved_back (string[] from, string[] to);

    public void record (Step s) {
        undone.remove_range (0, undone.length);
        add (steps, s);
    }

    private void add (GenericArray<Step> list, Step s) {
        list.add (s);
        if (list.length > 30) list.remove_index (0);
        changed ();
    }

    private Step? take (GenericArray<Step> list) {
        if (list.length == 0) return null;
        var s = list[list.length - 1];
        list.remove_index (list.length - 1);
        changed ();
        return s;
    }

    public string? next_label { get { return steps.length > 0 ? steps[steps.length - 1].label : null; } }
    public string? redo_label { get { return undone.length > 0 ? undone[undone.length - 1].label : null; } }

    /// Undoes the latest step; its label, or null when there was none.
    public async string? undo () throws Error {
        var s = take (steps);
        if (s == null) return null;
        var again = new Step (s.did, s.label);
        switch (s.did) {
        case Did.MOVED:
        case Did.RENAMED: yield put (s, s.to, s.from, again, undone); break;
        case Did.COPIED:
        case Did.MADE: yield bin (s.to, again, undone); break;
        case Did.TRASHED: yield restore (s.from, again, undone); break;
        }
        return s.label;
    }

    /// Does again what was undone last; its label, or null when there was nothing.
    public async string? redo () throws Error {
        var s = take (undone);
        if (s == null) return null;
        var again = new Step (s.did, s.label);
        switch (s.did) {
        case Did.MOVED:
        case Did.RENAMED: yield put (s, s.from, s.to, again, steps); break;
        case Did.COPIED:
        case Did.MADE: yield restore (s.to, again, steps); break;       // undoing it put it in the Trash
        case Did.TRASHED: yield bin (s.from, again, steps); break;
        }
        return s.label;
    }

    /// Moves `at` to `want`; what went is kept in `list` as `again`, even when some of it couldn't.
    private async void put (Step s, string[] at, string[] want, Step again, GenericArray<Step> list) throws Error {
        var was = new GenericArray<string> ();
        var now = new GenericArray<string> ();
        var trouble = new GenericArray<string> ();
        if (s.did == Did.RENAMED) {
            // all at once, so names that were swapped can be swapped back
            var names = new GenericArray<Renamed> ();
            for (int i = 0; i < at.length; i++) if (exists (at[i])) names.add (new Renamed (at[i], Path.get_basename (want[i]), null));
            rename_apply (names, was, now, trouble);
        } else {
            for (int i = at.length - 1; i >= 0 && trouble.length == 0; i--) {
                if (!exists (at[i])) continue;
                var t = new Transfer ({ at[i] }, Path.get_dirname (want[i]), true);
                t.rename_to = Path.get_basename (want[i]);
                yield t.run ();
                if (t.errors.length > 0) trouble.add (t.errors[0]);
                else if (t.made_to.length > 0) { was.insert (0, at[i]); now.insert (0, t.made_to[0]); }
            }
        }
        if (now.length > 0) {
            bool back = list == undone;
            again.from = back ? now.data : was.data;
            again.to = back ? was.data : now.data;
            add (list, again);
            // the step's own arrays: a signal copies one up to its closing null, which a GenericArray's data hasn't got
            if (back) moved_back (again.to, again.from); else moved_back (again.from, again.to);
        }
        if (trouble.length > 0) throw new IOError.FAILED (trouble[0]);
    }

    private async void bin (string[] paths, Step again, GenericArray<Step> list) throws Error {
        string[] gone = {};
        Error? trouble = null;
        foreach (var p in paths) {
            if (!exists (p)) continue;
            try { yield File.new_for_path (p).trash_async (Priority.DEFAULT, null); gone += p; }
            catch (Error e) { trouble = e; }
        }
        if (gone.length > 0) {
            if (again.did == Did.TRASHED) again.from = gone; else again.to = gone;
            add (list, again);
        }
        if (trouble != null) throw trouble;
    }

    private async void restore (string[] paths, Step again, GenericArray<Step> list) throws Error {
        string[] lost = {}, back = {};
        Error? trouble = null;
        foreach (var p in paths) {
            var stored = find_trashed (p);
            if (stored == null) { lost += Path.get_basename (p); continue; }
            try { back += yield restore_from_trash (stored); }
            catch (Error e) { trouble = e; }
        }
        if (back.length > 0) {
            if (again.did == Did.TRASHED) again.from = back; else again.to = back;
            add (list, again);
        }
        if (trouble != null) throw trouble;
        if (lost.length > 0)
            throw new IOError.NOT_FOUND ("%s isn't in the Trash any more. If it was on a drive that's been taken out, put the drive back in and look in the Trash.".printf (string.joinv (", ", lost)));
    }
}

// ── renaming many at once ──

public enum RenameMode { REPLACE, ADD, NUMBER, CASE }
public enum CaseKind { LOWER, UPPER, TITLE, SENTENCE }

/// How to rename (F2 on several files): find and replace (a regular expression, if asked), add text at the start or
/// end, number them ("Holiday ###" → Holiday 001, 002 …; "*" is the old name) or change the case. The extension stays
/// unless asked otherwise.
public class RenameOptions {
    public RenameMode mode = RenameMode.REPLACE;
    public string find = "";
    public string replace_with = "";
    public bool regex;
    public bool match_case;
    public string text = "";
    public bool at_start;
    public string pattern = "File ###";
    public int start = 1;
    public int step = 1;
    public CaseKind case_kind = CaseKind.LOWER;
    public bool include_extension;
}

public class Renamed {
    public string old_path;
    public string new_name;
    public string? problem;
    public Renamed (string old_path, string new_name, string? problem) { this.old_path = old_path; this.new_name = new_name; this.problem = problem; }
    public string old_name { owned get { return Path.get_basename (old_path); } }
    public bool changes { get { return problem == null && new_name != Path.get_basename (old_path); } }
}

/// "Trip ###" and 7 → "Trip 007"; no # adds " 7" at the end; "*" stands for the old name.
public string number_name (string pattern, int n, string old_stem) {
    var p = pattern.replace ("*", old_stem);
    int at = p.index_of_char ('#');
    if (at < 0) return "%s %d".printf (p, n);
    int len = 0;
    while (at + len < p.length && p[at + len] == '#') len++;
    var num = n.to_string ();
    while (num.length < len) num = "0" + num;
    return p.substring (0, at) + num + p.substring (at + len);
}

public string change_case (string s, CaseKind c) {
    switch (c) {
    case CaseKind.LOWER: return s.down ();
    case CaseKind.UPPER: return s.up ();
    case CaseKind.SENTENCE:
        if (s == "") return s;
        int i = 0;
        unichar first;
        s.get_next_char (ref i, out first);
        return first.toupper ().to_string () + s.substring (i).down ();
    default:
        var b = new StringBuilder ();
        bool start = true;
        int i = 0;
        unichar ch;
        while (s.get_next_char (ref i, out ch)) {
            b.append_unichar (start ? ch.toupper () : ch.tolower ());
            start = ch.isspace () || ch == '-' || ch == '_' || ch == '.' || ch == '(';
        }
        return b.str;
    }
}

/// The new names, and what's wrong with any of them, for `paths` in order.
public GenericArray<Renamed> rename_preview (string[] paths, RenameOptions o) {
    var result = new GenericArray<Renamed> ();
    Regex? rx = null;
    string? rx_error = null;
    if (o.mode == RenameMode.REPLACE && o.find != "") {
        try {
            var flags = o.match_case ? (RegexCompileFlags) 0 : RegexCompileFlags.CASELESS;
            rx = new Regex (o.regex ? o.find : Regex.escape_string (o.find), flags);
        } catch (RegexError e) { rx_error = "Not a valid pattern: " + e.message; }
    }
    int n = o.start;
    foreach (var path in paths) {
        var name = Path.get_basename (path);
        bool dir = FileUtils.test (path, FileTest.IS_DIR);
        string stem, ext;
        if (dir || o.include_extension) { stem = name; ext = ""; } else split_name (name, out stem, out ext);
        string new_stem = stem;
        string? problem = rx_error;
        switch (o.mode) {
        case RenameMode.REPLACE:
            if (rx != null) {
                try { new_stem = o.regex ? rx.replace (stem, -1, 0, o.replace_with) : rx.replace_literal (stem, -1, 0, o.replace_with); }
                catch (RegexError e) { problem = e.message; }
            }
            break;
        case RenameMode.ADD: new_stem = o.at_start ? o.text + stem : stem + o.text; break;
        case RenameMode.NUMBER: new_stem = number_name (o.pattern, n, stem); break;
        case RenameMode.CASE: new_stem = change_case (stem, o.case_kind); break;
        }
        n += o.step;
        var new_name = (new_stem + ext).strip ();
        if (problem == null) {
            if (new_name == "") problem = "The name would be empty.";
            else if (new_name.contains ("/")) problem = "A name can't contain “/”.";
            else if (new_name == "." || new_name == "..") problem = "That name isn't allowed.";
        }
        result.add (new Renamed (path, new_name, problem));
    }
    // two ending up with the same name, or a name that's taken by something that isn't being renamed
    var renaming = new GenericSet<string> (str_hash, str_equal);
    foreach (var p in paths) renaming.add (p);
    var seen = new HashTable<string, int> (str_hash, str_equal);
    for (int i = 0; i < result.length; i++) {
        var it = result[i];
        if (it.problem != null) continue;
        var target = Path.build_filename (Path.get_dirname (it.old_path), it.new_name);
        if (seen.contains (target)) {
            var other = result[seen[target]];
            if (it.new_name == it.old_name && other.problem == null) other.problem = "Same new name as “%s”.".printf (it.old_name);
            else it.problem = "Same new name as “%s”.".printf (other.old_name);
            continue;
        }
        seen[target] = i;
        if (it.new_name != it.old_name && exists (target) && !renaming.contains (target) && target.down () != it.old_path.down ())
            it.problem = "Something called that already exists.";
    }
    return result;
}

/// Renames all that change, in two steps through temporary names (so a → b and b → a works); the pairs done go to
/// `from` and `to`.
public void rename_apply (GenericArray<Renamed> items, GenericArray<string> from, GenericArray<string> to, GenericArray<string> errors) {
    var todo = new GenericArray<Renamed> ();
    var temps = new GenericArray<string> ();
    foreach (var it in items) {
        if (!it.changes) continue;
        var t = Path.build_filename (Path.get_dirname (it.old_path), ".rsrename-" + Uuid.string_random ().substring (0, 8));
        try {
            File.new_for_path (it.old_path).move (File.new_for_path (t), FileCopyFlags.NOFOLLOW_SYMLINKS);
            todo.add (it);
            temps.add (t);
        } catch (Error e) { errors.add ("%s: %s".printf (it.old_name, e.message)); }
    }
    for (int i = 0; i < todo.length; i++) {
        var it = todo[i];
        var dest = Path.build_filename (Path.get_dirname (it.old_path), it.new_name);
        try {
            if (exists (dest)) throw new IOError.EXISTS ("Something called that already exists.");
            File.new_for_path (temps[i]).move (File.new_for_path (dest), FileCopyFlags.NOFOLLOW_SYMLINKS);
            from.add (it.old_path);
            to.add (dest);
        } catch (Error e) {
            errors.add ("%s: %s".printf (it.old_name, e.message));
            try { File.new_for_path (temps[i]).move (File.new_for_path (it.old_path), FileCopyFlags.NOFOLLOW_SYMLINKS); } catch (Error e2) { }
        }
    }
}

// ── earlier versions ──

/// Documents Files keeps earlier versions of: what people write, up to 20 MB.
public const int64 VERSION_LIMIT = 20 * 1024 * 1024;
public const int VERSIONS_KEPT = 20;

public bool versionable (Entry e) {
    if (e.is_dir || e.size > VERSION_LIMIT || e.size < 0) return false;
    switch (e.kind) {
    case FileKind.DOCUMENT: case FileKind.SPREADSHEET: case FileKind.PRESENTATION: case FileKind.TEXT: case FileKind.CODE:
        return true;
    default:
        return false;
    }
}

public string versions_root () { return Path.build_filename (Environment.get_user_data_dir (), "redstaros", "versions"); }

public string versions_dir (string path) {
    return Path.build_filename (versions_root (), Checksum.compute_for_string (ChecksumType.SHA1, path));
}

public class Version : Object {
    public string file;
    public int64 when;          // the version's own modified time
    public int64 size;
    public Version (string file, int64 when, int64 size) { this.file = file; this.when = when; this.size = size; }
}

private bool all_digits (string s) {
    if (s == "") return false;
    for (int i = 0; i < s.length; i++) if (!s[i].isdigit ()) return false;
    return true;
}

/// A file's kept versions, newest first.
public GenericArray<Version> versions_of (string path) {
    var list = new GenericArray<Version> ();
    var dir = versions_dir (path);
    try {
        var d = Dir.open (dir);
        string? n;
        while ((n = d.read_name ()) != null) {
            if (!all_digits (n)) continue;
            var f = Path.build_filename (dir, n);
            int64 size = 0;
            try { size = File.new_for_path (f).query_info ("standard::size", FileQueryInfoFlags.NOFOLLOW_SYMLINKS).get_size (); } catch (Error e) { }
            list.add (new Version (f, int64.parse (n), size));
        }
    } catch (Error e) { }
    list.sort_with_data ((a, b) => a.when > b.when ? -1 : (a.when < b.when ? 1 : 0));
    return list;
}

/// Keeps a copy of a document as it is now, unless this version is already kept; the oldest go past twenty.
public async bool keep_version (string path) throws Error {
    var info = yield File.new_for_path (path).query_info_async ("standard::type,standard::size,time::modified", FileQueryInfoFlags.NOFOLLOW_SYMLINKS, Priority.LOW, null);
    if (info.get_file_type () != FileType.REGULAR || info.get_size () > VERSION_LIMIT) return false;
    var t = info.get_modification_date_time ();
    if (t == null) return false;
    var dir = versions_dir (path);
    var target = Path.build_filename (dir, t.to_unix ().to_string ());
    if (exists (target)) return false;
    DirUtils.create_with_parents (dir, 0700);
    FileUtils.set_contents (Path.build_filename (dir, "origin"), path);
    yield File.new_for_path (path).copy_async (File.new_for_path (target), FileCopyFlags.NOFOLLOW_SYMLINKS, Priority.LOW, null, null);
    var all = versions_of (path);
    for (int i = VERSIONS_KEPT; i < all.length; i++) FileUtils.remove (all[i].file);
    return true;
}

/// Puts an earlier version back, keeping the one it replaces as a version too.
public async void restore_version (string path, Version v) throws Error {
    var file = File.new_for_path (path);
    var info = file.query_info ("standard::type,standard::size,time::modified,etag::value", FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
    if (info.get_file_type () != FileType.REGULAR || info.get_size () > VERSION_LIMIT || info.get_modification_date_time () == null || info.get_etag () == null)
        throw new IOError.NOT_SUPPORTED ("Can't back up this document. Save a separate copy first.");
    uint8[] contents;
    yield File.new_for_path (v.file).load_contents_async (null, out contents, null);
    if (!yield keep_version (path)) {
        // Version names have second precision. Never mistake an older save in
        // the same second for a backup of the current bytes.
        var saved = File.new_for_path (versions_dir (path)).get_child (info.get_modification_date_time ().to_unix ().to_string ());
        uint8[] current, previous;
        yield file.load_contents_async (null, out current, null);
        yield saved.load_contents_async (null, out previous, null);
        if (current.length != previous.length || Memory.cmp (current, previous, current.length) != 0)
            throw new IOError.FAILED ("The latest edits aren't backed up. Save a separate copy before restoring.");
    }
    yield file.replace_contents_async (contents, info.get_etag (), false, FileCreateFlags.NONE, null, null);
}

/// Versions follow a file that's moved or renamed.
public void versions_moved (string from, string to) {
    var a = versions_dir (from);
    if (!FileUtils.test (a, FileTest.IS_DIR)) return;
    var b = versions_dir (to);
    if (exists (b)) return;
    FileUtils.rename (a, b);
    try { FileUtils.set_contents (Path.build_filename (b, "origin"), to); } catch (Error e) { }
}

// ── pinned folders: GTK's bookmarks ──

public string bookmarks_file () { return Path.build_filename (Environment.get_user_config_dir (), "gtk-3.0", "bookmarks"); }

/// GTK's bookmarks file: "URI [label]" a line. Only local folders are pins; the rest are kept as they are.
public class Bookmarks {
    public GenericArray<string> lines = new GenericArray<string> ();

    public static Bookmarks parse (string text) {
        var b = new Bookmarks ();
        foreach (var l in text.split ("\n")) if (l.strip () != "") b.lines.add (l.strip ());
        return b;
    }

    public string to_text () {
        var s = new StringBuilder ();
        foreach (var l in lines) { s.append (l); s.append_c ('\n'); }
        return s.str;
    }

    private static string? path_of (string line, out string? label) {
        label = null;
        int sp = line.index_of_char (' ');
        var uri = sp < 0 ? line : line.substring (0, sp);
        if (sp >= 0) label = line.substring (sp + 1).strip ();
        if (!uri.has_prefix ("file://")) return null;
        try { return Filename.from_uri (uri); } catch (Error e) { return null; }
    }

    /// The pinned folders: their labels (a folder's name when it has none) and paths.
    public GenericArray<Crumb> pins () {
        var list = new GenericArray<Crumb> ();
        foreach (var l in lines) {
            string? label;
            var p = path_of (l, out label);
            if (p != null) list.add (new Crumb (label ?? Path.get_basename (p), p));
        }
        return list;
    }

    public bool has (string path) {
        foreach (var c in pins ()) if (c.path == path) return true;
        return false;
    }

    public void add (string path) {
        if (has (path)) return;
        try { lines.add (Filename.to_uri (path)); } catch (Error e) { }
    }

    public void remove (string path) {
        for (int i = lines.length - 1; i >= 0; i--) {
            string? label;
            if (path_of (lines[i], out label) == path) lines.remove_index (i);
        }
    }

    public void moved (string from, string to) {
        for (int i = 0; i < lines.length; i++) {
            string? label;
            var p = path_of (lines[i], out label);
            if (p == null) continue;
            var np = moved_path (p, from, to);
            if (np == p) continue;
            try { lines[i] = Filename.to_uri (np) + (label != null ? " " + label : ""); } catch (Error e) { }
        }
    }
}

/// A path after `from` became `to` (it, or something inside it).
public string moved_path (string p, string from, string to) {
    if (p == from) return to;
    if (p.has_prefix (from + "/")) return to + p.substring (from.length);
    return p;
}

// ── what Files remembers ──

/// The colours tags are drawn in, in turn.
public const int TAG_COLOURS = 7;

public class FilesStore : Object {
    public string file;
    public GenericArray<string> starred = new GenericArray<string> ();
    public GenericArray<string> shelf = new GenericArray<string> ();
    public GenericArray<string> tag_names = new GenericArray<string> ();
    public HashTable<string, GenericArray<string>> tags = new HashTable<string, GenericArray<string>> (str_hash, str_equal);
    public GenericArray<string> servers = new GenericArray<string> ();
    public string view = "list";          // folders with none of their own
    public HashTable<string, string> views = new HashTable<string, string> (str_hash, str_equal);
    public string sort = "name";
    public bool descending;
    public bool show_hidden;
    public bool details = true;
    public bool shelf_shown = true;
    public bool versions = true;
    public int64 downloads_seen;
    public int name_width = 420;          // the list's Name column, as it was last dragged
    public signal void changed ();

    public FilesStore (string file) { this.file = file; }

    public static FilesStore load (string file) {
        var s = new FilesStore (file);
        var p = new Json.Parser ();
        try { p.load_from_file (file); } catch (Error e) { return s; }
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return s;
        var o = root.get_object ();
        read_list (o, "Starred", s.starred);
        read_list (o, "Shelf", s.shelf);
        read_list (o, "TagNames", s.tag_names);
        read_list (o, "Servers", s.servers);
        if (o.has_member ("Tags") && o.get_member ("Tags").get_node_type () == Json.NodeType.OBJECT) {
            o.get_object_member ("Tags").foreach_member ((obj, path, node) => {
                if (node.get_node_type () != Json.NodeType.ARRAY) return;
                var names = new GenericArray<string> ();
                node.get_array ().foreach_element ((a, i, n) => { if (n.get_value_type () == typeof (string)) names.add (n.get_string ()); });
                if (names.length > 0) s.tags.insert (path, names);
            });
        }
        s.view = text_member (o, "View", s.view);
        if (o.has_member ("FolderViews") && o.get_member ("FolderViews").get_node_type () == Json.NodeType.OBJECT) {
            o.get_object_member ("FolderViews").foreach_member ((obj, path, node) => {
                if (node.get_value_type () == typeof (string)) s.views.insert (path, node.get_string ());
            });
        }
        s.sort = text_member (o, "SortBy", s.sort);
        s.descending = bool_member (o, "SortDescending", false);
        s.show_hidden = bool_member (o, "ShowHidden", false);
        s.details = bool_member (o, "Details", true);
        s.shelf_shown = bool_member (o, "ShowShelf", true);
        s.versions = bool_member (o, "KeepVersions", true);
        if (o.has_member ("DownloadsSeen")) s.downloads_seen = o.get_int_member ("DownloadsSeen");
        if (o.has_member ("NameWidth")) s.name_width = (int) o.get_int_member ("NameWidth").clamp (120, 2000);
        return s;
    }

    private static void read_list (Json.Object o, string key, GenericArray<string> into) {
        if (!o.has_member (key) || o.get_member (key).get_node_type () != Json.NodeType.ARRAY) return;
        o.get_array_member (key).foreach_element ((a, i, n) => { if (n.get_value_type () == typeof (string)) into.add (n.get_string ()); });
    }

    private static string text_member (Json.Object o, string key, string fallback) {
        return o.has_member (key) && o.get_member (key).get_value_type () == typeof (string) ? o.get_string_member (key) : fallback;
    }

    private static bool bool_member (Json.Object o, string key, bool fallback) {
        return o.has_member (key) && o.get_member (key).get_value_type () == typeof (bool) ? o.get_boolean_member (key) : fallback;
    }

    public string to_json () {
        var b = new Json.Builder ();
        b.begin_object ();
        write_list (b, "Starred", starred);
        write_list (b, "Shelf", shelf);
        write_list (b, "TagNames", tag_names);
        b.set_member_name ("Tags");
        b.begin_object ();
        var keys = tags.get_keys ();
        keys.sort (strcmp);
        foreach (var k in keys) write_list (b, k, tags[k]);
        b.end_object ();
        write_list (b, "Servers", servers);
        b.set_member_name ("View"); b.add_string_value (view);
        b.set_member_name ("FolderViews");
        b.begin_object ();
        var folders = views.get_keys ();
        folders.sort (strcmp);
        foreach (var k in folders) { b.set_member_name (k); b.add_string_value (views[k]); }
        b.end_object ();
        b.set_member_name ("SortBy"); b.add_string_value (sort);
        b.set_member_name ("SortDescending"); b.add_boolean_value (descending);
        b.set_member_name ("ShowHidden"); b.add_boolean_value (show_hidden);
        b.set_member_name ("Details"); b.add_boolean_value (details);
        b.set_member_name ("ShowShelf"); b.add_boolean_value (shelf_shown);
        b.set_member_name ("KeepVersions"); b.add_boolean_value (versions);
        b.set_member_name ("DownloadsSeen"); b.add_int_value (downloads_seen);
        b.set_member_name ("NameWidth"); b.add_int_value (name_width);
        b.end_object ();
        var g = new Json.Generator ();
        g.pretty = true;
        g.root = b.get_root ();
        return g.to_data (null);
    }

    private static void write_list (Json.Builder b, string key, GenericArray<string> list) {
        b.set_member_name (key);
        b.begin_array ();
        foreach (var s in list) b.add_string_value (s);
        b.end_array ();
    }

    public void save () {
        try {
            DirUtils.create_with_parents (Path.get_dirname (file), 0700);
            FileUtils.set_contents (file, to_json ());
        } catch (Error e) { warning ("%s", e.message); }
        changed ();
    }

    private static int index_in (GenericArray<string> list, string s) {
        for (int i = 0; i < list.length; i++) if (list[i] == s) return i;
        return -1;
    }

    public bool is_starred (string path) { return index_in (starred, path) >= 0; }

    public bool toggle_star (string path) {
        int i = index_in (starred, path);
        if (i >= 0) starred.remove_index (i); else starred.add (path);
        save ();
        return i < 0;
    }

    public bool on_shelf (string path) { return index_in (shelf, path) >= 0; }

    public void shelve (string[] paths) {
        foreach (var p in paths) if (!on_shelf (p)) shelf.add (p);
        save ();
    }

    public void unshelve (string path) {
        int i = index_in (shelf, path);
        if (i >= 0) { shelf.remove_index (i); save (); }
    }

    public void clear_shelf () { shelf.remove_range (0, shelf.length); save (); }

    public string[] tags_of (string path) {
        var t = tags.lookup (path);
        string[] names = {};
        if (t != null) foreach (var n in t) names += n;
        return names;
    }

    public bool has_tag (string path, string name) {
        var t = tags.lookup (path);
        return t != null && index_in (t, name) >= 0;
    }

    public void tag (string path, string name, bool on) {
        var n = name.strip ();
        if (n == "") return;
        if (index_in (tag_names, n) < 0) tag_names.add (n);
        var t = tags.lookup (path);
        if (on) {
            if (t == null) { t = new GenericArray<string> (); tags.insert (path, t); }
            if (index_in (t, n) < 0) t.add (n);
        } else if (t != null) {
            int i = index_in (t, n);
            if (i >= 0) t.remove_index (i);
            if (t.length == 0) tags.remove (path);
        }
        save ();
    }

    /// The view chosen for a folder, or null when it has none of its own.
    public string? view_of (string folder) { return views.lookup (folder); }

    public void set_view (string folder, string id) {
        if (id == view) views.remove (folder); else views.insert (folder, id);
        save ();
    }

    /// One view for every folder, those with one of their own too.
    public void set_view_everywhere (string id) {
        view = id;
        views.remove_all ();
        save ();
    }

    /// Which of the colours a tag is drawn in.
    public int tag_colour (string name) {
        int i = index_in (tag_names, name);
        return (i < 0 ? 0 : i) % TAG_COLOURS;
    }

    public bool tagged (string path) { return tags.contains (path); }

    public void add_server (string uri) {
        int i = index_in (servers, uri);
        if (i >= 0) servers.remove_index (i);
        servers.insert (0, uri);
        while (servers.length > 8) servers.remove_index (servers.length - 1);
        save ();
    }

    /// Stars, tags and the Shelf follow what was moved or renamed.
    public void moved (string from, string to) {
        for (int i = 0; i < starred.length; i++) starred[i] = moved_path (starred[i], from, to);
        for (int i = 0; i < shelf.length; i++) shelf[i] = moved_path (shelf[i], from, to);
        var keys = tags.get_keys ();
        foreach (var k in keys) {
            var np = moved_path (k, from, to);
            if (np == k) continue;
            var t = tags.lookup (k);
            tags.insert (np, t);
            tags.remove (k);
        }
        foreach (var k in views.get_keys ()) {
            var np = moved_path (k, from, to);
            if (np == k) continue;
            views.insert (np, views[k]);
            views.remove (k);
        }
        save ();
    }

    /// Something deleted for good: no star, tags or place on the Shelf.
    public void forget (string path) {
        for (int i = starred.length - 1; i >= 0; i--) if (moved_path (starred[i], path, "") != starred[i]) starred.remove_index (i);
        for (int i = shelf.length - 1; i >= 0; i--) if (moved_path (shelf[i], path, "") != shelf[i]) shelf.remove_index (i);
        foreach (var k in tags.get_keys ()) if (moved_path (k, path, "") != k) tags.remove (k);
        foreach (var k in views.get_keys ()) if (moved_path (k, path, "") != k) views.remove (k);
        save ();
    }

    /// The shell's File Manager kept stars and pins in settings.json: brought over once, the first time.
    public void import_shell (string settings_json, Bookmarks pins) {
        var p = new Json.Parser ();
        try { p.load_from_file (settings_json); } catch (Error e) { return; }
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return;
        var o = root.get_object ();
        read_list (o, "StarredPaths", starred);
        var pinned = new GenericArray<string> ();
        read_list (o, "PinnedFolders", pinned);
        foreach (var f in pinned) pins.add (f);
    }
}

/// rclone's remotes ("name:" a line), for the cloud drives in the sidebar.
public string[] parse_remotes (string output) {
    string[] names = {};
    foreach (var l in output.split ("\n")) {
        var t = l.strip ();
        if (t.has_suffix (":") && t.length > 1) names += t.substring (0, t.length - 1);
    }
    return names;
}

}
