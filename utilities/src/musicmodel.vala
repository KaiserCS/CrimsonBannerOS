// SPDX-License-Identifier: GPL-3.0-or-later
// Music's model: the albums in your Music folder (one per folder, tracks in their numbered order, read from their
// paths as the C# Music did, the tags filling in once GStreamer has read them), the queue (an album or loose tracks,
// shuffled or not, repeating, with songs put next), and the deck's times.
namespace Utility {

public const string[] MUSIC_EXTENSIONS = { ".mp3", ".flac", ".wav", ".m4a", ".opus", ".aac", ".ogg", ".aif", ".aiff", ".wv",
                                          ".ape", ".wma", ".mka", ".oga" };
public const string UNKNOWN_ARTIST = "Unknown artist";
public const int MUSIC_MAX_FILES = 50000;     // the most songs the shelf reads from the Music folder
public const string LOOSE_TRACKS = "Loose tracks";
private const string[] COVER_NAMES = { "cover", "folder", "front", "albumart", "album", "art" };
private const string[] COVER_EXTS = { ".jpg", ".jpeg", ".png", ".webp", ".bmp" };

public bool music_file (string path) {
    var l = path.down ();
    foreach (var e in MUSIC_EXTENSIONS) if (l.has_suffix (e)) return true;
    return false;
}

/// One song.
public class Track : Object {
    public string path = "";
    public string title = "";
    public string artist = UNKNOWN_ARTIST;
    public string album = "";
    public int number;
    public int disc;                // 0 when the album has one disc, or it isn't known
    public int64 length;            // ms; 0 until known
    public string? podcast;         // an episode: its podcast's feed
    public string? episode;         // and its id there

    public Track copy () {
        var t = new Track ();
        t.path = path; t.title = title; t.artist = artist; t.album = album; t.number = number; t.disc = disc; t.length = length;
        t.podcast = podcast; t.episode = episode;
        return t;
    }
}

/// One album: a folder of tracks.
public class Album : Object {
    public string key = "";         // its folder (or what it was made from)
    public string title = "";
    public string artist = UNKNOWN_ARTIST;
    public string? cover;           // a picture beside the tracks
    public int year;
    public GenericArray<Track> tracks = new GenericArray<Track> ();

    public int64 length () { int64 t = 0; foreach (var x in tracks) t += x.length; return t; }
    /// More than one disc: CD1 and CD2 in the names, folders or tags.
    public bool multi_disc () { foreach (var x in tracks) if (x.disc > 1) return true; return false; }
    public bool lengths_known () { foreach (var x in tracks) if (x.length <= 0) return false; return tracks.length > 0; }

