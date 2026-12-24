// SPDX-License-Identifier: GPL-3.0-or-later
// Theater Mode's model: names of films and episodes, .nfo files, a library on disk, sites, the kept choices, a
// gamepad's reports, where a press of an arrow lands, and the on-screen keyboard. Its argument is data/sites.json.
using Theater;

string dir;

void eq (string? got, string? want, string what) {
    if (got != want) error ("%s: got «%s», expected «%s»", what, got ?? "(null)", want ?? "(null)");
}
void yes (bool ok, string what) { if (!ok) error ("%s", what); }

void put (string name, string words = "") {
    var path = Path.build_filename (dir, name);
    DirUtils.create_with_parents (Path.get_dirname (path), 0700);
    try { FileUtils.set_contents (path, words); } catch (Error e) { error ("%s", e.message); }
}

void film (string name, string title, int year) {
    string t;
    int y;
    film_name (name, out t, out y);
    eq ("%s|%d".printf (t, y), "%s|%d".printf (title, year), name);
}

void episode (string name, string? want) {
    string show, title;
    int s, n;
    eq (episode_name (name, out show, out s, out n, out title) ? "%s|%d|%d|%s".printf (show, s, n, title) : null, want, name);
}

void names () {
    film ("Metropolis (1927)", "Metropolis", 1927);
    film ("Nosferatu.1922.1080p.BluRay.x264", "Nosferatu", 1922);
    film ("2001 A Space Odyssey (1968)", "2001 A Space Odyssey", 1968);
    film ("1984", "1984", 0);
    film ("The_General_[1926]", "The General", 1926);
    film ("Dr. Mabuse the Gambler (1922)", "Dr. Mabuse the Gambler", 1922);
    film ("Some.Film.720p.WEB-DL", "Some Film", 0);
    film ("Holiday in the garden", "Holiday in the garden", 0);
    film ("Blade Runner 2049 (2017)", "Blade Runner 2049", 2017);
    film ("Броненосец Потёмкин (1925)", "Броненосец Потёмкин", 1925);
    episode ("Show.Name.S01E02.The.Title.720p.HDTV", "Show Name|1|2|The Title");
    episode ("Show Name 1x02", "Show Name|1|2|");
    episode ("s03e10 - The last one", "|3|10|The last one");
    episode ("Show S01E01-E02 Double", "Show|1|1|Double");
    episode ("Metropolis (1927)", null);
    episode ("Clip 1920x1080", null);
    yes (season_folder ("Season 2") == 2 && season_folder ("S02") == 2 && season_folder ("Specials") == 0 && season_folder ("Summer") == -1, "season folders");
}

void nfo () {
    var f = read_nfo ("<?xml version=\"1.0\"?>\n<movie><title>Strike &amp; win</title><year>1925</year><actor><name>A</name><title>no</title></actor><plot><![CDATA[A <b>strike</b>.]]></plot><director>One</director><director>Two</director></movie>\nhttps://example.org/");
    eq (f.lookup ("title"), "Strike & win", "a title");
    eq (f.lookup ("plot"), "A <b>strike</b>.", "a plot");
    eq (f.lookup ("director"), "One", "the first director");
    eq (f.lookup ("name"), null, "an actor's name isn't the film's");
    yes (read_nfo ("https://example.org/film/1").size () == 0, "an address by itself");
    yes (read_nfo ("").size () == 0, "nothing");
}

