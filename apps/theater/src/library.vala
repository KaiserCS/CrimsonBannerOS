// SPDX-License-Identifier: GPL-3.0-or-later
// What's in the person's folders, sorted for the couch: films, shows by season and episode, and the videos that are
// neither. Everything is read from the files themselves: their names, and the .nfo files and pictures beside them that
// Kodi and other media centres keep there, so a library arranged for one of those shows the same here. Nothing is
// looked up online and nothing is written into the folders. No GTK.
namespace Theater {

/// A film, or a video that isn't one.
public class Film : Object {
    public string path = "";
    public string title = "";
    public int year;                // 0 when nothing says
    public string plot = "";
    public int minutes;             // from the .nfo; 0 when it isn't known
    public string genre = "";
    public string director = "";
    public string? poster;          // upright, beside the film
    public string? still;           // wide
    public int64 added;             // when its file last changed, seconds since 1970
    /// Whether anything says it's a film: a year in its name, an .nfo or a poster. The rest are "Other videos".
    public bool known;

    /// "1927, 2 h 33 min, directed by Fritz Lang": as much as is known.
    public string facts () {
        string[] f = {};
        if (year > 0) f += year.to_string ();
        if (minutes > 0) f += Utility.video_total_text ((int64) minutes * 60000);
        if (director != "") f += "directed by " + director;
        else if (genre != "") f += genre;
        return string.joinv (", ", f);
    }
}

public class Episode : Object {
    public string path = "";
    public string show = "";
    public string title = "";       // "" when neither the name nor an .nfo gives one
    public int season;              // 0 is for specials
    public int number;
    public string plot = "";
    public string? still;
    public int64 added;

    public string place () { return season == 0 ? "Special %d".printf (number) : "Season %d, episode %d".printf (season, number); }
    public string label () { return title != "" ? title : "Episode %d".printf (number); }
}

public class Show : Object {
    public string title = "";
    public string folder = "";      // "" for episodes lying loose
    public int year;
    public string plot = "";
    public string? poster;
    public string? still;
    public GenericArray<Episode> episodes = new GenericArray<Episode> ();

    public int[] seasons () {
        int[] s = {};
        foreach (var e in episodes) if (!(e.season in s)) s += e.season;
        return s;                   // the episodes are in order, so these are too
    }

    /// "2 seasons, 16 episodes".
    public string facts () {
        int n = 0;
        foreach (var s in seasons ()) if (s > 0) n++;
        var e = how_many (episodes.length, "episode", "episodes");
        return n > 1 ? "%d seasons, %s".printf (n, e) : e;
    }