    /// "11 songs · 41 min" (the time once every length is known).
    public string summary () {
        var s = tracks.length == 1 ? "1 song" : "%d songs".printf (tracks.length);
        return lengths_known () ? s + " · " + video_total_text (length ()) : s;
    }
}

private bool music_root (string folder) {
    var f = folder.down ();
    return f == "" || f == "music" || f == "musik" || f == "downloads";
}

private Regex? numbered_re;
private Regex? disc_folder_re;

/// A folder that holds one disc of an album (CD1, CD 2, Disc 3, Disk4): its number, else 0.
public int disc_folder (string name) {
    if (disc_folder_re == null) {
        try { disc_folder_re = new Regex ("^\\s*(?:cd|disc|disk)\\s*(\\d{1,2})\\s*$", RegexCompileFlags.CASELESS); }
        catch (Error e) { }
    }
    MatchInfo? m = null;
    if (disc_folder_re != null && disc_folder_re.match (name, 0, out m) && m != null) return int.parse (m.fetch (1));
    return 0;
}

/// The disc a song's folder holds when it sits inside an album's (Album/CD2/…), else 0. A CD1 folder straight in
/// the Music folder is an album of its own.
private int disc_of_folder (string dir) {
    int n = disc_folder (Path.get_basename (dir));
    var above = Path.get_dirname (dir);
    return n > 0 && above != dir && !music_root (Path.get_basename (above).down ()) ? n : 0;
}

/// The folder an album is kept by: the song's own, or the one above it when that's a disc's folder (Album/CD2/…).
public string album_folder (string path) {
    var dir = Path.get_dirname (path);
    return disc_of_folder (dir) > 0 ? Path.get_dirname (dir) : dir;
}

/// The artist an "Artist - Album" folder names, or null.
public string? folder_artist (string folder) {
    var name = Path.get_basename (folder);
    int dash = name.index_of (" - ");
    return dash > 0 ? name.substring (0, dash).strip () : null;
}

/// A track's number, disc, title, artist and album as far as its path tells them: Artist/Album/01 - Title.flac,
/// Artist - Album/03. Title.mp3, Mix/07 Artist - Title.ogg, CD1-02 Title.flac, Album/CD2/01 Title.flac, Title.opus …
public Track track_from_path (string path) {
    if (numbered_re == null) {
        try { numbered_re = new Regex ("^\\s*(?:(?:cd|disc|disk)\\s*(\\d+)\\s*[-._ ]\\s*)?(\\d{1,3})(?:\\s*[-._)]\\s*|\\s+)(.+)$", RegexCompileFlags.CASELESS); }
        catch (Error e) { }
    }
    var t = new Track ();
    t.path = path;
    var base_name = Path.get_basename (path);
    int dot = base_name.last_index_of_char ('.');
    var name = (dot > 0 ? base_name.substring (0, dot) : base_name).replace ("_", " ").strip ();
    MatchInfo? m = null;
    if (numbered_re != null && numbered_re.match (name, 0, out m) && m != null) {
        int n = int.parse (m.fetch (2));
        if (n < 200) {
            // every group fetched before name changes: the match reads the string it was given
            var d = m.fetch (1);
            var title = m.fetch (3).strip ();
            t.number = n;
            if (d != null && d != "") t.disc = int.parse (d);
            name = title;
        }
    }
    var dir = Path.get_dirname (path);
    // Album/CD2/01 Title.flac: the disc's folder, then the album's
    int disc = disc_of_folder (dir);
    if (disc > 0) { t.disc = disc; dir = Path.get_dirname (dir); }
    var album = Path.get_basename (dir);
    var parent = Path.get_basename (Path.get_dirname (dir));
    if (dir == "." || dir == "/") album = "";
    // "Artist - Album" folders
    int dash = album.index_of (" - ");
    if (dash > 0) { t.artist = album.substring (0, dash).strip (); album = album.substring (dash + 3).strip (); }
    else if (!music_root (album) && !music_root (parent) && parent != "/" && parent != ".") t.artist = parent;
    // "Artist - Title" file names win over the folder
    dash = name.index_of (" - ");
    if (dash > 0) { t.artist = name.substring (0, dash).strip (); name = name.substring (dash + 3).strip (); }
    if (album == "" || music_root (album)) album = LOOSE_TRACKS;
    t.album = album;
    t.title = name != "" ? name : base_name;
    return t;
}

/// The album's cover beside its tracks: cover.jpg, folder.png, front.jpg …, or the only picture there.
public string? find_cover (string dir) {
    var pics = new GenericArray<string> ();
    try {
        var d = Dir.open (dir);
        string? n;
        while ((n = d.read_name ()) != null) {
            var l = n.down ();
            foreach (var e in COVER_EXTS) if (l.has_suffix (e)) { pics.add (n); break; }
        }
    } catch (Error e) { return null; }
    pics.sort ((a, b) => strcmp (a, b));
    foreach (var want in COVER_NAMES) {
        foreach (var p in pics) { var stem = p.down (); stem = stem.substring (0, stem.last_index_of_char ('.')); if (stem == want) return Path.build_filename (dir, p); }
        foreach (var p in pics) if (p.down ().has_prefix (want)) return Path.build_filename (dir, p);
    }
    return pics.length == 1 ? Path.build_filename (dir, pics[0]) : null;
}

public delegate string? CoverFinder (string dir);

/// One album per folder, tracks in their numbered order (unnumbered last, by name); albums by artist, then title,
/// "Unknown artist" last.
public GenericArray<Album> group_albums (string[] files, CoverFinder? cover = null) {
    var by_dir = new HashTable<string, GenericArray<Track>> (str_hash, str_equal);
    var dirs = new GenericArray<string> ();
    foreach (var f in files) {
        if (!music_file (f)) continue;
        var d = album_folder (f);
        var list = by_dir.lookup (d);
        if (list == null) { list = new GenericArray<Track> (); by_dir.insert (d, list); dirs.add (d); }
        list.add (track_from_path (f));
    }
    var albums = new GenericArray<Album> ();
    foreach (var d in dirs) {
        var tracks = by_dir.lookup (d);
        sort_tracks (tracks);
        var a = new Album ();
        a.key = d;
        a.title = tracks[0].album;
        string? only = tracks[0].artist;
        foreach (var t in tracks) if (t.artist != only) { only = null; break; }
        // songs with a guest on some: the "Artist - Album" folder still says whose album it is
        a.artist = only ?? folder_artist (d) ?? "Various artists";
        a.cover = cover != null ? cover (d) : find_cover (d);
        // a two-disc album with its cover in a disc's folder
        var first_dir = Path.get_dirname (tracks[0].path);
        if (a.cover == null && first_dir != d) a.cover = cover != null ? cover (first_dir) : find_cover (first_dir);
        a.tracks = tracks;
        albums.add (a);
    }
    sort_albums (albums);
    return albums;
}

/// An album's order: by disc, then number (unnumbered last), then file name.
public int compare_tracks (Track a, Track b) {
    int da = int.max (1, a.disc), db = int.max (1, b.disc);
    if (da != db) return da < db ? -1 : 1;
    int na = a.number == 0 ? int.MAX : a.number, nb = b.number == 0 ? int.MAX : b.number;
    if (na != nb) return na < nb ? -1 : 1;
    return Path.get_basename (a.path).down ().collate (Path.get_basename (b.path).down ());
}

public void sort_tracks (GenericArray<Track> tracks) { tracks.sort (compare_tracks); }

/// The number a list shows for a song: 4, or 2-04 on a two-disc album.
public string track_label (Track t, int index, bool multi_disc) {
    int n = t.number > 0 ? t.number : index + 1;
    return multi_disc ? "%d-%02d".printf (int.max (1, t.disc), n) : n.to_string ();
}

public void sort_albums (GenericArray<Album> albums) {
    albums.sort ((a, b) => {
        int ua = a.artist == UNKNOWN_ARTIST ? 1 : 0, ub = b.artist == UNKNOWN_ARTIST ? 1 : 0;
        if (ua != ub) return ua - ub;
        int c = a.artist.down ().collate (b.artist.down ());
        return c != 0 ? c : a.title.down ().collate (b.title.down ());
    });
}

/// The music folder: XDG_MUSIC_DIR (the system knows it), else ~/Music.
public string music_folder () {
    return Environment.get_user_special_dir (UserDirectory.MUSIC) ?? Path.build_filename (Environment.get_home_dir (), "Music");
}

/// Every music file under a folder (hidden ones and the Podcasts folder left out), at most `max`. Links are
/// followed (music kept on another drive and linked in), each real folder read once, so a link back up can't loop.
public string[] music_files_in (string root, int max = MUSIC_MAX_FILES) {
    string[] found = {};
    var seen = new HashTable<string, bool> (str_hash, str_equal);
    var stack = new GenericArray<string> ();
    stack.add (root);
    while (stack.length > 0 && found.length < max) {
        var dir = stack[stack.length - 1];
        stack.remove_index (stack.length - 1);
        var real = Posix.realpath (dir) ?? dir;
        if (seen.contains (real)) continue;
        seen.add (real);
        try {
            var d = Dir.open (dir);
            string? n;
            while ((n = d.read_name ()) != null && found.length < max) {
                if (n.has_prefix (".")) continue;
                var p = Path.build_filename (dir, n);
                if (FileUtils.test (p, FileTest.IS_DIR)) { if (!(dir == root && n == "Podcasts")) stack.add (p); }
                else if (music_file (n) && FileUtils.test (p, FileTest.IS_REGULAR)) found += p;
            }
        } catch (Error e) { }
    }
    return found;
}

/// The shelf's search: every word in the album's title, artist, or one of its songs.
public bool album_matches (Album a, string query) {
    foreach (var w in query.down ().split (" ")) {
        if (w == "") continue;
        bool hit = a.title.down ().contains (w) || a.artist.down ().contains (w);
        if (!hit) foreach (var t in a.tracks) if (t.title.down ().contains (w)) { hit = true; break; }
        if (!hit) return false;
    }
    return true;
}

/// Files dropped or opened, played as one disc in the order given (a whole folder's: that album).
public Album loose_album (string[] files) {
    string? dir = null;
    bool one_dir = true;
    foreach (var f in files) { var d = Path.get_dirname (f); if (dir == null) dir = d; else if (d != dir) one_dir = false; }
    if (one_dir && files.length > 0) {
        var g = group_albums (files);
        if (g.length == 1) return g[0];
    }
    var a = new Album ();
    a.key = "loaded:" + (files.length > 0 ? files[0] : "");
    a.title = "Loaded tracks";
    string? only = null;
    bool same = true;
    for (int i = 0; i < files.length; i++) {
        var t = track_from_path (files[i]);
        t.number = i + 1;
        if (only == null) only = t.artist; else if (t.artist != only) same = false;
        a.tracks.add (t);
    }
    a.artist = same && only != null ? only : "Various artists";
    return a;
}

/// What plays, in which order: the disc's tracks, shuffled or not, with songs put next, and where it is.
public class PlayQueue : Object {
    public GenericArray<Track> tracks = new GenericArray<Track> ();   // the disc, in its own order
    public int[] order = {};                                           // the play order: indices into tracks
    public int pos = -1;                                               // where in order
    public string repeat = "off";                                      // off, all, one
    public bool shuffle;
    public GenericArray<Track> next_up = new GenericArray<Track> ();  // put next by hand: played before the disc goes on
    public Track? playing;                                             // what's playing now (a disc track or one put next)
    public int failures;                                               // songs that couldn't play, one after another

