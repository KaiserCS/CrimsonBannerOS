// SPDX-License-Identifier: GPL-3.0-or-later
// Shared by the OpenDocument and Office Open XML readers and writers.
namespace Utility {

// Keep the original error domain for unreadable ZIP containers.
public errordomain WriterError { UNREADABLE, UNKNOWN }

public HashTable<string, Bytes> wzip_read (string path) throws Error {
    var files = new HashTable<string, Bytes> (str_hash, str_equal);
    var a = new Archive.Read ();
    a.support_format_zip ();
    if (a.open_filename (path, 16384) != Archive.Result.OK) throw new WriterError.UNREADABLE ("It isn't a zip file: %s", a.error_string () ?? "");
    unowned Archive.Entry e;
    int64 total = 0;
    var chunk = new uint8[65536];
    while (a.next_header (out e) == Archive.Result.OK) {
        var name = e.pathname ();
        var buf = new ByteArray ();
        ssize_t n;
        while ((n = a.read_data (chunk)) > 0) {
            buf.append (chunk[0:(int) n]);
            total += n;
            if (total > 400 * 1024 * 1024) throw new WriterError.UNREADABLE ("It unpacks to more than 400 MB.");
        }
        if (name != null) files.insert (name, ByteArray.free_to_bytes (buf));
    }
    return files;
}

public string wbytes_text (Bytes? b) {
    if (b == null) return "";
    unowned uint8[] data = b.get_data ();
    var s = new StringBuilder.sized (data.length + 1);
    s.append_len ((string) data, data.length);
    var t = s.str;
    return t.validate () ? t : t.make_valid ();
}

/// An attribute by its local name, whatever its namespace.
public string? wattr (Xml.Node* n, string local) {
    for (Xml.Attr* a = n->properties; a != null; a = a->next)
        if (a->name == local) return a->children != null ? a->children->content : "";
    return null;
}

/// The first child element of that local name.
public Xml.Node* wchild (Xml.Node* n, string local) {
    if (n == null) return null;
    for (Xml.Node* c = n->children; c != null; c = c->next) if (c->type == Xml.ElementType.ELEMENT_NODE && c->name == local) return c;
    return null;
}

/// The first element of that local name anywhere below.
public Xml.Node* wfind (Xml.Node* n, string local) {
    if (n == null) return null;
    for (Xml.Node* c = n->children; c != null; c = c->next) {
        if (c->type != Xml.ElementType.ELEMENT_NODE) continue;
        if (c->name == local) return c;
        var f = wfind (c, local);
        if (f != null) return f;
    }
    return null;
}

public string wesc (string s) { return Markup.escape_text (s); }

public int whex (string s) {
    int v = 0;
    for (int i = 0; i < s.length && i < 8; i++) {
        int d = s[i].xdigit_value ();
        if (d < 0) break;
        v = v * 16 + d;
    }
    return v;
}

/// A picture's size in pixels, from its own header (PNG, JPEG, GIF); false when it can't tell.
public bool wimage_size (Bytes b, out int w, out int h) {
    w = 0;
    h = 0;
    unowned uint8[] d = b.get_data ();
    if (d.length > 24 && d[0] == 0x89 && d[1] == 'P' && d[2] == 'N' && d[3] == 'G') {
        w = (d[16] << 24) | (d[17] << 16) | (d[18] << 8) | d[19];
        h = (d[20] << 24) | (d[21] << 16) | (d[22] << 8) | d[23];
        return w > 0 && h > 0;
    }
    if (d.length > 10 && d[0] == 'G' && d[1] == 'I' && d[2] == 'F') {
        w = d[6] | (d[7] << 8);
        h = d[8] | (d[9] << 8);
        return w > 0 && h > 0;
    }
    if (d.length > 4 && d[0] == 0xFF && d[1] == 0xD8) {
        int i = 2;
        while (i + 9 < d.length) {
            if (d[i] != 0xFF) { i++; continue; }
            uint8 m = d[i + 1];
            int len = (d[i + 2] << 8) | d[i + 3];
            if ((m >= 0xC0 && m <= 0xC3) || (m >= 0xC5 && m <= 0xC7) || (m >= 0xC9 && m <= 0xCB) || (m >= 0xCD && m <= 0xCF)) {
                h = (d[i + 5] << 8) | d[i + 6];
                w = (d[i + 7] << 8) | d[i + 8];
                return w > 0 && h > 0;
            }
            if (len < 2) break;
            i += 2 + len;
        }
    }
    return false;
}

public string wimage_ext (string type) { return type == "image/jpeg" ? "jpg" : type == "image/gif" ? "gif" : "png"; }

public const string ODF_NS = "xmlns:office=\"urn:oasis:names:tc:opendocument:xmlns:office:1.0\" xmlns:style=\"urn:oasis:names:tc:opendocument:xmlns:style:1.0\" xmlns:text=\"urn:oasis:names:tc:opendocument:xmlns:text:1.0\" xmlns:table=\"urn:oasis:names:tc:opendocument:xmlns:table:1.0\" xmlns:draw=\"urn:oasis:names:tc:opendocument:xmlns:drawing:1.0\" xmlns:fo=\"urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:meta=\"urn:oasis:names:tc:opendocument:xmlns:meta:1.0\" xmlns:svg=\"urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0\" office:version=\"1.3\"";

public double odf_length_pt (string? v) {
    if (v == null) return 0;
    var s = v.strip ();
    double n = double.parse (s);
    if (s.has_suffix ("cm")) return n / 2.54 * 72;
    if (s.has_suffix ("mm")) return n / 25.4 * 72;
    if (s.has_suffix ("in")) return n * 72;
    if (s.has_suffix ("pt")) return n;
    if (s.has_suffix ("px")) return n * 0.75;
    return 0;
}

}
