// SPDX-License-Identifier: GPL-3.0-or-later
// Video's model: the playlist and where it is, repeating, the speeds, times as the deck shows them, the videos it
// can open, what it remembers between times (volume, speed, repeat, the playlist panel) and where each video was
// left, for "Carry on watching" (on this computer only), and where its thumbnails are kept and which frame makes one.
namespace Utility {

public const string[] VIDEO_EXTENSIONS = { ".mp4", ".m4v", ".mkv", ".webm", ".avi", ".mov", ".wmv", ".flv", ".mpg",
                                          ".mpeg", ".ogv", ".ts", ".m2ts", ".3gp" };
public const string[] SUBTITLE_EXTENSIONS = { ".srt", ".vtt", ".ass", ".ssa", ".sub" };
public const double[] VIDEO_SPEEDS = { 0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0 };

public int clamp_int (int v, int lo, int hi) { return v < lo ? lo : v > hi ? hi : v; }
public int64 clamp_int64 (int64 v, int64 lo, int64 hi) { return v < lo ? lo : v > hi ? hi : v; }

// GTK can report motion at the same surface coordinates as the picture updates.
// Measure from the last accepted position so slow, small movements accumulate.
public class VideoPointer : Object {
    private bool known;
    private double x;
    private double y;

    public bool moved (double next_x, double next_y) {
        if (known && Math.fabs (next_x - x) < 2 && Math.fabs (next_y - y) < 2) return false;
        known = true;
        x = next_x;
        y = next_y;
        return true;
    }
}

public bool video_file (string path) {
    var l = path.down ();
    foreach (var e in VIDEO_EXTENSIONS) if (l.has_suffix (e)) return true;
    return false;
}

public bool subtitle_file (string path) {
    var l = path.down ();
    foreach (var e in SUBTITLE_EXTENSIONS) if (l.has_suffix (e)) return true;
    return false;
}

/// A time on the deck: 0:07, 12:04, 1:04:51.
public string video_time_text (int64 ms) {
    if (ms < 0) ms = 0;
    int s = (int) (ms / 1000);
    if (s >= 3600) return "%d:%02d:%02d".printf (s / 3600, (s / 60) % 60, s % 60);
    return "%d:%02d".printf (s / 60, s % 60);
}

/// A total, in words: 41 min, 2 h 41 min.
public string video_total_text (int64 ms) {
    int m = (int) ((ms + 30000) / 60000);
    if (m < 60) return "%d min".printf (m);
    return m % 60 == 0 ? "%d h".printf (m / 60) : "%d h %d min".printf (m / 60, m % 60);
}

/// A speed as the pill shows it: 1×, 0.75×, 1.5×.
public string video_speed_text (double s) {
    var t = "%.2f".printf (s);
    while (t.has_suffix ("0")) t = t.substring (0, t.length - 1);
    if (t.has_suffix (".")) t = t.substring (0, t.length - 1);
    return t + "×";
}

/// The next speed up or down the list, from wherever it is now.
public double video_step_speed (double now, int dir) {
    int at = 3;
    for (int i = 0; i < VIDEO_SPEEDS.length; i++) if (Math.fabs (VIDEO_SPEEDS[i] - now) < 0.001) at = i;
    int to = at + dir;
    if (to < 0) to = 0;
    if (to > VIDEO_SPEEDS.length - 1) to = VIDEO_SPEEDS.length - 1;
    return VIDEO_SPEEDS[to];
}

/// off → all → one → off.
public string video_next_repeat (string r) {
    return r == "off" ? "all" : r == "all" ? "one" : "off";
}

/// A video's name as people say it: the file's name without its extension, dots and underscores as spaces.
public string video_title (string path) {
    var n = Path.get_basename (path);
    int dot = n.last_index_of_char ('.');
    if (dot > 0) n = n.substring (0, dot);
    return n.replace ("_", " ").replace (".", " ").strip ();
}

/// A language's name from its code in a track's tags (en, eng, fr…), or the code itself.
public string language_name (string? code) {
    if (code == null || code.strip () == "") return "Unknown language";
    switch (code.down ().strip ()) {
    case "en": case "eng": return "English";
    case "es": case "spa": return "Spanish";
    case "fr": case "fre": case "fra": return "French";
    case "de": case "ger": case "deu": return "German";
    case "it": case "ita": return "Italian";
    case "pt": case "por": return "Portuguese";
    case "ru": case "rus": return "Russian";
    case "zh": case "chi": case "zho": return "Chinese";
    case "ja": case "jpn": return "Japanese";
    case "ko": case "kor": return "Korean";
    case "ar": case "ara": return "Arabic";
    case "hi": case "hin": return "Hindi";
    case "nl": case "dut": case "nld": return "Dutch";
    case "pl": case "pol": return "Polish";
    case "uk": case "ukr": return "Ukrainian";
    case "tr": case "tur": return "Turkish";
    case "vi": case "vie": return "Vietnamese";
    case "sv": case "swe": return "Swedish";
    case "fi": case "fin": return "Finnish";
    case "el": case "gre": case "ell": return "Greek";
    case "he": case "heb": return "Hebrew";
    case "und": return "Unknown language";
    default: return code.strip ();
    }
}

/// The playlist and which one is playing.
public class VideoList : Object {
    public GenericArray<string> paths = new GenericArray<string> ();
    public int index = -1;
    public HashTable<string, int64?> lengths = new HashTable<string, int64?> (str_hash, str_equal);   // known lengths, ms