void library () {
    put ("Metropolis (1927)/movie file.mkv");
    put ("Metropolis (1927)/Poster.JPG");
    put ("Metropolis (1927)/fanart.jpg");
    put ("Metropolis (1927)/movie.nfo", "<movie><title>Metropolis</title><runtime>153</runtime><director>Fritz Lang</director></movie>");
    put ("Metropolis (1927)/movie file-trailer.mkv");
    put ("The General (1926).mp4");
    put ("The General (1926)-poster.png");
    put ("A Trip to the Moon (1902).mp4");
    put ("garden.mp4");
    put ("notes.txt");
    put ("Harvest (1931)/VIDEO_TS/VIDEO_TS.IFO");
    put ("Harvest (1931)/VIDEO_TS/VTS_01_1.VOB");
    put ("Harvest (1931)/poster.jpg");
    put ("Backup of my files (2020).iso");
    put (".hidden (1950).mkv");
    put ("Decoy/Season 1/Decoy S01E10.mkv");
    put ("Decoy/Season 1/Decoy S01E02 Stranglehold.mkv");
    put ("Decoy/Season 1/Decoy S01E02 Stranglehold.nfo", "<episodedetails><plot>Two.</plot></episodedetails>");
    put ("Decoy/Specials/Decoy S00E01.mkv");
    put ("Decoy/Season 2/Decoy S02E01.mkv");
    put ("Decoy/poster.jpg");
    put ("Decoy/tvshow.nfo", "<tvshow><title>Decoy: Police Woman</title><premiered>1957-10-14</premiered></tvshow>");
    put ("Loose.Show.S01E01.mkv");
    FileUtils.symlink (dir, Path.build_filename (dir, "Decoy", "round again"));
    var l = Library.read ({ dir, dir });
    var titles = "";
    foreach (var f in l.films) titles += "%s (%d);".printf (f.title, f.year);
    eq (titles, "The General (1926);Harvest (1931);Metropolis (1927);A Trip to the Moon (1902);", "films, in order without their articles");
    yes (l.films[1].path.has_suffix ("Harvest (1931)") && l.films[1].poster.has_suffix ("poster.jpg"), "a DVD copied as a folder is one film");
    var m = l.films[2];
    yes (m.poster.has_suffix ("Poster.JPG") && m.still.has_suffix ("fanart.jpg") && m.minutes == 153, "Metropolis's pictures and length");
    eq (m.facts (), "1927, 2 h 33 min, directed by Fritz Lang", "a film's facts");
    yes (l.films[0].poster.has_suffix ("-poster.png") && l.films[3].poster == null, "a poster is its own film's");
    yes (l.others.length == 1 && l.others[0].title == "garden", "a home video isn't a film");
    yes (l.shows.length == 2, "two shows");
    var s = l.shows[0];
    eq (s.title, "Decoy: Police Woman", "the show's own name");
    yes (s.year == 1957 && s.poster != null && s.episodes.length == 4, "the show");
    var order = "";
    foreach (var e in s.episodes) order += "%d.%d ".printf (e.season, e.number);
    eq (order, "1.2 1.10 2.1 0.1 ", "episodes in order, specials last");
    eq (s.episodes[0].label (), "Stranglehold", "an episode's name");
    eq (s.episodes[0].plot, "Two.", "an episode's plot");
    eq (s.episodes[1].label (), "Episode 10", "an episode without one");
    eq (s.facts (), "2 seasons, 4 episodes", "a show's facts");
    yes (s.after (s.episodes[1].path) == s.episodes[2] && s.after (s.episodes[3].path) == null, "what's next");
    Show? of;
    yes (l.episode_at (s.episodes[2].path, out of) == s.episodes[2] && of == s && l.film_at (m.path) == m, "found by file");
    yes (Library.read ({ "/nowhere at all" }).films.length == 0, "a folder that isn't there");
    yes (finds ("mel TRIP", "A Trip, Méliès") && !finds ("trip sun", "A Trip"), "finding");
}