    /// What comes after an episode, or null after the last.
    public Episode? after (string path) {
        for (int i = 0; i + 1 < episodes.length; i++) if (episodes[i].path == path) return episodes[i + 1];
        return null;
    }
}

/// "1 film", "3 films".
public string how_many (int n, string one, string many) { return "%d %s".printf (n, n == 1 ? one : many); }

// ── names ──

private Regex pattern (string p) {
    try { return new Regex (p, RegexCompileFlags.CASELESS | RegexCompileFlags.OPTIMIZE); }
    catch (Error e) { error ("theater: %s", e.message); }
}

/// Words that start the part of a file's name about the file and not the film.
private const string JUNK = "\\b(2160p|1080p|1080i|720p|576p|480p|4k|uhd|hdr10|hdr|blu-?ray|bdrip|brrip|web-?dl|webrip|hdtv|dvdrip|dvd|x264|x265|h\\.?264|h\\.?265|hevc|xvid|divx|aac|ac3|dts|remux|remastered|proper|repack)\\b";

/// Dots and underscores as spaces, one space at a time, and nothing left hanging at the end.
private string spaced (string text) {
    // dots stand for spaces only in a name that has no spaces of its own: "Dr. Mabuse" keeps its dot
    var t = text.replace ("_", " ");
    if (!(" " in t.strip ())) t = t.replace (".", " ");
    try { t = pattern ("\\s+").replace (t, -1, 0, " "); } catch (Error e) { }
    t = t.strip ();
    while (t.has_suffix ("-") || t.has_suffix ("(") || t.has_suffix ("[") || t.has_suffix (",")) t = t.substring (0, t.length - 1).strip ();
    while (t.has_prefix ("-")) t = t.substring (1).strip ();
    return t;
}

private string without_extension (string name) {
    int dot = name.last_index_of_char ('.');
    return dot > 0 ? name.substring (0, dot) : name;
}

/// A film's title and year from its file's or folder's name: "Metropolis (1927)", "Nosferatu.1922.1080p.BluRay".
public void film_name (string name, out string title, out int year) {
    year = 0;
    var t = name;
    MatchInfo m;
    // the last year in the name that isn't its beginning: "2001 A Space Odyssey (1968)"
    int cut = -1;
    if (pattern ("[\\s._(\\[-]((?:18|19|20)\\d\\d)(?=$|[\\s._)\\]-])").match (t, 0, out m)) {
        try {
            do {
                int from, to;
                m.fetch_pos (0, out from, out to);
                int y = int.parse (m.fetch (1));
                if (from > 0 && y >= 1888 && y <= new DateTime.now_local ().get_year () + 1) { cut = from; year = y; }
            } while (m.next ());
        } catch (Error e) { }
    }
    if (cut > 0) t = t.substring (0, cut);
    else if (pattern (JUNK).match (t, 0, out m)) {
        int from, to;
        m.fetch_pos (0, out from, out to);
        if (from > 0) t = t.substring (0, from);
    }
    title = spaced (t);
    if (title == "") title = spaced (name);
}

/// An episode's show, season, number and title from its name: "Show.Name.S01E02.The.Title.720p", "Show 1x02".
public bool episode_name (string name, out string show, out int season, out int number, out string title) {
    show = ""; title = ""; season = 0; number = 0;
    MatchInfo m;
    if (!pattern ("(?:^|[\\s._\\[(-])(?:s(\\d{1,2})[\\s._-]?e(\\d{1,3})|(\\d{1,2})x(\\d{2,3}))(?:-?e\\d{1,3})*(?=$|[\\s._\\])-])").match (name, 0, out m)) return false;
    var s = m.fetch (1);
    bool letters = s != null && s != "";
    season = int.parse (letters ? s : m.fetch (3));
    number = int.parse (letters ? m.fetch (2) : m.fetch (4));
    int from, to;
    m.fetch_pos (0, out from, out to);
    show = spaced (name.substring (0, from));
    var rest = to < name.length ? name.substring (to) : "";
    if (rest.has_prefix (")") || rest.has_prefix ("]")) rest = rest.substring (1);
    if (pattern (JUNK).match (rest, 0, out m)) { m.fetch_pos (0, out from, out to); rest = rest.substring (0, from); }
    title = spaced (rest);
    return true;
}

/// A folder that holds one season: "Season 2", "S02", "Specials". -1 for any other.
public int season_folder (string name) {
    MatchInfo m;
    if (name.down () == "specials") return 0;
    if (pattern ("^(?:season|series|s)[\\s._-]*(\\d{1,2})$").match (name, 0, out m)) return int.parse (m.fetch (1));
    return -1;
}

// ── .nfo files ──

/// The facts at the top level of a Kodi .nfo, by element name; the first of each. Such files sometimes end in a bare
/// web address, or are nothing but one: what came before the first mistake is kept.
public HashTable<string, string> read_nfo (string text) {
    var r = new NfoReader ();
    r.read (text);
    return r.facts;
}

private class NfoReader {
    public HashTable<string, string> facts = new HashTable<string, string> (str_hash, str_equal);
    private int depth;
    private string at = "";
    private StringBuilder words = new StringBuilder ();
    private const MarkupParser PARSER = { begin, end, letters, null, null };

    public void read (string text) {
        try { new MarkupParseContext (PARSER, MarkupParseFlags.TREAT_CDATA_AS_TEXT, this, null).parse (text, -1); } catch (Error e) { }
    }
    private void begin (MarkupParseContext c, string name, string[] keys, string[] values) throws MarkupError {
        if (++depth == 2) { at = name; words.truncate (0); }
    }
    private void end (MarkupParseContext c, string name) throws MarkupError {
        if (depth-- != 2 || facts.contains (at)) return;
        var t = words.str.strip ();
        if (t != "") facts.insert (at, t);
    }
    private void letters (MarkupParseContext c, string text, size_t length) throws MarkupError {
        if (depth == 2) words.append_len (text, (ssize_t) length);
    }
}

private HashTable<string, string>? nfo_at (string file) {
    try {
        var info = File.new_for_path (file).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE);
        if (info.get_size () > 1024 * 1024) return null;
        string text;
        FileUtils.get_contents (file, out text);
        if (!text.validate ()) text = text.make_valid ();
        var f = read_nfo (text);
        return f.size () > 0 ? f : null;
    } catch (Error e) { return null; }
}

private int year_in (HashTable<string, string> f) {
    foreach (var k in new string[] { "year", "premiered", "aired" }) {
        var v = f.lookup (k);
        if (v != null && v.length >= 4) { int y = int.parse (v.substring (0, 4)); if (y >= 1888 && y < 2200) return y; }
    }
    return 0;
}

// ── folders ──

/// One folder's names, so its pictures are found without asking the disk about each.
private class Listing : Object {
    public string dir;
    public string[] videos = {};
    public string[] folders = {};
    private HashTable<string, string> files = new HashTable<string, string> (str_hash, str_equal);   // lower case → as it is

