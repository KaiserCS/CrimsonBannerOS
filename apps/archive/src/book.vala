// SPDX-License-Identifier: GPL-3.0-or-later
// A book opened for reading: an EPUB (its spine, contents and pictures, read from the zip as needed, through
// libarchive) or a plain text file. Chapters become Blocks, which the reading room draws.
namespace PeoplesArchive {

public enum BlockKind { HEADING, PARAGRAPH, QUOTE, LIST_ITEM, PREFORMATTED, RULE, IMAGE, CAPTION }

/// A stretch of text with one style.
public class Run : Object {
    public string text;
    public bool italic;
    public bool bold;
    public bool mono;
    public bool small;
    public string? link;

    public Run (string text, bool italic = false, bool bold = false, bool mono = false, bool small = false, string? link = null) {
        this.text = text; this.italic = italic; this.bold = bold; this.mono = mono; this.small = small; this.link = link;
    }

    public bool same_style (Run o) {
        return italic == o.italic && bold == o.bold && mono == o.mono && small == o.small && link == o.link;
    }
}

/// One block of a chapter, ready to draw: a heading, a paragraph, a picture…
public class Block : Object {
    public BlockKind kind;
    /// Headings 1–6; the nesting depth of quotes and lists.
    public int level;
    public GenericArray<Run> runs = new GenericArray<Run> ();
    /// A picture's path inside the book.
    public string? image;
    /// An id a link can point at.
    public string? anchor;

    public Block (BlockKind kind, int level = 0) { this.kind = kind; this.level = level; }

    public string text {
        owned get {
            var sb = new StringBuilder ();
            for (int i = 0; i < runs.length; i++) sb.append (runs[i].text);
            return sb.str;
        }
    }
}

public class Chapter : Object {
    public string title;
    /// Inside the book (EPUB), or "" for a text file.
    public string path;
    public Chapter (string title, string path) { this.title = title; this.path = path; }
}

public class TocEntry : Object {
    public string title;
    public int chapter;
    public string? fragment;
    public int depth;
    public TocEntry (string title, int chapter, string? fragment = null, int depth = 0) {
        this.title = title; this.chapter = chapter; this.fragment = fragment; this.depth = depth;
    }
}

public errordomain BookError { INVALID }

public class Book : Object {
    public string title = "";
    public string author = "";
    public string language = "";
    public string rights = "";
    /// Where it came from, when the book says: a web page's address, for one Crimson Online made of a page.
    public string source = "";
    public string? cover_path;
    public GenericArray<Chapter> chapters = new GenericArray<Chapter> ();
    public GenericArray<TocEntry> contents = new GenericArray<TocEntry> ();

    private string? zip;          // the EPUB's file
    private string? text_;        // a plain text book's text
    private GenericArray<string> names = new GenericArray<string> ();   // the files in the zip

    public static Book open (string file) throws Error {
        var b = new Book ();
        if (is_zip (file)) b.load_epub (file);
        else b.load_text (file);
        return b;
    }

    public static bool is_zip (string file) {
        try {
            var s = File.new_for_path (file).read ();
            uint8 head[4];
            size_t got;
            s.read_all (head, out got);
            return got == 4 && head[0] == 'P' && head[1] == 'K' && head[2] == 3 && head[3] == 4;
        } catch (Error e) { return false; }
    }

    // ───────── EPUB ─────────