    public int count { get { return paths.length; } }
    public string? current { get { return index >= 0 && index < paths.length ? paths[index] : null; } }

    /// Adds videos (each once); returns the index of the first one given, to play it.
    public int add (string[] files) {
        int first = -1;
        foreach (var f in files) {
            int at = -1;
            for (int i = 0; i < paths.length; i++) if (paths[i] == f) at = i;
            if (at < 0) { paths.add (f); at = paths.length - 1; }
            if (first < 0) first = at;
        }
        return first;
    }

    public void remove_at (int i) {
        if (i < 0 || i >= paths.length) return;
        paths.remove_index (i);
        if (i < index) index--;
        else if (i == index) index = paths.length == 0 ? -1 : int.min (index, paths.length - 1);
    }

    public void clear () { paths = new GenericArray<string> (); index = -1; }

    /// Where to go after this one ends, by the repeat mode: -1 for nowhere (stop).
    public int after_end (string repeat) {
        if (paths.length == 0) return -1;
        if (repeat == "one") return index;
        if (index + 1 < paths.length) return index + 1;
        return repeat == "all" ? 0 : -1;
    }

    public int next (string repeat) {
        if (paths.length == 0) return -1;
        if (index + 1 < paths.length) return index + 1;
        return repeat == "all" ? 0 : index;
    }

    public int previous (string repeat) {
        if (paths.length == 0) return -1;
        if (index > 0) return index - 1;
        return repeat == "all" ? paths.length - 1 : 0;
    }

    /// The deck's TRACK: 02/05, or --/-- with nothing open.
    public string track_text () {
        if (paths.length == 0 || index < 0) return "--/--";
        return "%02d/%02d".printf (index + 1, paths.length);
    }

    /// "5 videos · 2 h 41 min" (the total once every length is known).
    public string summary () {
        if (paths.length == 0) return "Empty";
        var s = paths.length == 1 ? "1 video" : "%d videos".printf (paths.length);
        int64 total = 0;
        foreach (var p in paths) {
            var l = lengths.lookup (p);
            if (l == null) return s;
            int64 v = l;
            total += v;
        }
        return s + " · " + video_total_text (total);
    }
}

/// The videos in a folder, by name (numbers in names in order: "Part 2" before "Part 10").
public string[] videos_in (string folder) {
    var names = new GenericArray<string> ();
    try {
        var d = Dir.open (folder);
        string? n;
        while ((n = d.read_name ()) != null) if (!n.has_prefix (".") && video_file (n)) names.add (n);
    } catch (Error e) { }
    names.sort ((a, b) => strcmp (a.collate_key_for_filename (), b.collate_key_for_filename ()));
    string[] list = {};
    foreach (var n in names) list += Path.build_filename (folder, n);
    return list;
}

/// Where a video was left.
public class Resume : Object {
    public string path = "";
    public int64 position;      // ms
    public int64 length;        // ms
    public int64 when;          // seconds since 1970
}

/// What Video remembers, in ~/.config/redstaros/video.json: its settings, and where each video was left (the 50
/// most recent). A video watched to its last minute, or for less than half a minute, isn't kept.
public class VideoMemory : Object {
    public string file;
    public int volume = 80;
    public bool muted;
    public double speed = 1.0;
    public string repeat = "off";
    public bool show_list;
    public bool subtitles = true;
    public GenericArray<Resume> places = new GenericArray<Resume> ();