    public void load (GenericArray<Track> list, int start = 0, uint32 seed = 0) {
        tracks = list;
        next_up = new GenericArray<Track> ();
        failures = 0;
        make_order (start, seed);
        playing = current;
    }

    /// Puts the disc's tracks in their proper order once their tags are read, keeping what's playing and what
    /// comes after it: in the disc's new order, or the same shuffled order.
    public void sort_tracks () {
        Track[] was = {};
        foreach (var i in order) was += tracks[i];
        Track? now = index >= 0 ? tracks[index] : null;
        Utility.sort_tracks (tracks);
        var at = new HashTable<Track, int> (direct_hash, direct_equal);
        for (int i = 0; i < tracks.length; i++) at.insert (tracks[i], i);
        int[] o = {};
        if (shuffle) foreach (var t in was) o += at.lookup (t);
        else for (int i = 0; i < tracks.length; i++) o += i;
        order = o;
        if (now != null) for (int i = 0; i < order.length; i++) if (order[i] == at.lookup (now)) pos = i;
    }

    /// A song played: whatever failed before it is forgotten.
    public void played () { failures = 0; }

    /// The song that couldn't play is skipped: the next (moving on even when repeating one), or null once every song
    /// on the disc, or ten in a row, have failed.
    public Track? after_failure () {
        failures++;
        if (failures >= int.min (10, tracks.length + next_up.length)) return null;
        return advance (repeat != "off");
    }