void sites (string file) {
    string json = "";
    GenericArray<SiteGroup> d = new GenericArray<SiteGroup> ();
    try { FileUtils.get_contents (file, out json); d = read_directory (json); } catch (Error e) { error ("sites.json: %s", e.message); }
    int n = 0;
    var seen = new GenericSet<string> (str_hash, str_equal);
    foreach (var g in d) foreach (var s in g.sites) {
        n++;
        yes (s.url.has_prefix ("https://") && web_address (s.url), "%s is encrypted".printf (s.title));
        yes (s.colour in ENAMELS && s.about != "" && s.by != "", "%s says what it is and who runs it".printf (s.title));
        yes (seen.add (s.url), "%s is there once".printf (s.title));
    }
    yes (n >= 15, "the directory's sites");
    eq (site_host ("https://www.Example.org/a?b"), "example.org", "a host");
    yes (!web_address ("javascript:alert(1)") && !web_address ("file:///etc/passwd") && !web_address ("https://") && !web_address ("words"), "only web pages");

    var c = new Choices (Path.build_filename (dir, "theater.json"));
    yes (!c.load (), "no choices yet");
    c.start_wall (d);
    yes (c.sites.length == 5, "the wall to begin with");
    int before = c.sites.length;
    yes (c.toggle (new Site ("Example", "https://example.org/")) && c.sites.length == before + 1, "added");
    yes (!c.toggle (new Site ("Example", "https://example.org")) && c.sites.length == before, "the same page without its slash, taken off");
    c.toggle (new Site ("Example", "https://example.org/", "rose"));
    c.move_first (c.on_wall ("https://example.org/"));
    c.video_folders = { "/films" };
    c.page_size = 1.75;
    yes (c.cursor && c.site_pictures, "a cursor and pictures to begin with");
    c.cursor = c.site_pictures = false;
    yes (c.save (), "saved");
    var k = new Choices (c.file);
    yes (k.load () && k.sites.length == c.sites.length && k.sites[0].title == "Example" && k.sites[0].colour == "rose", "the wall kept");
    yes (k.page_size == 1.75 && !k.cursor && !k.site_pictures && "/films" in k.folders (), "the rest kept");
    // a file someone else wrote to
    put ("bad.json", """{"folders": [1, "/a"], "sites": [3, {"url": "javascript:alert(1)"}, {"url": "https://a.org/", "colour": "red; }"}], "page_size": 40}""");
    var b = new Choices (Path.build_filename (dir, "bad.json"));
    yes (b.load () && b.sites.length == 1 && b.sites[0].colour in ENAMELS && b.page_size == 2.0 && b.video_folders.length == 1, "a damaged file");
    put ("worse.json", "{");
    yes (!new Choices (Path.build_filename (dir, "worse.json")).load (), "half a file");
}

void remote () {
    var p = new Pad ();
    yes (p.report (Pad.BUTTON | Pad.FIRST, 0x130, 1) == Theater.Action.NONE, "a pad's first report isn't a press");
    yes (p.report (Pad.BUTTON, 0x130, 1) == Theater.Action.OK && p.report (Pad.BUTTON, 0x130, 0) == Theater.Action.NONE, "A is OK, once");
    yes (p.report (Pad.AXIS, 16, -32767) == Theater.Action.LEFT && p.held == Theater.Action.LEFT, "the direction pad is held");
    p.report (Pad.AXIS, 16, 0);
    yes (p.held == Theater.Action.NONE, "and let go");
    p.report (Pad.AXIS, 0, 6000);
    yes (p.left_x == 0 && p.leaning () == Theater.Action.NONE, "a resting stick");
    p.report (Pad.AXIS, 0, 32767);
    yes (p.left_x > 0.99 && p.leaning () == Theater.Action.RIGHT, "a leaning one");
    p.report (Pad.AXIS, 1, -32768);
    yes (p.left_y <= -0.99, "all the way up");

    yes (nearest ({ 0, 100, 200 }, { 90, 90, 90 }, 150) == 1 && nearest ({}, {}, 1) == -1, "the nearest below");
    yes (scrolled (0, 1000, 3000, 950, 200, 96) == 246, "scrolled just enough");
    yes (scrolled (500, 1000, 3000, 550, 200, 96) == 454 && scrolled (0, 1000, 900, 700, 200, 96) == 0 && scrolled (0, 1000, 3000, 2900, 100, 96) == 2000, "back, and to the ends");
}