    private void load_epub (string file) throws Error {
        zip = file;
        // what's in it
        var a = new Archive.Read ();
        a.support_format_zip ();
        if (a.open_filename (file, 16384) != Archive.Result.OK) throw new BookError.INVALID ("It isn't a zip file People's Archive can open.");
        unowned Archive.Entry e;
        while (a.next_header (out e) == Archive.Result.OK) { names.add (e.pathname ()); a.read_data_skip (); }

        var container_text = read ("META-INF/container.xml");
        if (container_text == null) throw new BookError.INVALID ("This EPUB has no META-INF/container.xml.");
        var container = new XDoc (container_text);
        var rootfile = container.first ("rootfile");
        string? opf_path = rootfile != null ? X.attr (rootfile, "full-path") : null;
        if (opf_path == null) throw new BookError.INVALID ("This EPUB's container doesn't name its package.");
        var opf_text = read (opf_path);
        if (opf_text == null) throw new BookError.INVALID ("This EPUB's package %s is missing.".printf (opf_path));
        var opf = new XDoc (opf_text);
        var base_dir = dir (opf_path);

        Xml.Node* metadata = opf.first ("metadata");
        title = meta (metadata, "title");
        var creators = new GenericArray<string> ();
        if (metadata != null)
            foreach (var n in X.children (metadata, "creator")) {
                var t = clean (X.text (n));
                if (t.length > 0 && !contains (creators, t)) creators.add (t);
            }
        author = join (creators, ", ");
        language = meta (metadata, "language");
        rights = meta (metadata, "rights");
        source = meta (metadata, "source");

        // the manifest: id → path, type, properties
        var paths = new HashTable<string, string> (str_hash, str_equal);
        var types = new HashTable<string, string> (str_hash, str_equal);
        var props = new HashTable<string, string> (str_hash, str_equal);
        var ids = new GenericArray<string> ();
        Xml.Node* manifest = opf.first ("manifest");
        if (manifest != null)
            foreach (var it in X.children (manifest, "item")) {
                var id = X.attr (it, "id"); var href = X.attr (it, "href");
                if (id == null || href == null) continue;
                paths.insert (id, join_path (base_dir, href));
                types.insert (id, X.attr (it, "media-type") ?? "");
                props.insert (id, X.attr (it, "properties") ?? "");
                ids.add (id);
            }
        // the cover: EPUB 3's cover-image, or EPUB 2's <meta name="cover">
        for (int i = 0; i < ids.length && cover_path == null; i++)
            if (has_word (props.get (ids[i]), "cover-image")) cover_path = paths.get (ids[i]);
        if (cover_path == null && metadata != null)
            foreach (var m in X.children (metadata, "meta"))
                if (X.attr (m, "name") == "cover") {
                    var cid = X.attr (m, "content");
                    if (cid != null && paths.contains (cid)) cover_path = paths.get (cid);
                }

        // the spine: the chapters, in reading order
        Xml.Node* spine = opf.first ("spine");
        if (spine != null)
            foreach (var r in X.children (spine, "itemref")) {
                var idref = X.attr (r, "idref");
                if (idref == null || !paths.contains (idref)) continue;
                if (!types.get (idref).down ().contains ("html")) continue;
                chapters.add (new Chapter ("", paths.get (idref)));
            }
        if (chapters.length == 0) throw new BookError.INVALID ("This EPUB has nothing to read in its spine.");

        // the contents: EPUB 3's navigation document, else EPUB 2's NCX
        for (int i = 0; i < ids.length; i++)
            if (has_word (props.get (ids[i]), "nav")) {
                var nav = read (paths.get (ids[i]));
                if (nav != null) read_nav (nav, dir (paths.get (ids[i])));
                break;
            }
        if (contents.length == 0) {
            string? ncx = null;
            var toc_id = spine != null ? X.attr (spine, "toc") : null;
            if (toc_id != null && paths.contains (toc_id)) ncx = paths.get (toc_id);
            for (int i = 0; i < ids.length && ncx == null; i++)
                if (types.get (ids[i]) == "application/x-dtbncx+xml") ncx = paths.get (ids[i]);
            if (ncx != null) {
                var t = read (ncx);
                if (t != null) read_ncx (t, dir (ncx));
            }
        }
        // each chapter's title: its first entry in the contents, else its first heading, else its number
        for (int i = 0; i < chapters.length; i++) {
            string? t = null;
            for (int k = 0; k < contents.length && t == null; k++) if (contents[k].chapter == i) t = contents[k].title;
            if (t == null || t == "") {
                var blocks = chapter_blocks (i);
                for (int k = 0; k < blocks.length && (t == null || t == ""); k++) if (blocks[k].kind == BlockKind.HEADING) t = blocks[k].text;
            }
            chapters[i].title = t == null || t.strip () == "" ? "Part %d".printf (i + 1) : trim (t, 80);
        }
        if (contents.length == 0)
            for (int i = 0; i < chapters.length; i++) contents.add (new TocEntry (chapters[i].title, i));
        if (title.length == 0) title = name_without_extension (file);
    }

