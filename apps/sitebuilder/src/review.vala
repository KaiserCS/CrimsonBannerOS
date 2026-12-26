// SPDX-License-Identifier: GPL-3.0-or-later
// A look over the site before it's published: what readers would trip on, and what can't be taken back.
namespace SiteBuilder {

public class Finding : Object {
    /// It has to be put right first.
    public bool must;
    public string words;
    /// Where it is; -1 for the site as a whole.
    public int page = -1;
    public int part = -1;
    public Finding (bool must, string words, int page = -1, int part = -1) { this.must = must; this.words = words; this.page = page; this.part = part; }
}

public class Review : Object {
    // as a signed site can have them (browser/src/site-model.vala)
    private const int64 MOST_BYTES = 100 << 20;
    private const int MOST_FILES = 2000;

    public static GenericArray<Finding> of (Site s, string? folder, Date today) {
        var found = new GenericArray<Finding> ();
        if (s.name.strip () == "") found.add (new Finding (true, "The site has no name."));
        bool any = false;
        for (int j = 0; j < s.pages[0].parts.length; j++) if (!s.pages[0].parts[j].blank) any = true;
        if (!any) found.add (new Finding (true, "The front page is empty.", 0));
        for (int i = 0; i < s.pages.length; i++) {
            var p = s.pages[i];
            var on = p.front ? "the front page" : "“%s”".printf (p.title);
            if (p.title.strip () == "") found.add (new Finding (true, "A page has no title.", i));
            bool full = false;
            for (int j = 0; j < p.parts.length; j++) {
                if (p.parts[j].blank) { found.add (new Finding (false, "“%s” on %s is empty, so readers won't see it.".printf (p.parts[j].name, on), i, j)); continue; }
                full = true;
                part (s, p.parts[j], i, j, on, folder, today, found);
            }
            if (!full && !p.front) found.add (new Finding (false, "“%s” has nothing on it but its title.".printf (p.title), i));
        }
        if (folder != null) size (folder, found);
        return found;
    }

    private static void part (Site s, Part p, int i, int j, string on, string? folder, Date today, GenericArray<Finding> found) {
        var name = "“%s” on %s".printf (p.name, on);
        if (p.kind.id == "picture" && p.values["alt"].strip () == "" && p.values["plain"] == "")
            found.add (new Finding (true, "A picture on %s doesn't say what it shows. Describe it, or say it's only decoration.".printf (on), i, j));
        bool film = p.kind.id == "video";
        if (film && p.values["alt"].strip () == "") found.add (new Finding (true, "%s doesn't say what it shows, for people who can't see it.".printf (name), i, j));
        if ((film || p.kind.id == "sound") && p.values["plain"] == "") {
            if (p.values["words"].strip () == "") found.add (new Finding (true, "%s has nothing for people who can't hear it. Write what's said, or say there are no words in it.".printf (name), i, j));
            if (film && p.values["captions"] == "") found.add (new Finding (false, "%s has no captions, which let people who can't hear it follow along as it plays.".printf (name), i, j));
        }
        if ((p.kind.entry != "" || film || p.kind.id == "sound") && p.values["title"].strip () == "" && p.kind.id != "steps") found.add (new Finding (false, "%s has no heading, which people who listen to a page find their way by.".printf (name), i, j));
        var d = Date ();
        if (p.kind.id == "event" && Writer.day (p.values["date"], out d) && d.compare (today) < 0) found.add (new Finding (false, "%s was on %s, which has passed.".printf (name, Writer.long_day (d)), i, j));
        bool mail = false, phone = false;
        var w = new Writer (s, s.pages[i], false);
        for (int e = -1; e < p.entries.length; e++) {
            var v = p.at (e);
            if (e >= 0 && v.blank) continue;
            foreach (var f in e < 0 ? p.kind.fields : p.kind.entry_fields) {
                var t = v[f.key];
                if (f.ask == Ask.LINK && t == "" && (p.kind.id == "papers" || p.kind.id == "sites" || v["key"] != ""))
                    found.add (new Finding (false, "“%s” on %s doesn't open anything yet.".printf (p.kind.id == "event" ? v["key"] : v["title"], on), i, j));
                else if (f.ask == Ask.LINK && t != "" && (w.address (t) == "" || gone (folder, t)))
                    found.add (new Finding (true, "“%s” on %s has a link that goes nowhere.".printf (p.kind.id == "event" ? v["key"] : v["title"], on), i, j));
                if (f.ask == Ask.PICTURE && gone (folder, t)) found.add (new Finding (true, "The file of a picture on %s is gone from the site's folder. Choose it again.".printf (on), i, j));
                if ((f.ask == Ask.SOUND || f.ask == Ask.VIDEO || f.ask == Ask.CAPTIONS) && gone (folder, t)) found.add (new Finding (true, "The file of %s is gone from the site's folder. Choose it again.".printf (name), i, j));
                if (f.ask != Ask.LINE && f.ask != Ask.TEXT) continue;
                if (f.ask == Ask.TEXT) lost (w, t, folder, on, i, j, found);
                mail |= Regex.match_simple ("[^\\s@]+@[^\\s@]+\\.[a-z]{2,}", t, RegexCompileFlags.CASELESS);
                phone |= Regex.match_simple ("(?<![\\d/-])(?:\\+|\\(?\\d)(?:[ ().-]{0,2}\\d){8,14}(?![\\d/-])", t);
            }
        }
        if (mail || phone) found.add (new Finding (false, "%s has what looks like %s. Leave out a person's own unless they agreed to everybody having it.".printf (name, mail && phone ? "an email address and a phone number" : mail ? "an email address" : "a phone number"), i, j));
    }

    /// A file of the site that isn't in its folder, nor waiting beside it.
    private static bool gone (string? folder, string path) {
        return folder != null && Site.media_name (path) && !FileUtils.test (Path.build_filename (folder, path), FileTest.EXISTS)
            && !FileUtils.test (Path.build_filename (folder, Site.UNUSED, path), FileTest.EXISTS);
    }

    private static void lost (Writer w, string text, string? folder, string on, int i, int j, GenericArray<Finding> found) {
        try {
            MatchInfo m;
            new Regex ("\\[([^\\[\\]]+)\\]\\(([^()\\s]+)\\)").match (text, 0, out m);
            while (m.matches ()) {
                if (w.address (m.fetch (2)) == "" || gone (folder, m.fetch (2))) found.add (new Finding (true, "“%s” on %s has a link that goes nowhere.".printf (m.fetch (1), on), i, j));
                m.next ();
            }
        } catch (RegexError e) { }
    }

    private static void size (string folder, GenericArray<Finding> found) {
        int files = 0;
        int64 bytes = 0;
        count (folder, ref files, ref bytes);
        if (files > MOST_FILES) found.add (new Finding (true, "It has %d files. A site can have up to %d.".printf (files, MOST_FILES)));
        if (bytes > MOST_BYTES) found.add (new Finding (true, "It's %s. A site can have up to 100 MB.".printf (format_size (bytes))));
    }
    private static void count (string at, ref int files, ref int64 bytes) {
        try {
            var d = Dir.open (at);
            unowned string? n;
            while ((n = d.read_name ()) != null) {
                var path = Path.build_filename (at, n);
                if (n.has_prefix (".") || FileUtils.test (path, FileTest.IS_SYMLINK)) continue;
                if (FileUtils.test (path, FileTest.IS_DIR)) { count (path, ref files, ref bytes); continue; }
                files++;
                bytes += File.new_for_path (path).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NOFOLLOW_SYMLINKS).get_size ();
            }
        } catch (Error e) { }
    }
}

}