void keyboard () {
    foreach (var kind in new Kind[] { Kind.WORDS, Kind.ADDRESS, Kind.EMAIL, Kind.NUMBER }) foreach (var face in new Face[] { Face.LETTERS, Face.SYMBOLS, Face.ACCENTS })
        foreach (var capitals in new bool[] { false, true }) foreach (var secret in new bool[] { false, true }) foreach (var many in new bool[] { false, true }) {
            var rows = keyboard_rows (kind, face, capitals, secret, many);
            yes (rows.length == EDIT_ROWS.length, "a row for each of the editing keys");
            bool pad = kind == Kind.NUMBER && face == Face.LETTERS;
            foreach (var r in rows) {
                int wide = 0;
                bool space = false;
                foreach (var w in r.split (" ")) { wide += key_span (w, kind, face); if (w == "space") space = true; }
                int across = pad ? PAD_ACROSS : KEYS_ACROSS;
                yes (space ? wide < across : wide == across, "a full row: " + r);
            }
        }
    yes ("Q W" in keyboard_rows (Kind.WORDS, Face.LETTERS, true)[1] && "É" in keyboard_rows (Kind.WORDS, Face.ACCENTS, true)[1], "capitals, accented too");
    yes (keyboard_rows (Kind.WORDS, Face.LETTERS, true)[3].has_prefix ("shift Z"), "but not of the keys that do something");
    yes (".com" in keyboard_rows (Kind.ADDRESS, Face.LETTERS)[4] && "@" in keyboard_rows (Kind.EMAIL, Face.LETTERS)[4], "an address's keys");
    yes ("show" in keyboard_rows (Kind.WORDS, Face.LETTERS, false, true)[4] && "line" in keyboard_rows (Kind.WORDS, Face.LETTERS, false, false, true)[4], "a password's, and a longer text's");

    var t = new Typing ("Pelí");
    t.left ();
    t.type ("ó");
    eq (t.before + "|" + t.after, "Peló|í", "typed in the middle");
    t.rub_out ();
    t.rub_out_after ();
    t.rub_out_after ();
    eq (t.text, "Pel", "rubbed out on either side");
    t.to_start ();
    t.rub_out ();
    t.left ();
    t.right ();
    eq (t.before + "|" + t.after, "P|el", "from the start");
    t.to_end ();
    t.right ();
    eq (t.before, "Pel", "to the end");
    t.clear ();
    t.rub_out ();
    eq (t.text, "", "cleared");

    var g = new Guesses ();
    g.add ("The Internet Archive", "https://archive.org/", "archive.org");
    g.add ("ARTE", "https://www.arte.tv/", "arte.tv");
    g.add ("Los Olvidados", "Los Olvidados");
    g.add ("Ártico", "Ártico");
    g.add ("Again", "Ártico");
    eq (offered (g, ""), "", "nothing before a letter");
    eq (offered (g, "ar"), "The Internet Archive, ARTE, Ártico", "by the address, and whatever the accents");
    eq (offered (g, "INT"), "The Internet Archive", "a word further on");
    eq (offered (g, "olv"), "Los Olvidados", "and another");
    eq (offered (g, "rte"), "", "not the middle of a word");
    g.at_once = true;
    eq (offered (g, "", 2), "The Internet Archive, ARTE", "the first, at once");
}
string offered (Guesses g, string so_far, int most = 4) {
    string[] s = {};
    foreach (var o in g.best (so_far, most)) s += o.label;
    return string.joinv (", ", s);
}

void clear (string d) {
    try {
        var l = Dir.open (d);
        string? n;
        while ((n = l.read_name ()) != null) {
            var p = Path.build_filename (d, n);
            if (FileUtils.test (p, FileTest.IS_DIR) && !FileUtils.test (p, FileTest.IS_SYMLINK)) clear (p); else FileUtils.unlink (p);
        }
    } catch (Error e) { }
    DirUtils.remove (d);
}