    private static string meta (Xml.Node* metadata, string name) {
        if (metadata == null) return "";
        foreach (var n in X.children (metadata, name)) {
            var t = clean (X.text (n));
            if (t.length > 0) return t;
        }
        return "";
    }

    private void read_nav (string text, string d) {
        try {
            var doc = new XDoc (text);
            Xml.Node* toc = null;
            foreach (var n in doc.all ("nav")) {
                var type = X.attr (n, "type");
                if (type != null && type.contains ("toc")) { toc = n; break; }
            }
            if (toc == null) toc = doc.first ("nav");
            if (toc == null) return;
            Xml.Node* top = X.descendant (toc, "ol");
            if (top == null) top = X.descendant (toc, "ul");
            if (top != null) walk_nav (top, d, 0);
        } catch (Error e) { }
    }

    private void walk_nav (Xml.Node* list, string d, int depth) {
        for (Xml.Node* li = list->children; li != null; li = li->next) {
            if (!X.named (li, "li")) continue;
            Xml.Node* a = X.child (li, "a");
            if (a == null) a = X.child (li, "span");
            if (a != null) {
                var href = X.attr (a, "href");
                if (href != null) add_entry (clean (X.text (a)), join_path (d, href), depth);
            }
            Xml.Node* sub = X.child (li, "ol");
            if (sub == null) sub = X.child (li, "ul");
            if (sub != null) walk_nav (sub, d, depth + 1);
        }
    }

    private void read_ncx (string text, string d) {
        try {
            var doc = new XDoc (text);
            Xml.Node* map = doc.first ("navMap");
            if (map != null) walk_ncx (map, d, 0);
        } catch (Error e) { }
    }

    private void walk_ncx (Xml.Node* parent, string d, int depth) {
        for (Xml.Node* p = parent->children; p != null; p = p->next) {
            if (!X.named (p, "navPoint")) continue;
            Xml.Node* label = X.child (p, "navLabel");
            Xml.Node* content = X.child (p, "content");
            var src = content != null ? X.attr (content, "src") : null;
            if (src != null) add_entry (clean (label != null ? X.text (label) : ""), join_path (d, src), depth);
            walk_ncx (p, d, depth + 1);
        }
    }

    private void add_entry (string t, string target, int depth) {
        int hash = target.index_of ("#");
        var path = hash >= 0 ? target.substring (0, hash) : target;
        string? frag = hash >= 0 ? target.substring (hash + 1) : null;
        for (int i = 0; i < chapters.length; i++)
            if (chapters[i].path == path) {
                if (t.length > 0) contents.add (new TocEntry (trim (t, 120), i, frag, depth));
                return;
            }
    }

    private string? find_name (string path) {
        for (int i = 0; i < names.length; i++) if (names[i] == path) return names[i];
        for (int i = 0; i < names.length; i++) if (names[i].down () == path.down ()) return names[i];
        return null;
    }

