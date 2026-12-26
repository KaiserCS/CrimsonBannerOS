// SPDX-License-Identifier: GPL-3.0-or-later
// Writer's exchange formats: OpenDocument text (.odt, ISO/IEC 26300) and Word (.docx, Office Open XML). Both are
// zips of XML: libarchive reads and writes the zip, libxml2 the XML. What Writer's model holds goes both ways;
// the rest of a file (comments, tracked changes, fields) is read as its text, or left out.
namespace Utility {

// ── zips ──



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

/// A plain zip writer: OpenDocument wants its first entry, the mimetype, stored and with no extra fields, so that
/// its type is in the file's first bytes (libarchive adds fields of its own). Deflate through GLib's zlib.
public class WZip {
    private DataOutputStream out;
    private int64 at;
    private ByteArray central = new ByteArray ();
    private int count;
    private string path;
    private uint16 dos_time;
    private uint16 dos_date;
    private static uint32[]? table;

    public WZip (string path) throws Error {
        this.path = path;
        FileUtils.remove (path);
        var f = File.new_for_path (path).create (FileCreateFlags.REPLACE_DESTINATION);
        out = new DataOutputStream (f);
        out.byte_order = DataStreamByteOrder.LITTLE_ENDIAN;
        var now = new DateTime.now_local ();
        dos_time = (uint16) ((now.get_hour () << 11) | (now.get_minute () << 5) | (now.get_second () / 2));
        dos_date = (uint16) (((now.get_year () - 1980) << 9) | (now.get_month () << 5) | now.get_day_of_month ());
    }

    public static uint32 crc32 (uint8[] data) {
        if (table == null) {
            table = new uint32[256];
            for (uint32 n = 0; n < 256; n++) {
                uint32 c = n;
                for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? ((uint32) 0xEDB88320) ^ (c >> 1) : c >> 1;
                table[n] = c;
            }
        }
        uint32 crc = (uint32) 0xFFFFFFFF;
        foreach (var b in data) crc = table[(crc ^ b) & 0xFF] ^ (crc >> 8);
        return crc ^ (uint32) 0xFFFFFFFF;
    }

    private static void le16 (ByteArray a, uint v) { a.append ({ (uint8) (v & 0xFF), (uint8) ((v >> 8) & 0xFF) }); }
    private static void le32 (ByteArray a, uint32 v) { a.append ({ (uint8) (v & 0xFF), (uint8) ((v >> 8) & 0xFF), (uint8) ((v >> 16) & 0xFF), (uint8) ((v >> 24) & 0xFF) }); }

    public void add (string name, uint8[] data, bool store = false) throws Error {
        uint32 crc = crc32 (data);
        uint8[] body = data;
        Bytes? packed = null;
        if (!store) {
            var mem = new MemoryOutputStream.resizable ();
            var conv = new ConverterOutputStream (mem, new ZlibCompressor (ZlibCompressorFormat.RAW, 6));
            size_t written;
            conv.write_all (data, out written);
            conv.close ();
            packed = mem.steal_as_bytes ();
            body = packed.get_data ();
        }
        uint16 method = store ? 0 : 8;
        var head = new ByteArray ();
        le32 (head, 0x04034b50);
        le16 (head, 20); le16 (head, 0x0800); le16 (head, method); le16 (head, dos_time); le16 (head, dos_date);
        le32 (head, crc); le32 (head, (uint32) body.length); le32 (head, (uint32) data.length);
        le16 (head, name.length); le16 (head, 0);
        head.append (name.data);
        out.write_all (head.data, null);
        out.write_all (body, null);
        var c = central;
        le32 (c, 0x02014b50);
        le16 (c, 20); le16 (c, 20); le16 (c, 0x0800); le16 (c, method); le16 (c, dos_time); le16 (c, dos_date);
        le32 (c, crc); le32 (c, (uint32) body.length); le32 (c, (uint32) data.length);
        le16 (c, name.length); le16 (c, 0); le16 (c, 0); le16 (c, 0); le16 (c, 0); le32 (c, (uint32) 0x81A40000); le32 (c, (uint32) at);
        c.append (name.data);
        at += head.len + body.length;
        count++;
    }

