// SPDX-License-Identifier: GPL-3.0-or-later
// A web page's article as a book: an EPUB 3 with one chapter, for People's Archive or any other reading app. No window and no WebKit
// here. Its pictures are packed already, so the zip only stores.
namespace Online {

public class ZipStore : Object {
    private ByteArray all = new ByteArray ();
    private ByteArray index = new ByteArray ();
    private uint16 count = 0;
    private static uint32[]? table = null;
    private OutputStream? to = null;
    private int64 gone = 0;                 // written to `to` already

    /// One written to `to` as it's made, for what's too big to have in memory. What `finish` gives is the end of it, still to be written.
    public ZipStore.into (OutputStream to) { this.to = to; }

    public void add (string name, uint8[] data) {
        begin (name, crc (data), data.length);
        all.append (data);
    }

    /// A file of this size and CRC, read from `from` (which is checked by the caller).
    public void copy (string name, uint32 sum, int64 size, InputStream from, Checksum check) throws Error {
        begin (name, sum, size);
        to.write_all (all.data, null);
        gone += all.len;
        all.set_size (0);
        var some = new uint8[1 << 18];
        for (int64 left = size; left > 0;) {
            var n = from.read (some[0:int64.min (left, some.length)]);
            if (n <= 0) break;
            check.update (some, n);
            to.write_all (some[0:n], null);
            gone += n;
            left -= n;
        }
    }

    private void begin (string name, uint32 sum, int64 size) {
        var start = gone + all.len;
        var head = new ByteArray ();
        put (head, 20, 2);                  // the version that can read it
        put (head, 0x0800, 2);              // names are UTF-8
        put (head, 0, 2);                   // stored
        put (head, 0, 2);
        put (head, 0x21, 2);                // 1 January 1980: the book has its own date inside
        put (head, sum, 4);
        put (head, size, 4);
        put (head, size, 4);
        put (head, name.length, 2);
        put (head, 0, 2);
        put (all, 0x04034b50, 4);
        all.append (head.data);
        all.append (name.data);
        put (index, 0x02014b50, 4);
        put (index, 20, 2);
        index.append (head.data);
        put (index, 0, 2);
        put (index, 0, 2);
        put (index, 0, 2);
        put (index, 0, 4);
        put (index, start, 4);
        index.append (name.data);
        count++;
    }

    public Bytes finish () {
        var start = gone + all.len;
        all.append (index.data);
        put (all, 0x06054b50, 4);
        put (all, 0, 4);
        put (all, count, 2);
        put (all, count, 2);
        put (all, index.len, 4);
        put (all, start, 4);
        put (all, 0, 2);
        return ByteArray.free_to_bytes ((owned) all);
    }

    private static void put (ByteArray to, int64 n, int bytes) {
        for (int i = 0; i < bytes; i++) to.append ({ (uint8) ((n >> (8 * i)) & 0xff) });
    }

    /// `before`: of what came before `data`, to go on from.
    public static uint32 crc (uint8[] data, uint32 before = 0) {
        if (table == null) {
            var t = new uint32[256];
            for (uint32 i = 0; i < 256; i++) {
                uint32 c = i;
                for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xedb88320U ^ (c >> 1) : c >> 1;
                t[i] = c;
            }
            table = t;
        }
        uint32 r = before ^ 0xffffffffU;
        foreach (var b in data) r = table[(r ^ b) & 0xff] ^ (r >> 8);
        return r ^ 0xffffffffU;
    }
}

/// An article found on a page (data/offers.js), and the book of it.
public class ArticleBook : Object {
    public string title = "";
    public string author = "";
    public string site = "";
    public string url = "";
    public string language = "";
    public string date = "";                // "2026-12-23", when the page says
    public string body = "";                // XHTML, with crimson-copy:N: for its Nth picture
    private GenericArray<Bytes?> pictures = new GenericArray<Bytes?> ();
    private string[] kinds = {};
    /// All its pictures together. Past it, the rest are left out.
    private const int64 MOST = 60 * 1024 * 1024;
    private int64 size = 0;

    /// The next picture, by its kind ("image/png"); one that can't be in a book, or didn't come, is left out.
    public void add_picture (owned uint8[]? data, string kind) {
        bool fits = data != null && ending (kind) != "" && size + data.length <= MOST;
        if (fits) size += data.length;
        pictures.add (fits ? new Bytes.take ((owned) data) : null);
        kinds += kind;
    }