/// However bright the picture, white words and the quieter ones (@quiet in theater.css) can be read on the wall.
void lit_wall () {
    var white = new uint8[LAMP_W * LAMP_H * 3];
    for (int i = 0; i < white.length; i++) white[i] = 255;
    var halves = new uint8[white.length];           // black, and the brightest yellow
    for (int i = 0; i < halves.length; i++) halves[i] = (i / 3) % LAMP_W < LAMP_W / 2 || i % 3 == 2 ? 0 : 255;
    double quiet = 0.2126 * linear (0xD2 / 255.0) + 0.7152 * linear (0xD4 / 255.0) + 0.0722 * linear (0xD8 / 255.0);
    int n = 0;
    foreach (var wall in new Bytes[] { new Bytes (wall_lit_by (white)), new Bytes (wall_lit_by (halves)), new Bytes (wall_lit_by (pool_of (1, 1, 1))) }) {
        unowned uint8[] p = wall.get_data ();
        yes (p.length == WALL_W * WALL_H * 3, "the wall's size");
        double most = 0, least = 1;
        for (int i = 0; i < p.length; i += 3) {
            double l = 0.2126 * linear (p[i] / 255.0) + 0.7152 * linear (p[i + 1] / 255.0) + 0.0722 * linear (p[i + 2] / 255.0);
            most = double.max (most, l);
            least = double.min (least, l);
        }
        yes ((quiet + 0.05) / (most + 0.05) >= 4.5, "picture %d: words on a wall as light as %.3f".printf (n, most));
        yes (most > 0.03, "picture %d: the wall is lit".printf (n));
        yes (n != 1 || least < 0.001, "the dark half of a picture leaves the wall dark");
        n++;
    }
}

string listed (GenericArray<IconLink> icons) {
    var s = new StringBuilder ();
    foreach (var i in icons) s.append ("%s %d;".printf (i.url, i.size));
    return s.str;
}

void icons () {
    string manifest;
    eq (listed (icons_in_page ("""<!doctype html><LINK REL="shortcut icon" href=/favicon.ico><link rel='apple-touch-icon' href='touch.png?a=1&amp;b=2'>
        <link rel="icon" sizes="16x16 512x512" href="//cdn.example.org/big.png"><link rel="icon" sizes="192x192" href="https://example.org/m.png">
        <link rel="stylesheet" href="a.css"><link rel="manifest" href="/app/site.webmanifest"><link rel="icon" href="http://example.org/plain.png">""",
        "https://example.org/films/", out manifest)),
        "https://example.org/films/touch.png?a=1&b=2 180;https://example.org/m.png 192;https://cdn.example.org/big.png 512;https://example.org/favicon.ico 32;", "a page's pictures");
    eq (manifest, "https://example.org/app/site.webmanifest", "a page's manifest");
    eq (listed (icons_in_page ("<p>nothing <link", "https://example.org/", out manifest)), "", "a page with none");
    eq (manifest, null, "no manifest");
    eq (listed (icons_in_manifest ("""{"icons":[{"src":"a.png","sizes":"48x48"},{"src":"mono.png","sizes":"512x512","purpose":"monochrome"},{"src":"b.svg","sizes":"any"},7]}""",
        "https://example.org/app/m.json")), "https://example.org/app/b.svg 512;https://example.org/app/a.png 48;", "a manifest's pictures");
    eq (listed (icons_in_manifest ("[1]", "https://example.org/")), "", "a manifest that isn't one");
}

int main (string[] args) {
    Intl.setlocale (LocaleCategory.ALL, "C.UTF-8");
    try { dir = DirUtils.make_tmp ("theater-test-XXXXXX"); } catch (Error e) { error ("%s", e.message); }
    names ();
    nfo ();
    library ();
    sites (args[1]);
    remote ();
    keyboard ();
    lit_wall ();
    icons ();
    clear (dir);
    print ("theater: ok\n");
    return 0;
}