    public VideoMemory (string file) { this.file = file; }

    public static string default_file () {
        return Path.build_filename (Environment.get_user_config_dir (), "redstaros", "video.json");
    }

    public void load () {
        string text;
        try { FileUtils.get_contents (file, out text); } catch (Error e) { return; }
        var p = new Json.Parser ();
        try { p.load_from_data (text); } catch (Error e) { return; }
        var r = p.get_root ();
        if (r == null || r.get_node_type () != Json.NodeType.OBJECT) return;
        var o = r.get_object ();
        if (o.has_member ("volume")) volume = clamp_int ((int) o.get_int_member ("volume"), 0, 100);
        if (o.has_member ("muted")) muted = o.get_boolean_member ("muted");
        if (o.has_member ("speed")) speed = video_step_speed (o.get_double_member ("speed"), 0);
        if (o.has_member ("repeat")) { var rp = o.get_string_member ("repeat"); repeat = rp == "all" || rp == "one" ? rp : "off"; }
        if (o.has_member ("show_list")) show_list = o.get_boolean_member ("show_list");
        if (o.has_member ("subtitles")) subtitles = o.get_boolean_member ("subtitles");
        if (o.has_member ("places") && o.get_member ("places").get_node_type () == Json.NodeType.ARRAY) {
            foreach (var n in o.get_array_member ("places").get_elements ()) {
                if (n.get_node_type () != Json.NodeType.OBJECT) continue;
                var po = n.get_object ();
                if (!po.has_member ("path")) continue;
                var x = new Resume ();
                x.path = po.get_string_member ("path");
                x.position = po.has_member ("position") ? po.get_int_member ("position") : 0;
                x.length = po.has_member ("length") ? po.get_int_member ("length") : 0;
                x.when = po.has_member ("when") ? po.get_int_member ("when") : 0;
                places.add (x);
            }
        }
    }

    public void save () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("volume"); b.add_int_value (volume);
        b.set_member_name ("muted"); b.add_boolean_value (muted);
        b.set_member_name ("speed"); b.add_double_value (speed);
        b.set_member_name ("repeat"); b.add_string_value (repeat);
        b.set_member_name ("show_list"); b.add_boolean_value (show_list);
        b.set_member_name ("subtitles"); b.add_boolean_value (subtitles);
        b.set_member_name ("places");
        b.begin_array ();
        foreach (var x in places) {
            b.begin_object ();
            b.set_member_name ("path"); b.add_string_value (x.path);
            b.set_member_name ("position"); b.add_int_value (x.position);
            b.set_member_name ("length"); b.add_int_value (x.length);
            b.set_member_name ("when"); b.add_int_value (x.when);
            b.end_object ();
        }
        b.end_array ();
        b.end_object ();
        var g = new Json.Generator ();
        g.root = b.get_root ();
        g.pretty = true;
        try {
            DirUtils.create_with_parents (Path.get_dirname (file), 0700);
            FileUtils.set_contents (file, g.to_data (null));
        } catch (Error e) { }
    }

    private int find (string path) {
        for (int i = 0; i < places.length; i++) if (places[i].path == path) return i;
        return -1;
    }

    /// Notes where a video is; a finished one (or barely started) is forgotten instead.
    public void remember (string path, int64 position, int64 length, int64 now) {
        int i = find (path);
        if (i >= 0) places.remove_index (i);
        if (position < 30000 || (length > 0 && position > length - 60000)) return;
        var x = new Resume ();
        x.path = path; x.position = position; x.length = length; x.when = now;
        places.insert (0, x);
        while (places.length > 50) places.remove_index (places.length - 1);
    }