    /// (WebP is in EPUB since 3.3)
    private static string ending (string kind) {
        switch (kind) {
        case "image/png": return "png";
        case "image/jpeg": return "jpg";
        case "image/gif": return "gif";
        case "image/webp": return "webp";
        case "image/svg+xml": return "svg";
        }
        return "";
    }

    /// `made`: today, as "2026-12-23T18:58:00Z"; `day`: in words.
    public Bytes make (string made, string day) {
        var z = new ZipStore ();
        z.add ("mimetype", "application/epub+zip".data);         // first, as EPUB asks
        z.add ("META-INF/container.xml", ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\">"
            + "<rootfiles><rootfile full-path=\"book/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>\n").data);
        var items = new StringBuilder ();
        string[] places = {};
        for (int i = 0; i < pictures.length; i++) {
            if (pictures[i] == null) { places += ""; continue; }
            var name = "pictures/%d.%s".printf (i + 1, ending (kinds[i]));
            z.add ("book/" + name, pictures[i].get_data ());
            items.append ("<item id=\"p%d\" href=\"%s\" media-type=\"%s\"/>\n".printf (i + 1, name, kinds[i]));
            places += name;
        }
        var t = xml (title != "" ? title : site), lang = xml (language != "" ? language : "und");
        string by = author != "" ? xml (author) + " · " : "";
        string from = "<a href=\"%s\">%s</a>".printf (xml (url), xml (site));
        z.add ("book/article.xhtml", ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE html>\n<html xmlns=\"http://www.w3.org/1999/xhtml\" xml:lang=\"" + lang + "\" lang=\"" + lang + "\">"
            + "<head><title>" + t + "</title></head><body>\n<h1>" + t + "</h1>\n<p>" + by + from + ". Copied on " + xml (day) + ".</p>\n"
            + with_pictures (body, places) + "\n</body></html>\n").data);
        z.add ("book/nav.xhtml", ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE html>\n<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\">"
            + "<head><title>Contents</title></head><body><nav epub:type=\"toc\"><ol><li><a href=\"article.xhtml\">" + t + "</a></li></ol></nav></body></html>\n").data);
        string more = author != "" ? "<dc:creator>" + xml (author) + "</dc:creator>" : "";
        if (date != "") more += "<dc:date>" + xml (date) + "</dc:date>";
        z.add ("book/content.opf", ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\">\n"
            + "<metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:identifier id=\"id\">" + xml (url) + "</dc:identifier><dc:title>" + t + "</dc:title>" + more
            + "<dc:publisher>" + xml (site) + "</dc:publisher><dc:source>" + xml (url) + "</dc:source><dc:language>" + lang + "</dc:language>"
            + "<dc:rights>Copied from " + xml (site) + " for reading. The site's own terms apply.</dc:rights>"
            + "<meta property=\"dcterms:modified\">" + made + "</meta></metadata>\n<manifest>\n<item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>\n"
            + "<item id=\"article\" href=\"article.xhtml\" media-type=\"application/xhtml+xml\"/>\n" + items.str + "</manifest>\n<spine><itemref idref=\"article\"/></spine>\n</package>\n").data);
        return z.finish ();
    }

    /// Each picture where the page had it. One that was left out leaves what it's called, if anything.
    private static string with_pictures (string body, string[] places) {
        try {
            return new Regex ("<img src=\"crimson-copy:([0-9]{1,6}):\" alt=\"([^\"]*)\" ?/>").replace_eval (body, -1, 0, 0, (m, to) => {
                int n = int.parse (m.fetch (1));
                var place = n < places.length ? places[n] : "";
                if (place != "") to.append ("<img src=\"" + place + "\" alt=\"" + m.fetch (2) + "\"/>");
                else if (m.fetch (2) != "") to.append ("<em>[" + m.fetch (2) + "]</em>");
                return false;
            });
        } catch (RegexError e) { return body; }
    }

    /// Text as XML has it: marks escaped, and the control characters it can't hold left out.
    public static string xml (string s) {
        var safe = new StringBuilder ();
        unichar c;
        for (int i = 0; s.get_next_char (ref i, out c);) if (c >= 0x20 && c != 0x7f && c != 0xfffe && c != 0xffff) safe.append_unichar (c); else safe.append_c (' ');
        return Markup.escape_text (safe.str);
    }
}

}