    /// A file inside the book, as bytes (null when there's none, or when it's over 30 MB).
    public Bytes? read_bytes (string path) {
        if (zip == null) return null;
        var name = find_name (path);
        if (name == null) return null;
        var a = new Archive.Read ();
        a.support_format_zip ();
        if (a.open_filename (zip, 16384) != Archive.Result.OK) return null;
        unowned Archive.Entry e;
        while (a.next_header (out e) == Archive.Result.OK) {
            if (e.pathname () != name) { a.read_data_skip (); continue; }
            var buf = new ByteArray ();
            uint8[] chunk = new uint8[65536];
            ssize_t n;
            while ((n = a.read_data (chunk)) > 0) {
                buf.append (chunk[0:(int) n]);
                if (buf.len > 30000000) return null;
            }
            return ByteArray.free_to_bytes ((owned) buf);
        }
        return null;
    }

    /// A file inside the book, as text.
    public string? read (string path) {
        var b = read_bytes (path);
        if (b == null) return null;
        unowned uint8[] d = b.get_data ();
        var z = new uint8[d.length + 1];                     // the data isn't 0-terminated
        Memory.copy (z, d, d.length);
        z[d.length] = 0;
        string text = (string) z;
        if (text.has_prefix ("\xEF\xBB\xBF")) text = text.substring (3);
        return text.validate () ? text : text.make_valid ();
    }

    /// A chapter as blocks to draw.
    public GenericArray<Block> chapter_blocks (int index) {
        if (index < 0 || index >= chapters.length) return new GenericArray<Block> ();
        if (text_ != null) return text_blocks (text_);
        var path = chapters[index].path;
        var xhtml = read (path);
        if (xhtml == null) {
            var list = new GenericArray<Block> ();
            list.add (para ("(This part of the book, %s, is missing.)".printf (path)));
            return list;
        }
        return Xhtml.to_blocks (xhtml, dir (path));
    }

    // ───────── plain text ─────────

    private void load_text (string file) throws Error {
        string t;
        FileUtils.get_contents (file, out t);
        text_ = t.validate () ? t : t.make_valid ();
        title = name_without_extension (file);
        // Project Gutenberg's plain texts say what they are near the top
        var head = text_.length > 4000 ? text_.substring (0, 4000) : text_;
        MatchInfo m;
        if (/^Title:\s*(.+)$/m.match (head, 0, out m)) title = m.fetch (1).strip ();
        if (/^Author:\s*(.+)$/m.match (head, 0, out m)) author = m.fetch (1).strip ();
        chapters.add (new Chapter (title, ""));
        contents.add (new TocEntry (title, 0));
    }

    /// Plain text: paragraphs between blank lines, their lines joined.
    public static GenericArray<Block> text_blocks (string text) {
        var blocks = new GenericArray<Block> ();
        try {
            var paras = new Regex ("\\n\\s*\\n").split (text.replace ("\r\n", "\n"));
            var lines = new Regex ("\\s*\\n\\s*");
            foreach (var p in paras) {
                var t = lines.replace (p.strip (), -1, 0, " ");
                if (t.length > 0) blocks.add (para (t));
            }
        } catch (RegexError e) { }
        return blocks;
    }

    private static Block para (string text) {
        var b = new Block (BlockKind.PARAGRAPH);
        b.runs.add (new Run (text));
        return b;
    }

    // ───────── helpers ─────────

    public static string dir (string path) {
        int i = path.last_index_of ("/");
        return i < 0 ? "" : path.substring (0, i + 1);
    }

    /// A link from a file in a folder, as a path from the book's root ("../" and "./" resolved).
    public static string join_path (string d, string href) {
        var h = Uri.unescape_string (href) ?? href;
        var parts = new GenericArray<string> ();
        var whole = h.has_prefix ("/") ? h.substring (1) : d + h;
        foreach (var p in whole.split ("/")) {
            if (p == "..") { if (parts.length > 0) parts.remove_index (parts.length - 1); }
            else if (p != "." && p.length > 0) parts.add (p);
        }
        return join (parts, "/") + (h.has_suffix ("/") ? "/" : "");
    }

    public static string clean (string s) {
        try { return new Regex ("\\s+").replace (s, -1, 0, " ").strip (); }
        catch (RegexError e) { return s.strip (); }
    }