    public Listing (string dir) {
        this.dir = dir;
        try {
            var d = Dir.open (dir);
            string? n;
            while ((n = d.read_name ()) != null) {
                if (n.has_prefix (".")) continue;
                if (FileUtils.test (Path.build_filename (dir, n), FileTest.IS_DIR)) { folders += n; continue; }
                files.insert (n.down (), n);
                if ((Utility.video_file (n) || (n.down ().has_suffix (".iso") && Utility.dvd_at (Path.build_filename (dir, n)))) && !extra (without_extension (n))) videos += n;
            }
        } catch (Error e) { }
        sort_names (ref videos);
        sort_names (ref folders);
    }

    public string? find (string name) {
        var n = files.lookup (name.down ());
        return n != null ? Path.build_filename (dir, n) : null;
    }

    /// The first there is of these pictures, .jpg or .png.
    public string? picture (string[] names) {
        foreach (var n in names) foreach (var e in new string[] { ".jpg", ".png", ".jpeg", ".webp" }) {
            var f = find (n + e);
            if (f != null) return f;
        }
        return null;
    }
}

private void sort_names (ref string[] names) {
    var a = new GenericArray<string> ();
    foreach (var n in names) a.add (n);
    a.sort ((x, y) => strcmp (x.collate_key_for_filename (), y.collate_key_for_filename ()));
    string[] r = {};
    foreach (var n in a) r += n;
    names = r;
}

/// Trailers and samples, which sit beside a film and aren't it.
private bool extra (string stem) {
    var s = stem.down ();
    return s == "sample" || s == "trailer" || s.has_suffix ("-sample") || s.has_suffix (".sample") || s.has_suffix ("-trailer") || s.has_suffix (".trailer");
}

/// A name to put things in order by: capitals aside, and without its leading article.
public string sort_name (string title) {
    var t = title.casefold ();
    foreach (var a in new string[] { "the ", "a ", "an " }) if (t.has_prefix (a) && t.length > a.length) return t.substring (a.length);
    return t;
}

public class Library : Object {
    public const int MAX_DEPTH = 8;
    public const int MAX_VIDEOS = 20000;

    public GenericArray<Film> films = new GenericArray<Film> ();
    public GenericArray<Film> others = new GenericArray<Film> ();
    public GenericArray<Show> shows = new GenericArray<Show> ();

    private HashTable<string, Show> by_name = new HashTable<string, Show> (str_hash, str_equal);
    private HashTable<string, bool> seen = new HashTable<string, bool> (str_hash, str_equal);
    private int count;

    /// Everything under these folders. Slow on a big or sleeping drive: on a thread of its own in the program.
    public static Library read (string[] roots) {
        var l = new Library ();
        foreach (var r in roots) l.walk (r, r, 0);
        l.films.sort ((a, b) => by_title (a.title, b.title, a.year, b.year));
        l.others.sort ((a, b) => a.added > b.added ? -1 : a.added < b.added ? 1 : strcmp (a.path, b.path));
        l.shows.sort ((a, b) => by_title (a.title, b.title, a.year, b.year));
        foreach (var s in l.shows) s.episodes.sort ((a, b) =>
            // specials come last
            a.season != b.season ? (a.season == 0 ? 1 : b.season == 0 ? -1 : a.season - b.season)
            : a.number != b.number ? a.number - b.number : strcmp (a.path, b.path));
        return l;
    }

    private static int by_title (string a, string b, int ay, int by) {
        int c = sort_name (a).collate (sort_name (b));
        return c != 0 ? c : ay - by;
    }

    /// Any video by its file: what plays after it, and what Carry on calls it.
    public Film? film_at (string path) {
        foreach (var f in films) if (f.path == path) return f;
        foreach (var f in others) if (f.path == path) return f;
        return null;
    }

    public Episode? episode_at (string path, out Show? show = null) {
        show = null;
        foreach (var s in shows) foreach (var e in s.episodes) if (e.path == path) { show = s; return e; }
        return null;
    }

    private void walk (string root, string dir, int depth) {
        if (depth > MAX_DEPTH || count >= MAX_VIDEOS) return;
        // each real folder once, so a link back up can't loop
        var real = Posix.realpath (dir) ?? dir;
        if (seen.contains (real)) return;
        seen.insert (real, true);
        var here = new Listing (dir);
        foreach (var v in here.videos) {
            if (count++ >= MAX_VIDEOS) return;
            string show, title;
            int season, number;
            if (episode_name (without_extension (v), out show, out season, out number, out title)) add_episode (root, here, v, show, season, number, title);
            else add_film (root, here, v);
        }
        foreach (var f in here.folders) {
            var sub = Path.build_filename (dir, f);
            // a DVD copied as a folder is one film
            if (f.up () != "VIDEO_TS" && Utility.dvd_folder (sub) != null) { if (count++ < MAX_VIDEOS) add_film (root, new Listing (sub), null); }
            else walk (root, sub, depth + 1);
        }
    }