    public void forget (string path) { int i = find (path); if (i >= 0) places.remove_index (i); }

    /// Where to start this video: where it was left, a few seconds back, or the beginning.
    public int64 start_at (string path) {
        int i = find (path);
        return i < 0 ? 0 : int64.max (0, places[i].position - 5000);
    }

    /// "Carry on watching": the most recent, still on this computer, at most `max`.
    public GenericArray<Resume> recent (int max = 4) {
        var list = new GenericArray<Resume> ();
        foreach (var x in places) if (list.length < max && FileUtils.test (x.path, FileTest.IS_REGULAR)) list.add (x);
        return list;
    }
}

// ── thumbnails ──

/// The biggest side of a thumbnail, in pixels: the freedesktop.org specification's "large".
public const int VIDEO_THUMB_SIZE = 256;
/// A frame that varies less than this (the variance of its colour bytes) is too flat to show: black between
/// scenes, a fade, a blank card. GNOME's Totem uses the same mark.
public const double VIDEO_FRAME_FLAT = 256.0;

/// Where a video's thumbnail is kept, as the freedesktop.org thumbnail specification has it, so that Files shows
/// the same picture: ~/.cache/thumbnails/large/, named by the MD5 of the video's URI.
public string video_thumb_file (string path, string size = "large", string? cache = null) {
    var uri = File.new_for_path (path).get_uri ();
    return Path.build_filename (cache ?? Environment.get_user_cache_dir (), "thumbnails", size,
                                Checksum.compute_for_string (ChecksumType.MD5, uri) + ".png");
}

/// When a file was last changed, in whole seconds (the thumbnail's Thumb::MTime), or -1 when it can't be read.
public int64 video_modified (string path) {
    try {
        var info = File.new_for_path (path).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE);
        if (!info.has_attribute (FileAttribute.TIME_MODIFIED)) return -1;
        return (int64) info.get_attribute_uint64 (FileAttribute.TIME_MODIFIED);
    } catch (Error e) { return -1; }
}

/// Where in a video to look for its picture, in ms: a tenth of the way in (past most opening titles), then a third,
/// then two thirds; the start, when its length isn't known.
public int64[] video_thumb_times (int64 length_ms) {
    if (length_ms <= 0) return { 0 };
    return { length_ms / 10, length_ms / 3, length_ms * 2 / 3 };
}

/// A frame's size made to fit in a square of `box` pixels, its shape kept (and at least a pixel each way).
public void video_thumb_fit (int width, int height, int box, out int w, out int h) {
    if (width <= 0 || height <= 0) { w = h = box; return; }
    if (width <= box && height <= box) { w = width; h = height; return; }
    if (width >= height) { w = box; h = int.max (1, (int) Math.round ((double) height * box / width)); }
    else { h = box; w = int.max (1, (int) Math.round ((double) width * box / height)); }
}

/// How much a frame varies: the variance of its colour bytes (alpha, and the padding at the ends of rows, left
/// out). Black, white or a single colour scores 0.
public double video_frame_variety (uint8[] pixels, int width, int height, int stride, int channels) {
    if (width <= 0 || height <= 0 || channels < 3 || pixels.length < (height - 1) * stride + width * channels) return 0;
    double sum = 0, squares = 0;
    int64 n = 0;
    for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
            int at = y * stride + x * channels;
            for (int c = 0; c < 3; c++) { double v = pixels[at + c]; sum += v; squares += v * v; }
            n += 3;
        }
    }
    double mean = sum / n;
    return squares / n - mean * mean;
}

/// When a place was left, as the list says it: today, yesterday, Tuesday, 26 November.
public string video_when_text (int64 when, int64 now) {
    var t = new DateTime.from_unix_local (when);
    var n = new DateTime.from_unix_local (now);
    int days = n.get_day_of_year () - t.get_day_of_year () + (n.get_year () - t.get_year ()) * 365;
    if (days <= 0) return "today";
    if (days == 1) return "yesterday";
    if (days < 7) return t.format ("%A");
    return t.format ("%-d %B");
}

}