    public static string trim (string s, int n) {
        if (s.char_count () <= n) return s;
        return s.substring (0, s.index_of_nth_char (n - 1)).chomp () + "…";
    }

    public static string join (GenericArray<string> list, string sep) {
        var sb = new StringBuilder ();
        for (int i = 0; i < list.length; i++) { if (i > 0) sb.append (sep); sb.append (list[i]); }
        return sb.str;
    }

    public static bool contains (GenericArray<string> list, string s) {
        for (int i = 0; i < list.length; i++) if (list[i] == s) return true;
        return false;
    }

    private static bool has_word (string? words, string word) {
        if (words == null) return false;
        foreach (var w in words.split (" ")) if (w == word) return true;
        return false;
    }

    public static string name_without_extension (string file) {
        var b = Path.get_basename (file);
        int dot = b.last_index_of (".");
        return dot > 0 ? b.substring (0, dot) : b;
    }
}

// ───────── XML, read with libxml2 (by local names, as the C# reader's XPath did) ─────────

/// A parsed document; HTML's named characters (&nbsp;, &mdash;…) are turned into numbers first, which XML reads
/// without HTML's list.
public class XDoc : Object {
    private Xml.Doc* doc;

    public XDoc (string text) throws Error {
        var t = Xhtml.entities (text);
        doc = Xml.Parser.read_memory (t, t.length, null, "utf-8",
            Xml.ParserOption.RECOVER | Xml.ParserOption.NONET | Xml.ParserOption.NOERROR | Xml.ParserOption.NOWARNING);
        if (doc == null || doc->get_root_element () == null) throw new BookError.INVALID ("It couldn't be read as XML.");
    }

    ~XDoc () { if (doc != null) delete doc; }

    public Xml.Node* root { get { return doc->get_root_element (); } }

    /// The first element with this local name, anywhere.
    public Xml.Node* first (string name) {
        Xml.Node* r = root;
        if (X.named (r, name)) return r;
        return X.descendant (r, name);
    }

    /// Every element with this local name, in document order.
    public Xml.Node*[] all (string name) {
        return X.collect (root, name);
    }
}

namespace X {
    public bool named (Xml.Node* n, string name) {
        return n != null && n->type == Xml.ElementType.ELEMENT_NODE && n->name == name;
    }

    public Xml.Node* child (Xml.Node* parent, string name) {
        for (Xml.Node* c = parent->children; c != null; c = c->next) if (named (c, name)) return c;
        return null;
    }

    public Xml.Node*[] children (Xml.Node* parent, string name) {
        Xml.Node*[] list = {};
        for (Xml.Node* c = parent->children; c != null; c = c->next) if (named (c, name)) list += c;
        return list;
    }

    public Xml.Node* descendant (Xml.Node* parent, string name) {
        for (Xml.Node* c = parent->children; c != null; c = c->next) {
            if (named (c, name)) return c;
            Xml.Node* d = descendant (c, name);
            if (d != null) return d;
        }
        return null;
    }

    /// Every element with this local name under (and including) a node, in document order.
    public Xml.Node*[] collect (Xml.Node* root, string name) {
        Xml.Node*[] list = {};
        Xml.Node* n = root;
        while (n != null) {
            if (named (n, name)) list += n;
            if (n->children != null) { n = n->children; continue; }
            while (n != null && n != root && n->next == null) n = n->parent;
            if (n == null || n == root) break;
            n = n->next;
        }
        return list;
    }

    /// An attribute by its local name, whatever its namespace (xlink:href is href).
    public string? attr (Xml.Node* n, string name) {
        for (Xml.Attr* a = n->properties; a != null; a = a->next)
            if (a->name == name) return a->children != null ? a->children->get_content () : "";
        return null;
    }

    public string text (Xml.Node* n) {
        return n->get_content () ?? "";
    }
}

}