    /// A film from its file in a folder, or with no name from a folder that's a DVD.
    private void add_film (string root, Listing here, string? name) {
        var stem = name != null ? without_extension (name) : Path.get_basename (here.dir);
        var f = new Film ();
        f.path = name != null ? Path.build_filename (here.dir, name) : here.dir;
        f.added = Utility.video_modified (f.path);
        string t;
        int y;
        film_name (stem, out t, out y);
        // a film alone in its folder can go by the folder's name, and has the folder's pictures
        bool alone = name == null || (here.videos.length == 1 && here.dir != root);
        if (alone && y == 0) {
            string ft;
            int fy;
            film_name (Path.get_basename (here.dir), out ft, out fy);
            if (fy > 0) { t = ft; y = fy; }
        }
        f.title = t;
        f.year = y;
        f.poster = here.picture ({ stem + "-poster", stem });
        f.still = here.picture ({ stem + "-fanart", stem + "-landscape", stem + "-thumb" });
        var nfo_file = here.find (stem + ".nfo");
        if (alone) {
            f.poster = f.poster ?? here.picture ({ "poster", "folder", "movie", "cover" });
            f.still = f.still ?? here.picture ({ "fanart", "backdrop", "landscape" });
            nfo_file = nfo_file ?? here.find ("movie.nfo");
        }
        var nfo = nfo_file != null ? nfo_at (nfo_file) : null;
        if (nfo != null) {
            f.title = nfo.lookup ("title") ?? f.title;
            int ny = year_in (nfo);
            if (ny > 0) f.year = ny;
            f.plot = nfo.lookup ("plot") ?? nfo.lookup ("outline") ?? "";
            f.minutes = Utility.clamp_int (int.parse (nfo.lookup ("runtime") ?? "0"), 0, 6000);
            f.genre = nfo.lookup ("genre") ?? "";
            f.director = nfo.lookup ("director") ?? "";
        }
        f.known = f.year > 0 || nfo != null || f.poster != null;
        if (f.known) films.add (f); else others.add (f);
    }

    private void add_episode (string root, Listing here, string name, string named, int season, int number, string title) {
        var stem = without_extension (name);
        // the show's folder: the one above a season's, or the one the episode is in
        string folder = here.dir;
        if (folder != root && season_folder (Path.get_basename (folder)) >= 0) folder = Path.get_dirname (folder);
        var e = new Episode ();
        e.path = Path.build_filename (here.dir, name);
        e.season = season;
        e.number = number;
        e.title = title;
        e.added = Utility.video_modified (e.path);
        e.still = here.picture ({ stem + "-thumb", stem });
        var nfo_file = here.find (stem + ".nfo");
        var nfo = nfo_file != null ? nfo_at (nfo_file) : null;
        if (nfo != null) {
            e.title = nfo.lookup ("title") ?? e.title;
            e.plot = nfo.lookup ("plot") ?? "";
        }
        bool own = folder != root && folder.has_prefix (root);
        string show_title = named;
        int year = 0;
        if (own) film_name (Path.get_basename (folder), out show_title, out year);
        else if (named != "") film_name (named, out show_title, out year);
        if (show_title == "") show_title = "Loose episodes";
        var key = show_title.casefold ();
        var s = by_name.lookup (key);
        if (s == null) {
            s = new Show ();
            s.title = show_title;
            s.year = year;
            if (own) {
                s.folder = folder;
                var top = folder == here.dir ? here : new Listing (folder);
                s.poster = top.picture ({ "poster", "folder", "cover", "season01-poster" });
                s.still = top.picture ({ "fanart", "backdrop", "landscape", "banner" });
                var sf = top.find ("tvshow.nfo");
                var sn = sf != null ? nfo_at (sf) : null;
                if (sn != null) {
                    s.title = sn.lookup ("title") ?? s.title;
                    s.plot = sn.lookup ("plot") ?? "";
                    int y = year_in (sn);
                    if (y > 0) s.year = y;
                }
            }
            by_name.insert (key, s);
            shows.add (s);
        }
        e.show = s.title;
        s.episodes.add (e);
    }
}

// ── finding ──

/// Whether every word of a search is in the text, capitals and accents aside.
public bool finds (string words, string text) {
    var t = plain (text);
    foreach (var w in plain (words).split (" ")) if (w != "" && !(w in t)) return false;
    return true;
}

/// Small letters without their accents, to compare by.
public string plain (string text) {
    var s = new StringBuilder ();
    unichar c;
    var d = text.normalize (-1, NormalizeMode.ALL) ?? text;
    for (int i = 0; d.get_next_char (ref i, out c);) if (!c.ismark ()) s.append_unichar (c);
    return s.str.casefold ();
}

}