    public void close () throws Error {
        out.write_all (central.data, null);
        var end = new ByteArray ();
        le32 (end, 0x06054b50);
        le16 (end, 0); le16 (end, 0); le16 (end, count); le16 (end, count);
        le32 (end, central.len); le32 (end, (uint32) at);
        le16 (end, 0);
        out.write_all (end.data, null);
        out.close ();
    }
}


// ── XML helpers ──

public Xml.Doc* wxml (string text) {
    return Xml.Parser.read_memory (text, text.length, null, null,
        Xml.ParserOption.RECOVER | Xml.ParserOption.NONET | Xml.ParserOption.NOERROR | Xml.ParserOption.NOWARNING);
}

public const string WRITER_PAGE_FOOTER = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:p><w:pPr><w:pStyle w:val="Footer"/></w:pPr><w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>1</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r></w:p></w:ftr>
""";

// Inspect XML elements by local name, including alternate prefixes and ancillary
// parts. Run before the importer flattens revisions and field results into text.
public class WriterLoss : Object {
    bool comments;
    bool changes;
    bool fields;
    bool unreadable;

    void inspect (Xml.Node* n, bool word, bool styles) {
        for (; n != null; n = n->next) {
            if (n->type != Xml.ElementType.ELEMENT_NODE) continue;
            string k = n->name;
            if (word) {
                if (k.has_prefix ("comment")) comments = true;
                if (k == "ins" || k == "del" || k == "delText" || k.has_suffix ("Change") ||
                    k.has_prefix ("moveFrom") || k.has_prefix ("moveTo") || k.has_prefix ("cellIns") ||
                    k == "cellDel" || k == "cellMerge" || k.has_prefix ("customXmlIns") ||
                    k.has_prefix ("customXmlDel")) changes = true;
                if (k == "fldSimple" || k == "instrText" || k == "fldChar" || k == "delInstrText") fields = true;
            } else {
                if (k == "annotation" || k == "annotation-end") comments = true;
                if (k == "tracked-changes" || k == "changed-region" || k == "change" ||
                    k == "change-start" || k == "change-end") changes = true;
                if (n->ns != null && n->ns->href == "urn:oasis:names:tc:opendocument:xmlns:text:1.0") {
                    switch (k) {
                    case "page-number":
                        if (!styles || wattr (n, "select-page") != "current") fields = true;
                        break;
                    case "date": case "time": case "chapter": case "page-continuation":
                    case "file-name": case "sheet-name": case "template-name": case "title":
                    case "subject": case "description": case "keywords": case "creator":
                    case "initial-creator": case "printed-by": case "editing-duration":
                    case "editing-cycles": case "expression": case "placeholder": case "text-input":
                    case "sequence": case "conditional-text": case "hidden-text": case "hidden-paragraph":
                    case "bibliography-mark": case "drop-down": case "measure": case "table-of-content":
                        fields = true;
                        break;
                    default:
                        if (k.has_prefix ("author-") || k.has_prefix ("sender-") || k.has_prefix ("variable-") ||
                            k.has_prefix ("user-field-") || k.has_prefix ("database-") || k.has_prefix ("meta-field") ||
                            k.has_suffix ("-ref") || k.has_suffix ("-count") || k.has_suffix ("-date") ||
                            k.has_suffix ("-time")) fields = true;
                        break;
                    }
                }
            }
            inspect (n->children, word, styles);
        }
    }

    public string scan (HashTable<string, Bytes> files, bool word) {
        foreach (var name in files.get_keys ()) {
            if (word) {
                if (!name.has_prefix ("word/") || !name.has_suffix (".xml")) continue;
                if (name.has_prefix ("word/comments")) comments = true;
            } else if (name != "content.xml" && name != "styles.xml") continue;
            string xml = wbytes_text (files.lookup (name));
            // Writer can reproduce its own standard PAGE footer.
            if (word && name == "word/footer1.xml" && xml == WRITER_PAGE_FOOTER) continue;
            Xml.Doc* tree = Xml.Parser.read_memory (xml, xml.length, null, null,
                Xml.ParserOption.NONET | Xml.ParserOption.NOERROR | Xml.ParserOption.NOWARNING);
            if (tree == null) { unreadable = true; continue; }
            inspect (tree->get_root_element (), word, name == "styles.xml");
            delete tree;
        }
        string[] items = {};
        if (comments) items += "comments";
        if (changes) items += "tracked changes";
        if (fields) items += "dynamic fields";
        if (unreadable) items += "unreadable document content";
        return string.joinv (", ", items);
    }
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

/// A picture's size on the page in points: as set, else its own (at 96 per inch), no wider than the text.
public void wimage_points (WBlock b, double max_w, out double w, out double h) {
    int pw, ph;
    if (!wimage_size (b.image, out pw, out ph)) { pw = 320; ph = 240; }
    w = b.img_w > 0 ? b.img_w : pw * 0.75;
    h = b.img_h > 0 ? b.img_h : (b.img_w > 0 ? b.img_w * ph / (double) pw : ph * 0.75);
    if (w > max_w) { h *= max_w / w; w = max_w; }
}

public string wimage_ext (string type) { return type == "image/jpeg" ? "jpg" : type == "image/gif" ? "gif" : "png"; }

public string wtype_of_name (string name) {
    var n = name.down ();
    return n.has_suffix (".jpg") || n.has_suffix (".jpeg") ? "image/jpeg" : n.has_suffix (".gif") ? "image/gif" : "image/png";
}

public const string WFONT = "Noto Serif";

// ══════════════════════ OpenDocument ══════════════════════

public const string ODF_NS = "xmlns:office=\"urn:oasis:names:tc:opendocument:xmlns:office:1.0\" xmlns:style=\"urn:oasis:names:tc:opendocument:xmlns:style:1.0\" xmlns:text=\"urn:oasis:names:tc:opendocument:xmlns:text:1.0\" xmlns:table=\"urn:oasis:names:tc:opendocument:xmlns:table:1.0\" xmlns:draw=\"urn:oasis:names:tc:opendocument:xmlns:drawing:1.0\" xmlns:fo=\"urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:meta=\"urn:oasis:names:tc:opendocument:xmlns:meta:1.0\" xmlns:svg=\"urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0\" office:version=\"1.3\"";

public string odf_parent (WStyle s) {
    switch (s) {
    case WStyle.H1: return "Heading_20_1";
    case WStyle.H2: return "Heading_20_2";
    case WStyle.H3: return "Heading_20_3";
    case WStyle.QUOTE: return "Quotations";
    case WStyle.CODE: return "Preformatted_20_Text";
    default: return "Text_20_body";
    }
}

public string odf_text_props (WRun r) {
    var s = new StringBuilder ();
    if (r.bold) s.append (" fo:font-weight=\"bold\" style:font-weight-asian=\"bold\" style:font-weight-complex=\"bold\"");
    if (r.italic) s.append (" fo:font-style=\"italic\" style:font-style-asian=\"italic\" style:font-style-complex=\"italic\"");
    if (r.underline) s.append (" style:text-underline-style=\"solid\" style:text-underline-width=\"auto\" style:text-underline-color=\"font-color\"");
    if (r.strike) s.append (" style:text-line-through-style=\"solid\"");
    if (r.sup) s.append (" style:text-position=\"super 58%\"");
    if (r.sub) s.append (" style:text-position=\"sub 58%\"");
    if (r.font != null) s.append (" fo:font-family=\"%s\"".printf (wesc (r.font)));
    if (r.size > 0) s.append (" fo:font-size=\"%gpt\"".printf (r.size));
    if (r.color != null) s.append (" fo:color=\"%s\"".printf (r.color));
    if (r.highlight != null) s.append (" fo:background-color=\"%s\"".printf (r.highlight));
    return s.str;
}

public class OdtWriter {
    private WDoc d;
    private StringBuilder body = new StringBuilder ();
    private StringBuilder autos = new StringBuilder ();
    private HashTable<string, string> pstyles = new HashTable<string, string> (str_hash, str_equal);
    private HashTable<string, string> tstyles = new HashTable<string, string> (str_hash, str_equal);
    public GenericArray<string> picture_names = new GenericArray<string> ();
    public GenericArray<Bytes> pictures = new GenericArray<Bytes> ();
    private int tables;

    public OdtWriter (WDoc d) { this.d = d; }

    private string pstyle (WPara p, bool brk, bool rule = false) {
        var props = new StringBuilder ();
        if (p.align != WAlign.LEFT) props.append (" fo:text-align=\"%s\"".printf (p.align == WAlign.CENTER ? "center" : p.align == WAlign.RIGHT ? "end" : "justify"));
        if (p.spacing != 1.0) props.append (" fo:line-height=\"%d%%\"".printf ((int) (p.spacing * 100)));
        if (p.level > 0 && p.list == WList.NONE) props.append (" fo:margin-left=\"%gcm\"".printf (p.level * 1.0));
        if (brk) props.append (" fo:break-before=\"page\"");
        if (rule) props.append (" fo:border-bottom=\"0.5pt solid #777777\" fo:padding-bottom=\"0.1cm\"");
        var key = odf_parent (p.style) + "|" + props.str;
        var name = pstyles.lookup (key);
        if (name == null) {
            name = "P%u".printf (pstyles.size () + 1);
            pstyles.insert (key, name);
            autos.append ("<style:style style:name=\"%s\" style:family=\"paragraph\" style:parent-style-name=\"%s\"><style:paragraph-properties%s/></style:style>\n".printf (name, odf_parent (p.style), props.str));
        }
        return name;
    }

    private string? tstyle (WRun r) {
        var props = odf_text_props (r);
        if (props == "") return null;
        var name = tstyles.lookup (props);
        if (name == null) {
            name = "T%u".printf (tstyles.size () + 1);
            tstyles.insert (props, name);
            autos.append ("<style:style style:name=\"%s\" style:family=\"text\"><style:text-properties%s/></style:style>\n".printf (name, props));
        }
        return name;
    }

    /// Text with ODF's spaces, tabs and line breaks.
    private static string odf_text (string t) {
        var s = new StringBuilder ();
        int spaces = 0;
        unichar c = 0;
        int i = 0;
        WAct flush = () => {
            if (spaces == 0) return;
            s.append_c (' ');
            if (spaces > 1) s.append ("<text:s text:c=\"%d\"/>".printf (spaces - 1));
            spaces = 0;
        };
        while (t.get_next_char (ref i, out c)) {
            if (c == ' ') { spaces++; continue; }
            flush ();
            if (c == '\t') s.append ("<text:tab/>");
            else if (c == '\n') s.append ("<text:line-break/>");
            else s.append (wesc (c.to_string ()));
        }
        flush ();
        return s.str;
    }

    private string runs (WPara p) {
        var s = new StringBuilder ();
        foreach (var r in p.runs) {
            var t = odf_text (r.text);
            var st = tstyle (r);
            if (st != null) t = "<text:span text:style-name=\"%s\">%s</text:span>".printf (st, t);
            if (r.link != null) t = "<text:a xlink:type=\"simple\" xlink:href=\"%s\">%s</text:a>".printf (wesc (r.link), t);
            s.append (t);
        }
        return s.str;
    }

    private string para_xml (WPara p, bool brk) {
        var st = pstyle (p, brk);
        if (p.style == WStyle.H1 || p.style == WStyle.H2 || p.style == WStyle.H3)
            return "<text:h text:style-name=\"%s\" text:outline-level=\"%d\">%s</text:h>".printf (st, p.style == WStyle.H1 ? 1 : p.style == WStyle.H2 ? 2 : 3, runs (p));
        return "<text:p text:style-name=\"%s\">%s</text:p>".printf (st, runs (p));
    }

    public string content () {
        bool brk = false;
        int i = 0;
        while (i < d.blocks.length) {
            var b = d.blocks[i];
            switch (b.kind) {
            case WKind.PARA:
                if (b.para.list != WList.NONE) {
                    // a run of list paragraphs, nested by level
                    int j = i;
                    while (j < d.blocks.length && d.blocks[j].kind == WKind.PARA && d.blocks[j].para.list != WList.NONE) j++;
                    list_xml (i, j, brk);
                    brk = false;
                    i = j;
                    continue;
                }
                body.append (para_xml (b.para, brk)).append_c ('\n');
                brk = false;
                break;
            case WKind.TABLE:
                table_xml (b, brk);
                brk = false;
                break;
            case WKind.IMAGE:
                image_xml (b, brk);
                brk = false;
                break;
            case WKind.RULE:
                body.append ("<text:p text:style-name=\"%s\"/>\n".printf (pstyle (new WPara (), brk, true)));
                brk = false;
                break;
            case WKind.BREAK:
                brk = true;
                break;
            }
            i++;
        }
        if (brk) body.append ("<text:p text:style-name=\"%s\"/>\n".printf (pstyle (new WPara (), true)));
        var lists = """<text:list-style style:name="LB">%s</text:list-style>
<text:list-style style:name="LN">%s</text:list-style>
""";
        var lb = new StringBuilder ();
        var ln = new StringBuilder ();
        for (int lv = 1; lv <= 9; lv++) {
            lb.append ("<text:list-level-style-bullet text:level=\"%d\" text:bullet-char=\"%s\"><style:list-level-properties text:list-level-position-and-space-mode=\"label-alignment\"><style:list-level-label-alignment text:label-followed-by=\"listtab\" fo:text-indent=\"-0.635cm\" fo:margin-left=\"%gcm\"/></style:list-level-properties></text:list-level-style-bullet>".printf (lv, lv % 2 == 1 ? "•" : "◦", 0.635 * lv * 1.4));
            ln.append ("<text:list-level-style-number text:level=\"%d\" style:num-suffix=\".\" style:num-format=\"1\"><style:list-level-properties text:list-level-position-and-space-mode=\"label-alignment\"><style:list-level-label-alignment text:label-followed-by=\"listtab\" fo:text-indent=\"-0.635cm\" fo:margin-left=\"%gcm\"/></style:list-level-properties></text:list-level-style-number>".printf (lv, 0.635 * lv * 1.4));
        }
        return """<?xml version="1.0" encoding="UTF-8"?>
<office:document-content %s>
<office:automatic-styles>
%s%s<style:style style:name="Tbl" style:family="table"><style:table-properties style:width="%scm" table:align="margins"/></style:style>
<style:style style:name="Cell" style:family="table-cell"><style:table-cell-properties fo:padding="0.1cm" fo:border="0.5pt solid #000000"/></style:style>
<style:style style:name="Head" style:family="paragraph" style:parent-style-name="Table_20_Contents"><style:text-properties fo:font-weight="bold"/></style:style>
<style:style style:name="Fr" style:family="graphic"><style:graphic-properties style:vertical-pos="top" style:vertical-rel="baseline"/></style:style>
</office:automatic-styles>
<office:body><office:text>
%s</office:text></office:body>
</office:document-content>
""".printf (ODF_NS, autos.str, lists.printf (lb.str, ln.str), wcm (d.body_width), body.str);
    }

    private void list_xml (int from, int to, bool brk) {
        // open and close lists as the levels go up and down; each item one paragraph
        var kinds = new GenericArray<string> ();
        bool first = true;
        for (int i = from; i < to; i++) {
            var p = d.blocks[i].para;
            int lv = clamp_int (p.level, 0, 8);
            var style = p.list == WList.BULLET ? "LB" : "LN";
            while (kinds.length > lv + 1) { body.append ("</text:list-item></text:list>"); kinds.remove_index (kinds.length - 1); }
            if (kinds.length == lv + 1 && kinds[lv] != style) { body.append ("</text:list-item></text:list>"); kinds.remove_index (kinds.length - 1); }
            if (kinds.length == lv + 1) body.append ("</text:list-item><text:list-item>");
            while (kinds.length < lv + 1) {
                body.append ("<text:list text:style-name=\"%s\"><text:list-item>".printf (style));
                kinds.add (style);
            }
            var q = p.copy ();
            q.list = WList.NONE;
            q.level = 0;
            body.append (para_xml (q, first && brk));
            first = false;
        }
        while (kinds.length > 0) { body.append ("</text:list-item></text:list>"); kinds.remove_index (kinds.length - 1); }
        body.append_c ('\n');
    }

    private void table_xml (WBlock b, bool brk) {
        if (brk) body.append ("<text:p text:style-name=\"%s\"/>\n".printf (pstyle (new WPara (), true)));
        tables++;
        body.append ("<table:table table:name=\"Table%d\" table:style-name=\"Tbl\"><table:table-column table:number-columns-repeated=\"%d\"/>\n".printf (tables, b.columns ()));
        for (int r = 0; r < b.rows.length; r++) {
            bool head = r == 0 && b.header_row;
            if (head) body.append ("<table:table-header-rows>");
            body.append ("<table:table-row>");
            foreach (var c in b.rows[r]) {
                var q = c.copy ();
                q.list = WList.NONE;
                var x = para_xml (q, false);
                if (head) x = "<text:p text:style-name=\"Head\">%s</text:p>".printf (runs (c));
                body.append ("<table:table-cell table:style-name=\"Cell\" office:value-type=\"string\">%s</table:table-cell>".printf (x));
            }
            body.append ("</table:table-row>");
            if (head) body.append ("</table:table-header-rows>");
            body.append_c ('\n');
        }
        body.append ("</table:table>\n");
    }

    private void image_xml (WBlock b, bool brk) {
        if (b.image == null) return;
        var name = "Pictures/%d.%s".printf (pictures.length + 1, wimage_ext (b.image_type));
        pictures.add (b.image);
        picture_names.add (name);
        double w, h;
        wimage_points (b, d.body_width, out w, out h);
        var p = new WPara ();
        p.align = b.img_align;
        body.append ("<text:p text:style-name=\"%s\"><draw:frame draw:style-name=\"Fr\" draw:name=\"Picture%d\" text:anchor-type=\"as-char\" svg:width=\"%gpt\" svg:height=\"%gpt\" draw:z-index=\"0\"><draw:image xlink:href=\"%s\" xlink:type=\"simple\" xlink:show=\"embed\" xlink:actuate=\"onLoad\" draw:mime-type=\"%s\"/></draw:frame></text:p>\n".printf (
            pstyle (p, brk), pictures.length, w, h, name, b.image_type));
    }
}

/// Points in centimetres, with a point for the decimals in every language.
string wcm (double points) { return (points * 2.54 / 72).format (new char[double.DTOSTR_BUF_SIZE], "%.2f"); }

public string odt_styles (WDoc d) {
    string page = "fo:page-width=\"%scm\" fo:page-height=\"%scm\" style:print-orientation=\"%s\"".printf (
        wcm (d.page_width), wcm (d.page_height), d.landscape ? "landscape" : "portrait");
    string footer = d.page_numbers ? "<style:footer><text:p text:style-name=\"Footer\"><text:page-number text:select-page=\"current\"/></text:p></style:footer>" : "";
    return """<?xml version="1.0" encoding="UTF-8"?>
<office:document-styles %s>
<office:font-face-decls/>
<office:styles>
<style:default-style style:family="paragraph"><style:paragraph-properties fo:orphans="2" fo:widows="2"/><style:text-properties style:font-name="%s" fo:font-family="%s" fo:font-size="11pt" fo:language="en" fo:country="GB"/></style:default-style>
<style:style style:name="Standard" style:family="paragraph" style:class="text"/>
<style:style style:name="Text_20_body" style:display-name="Text body" style:family="paragraph" style:parent-style-name="Standard" style:class="text"><style:paragraph-properties fo:margin-top="0cm" fo:margin-bottom="0.21cm" fo:line-height="115%%"/></style:style>
<style:style style:name="Heading" style:family="paragraph" style:parent-style-name="Standard" style:next-style-name="Text_20_body" style:class="text"><style:paragraph-properties fo:keep-with-next="always"/><style:text-properties fo:font-weight="bold"/></style:style>
<style:style style:name="Heading_20_1" style:display-name="Heading 1" style:family="paragraph" style:parent-style-name="Heading" style:default-outline-level="1" style:class="text"><style:paragraph-properties fo:margin-top="0.49cm" fo:margin-bottom="0.28cm"/><style:text-properties fo:font-size="22pt" fo:font-weight="bold"/></style:style>
<style:style style:name="Heading_20_2" style:display-name="Heading 2" style:family="paragraph" style:parent-style-name="Heading" style:default-outline-level="2" style:class="text"><style:paragraph-properties fo:margin-top="0.42cm" fo:margin-bottom="0.21cm"/><style:text-properties fo:font-size="16pt" fo:font-weight="bold"/></style:style>
<style:style style:name="Heading_20_3" style:display-name="Heading 3" style:family="paragraph" style:parent-style-name="Heading" style:default-outline-level="3" style:class="text"><style:paragraph-properties fo:margin-top="0.32cm" fo:margin-bottom="0.14cm"/><style:text-properties fo:font-size="13pt" fo:font-weight="bold"/></style:style>
<style:style style:name="Quotations" style:family="paragraph" style:parent-style-name="Standard" style:class="html"><style:paragraph-properties fo:margin-left="1cm" fo:margin-right="1cm" fo:margin-bottom="0.21cm"/><style:text-properties fo:font-style="italic" fo:color="#555555"/></style:style>
<style:style style:name="Preformatted_20_Text" style:display-name="Preformatted Text" style:family="paragraph" style:parent-style-name="Standard" style:class="html"><style:text-properties style:font-name="Noto Sans Mono" fo:font-family="'Noto Sans Mono'" fo:font-size="10pt"/></style:style>
<style:style style:name="Table_20_Contents" style:display-name="Table Contents" style:family="paragraph" style:parent-style-name="Standard" style:class="extra"/>
<style:style style:name="Footer" style:family="paragraph" style:parent-style-name="Standard" style:class="extra"><style:paragraph-properties fo:text-align="center"/><style:text-properties fo:font-size="9pt" fo:color="#666666"/></style:style>
</office:styles>
<office:automatic-styles>
<style:page-layout style:name="pm1"><style:page-layout-properties %s fo:margin-top="2cm" fo:margin-bottom="1.5cm" fo:margin-left="2cm" fo:margin-right="2cm"/><style:footer-style><style:header-footer-properties fo:min-height="0.6cm" fo:margin-top="0.3cm"/></style:footer-style></style:page-layout>
</office:automatic-styles>
<office:master-styles><style:master-page style:name="Standard" style:page-layout-name="pm1">%s</style:master-page></office:master-styles>
</office:document-styles>
""".printf (ODF_NS, WFONT, WFONT, page, footer);
}

public void odt_write (WDoc d, string path) throws Error {
    var w = new OdtWriter (d);
    var content = w.content ();
    var zip = new WZip (path);
    // the mimetype first and not compressed, as OpenDocument asks, so the file is known by its first bytes
    zip.add ("mimetype", "application/vnd.oasis.opendocument.text".data, true);
    var manifest = new StringBuilder ("""<?xml version="1.0" encoding="UTF-8"?>
<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.3">
 <manifest:file-entry manifest:full-path="/" manifest:version="1.3" manifest:media-type="application/vnd.oasis.opendocument.text"/>
 <manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/>
 <manifest:file-entry manifest:full-path="styles.xml" manifest:media-type="text/xml"/>
 <manifest:file-entry manifest:full-path="meta.xml" manifest:media-type="text/xml"/>
""");
    for (int i = 0; i < w.pictures.length; i++)
        manifest.append (" <manifest:file-entry manifest:full-path=\"%s\" manifest:media-type=\"%s\"/>\n".printf (w.picture_names[i], wtype_of_name (w.picture_names[i])));
    manifest.append ("</manifest:manifest>\n");
    zip.add ("META-INF/manifest.xml", manifest.str.data);
    zip.add ("content.xml", content.data);
    zip.add ("styles.xml", odt_styles (d).data);
    var now = new DateTime.now_utc ().format ("%Y-%m-%dT%H:%M:%S");
    zip.add ("meta.xml", ("""<?xml version="1.0" encoding="UTF-8"?>
<office:document-meta %s><office:meta><meta:generator>Crimson Banner Writer</meta:generator>%s<meta:creation-date>%s</meta:creation-date><dc:date>%s</dc:date></office:meta></office:document-meta>
""").printf (ODF_NS, d.title != "" ? "<dc:title>%s</dc:title>".printf (wesc (d.title)) : "", now, now).data);
    for (int i = 0; i < w.pictures.length; i++) zip.add (w.picture_names[i], w.pictures[i].get_data ());
    zip.close ();
}

/// What an ODF style says, its parents' included.
public class OdfStyle {
    public string? parent;
    public HashTable<string, string> props = new HashTable<string, string> (str_hash, str_equal);
    public int outline;
}

public class OdtReader {
    private WDoc d = new WDoc ();
    private HashTable<string, Bytes> files;
    private HashTable<string, OdfStyle> styles = new HashTable<string, OdfStyle> (str_hash, str_equal);
    private HashTable<string, bool> list_bullet = new HashTable<string, bool> (str_hash, str_equal);

    public OdtReader (HashTable<string, Bytes> files) { this.files = files; }

    private void read_styles (Xml.Node* n) {
        for (Xml.Node* c = n != null ? n->children : null; c != null; c = c->next) {
            if (c->type != Xml.ElementType.ELEMENT_NODE) continue;
            if (c->name == "style") {
                var name = wattr (c, "name");
                if (name == null) continue;
                var st = new OdfStyle ();
                st.parent = wattr (c, "parent-style-name");
                var ol = wattr (c, "default-outline-level");
                st.outline = ol != null ? int.parse (ol) : 0;
                for (Xml.Node* p = c->children; p != null; p = p->next) {
                    if (p->type != Xml.ElementType.ELEMENT_NODE) continue;
                    for (Xml.Attr* a = p->properties; a != null; a = a->next)
                        st.props.insert (a->name, a->children != null ? a->children->content : "");
                }
                styles.insert (name, st);
            } else if (c->name == "list-style") {
                var name = wattr (c, "name");
                if (name == null) continue;
                var first = wchild (c, "list-level-style-bullet");
                list_bullet.insert (name, first != null);
            }
        }
    }

    private string? prop (string? style, string name) {
        int guard = 0;
        var s = style;
        while (s != null && guard++ < 20) {
            var st = styles.lookup (s);
            if (st == null) return null;
            var v = st.props.lookup (name);
            if (v != null) return v;
            s = st.parent;
        }
        return null;
    }

    private bool has_ancestor (string? style, string name) {
        int guard = 0;
        var s = style;
        while (s != null && guard++ < 20) {
            if (s == name) return true;
            var st = styles.lookup (s);
            if (st == null) return false;
            s = st.parent;
        }
        return false;
    }

    private int outline (string? style) {
        int guard = 0;
        var s = style;
        while (s != null && guard++ < 20) {
            var st = styles.lookup (s);
            if (st == null) return 0;
            if (st.outline > 0) return st.outline;
            s = st.parent;
        }
        return 0;
    }

    private void text_format (string? style, WRun r) {
        if (style == null) return;
        var w = prop (style, "font-weight");
        if (w != null) r.bold = w == "bold" || int.parse (w) >= 600;
        var it = prop (style, "font-style");
        if (it != null) r.italic = it == "italic" || it == "oblique";
        var u = prop (style, "text-underline-style");
        if (u != null) r.underline = u != "none";
        var l = prop (style, "text-line-through-style");
        if (l != null) r.strike = l != "none";
        var pos = prop (style, "text-position");
        if (pos != null) { r.sup = pos.has_prefix ("super") || (pos.length > 0 && pos[0].isdigit () && int.parse (pos) > 0); r.sub = pos.has_prefix ("sub") || pos.has_prefix ("-"); }
        var c = wcolor (prop (style, "color"));
        if (c != null && c != "#000000") r.color = c;
        var bg = prop (style, "background-color");
        if (bg != null && bg != "transparent") r.highlight = wcolor (bg);
        var sz = prop (style, "font-size");
        if (sz != null && sz.has_suffix ("pt")) r.size = wclamp (double.parse (sz.substring (0, sz.length - 2)), 4, 200);
        var f = prop (style, "font-name") ?? prop (style, "font-family");
        if (f != null) r.font = f.replace ("'", "").strip ();
    }

    private WPara para_of (Xml.Node* n, WList list, int level) {
        var p = new WPara ();
        var style = wattr (n, "style-name");
        if (n->name == "h") {
            var lv = wattr (n, "outline-level");
            int o = lv != null ? int.parse (lv) : outline (style);
            p.style = o <= 1 ? WStyle.H1 : o == 2 ? WStyle.H2 : WStyle.H3;
        } else {
            int o = outline (style);
            if (o > 0) p.style = o <= 1 ? WStyle.H1 : o == 2 ? WStyle.H2 : WStyle.H3;
            else if (has_ancestor (style, "Quotations")) p.style = WStyle.QUOTE;
            else if (has_ancestor (style, "Preformatted_20_Text") || has_ancestor (style, "Source_20_Text")) p.style = WStyle.CODE;
        }
        var al = prop (style, "text-align");
        if (al != null) p.align = al == "center" ? WAlign.CENTER : (al == "end" || al == "right") ? WAlign.RIGHT : al == "justify" ? WAlign.JUSTIFY : WAlign.LEFT;
        var lh = prop (style, "line-height");
        if (lh != null && lh.has_suffix ("%")) p.spacing = wclamp (double.parse (lh.substring (0, lh.length - 1)) / 100.0, 0.8, 3.0);
        if (p.spacing > 0.99 && p.spacing < 1.2) p.spacing = 1.0;
        p.list = list;
        p.level = level;
        var base_fmt = new WRun ();
        text_format (style, base_fmt);
        // the paragraph style's own bold or italic is the style's, not the text's
        if (wstyle_bold (p.style)) base_fmt.bold = false;
        if (p.style == WStyle.QUOTE) { base_fmt.italic = false; base_fmt.color = null; }
        if (p.style != WStyle.NORMAL) { base_fmt.size = 0; base_fmt.font = null; }
        inlines (n, p, base_fmt);
        p.normalize ();
        return p;
    }

    private void inlines (Xml.Node* parent, WPara p, WRun fmt) {
        for (Xml.Node* c = parent->children; c != null; c = c->next) {
            if (c->type == Xml.ElementType.TEXT_NODE) { p.runs.add (fmt.copy_with (c->content)); continue; }
            if (c->type != Xml.ElementType.ELEMENT_NODE) continue;
            switch (c->name) {
            case "span": {
                var f = fmt.copy ();
                text_format (wattr (c, "style-name"), f);
                inlines (c, p, f);
                break;
            }
            case "a": {
                var f = fmt.copy ();
                f.link = wattr (c, "href");
                inlines (c, p, f);
                break;
            }
            case "s": {
                var cnt = wattr (c, "c");
                p.runs.add (fmt.copy_with (string.nfill (cnt != null ? clamp_int (int.parse (cnt), 1, 200) : 1, ' ')));
                break;
            }
            case "tab": p.runs.add (fmt.copy_with ("\t")); break;
            case "line-break": p.runs.add (fmt.copy_with ("\n")); break;
            case "frame": pending_frame (c); break;
            case "note": case "annotation": case "bookmark": case "bookmark-start": case "bookmark-end": case "soft-page-break":
            case "reference-mark": case "sequence-decls": case "tracked-changes": case "change-start": case "change-end":
                break;
            default:
                inlines (c, p, fmt);
                break;
            }
        }
    }

    private GenericArray<WBlock> frames = new GenericArray<WBlock> ();

    private void pending_frame (Xml.Node* frame) {
        var img = wchild (frame, "image");
        if (img == null) return;
        var href = wattr (img, "href");
        if (href == null) return;
        var data = files.lookup (href);
        if (data == null) return;
        var b = new WBlock ();
        b.kind = WKind.IMAGE;
        b.image = data;
        b.image_type = wattr (img, "mime-type") ?? wtype_of_name (href);
        b.img_w = length_pt (wattr (frame, "width"));
        b.img_h = length_pt (wattr (frame, "height"));
        frames.add (b);
    }

    public static double length_pt (string? v) {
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

    private void add_para (WPara p, string? style) {
        var brk = prop (style, "break-before");
        if (brk == "page" && d.blocks.length > 0) { var b = new WBlock (); b.kind = WKind.BREAK; d.blocks.add (b); }
        bool picture_only = p.text ().strip () == "" && frames.length > 0;
        if (!picture_only) d.blocks.add (new WBlock.of (p));
        foreach (var f in frames) { f.img_align = p.align == WAlign.LEFT ? WAlign.LEFT : p.align; d.blocks.add (f); }
        frames = new GenericArray<WBlock> ();
        var bottom = prop (style, "border-bottom");
        if (bottom != null && bottom != "none" && p.text ().strip () == "" && !picture_only) {
            d.blocks.remove_index (d.blocks.length - 1);
            var r = new WBlock (); r.kind = WKind.RULE; d.blocks.add (r);
        }
    }

    private void blocks (Xml.Node* parent, int list_depth, bool bullet) {
        for (Xml.Node* c = parent->children; c != null; c = c->next) {
            if (c->type != Xml.ElementType.ELEMENT_NODE) continue;
            switch (c->name) {
            case "p": case "h":
                add_para (para_of (c, list_depth > 0 ? (bullet ? WList.BULLET : WList.NUMBER) : WList.NONE, int.max (list_depth - 1, 0)), wattr (c, "style-name"));
                break;
            case "list": {
                var ls = wattr (c, "style-name");
                bool b = list_depth > 0 ? bullet : true;
                if (ls != null && list_bullet.contains (ls)) b = list_bullet.lookup (ls);
                for (Xml.Node* item = c->children; item != null; item = item->next)
                    if (item->type == Xml.ElementType.ELEMENT_NODE && (item->name == "list-item" || item->name == "list-header")) blocks (item, list_depth + 1, b);
                break;
            }
            case "table":
                table (c);
                break;
            case "section": case "index-body": case "table-of-content": case "alphabetical-index": case "illustration-index":
                blocks (c, list_depth, bullet);
                break;
            default:
                break;
            }
        }
    }

    private void table (Xml.Node* t) {
        var b = new WBlock ();
        b.kind = WKind.TABLE;
        b.rows = new GenericArray<GenericArray<WPara>> ();
        rows (t, b);
        if (b.rows.length > 0) { d.blocks.add (b); }
    }

    private void rows (Xml.Node* parent, WBlock b) {
        for (Xml.Node* r = parent->children; r != null; r = r->next) {
            if (r->type != Xml.ElementType.ELEMENT_NODE) continue;
            if (r->name == "table-header-rows") { if (b.rows.length == 0) b.header_row = true; rows (r, b); continue; }
            if (r->name == "table-rows") { rows (r, b); continue; }
            if (r->name != "table-row") continue;
            var row = new GenericArray<WPara> ();
            for (Xml.Node* cell = r->children; cell != null; cell = cell->next) {
                if (cell->type != Xml.ElementType.ELEMENT_NODE) continue;
                if (cell->name != "table-cell" && cell->name != "covered-table-cell") continue;
                var rep = wattr (cell, "number-columns-repeated");
                int times = rep != null ? clamp_int (int.parse (rep), 1, 64) : 1;
                for (int k = 0; k < times; k++) {
                    WPara? cp = null;
                    for (Xml.Node* q = cell->children; q != null; q = q->next) {
                        if (q->type != Xml.ElementType.ELEMENT_NODE || (q->name != "p" && q->name != "h")) continue;
                        var one = para_of (q, WList.NONE, 0);
                        if (cp == null) cp = one;
                        else { cp.insert (cp.length (), "\n", cp.format_at (cp.length ())); cp.append (one); }
                    }
                    frames = new GenericArray<WBlock> ();
                    row.add (cp ?? new WPara ());
                }
            }
            if (row.length > 0) b.rows.add (row);
        }
    }

    public WDoc read () throws Error {
        var content = files.lookup ("content.xml");
        if (content == null) throw new WriterError.UNREADABLE ("It has no content.xml: it isn't an OpenDocument text.");
        var st = files.lookup ("styles.xml");
        if (st != null) {
            Xml.Doc* sd = wxml (wbytes_text (st));
            if (sd != null) {
                Xml.Node* root = sd->get_root_element ();
                read_styles (wchild (root, "styles"));
                read_styles (wchild (root, "automatic-styles"));
                var layout = wfind (root, "page-layout-properties");
                if (layout != null) {
                    double w = OdtReader.length_pt (wattr (layout, "page-width")), h = OdtReader.length_pt (wattr (layout, "page-height"));
                    // its measures say how it lies; the orientation it names is only for the printer
                    d.landscape = h > 0 && w > h;
                    double across = d.landscape ? h : w;
                    d.letter = across > 605 && across < 620;
                }
                d.page_numbers = wfind (wchild (root, "master-styles"), "page-number") != null;
                delete sd;
            }
        }
        Xml.Doc* doc = wxml (wbytes_text (content));
        if (doc == null) throw new WriterError.UNREADABLE ("Its content.xml isn't readable XML.");
        Xml.Node* root = doc->get_root_element ();
        read_styles (wchild (root, "automatic-styles"));
        var text = wchild (wchild (root, "body"), "text");
        if (text != null) blocks (text, 0, true);
        delete doc;
        var meta = files.lookup ("meta.xml");
        if (meta != null) {
            Xml.Doc* md = wxml (wbytes_text (meta));
            if (md != null) {
                var t = wfind (md->get_root_element (), "title");
                if (t != null) d.title = t->get_content ().strip ();
                delete md;
            }
        }
        d.ensure_valid ();
        return d;
    }
}

public WDoc odt_read (string path) throws Error {
    var files = wzip_read (path);
    var doc = new OdtReader (files).read ();
    doc.import_loss = new WriterLoss ().scan (files, false);
    return doc;
}

// ══════════════════════ Word ══════════════════════

public const string W_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main";

public class DocxWriter {
    private WDoc d;
    private StringBuilder body = new StringBuilder ();
    public StringBuilder rels = new StringBuilder ();
    public GenericArray<string> media_names = new GenericArray<string> ();
    public GenericArray<Bytes> media = new GenericArray<Bytes> ();
    private int rid = 10;
    private int pics;

    public DocxWriter (WDoc d) { this.d = d; }

    private static string text_xml (string t) {
        var s = new StringBuilder ();
        var cur = new StringBuilder ();
        WAct flush = () => { if (cur.len > 0) { s.append ("<w:t xml:space=\"preserve\">%s</w:t>".printf (wesc (cur.str))); cur.truncate (0); } };
        unichar c = 0;
        int i = 0;
        while (t.get_next_char (ref i, out c)) {
            if (c == '\t') { flush (); s.append ("<w:tab/>"); }
            else if (c == '\n') { flush (); s.append ("<w:br/>"); }
            else cur.append_unichar (c);
        }
        flush ();
        return s.str;
    }

    private static string rpr (WRun r) {
        var s = new StringBuilder ();
        if (r.font != null) s.append ("<w:rFonts w:ascii=\"%s\" w:hAnsi=\"%s\" w:cs=\"%s\"/>".printf (wesc (r.font), wesc (r.font), wesc (r.font)));
        if (r.bold) s.append ("<w:b/>");
        if (r.italic) s.append ("<w:i/>");
        if (r.strike) s.append ("<w:strike/>");
        if (r.color != null) s.append ("<w:color w:val=\"%s\"/>".printf (r.color.substring (1).up ()));
        if (r.size > 0) s.append ("<w:sz w:val=\"%d\"/>".printf ((int) Math.round (r.size * 2)));
        if (r.highlight != null) s.append ("<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"%s\"/>".printf (r.highlight.substring (1).up ()));
        if (r.underline || (r.link != null && r.color == null)) s.append ("<w:u w:val=\"single\"/>");
        if (r.sup) s.append ("<w:vertAlign w:val=\"superscript\"/>");
        if (r.sub) s.append ("<w:vertAlign w:val=\"subscript\"/>");
        if (r.link != null && r.color == null) s.insert (0, "<w:rStyle w:val=\"Hyperlink\"/>");
        return s.len > 0 ? "<w:rPr>" + s.str + "</w:rPr>" : "";
    }

    private string runs (WPara p) {
        var s = new StringBuilder ();
        int i = 0;
        while (i < p.runs.length) {
            var r = p.runs[i];
            if (r.link != null) {
                // a link's runs together, in one hyperlink
                var id = "rId%d".printf (++rid);
                rels.append ("<Relationship Id=\"%s\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink\" Target=\"%s\" TargetMode=\"External\"/>".printf (id, wesc (r.link)));
                s.append ("<w:hyperlink r:id=\"%s\">".printf (id));
                var link = r.link;
                while (i < p.runs.length && p.runs[i].link == link) { s.append ("<w:r>%s%s</w:r>".printf (rpr (p.runs[i]), text_xml (p.runs[i].text))); i++; }
                s.append ("</w:hyperlink>");
                continue;
            }
            s.append ("<w:r>%s%s</w:r>".printf (rpr (r), text_xml (r.text)));
            i++;
        }
        return s.str;
    }

    private string ppr (WPara p, bool brk, bool rule = false, string? style_override = null) {
        var s = new StringBuilder ();
        string? st = style_override;
        if (st == null) switch (p.style) {
            case WStyle.H1: st = "Heading1"; break;
            case WStyle.H2: st = "Heading2"; break;
            case WStyle.H3: st = "Heading3"; break;
            case WStyle.QUOTE: st = "Quote"; break;
            case WStyle.CODE: st = "Code"; break;
            default: break;
        }
        if (st != null) s.append ("<w:pStyle w:val=\"%s\"/>".printf (st));
        if (brk) s.append ("<w:pageBreakBefore/>");
        if (p.list != WList.NONE) s.append ("<w:numPr><w:ilvl w:val=\"%d\"/><w:numId w:val=\"%d\"/></w:numPr>".printf (clamp_int (p.level, 0, 8), p.list == WList.BULLET ? 1 : 2));
        if (rule) s.append ("<w:pBdr><w:bottom w:val=\"single\" w:sz=\"6\" w:space=\"1\" w:color=\"777777\"/></w:pBdr>");
        if (p.spacing != 1.0) s.append ("<w:spacing w:line=\"%d\" w:lineRule=\"auto\"/>".printf ((int) (p.spacing * 240)));
        if (p.level > 0 && p.list == WList.NONE) s.append ("<w:ind w:left=\"%d\"/>".printf (p.level * 567));
        if (p.align != WAlign.LEFT) s.append ("<w:jc w:val=\"%s\"/>".printf (p.align == WAlign.CENTER ? "center" : p.align == WAlign.RIGHT ? "right" : "both"));
        return s.len > 0 ? "<w:pPr>" + s.str + "</w:pPr>" : "";
    }

    public string document () {
        bool brk = false;
        foreach (var b in d.blocks) {
            switch (b.kind) {
            case WKind.PARA:
                body.append ("<w:p>%s%s</w:p>\n".printf (ppr (b.para, brk), runs (b.para)));
                brk = false;
                break;
            case WKind.TABLE:
                if (brk) body.append ("<w:p><w:r><w:br w:type=\"page\"/></w:r></w:p>\n");
                brk = false;
                table (b);
                break;
            case WKind.IMAGE:
                image (b, brk);
                brk = false;
                break;
            case WKind.RULE:
                body.append ("<w:p>%s</w:p>\n".printf (ppr (new WPara (), brk, true)));
                brk = false;
                break;
            case WKind.BREAK:
                brk = true;
                break;
            }
        }
        if (brk) body.append ("<w:p><w:r><w:br w:type=\"page\"/></w:r></w:p>\n");
        int pw = (int) Math.round (d.page_width * 20), ph = (int) Math.round (d.page_height * 20);
        var footer = d.page_numbers ? "<w:footerReference w:type=\"default\" r:id=\"rId3\"/>" : "";
        return """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">
<w:body>
%s<w:sectPr>%s<w:pgSz w:w="%d" w:h="%d"%s/><w:pgMar w:top="1134" w:right="1134" w:bottom="850" w:left="1134" w:header="567" w:footer="567" w:gutter="0"/></w:sectPr>
</w:body>
</w:document>
""".printf (body.str, footer, pw, ph, d.landscape ? " w:orient=\"landscape\"" : "");
    }

    private void table (WBlock b) {
        int cols = b.columns (), col = (int) Math.round (d.body_width * 20) / cols;
        body.append ("<w:tbl><w:tblPr><w:tblW w:w=\"5000\" w:type=\"pct\"/><w:tblBorders>");
        foreach (var side in new string[] { "top", "left", "bottom", "right", "insideH", "insideV" })
            body.append ("<w:%s w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"000000\"/>".printf (side));
        body.append ("</w:tblBorders><w:tblCellMar><w:left w:w=\"85\" w:type=\"dxa\"/><w:right w:w=\"85\" w:type=\"dxa\"/></w:tblCellMar></w:tblPr><w:tblGrid>");
        for (int c = 0; c < cols; c++) body.append ("<w:gridCol w:w=\"%d\"/>".printf (col));
        body.append ("</w:tblGrid>\n");
        for (int r = 0; r < b.rows.length; r++) {
            body.append ("<w:tr>");
            if (r == 0 && b.header_row) body.append ("<w:trPr><w:tblHeader/></w:trPr>");
            foreach (var cell in b.rows[r]) {
                var p = cell.copy ();
                if (r == 0 && b.header_row) foreach (var run in p.runs) run.bold = true;
                body.append ("<w:tc><w:tcPr><w:tcW w:w=\"%d\" w:type=\"dxa\"/></w:tcPr><w:p>%s%s</w:p></w:tc>".printf (col, ppr (p, false), runs (p)));
            }
            body.append ("</w:tr>\n");
        }
        body.append ("</w:tbl>\n");
    }

    private void image (WBlock b, bool brk) {
        if (b.image == null) return;
        pics++;
        var name = "media/image%d.%s".printf (pics, wimage_ext (b.image_type));
        media.add (b.image);
        media_names.add (name);
        var id = "rId%d".printf (++rid);
        rels.append ("<Relationship Id=\"%s\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"%s\"/>".printf (id, name));
        double w, h;
        wimage_points (b, d.body_width, out w, out h);
        long cx = (long) (w * 12700), cy = (long) (h * 12700);
        var p = new WPara ();
        p.align = b.img_align;
        body.append (("<w:p>%s<w:r><w:drawing><wp:inline distT=\"0\" distB=\"0\" distL=\"0\" distR=\"0\"><wp:extent cx=\"%ld\" cy=\"%ld\"/><wp:docPr id=\"%d\" name=\"Picture %d\"/>" +
            "<a:graphic><a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><pic:pic><pic:nvPicPr><pic:cNvPr id=\"%d\" name=\"Picture %d\"/><pic:cNvPicPr/></pic:nvPicPr>" +
            "<pic:blipFill><a:blip r:embed=\"%s\"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"%ld\" cy=\"%ld\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>" +
            "</a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>\n").printf (ppr (p, brk), cx, cy, pics, pics, pics, pics, id, cx, cy));
    }
}

public string docx_styles () {
    return """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="%s" w:hAnsi="%s" w:cs="%s"/><w:sz w:val="22"/><w:lang w:val="en-GB"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="276" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>
<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:pPr><w:keepNext/><w:spacing w:before="280" w:after="160"/><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:b/><w:sz w:val="44"/></w:rPr></w:style>
<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:pPr><w:keepNext/><w:spacing w:before="240" w:after="120"/><w:outlineLvl w:val="1"/></w:pPr><w:rPr><w:b/><w:sz w:val="32"/></w:rPr></w:style>
<w:style w:type="paragraph" w:styleId="Heading3"><w:name w:val="heading 3"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:pPr><w:keepNext/><w:spacing w:before="180" w:after="80"/><w:outlineLvl w:val="2"/></w:pPr><w:rPr><w:b/><w:sz w:val="26"/></w:rPr></w:style>
<w:style w:type="paragraph" w:styleId="Quote"><w:name w:val="Quote"/><w:basedOn w:val="Normal"/><w:pPr><w:ind w:left="567" w:right="567"/></w:pPr><w:rPr><w:i/><w:color w:val="555555"/></w:rPr></w:style>
<w:style w:type="paragraph" w:styleId="Code"><w:name w:val="Code"/><w:basedOn w:val="Normal"/><w:pPr><w:spacing w:after="0"/></w:pPr><w:rPr><w:rFonts w:ascii="Noto Sans Mono" w:hAnsi="Noto Sans Mono"/><w:sz w:val="20"/></w:rPr></w:style>
<w:style w:type="paragraph" w:styleId="Footer"><w:name w:val="footer"/><w:basedOn w:val="Normal"/><w:pPr><w:jc w:val="center"/></w:pPr><w:rPr><w:sz w:val="18"/><w:color w:val="666666"/></w:rPr></w:style>
<w:style w:type="character" w:styleId="Hyperlink"><w:name w:val="Hyperlink"/><w:rPr><w:color w:val="0B57D0"/><w:u w:val="single"/></w:rPr></w:style>
</w:styles>
""".printf (WFONT, WFONT, WFONT);
}

public string docx_numbering () {
    var s = new StringBuilder ("""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
""");
    for (int a = 0; a < 2; a++) {
        s.append ("<w:abstractNum w:abstractNumId=\"%d\"><w:multiLevelType w:val=\"hybridMultilevel\"/>".printf (a));
        for (int lv = 0; lv < 9; lv++) {
            if (a == 0) s.append ("<w:lvl w:ilvl=\"%d\"><w:start w:val=\"1\"/><w:numFmt w:val=\"bullet\"/><w:lvlText w:val=\"%s\"/><w:lvlJc w:val=\"left\"/><w:pPr><w:ind w:left=\"%d\" w:hanging=\"360\"/></w:pPr></w:lvl>".printf (lv, lv % 2 == 0 ? "•" : "◦", 720 * (lv + 1)));
            else s.append ("<w:lvl w:ilvl=\"%d\"><w:start w:val=\"1\"/><w:numFmt w:val=\"decimal\"/><w:lvlText w:val=\"%%%d.\"/><w:lvlJc w:val=\"left\"/><w:pPr><w:ind w:left=\"%d\" w:hanging=\"360\"/></w:pPr></w:lvl>".printf (lv, lv + 1, 720 * (lv + 1)));
        }
        s.append ("</w:abstractNum>\n");
    }
    s.append ("<w:num w:numId=\"1\"><w:abstractNumId w:val=\"0\"/></w:num><w:num w:numId=\"2\"><w:abstractNumId w:val=\"1\"/></w:num>\n</w:numbering>\n");
    return s.str;
}

public void docx_write (WDoc d, string path) throws Error {
    var w = new DocxWriter (d);
    var document = w.document ();
    var zip = new WZip (path);
    var types = new StringBuilder ("""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Default Extension="png" ContentType="image/png"/><Default Extension="jpg" ContentType="image/jpeg"/><Default Extension="gif" ContentType="image/gif"/>
<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
<Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/>
<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>
""");
    if (d.page_numbers) types.append ("<Override PartName=\"/word/footer1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml\"/>\n");
    types.append ("</Types>\n");
    zip.add ("[Content_Types].xml", types.str.data);
    zip.add ("_rels/.rels", """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/></Relationships>
""".data);
    zip.add ("word/document.xml", document.data);
    zip.add ("word/styles.xml", docx_styles ().data);
    zip.add ("word/numbering.xml", docx_numbering ().data);
    var rels = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
        "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>" +
        "<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering\" Target=\"numbering.xml\"/>" +
        (d.page_numbers ? "<Relationship Id=\"rId3\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer\" Target=\"footer1.xml\"/>" : "") +
        w.rels.str + "</Relationships>\n";
    zip.add ("word/_rels/document.xml.rels", rels.data);
    if (d.page_numbers)
        zip.add ("word/footer1.xml", WRITER_PAGE_FOOTER.data);
    var now = new DateTime.now_utc ().format ("%Y-%m-%dT%H:%M:%SZ");
    zip.add ("docProps/core.xml", ("""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><dc:title>%s</dc:title><dc:creator></dc:creator><dcterms:created xsi:type="dcterms:W3CDTF">%s</dcterms:created><dcterms:modified xsi:type="dcterms:W3CDTF">%s</dcterms:modified></cp:coreProperties>
""").printf (wesc (d.title), now, now).data);
    for (int i = 0; i < w.media.length; i++) zip.add ("word/" + w.media_names[i], w.media[i].get_data ());
    zip.close ();
}

public class DocxReader {
    private WDoc d = new WDoc ();
    private HashTable<string, Bytes> files;
    private HashTable<string, string> rels = new HashTable<string, string> (str_hash, str_equal);
    private HashTable<string, string> style_names = new HashTable<string, string> (str_hash, str_equal);   // id → name
    private HashTable<string, Xml.Node*> style_nodes = new HashTable<string, Xml.Node*> (str_hash, str_equal);
    private HashTable<string, string> style_based = new HashTable<string, string> (str_hash, str_equal);
    private HashTable<string, bool> num_bullet = new HashTable<string, bool> (str_hash, str_equal);           // "numId:ilvl" → bullet
    private Xml.Doc* styles_doc;
    private Xml.Doc* numbering_doc;

    public DocxReader (HashTable<string, Bytes> files) { this.files = files; }

    ~DocxReader () {
        if (styles_doc != null) delete styles_doc;
        if (numbering_doc != null) delete numbering_doc;
    }

    private static string? val (Xml.Node* n, string child) {
        var c = wchild (n, child);
        return c != null ? wattr (c, "val") : null;
    }

    /// A toggle like <w:b/> or <w:b w:val="false"/>.
    private static bool? toggle (Xml.Node* rpr, string name) {
        var c = wchild (rpr, name);
        if (c == null) return null;
        var v = wattr (c, "val");
        return v == null || !(v == "0" || v == "false" || v == "none");
    }

    private void read_rels () {
        Xml.Doc* x = wxml (wbytes_text (files.lookup ("word/_rels/document.xml.rels")));
        if (x == null) return;
        for (Xml.Node* r = x->get_root_element () != null ? x->get_root_element ()->children : null; r != null; r = r->next) {
            if (r->type != Xml.ElementType.ELEMENT_NODE) continue;
            var id = wattr (r, "Id"), target = wattr (r, "Target");
            if (id != null && target != null) rels.insert (id, target);
        }
        delete x;
    }

    private void read_styles () {
        var b = files.lookup ("word/styles.xml");
        if (b == null) return;
        styles_doc = wxml (wbytes_text (b));
        if (styles_doc == null || styles_doc->get_root_element () == null) return;
        for (Xml.Node* s = styles_doc->get_root_element ()->children; s != null; s = s->next) {
            if (s->type != Xml.ElementType.ELEMENT_NODE || s->name != "style") continue;
            var id = wattr (s, "styleId");
            if (id == null) continue;
            style_names.insert (id, (val (s, "name") ?? id).down ());
            style_nodes.insert (id, s);
            var based = val (s, "basedOn");
            if (based != null) style_based.insert (id, based);
        }
    }

    private void read_numbering () {
        var b = files.lookup ("word/numbering.xml");
        if (b == null) return;
        numbering_doc = wxml (wbytes_text (b));
        if (numbering_doc == null || numbering_doc->get_root_element () == null) return;
        var abstract_bullets = new HashTable<string, bool> (str_hash, str_equal);
        Xml.Node* root = numbering_doc->get_root_element ();
        for (Xml.Node* a = root->children; a != null; a = a->next) {
            if (a->type != Xml.ElementType.ELEMENT_NODE || a->name != "abstractNum") continue;
            var aid = wattr (a, "abstractNumId");
            for (Xml.Node* lv = a->children; lv != null; lv = lv->next) {
                if (lv->type != Xml.ElementType.ELEMENT_NODE || lv->name != "lvl") continue;
                abstract_bullets.insert ("%s:%s".printf (aid, wattr (lv, "ilvl") ?? "0"), (val (lv, "numFmt") ?? "decimal") == "bullet");
            }
        }
        for (Xml.Node* n = root->children; n != null; n = n->next) {
            if (n->type != Xml.ElementType.ELEMENT_NODE || n->name != "num") continue;
            var nid = wattr (n, "numId");
            var aid = val (n, "abstractNumId");
            for (int lv = 0; lv < 9; lv++) {
                var key = "%s:%d".printf (aid, lv);
                if (abstract_bullets.contains (key)) num_bullet.insert ("%s:%d".printf (nid, lv), abstract_bullets.lookup (key));
            }
        }
    }

    /// The paragraph style a style id is, by its name or the one it's based on.
    private WStyle style_kind (string? id) {
        int guard = 0;
        var s = id;
        while (s != null && guard++ < 12) {
            var name = style_names.lookup (s) ?? s.down ();
            if (name == "heading 1" || name == "title" || name == "heading1") return WStyle.H1;
            if (name == "heading 2" || name == "subtitle" || name == "heading2") return WStyle.H2;
            if (name.has_prefix ("heading ") || name.has_prefix ("heading")) return WStyle.H3;
            if (name == "quote" || name == "intense quote" || name == "block text") return WStyle.QUOTE;
            if (name == "code" || name == "html preformatted" || name == "plain text" || name == "source code") return WStyle.CODE;
            s = style_based.lookup (s);
        }
        return WStyle.NORMAL;
    }

    private void run_format (Xml.Node* rpr, WRun r) {
        if (rpr == null) return;
        bool? t;
        t = toggle (rpr, "b"); if (t != null) r.bold = (bool) t;
        t = toggle (rpr, "i"); if (t != null) r.italic = (bool) t;
        t = toggle (rpr, "strike"); if (t != null) r.strike = (bool) t;
        t = toggle (rpr, "dstrike"); if (t != null && (bool) t) r.strike = true;
        var u = val (rpr, "u");
        if (u != null) r.underline = u != "none";
        var va = val (rpr, "vertAlign");
        if (va != null) { r.sup = va == "superscript"; r.sub = va == "subscript"; }
        var c = val (rpr, "color");
        if (c != null && c != "auto" && c.length == 6 && c.down () != "000000") r.color = wcolor ("#" + c);
        var sz = val (rpr, "sz");
        if (sz != null && int.parse (sz) > 0) r.size = int.parse (sz) / 2.0;
        var fonts = wchild (rpr, "rFonts");
        if (fonts != null) { var f = wattr (fonts, "ascii") ?? wattr (fonts, "hAnsi"); if (f != null) r.font = f; }
        var shd = wchild (rpr, "shd");
        if (shd != null) { var fill = wattr (shd, "fill"); if (fill != null && fill != "auto" && fill.length == 6) r.highlight = wcolor ("#" + fill); }
        var hl = val (rpr, "highlight");
        if (hl != null && hl != "none") r.highlight = highlight_colour (hl);
    }

    private static string? highlight_colour (string name) {
        switch (name) {
        case "yellow": return "#ffff00";
        case "green": return "#00ff00";
        case "cyan": return "#00ffff";
        case "magenta": return "#ff00ff";
        case "blue": return "#0000ff";
        case "red": return "#ff0000";
        case "lightGray": return "#d3d3d3";
        case "darkGray": return "#a9a9a9";
        default: return "#ffff00";
        }
    }

    /// The character format a paragraph style gives its text (its own and the styles it's based on).
    private void style_run_format (string? id, WRun r) {
        var chain = new GenericArray<string> ();
        int guard = 0;
        var s = id;
        while (s != null && guard++ < 12) { chain.add (s); s = style_based.lookup (s); }
        for (int i = chain.length - 1; i >= 0; i--) {
            Xml.Node* n = style_nodes.lookup (chain[i]);
            if (n != null) run_format (wchild (n, "rPr"), r);
        }
    }

    private GenericArray<WBlock> pictures = new GenericArray<WBlock> ();
    private bool page_break_after;

    private WPara para_of (Xml.Node* p) {
        var para = new WPara ();
        var ppr = wchild (p, "pPr");
        string? sid = ppr != null ? val (ppr, "pStyle") : null;
        para.style = style_kind (sid);
        if (ppr != null) {
            var jc = val (ppr, "jc");
            if (jc != null) para.align = jc == "center" ? WAlign.CENTER : (jc == "right" || jc == "end") ? WAlign.RIGHT : (jc == "both" || jc == "distribute") ? WAlign.JUSTIFY : WAlign.LEFT;
            var np = wchild (ppr, "numPr");
            if (np != null) {
                var nid = val (np, "numId");
                int lv = clamp_int (int.parse (val (np, "ilvl") ?? "0"), 0, 8);
                if (nid != null && nid != "0") {
                    para.list = num_bullet.lookup ("%s:%d".printf (nid, lv)) ? WList.BULLET : WList.NUMBER;
                    if (!num_bullet.contains ("%s:%d".printf (nid, lv))) para.list = WList.BULLET;
                    para.level = lv;
                }
            }
            var sp = wchild (ppr, "spacing");
            if (sp != null && (wattr (sp, "lineRule") ?? "auto") == "auto" && wattr (sp, "line") != null) {
                var l = int.parse (wattr (sp, "line")) / 240.0;
                if (l >= 1.4) para.spacing = wclamp (l, 0.8, 3.0);
            }
            var ind = wchild (ppr, "ind");
            if (ind != null && para.list == WList.NONE && para.style == WStyle.NORMAL) {
                var left = wattr (ind, "left") ?? wattr (ind, "start");
                if (left != null) para.level = clamp_int (int.parse (left) / 567, 0, 8);
            }
        }
        var base_fmt = new WRun ();
        if (para.style == WStyle.NORMAL) style_run_format (sid, base_fmt);
        runs (p, para, base_fmt, null);
        para.normalize ();
        return para;
    }

    private void runs (Xml.Node* parent, WPara para, WRun base_fmt, string? link) {
        for (Xml.Node* c = parent->children; c != null; c = c->next) {
            if (c->type != Xml.ElementType.ELEMENT_NODE) continue;
            switch (c->name) {
            case "r": {
                var f = base_fmt.copy ();
                f.link = link;
                var rpr = wchild (c, "rPr");
                if (rpr != null) {
                    var rs = val (rpr, "rStyle");
                    if (rs != null) style_run_format (rs, f);
                    run_format (rpr, f);
                }
                if (link != null && f.color == "#0b57d0") f.color = null;
                if (link != null && f.underline && f.color == null) f.underline = false;
                for (Xml.Node* t = c->children; t != null; t = t->next) {
                    if (t->type != Xml.ElementType.ELEMENT_NODE) continue;
                    switch (t->name) {
                    case "t": para.runs.add (f.copy_with (t->get_content ())); break;
                    case "tab": para.runs.add (f.copy_with ("\t")); break;
                    case "br": case "cr":
                        if (wattr (t, "type") == "page") page_break_after = true;
                        else para.runs.add (f.copy_with ("\n"));
                        break;
                    case "noBreakHyphen": para.runs.add (f.copy_with ("‑")); break;
                    case "sym": {
                        var ch = wattr (t, "char");
                        if (ch != null) { unichar u = (unichar) whex (ch); if (u >= 0xF000) u -= 0xF000; if (u >= 32) para.runs.add (f.copy_with (u.to_string ())); }
                        break;
                    }
                    case "drawing": case "pict": picture (t); break;
                    case "AlternateContent": {
                        var fb = wchild (t, "Choice") ?? wchild (t, "Fallback");
                        if (fb != null) { var dr = wfind (fb, "blip"); if (dr != null) picture (fb); }
                        break;
                    }
                    default: break;
                    }
                }
                break;
            }
            case "hyperlink": {
                var id = wattr (c, "id");
                string? target = id != null ? rels.lookup (id) : null;
                var anchor = wattr (c, "anchor");
                runs (c, para, base_fmt, target ?? (anchor != null ? "#" + anchor : null));
                break;
            }
            case "ins": case "smartTag": case "sdt": case "sdtContent": case "customXml": case "fldSimple":
                runs (c, para, base_fmt, link);
                break;
            case "del": case "pPr": case "bookmarkStart": case "bookmarkEnd": case "proofErr": case "commentRangeStart": case "commentRangeEnd":
                break;
            default:
                break;
            }
        }
    }

    private void picture (Xml.Node* n) {
        var blip = wfind (n, "blip");
        string? id = blip != null ? (wattr (blip, "embed") ?? wattr (blip, "link")) : null;
        if (id == null) { var im = wfind (n, "imagedata"); if (im != null) id = wattr (im, "id"); }
        if (id == null) return;
        var target = rels.lookup (id);
        if (target == null) return;
        var path = target.has_prefix ("/") ? target.substring (1) : "word/" + target;
        var data = files.lookup (path);
        if (data == null) return;
        var b = new WBlock ();
        b.kind = WKind.IMAGE;
        b.image = data;
        b.image_type = wtype_of_name (path);
        var ext = wfind (n, "extent");
        if (ext != null) {
            b.img_w = double.parse (wattr (ext, "cx") ?? "0") / 12700.0;
            b.img_h = double.parse (wattr (ext, "cy") ?? "0") / 12700.0;
        }
        pictures.add (b);
    }

    private void add_para (Xml.Node* n) {
        var ppr = wchild (n, "pPr");
        bool before = ppr != null && toggle (ppr, "pageBreakBefore") == true;
        if (before && d.blocks.length > 0) { var b = new WBlock (); b.kind = WKind.BREAK; d.blocks.add (b); }
        page_break_after = false;
        var p = para_of (n);
        bool rule = ppr != null && wfind (ppr, "pBdr") != null && p.text ().strip () == "";
        bool picture_only = p.text ().strip () == "" && pictures.length > 0;
        if (rule) { var b = new WBlock (); b.kind = WKind.RULE; d.blocks.add (b); }
        else if (!picture_only && !(page_break_after && p.text () == "")) d.blocks.add (new WBlock.of (p));
        foreach (var pic in pictures) { pic.img_align = p.align; d.blocks.add (pic); }
        pictures = new GenericArray<WBlock> ();
        if (page_break_after) { var b = new WBlock (); b.kind = WKind.BREAK; d.blocks.add (b); page_break_after = false; }
    }

    private void body (Xml.Node* parent) {
        for (Xml.Node* c = parent->children; c != null; c = c->next) {
            if (c->type != Xml.ElementType.ELEMENT_NODE) continue;
            switch (c->name) {
            case "p": add_para (c); break;
            case "tbl": table (c); break;
            case "sdt": var sc = wchild (c, "sdtContent"); if (sc != null) body (sc); break;
            case "customXml": body (c); break;
            default: break;
            }
        }
    }

    private void table (Xml.Node* t) {
        var b = new WBlock ();
        b.kind = WKind.TABLE;
        b.rows = new GenericArray<GenericArray<WPara>> ();
        for (Xml.Node* tr = t->children; tr != null; tr = tr->next) {
            if (tr->type != Xml.ElementType.ELEMENT_NODE || tr->name != "tr") continue;
            var row = new GenericArray<WPara> ();
            var trpr = wchild (tr, "trPr");
            if (b.rows.length == 0 && trpr != null && wchild (trpr, "tblHeader") != null) b.header_row = true;
            for (Xml.Node* tc = tr->children; tc != null; tc = tc->next) {
                if (tc->type != Xml.ElementType.ELEMENT_NODE || tc->name != "tc") continue;
                WPara? cell = null;
                for (Xml.Node* p = tc->children; p != null; p = p->next) {
                    if (p->type != Xml.ElementType.ELEMENT_NODE || p->name != "p") continue;
                    var one = para_of (p);
                    one.list = WList.NONE;
                    if (cell == null) cell = one;
                    else { cell.insert (cell.length (), "\n", cell.format_at (cell.length ())); cell.append (one); }
                }
                pictures = new GenericArray<WBlock> ();
                row.add (cell ?? new WPara ());
                var tcpr = wchild (tc, "tcPr");
                var span = tcpr != null ? val (tcpr, "gridSpan") : null;
                for (int k = 1; span != null && k < clamp_int (int.parse (span), 1, 64); k++) row.add (new WPara ());
            }
            if (row.length > 0) b.rows.add (row);
        }
        if (b.header_row && b.rows.length > 0)
            foreach (var c in b.rows[0]) foreach (var r in c.runs) r.bold = false;
        if (b.rows.length > 0) d.blocks.add (b);
    }

    public WDoc read () throws Error {
        var doc_bytes = files.lookup ("word/document.xml");
        if (doc_bytes == null) throw new WriterError.UNREADABLE ("It has no word/document.xml: it isn't a Word document.");
        read_rels ();
        read_styles ();
        read_numbering ();
        Xml.Doc* x = wxml (wbytes_text (doc_bytes));
        if (x == null) throw new WriterError.UNREADABLE ("Its document.xml isn't readable XML.");
        var bd = wchild (x->get_root_element (), "body");
        if (bd != null) {
            body (bd);
            var sect = wchild (bd, "sectPr");
            var sz = sect != null ? wchild (sect, "pgSz") : null;
            if (sz != null) {
                int w = int.parse (wattr (sz, "w") ?? "0"), h = int.parse (wattr (sz, "h") ?? "0");
                d.landscape = h > 0 && w > h;
                d.letter = (d.landscape ? h : w) == 12240;
            }
            d.page_numbers = sect != null && wchild (sect, "footerReference") != null;
        }
        delete x;
        var core = files.lookup ("docProps/core.xml");
        if (core != null) {
            Xml.Doc* c = wxml (wbytes_text (core));
            if (c != null) { var t = wfind (c->get_root_element (), "title"); if (t != null) d.title = t->get_content ().strip (); delete c; }
        }
        d.ensure_valid ();
        return d;
    }
}

public WDoc docx_read (string path) throws Error {
    var files = wzip_read (path);
    var doc = new DocxReader (files).read ();
    doc.import_loss = new WriterLoss ().scan (files, true);
    return doc;
}

}