    /// The play order; shuffled, the chosen track comes first and the rest in a fixed random order.
    public void make_order (int first, uint32 seed = 0) {
        int[] o = {};
        for (int i = 0; i < tracks.length; i++) o += i;
        if (shuffle && o.length > 1) {
            // if/else, not ?:, which valac 0.56.16 refuses for a Rand ("duplicating `Rand' instance")
            Rand r;
            if (seed != 0) r = new Rand.with_seed (seed);
            else r = new Rand ();
            for (int i = o.length - 1; i > 0; i--) { int j = r.int_range (0, i + 1); int t = o[i]; o[i] = o[j]; o[j] = t; }
            if (first >= 0 && first < tracks.length) {
                int at = 0;
                for (int i = 0; i < o.length; i++) if (o[i] == first) at = i;
                int t = o[0]; o[0] = o[at]; o[at] = t;
            }
            order = o;
            pos = 0;
        } else {
            order = o;
            pos = clamp_int (first, 0, int.max (0, tracks.length - 1));
            if (tracks.length == 0) pos = -1;
        }
    }

    public void set_shuffle (bool on, uint32 seed = 0) {
        int now = index;
        shuffle = on;
        make_order (now >= 0 ? now : 0, seed);
    }

    /// The disc's track at pos (its index in tracks), or -1.
    public int index { get { return pos >= 0 && pos < order.length ? order[pos] : -1; } }
    public Track? current {
        owned get {
            int i = index;
            if (i < 0 || i >= tracks.length) return null;
            Track t = tracks[i];
            return t;
        }
    }

    public void jump (int track_index) {
        for (int i = 0; i < order.length; i++) if (order[i] == track_index) { pos = i; break; }
        playing = current;
    }

    /// Plays this song after the one playing (before the disc goes on).
    public void put_next (Track t) { next_up.insert (0, t); }
    /// Adds this song to the end of what's put next.
    public void put_last (Track t) { next_up.add (t); }

    /// After a track ends: one put next, the same again (repeat one), the disc's next, back to its start (repeat
    /// all), or nothing (null: the end).
    public Track? after_end () {
        if (repeat == "one" && playing != null) return playing;
        return advance (repeat == "all");
    }

    /// The Next key: like a track ending, except "repeat one" moves on too.
    public Track? next () { return advance (repeat != "off"); }

    private Track? advance (bool wrap) {
        if (next_up.length > 0) { playing = next_up[0]; next_up.remove_index (0); return playing; }
        if (order.length == 0) return null;
        if (pos + 1 < order.length) pos++;
        else if (wrap) pos = 0;
        else return null;
        playing = current;
        return playing;
    }

    /// The Previous key goes back a track (or to the last, repeating all); the caller restarts the track instead
    /// when it's more than a few seconds in.
    public Track? previous () {
        if (order.length == 0) return null;
        if (pos > 0) pos--;
        else if (repeat == "all") pos = order.length - 1;
        playing = current;
        return playing;
    }

    /// The deck's TRACK: 04/11, --/-- with nothing.
    public string track_text () {
        if (tracks.length == 0 || index < 0) return "--/--";
        return "%02d/%02d".printf (index + 1, tracks.length);
    }
}

/// The deck's TIME: 01:42, 63:05 (minutes past an hour, as a CD player shows them).
public string lcd_time (int64 ms) {
    int s = (int) (int64.max (0, ms) / 1000);
    return "%02d:%02d".printf (s / 60, s % 60);
}

}
