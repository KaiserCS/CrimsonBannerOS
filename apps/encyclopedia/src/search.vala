// SPDX-License-Identifier: GPL-3.0-or-later
// One encyclopedia open: its file, its indexes, and what a search finds in it. Every method here may take a while
// (the file can be on a slow drive), so the window calls them from a thread.
namespace Encyclopedia {

/// An article found, or taken by chance.
public class Found : Object {
    public string address;          // as ZimFile.find () takes it
    public string title;
    public string other_name = "";  // the name that matched, where it isn't the title
    public string words = "";       // where the words are, or how the article begins; \x01 and \x02 round the words looked for
}

public class Book : Object {
    public ZimFile zim { get; private set; }
    public string file { get { return zim.file; } }
    /// The same for every edition ("wikipedia_en_chemistry"), so saved articles outlast the file.
    public string name { get; private set; }
    public string title { get; private set; }
    public string summary { get; private set; }
    public string language { get; private set; }
    public string flavour { get; private set; }
    public string date { get; private set; }            // "2026-10-12"
    public string source { get; private set; }          // "en.wikipedia.org"
    public string publisher { get; private set; }
    public int64 articles { get; private set; }

    private Mutex busy = Mutex ();
    private Index? titles;
    private Index? texts;
    private bool opened;

    public Book (string file) throws Error {
        zim = new ZimFile (file);
        var stem = Path.get_basename (file);
        if (stem.down ().has_suffix (".zim")) stem = stem.substring (0, stem.length - 4);
        name = zim.about ("Name");
        if (name == "") name = stem;
        title = zim.about ("Title");
        if (title == "") title = stem.replace ("_", " ");
        summary = zim.about ("Description");
        language = zim.about ("Language");
        flavour = zim.about ("Flavour").replace ("_", "");
        date = zim.about ("Date");
        source = zim.about ("Source");
        publisher = zim.about ("Publisher");
        articles = zim.articles ();
    }

    /// Whether the words in the articles can be searched, and not only the names.
    public bool searches_text { get { busy.lock (); open_indexes (); bool has = texts != null; busy.unlock (); return has; } }

    private void open_indexes () {
        if (opened) return;
        opened = true;
        titles = zim.index ("title");
        texts = zim.index ("fulltext");
    }

    private Found found (Entry e, Entry real) {
        var f = new Found ();
        f.address = zim.address (real);
        f.title = real.title;
        if (e.number != real.number && bare (e.title) != bare (real.title)) f.other_name = e.title;
        return f;
    }

    /// A name without its case, accents and punctuation, to compare.
    public static string bare (string s) {
        var b = new StringBuilder ();
        unichar c;
        int i = 0;
        var d = s.normalize (-1, NormalizeMode.ALL) ?? s;
        while (d.get_next_char (ref i, out c)) if (c.isalnum ()) b.append_unichar (c.tolower ());
        return b.str;
    }

    /// Articles by name: the one called just that, then names that begin so, then names with those words in them.
    public GenericArray<Found> by_name (string typed, int most, Cancellable? cancel = null) throws ZimError {
        var result = new GenericArray<Found> ();
        var words = tidy (typed);
        if (words == "") return result;
        var seen = new GenericSet<uint32> (direct_hash, direct_equal);
        var begin = zim.beginning (words, most * 4, cancel);
        var want = bare (words);
        // the shortest name is the nearest to what was typed; an article comes before another name for one
        begin.sort_with_data ((a, b) => {
            bool ea = bare (a.title) == want, eb = bare (b.title) == want;
            if (ea != eb) return ea ? -1 : 1;
            if (a.redirect != b.redirect) return a.redirect ? 1 : -1;
            int d = a.title.char_count () - b.title.char_count ();
            return d != 0 ? d : strcmp (a.title, b.title);
        });
        // half the places at most for these, when there's an index to fill the rest
        busy.lock ();
        open_indexes ();
        bool indexed = titles != null;
        busy.unlock ();
        for (int i = 0; i < begin.length && result.length < (indexed ? most / 2 : most); i++) {
            if (cancel != null && cancel.is_cancelled ()) return result;
            add (result, seen, begin[i]);
        }
        if (!indexed) return result;
        busy.lock ();
        var paths = titles.find (words, most);
        busy.unlock ();
        foreach (var p in paths) {
            if (result.length >= most) break;
            if (cancel != null && cancel.is_cancelled ()) return result;
            var e = zim.find_indexed (p);
            if (e != null) add (result, seen, e);
        }
        for (int i = most / 2; i < begin.length && result.length < most; i++) add (result, seen, begin[i]);
        return result;
    }

    private void add (GenericArray<Found> result, GenericSet<uint32> seen, Entry e) throws ZimError {
        var real = zim.resolve (e);
        if (!real.is_page || real.number in seen) return;
        seen.add (real.number);
        result.add (found (e, real));
    }

    /// Articles with those words in them, the best first, each with the piece the words are in.
    public GenericArray<Found> by_text (string typed, int most, Cancellable? cancel = null) throws ZimError {
        var result = new GenericArray<Found> ();
        var words = tidy (typed);
        if (words == "") return result;
        busy.lock ();
        open_indexes ();
        string[] paths = {};
        if (texts != null) paths = texts.find (words, most);
        busy.unlock ();
        var seen = new GenericSet<uint32> (direct_hash, direct_equal);
        foreach (var p in paths) {
            if (cancel != null && cancel.is_cancelled ()) return result;
            var e = zim.find_indexed (p);
            if (e == null) continue;
            int before = result.length;
            add (result, seen, e);
            if (result.length == before) continue;
            var text = Html.reading (zim.text (e));
            busy.lock ();
            result[before].words = Html.decode (texts.snippet (words, text, 220)).strip ();
            busy.unlock ();
        }
        return result;
    }

    /// Some articles taken by chance, with how each begins.
    public GenericArray<Found> by_chance (int many, Cancellable? cancel = null) throws ZimError {
        var result = new GenericArray<Found> ();
        var seen = new GenericSet<uint32> (direct_hash, direct_equal);
        for (int tries = 0; tries < many * 4 && result.length < many; tries++) {
            if (cancel != null && cancel.is_cancelled ()) break;
            var e = zim.any_page ();
            if (e == null) break;
            if (e.number in seen) continue;
            seen.add (e.number);
            var words = Html.beginning (zim.text (e), 170);
            if (words == "") continue;      // lists and the like, where there's something better
            var f = found (e, e);
            f.words = words;
            result.add (f);
        }
        return result;
    }

    /// What was typed with single spaces, and no longer than a name can be.
    public static string tidy (string typed) {
        var b = new StringBuilder ();
        foreach (var w in typed.strip ().split_set (" \t\n_")) if (w != "") {
            if (b.len + w.length > 200) break;
            if (b.len > 0) b.append_c (' ');
            b.append (w);
        }
        return b.str;
    }

    /// "October 2026", or "" when the file doesn't say.
    public static string month (string date) {
        var p = date.split ("-");
        if (p.length < 2) return "";
        int y = int.parse (p[0]), m = int.parse (p[1]);
        if (y < 1990 || y > 9000 || m < 1 || m > 12) return "";
        return new DateTime.utc (y, m, 1, 0, 0, 0).format ("%B %Y");
    }

    public string month_text { owned get { return month (date); } }

    /// What a flavour leaves out, in plain words.
    public static string flavour_text (string flavour) {
        switch (flavour) {
        case "mini": return "Introductions only";
        case "nopic": return "Without pictures";
        case "maxi": return "With pictures";
        default: return "Complete";
        }
    }
}

}
