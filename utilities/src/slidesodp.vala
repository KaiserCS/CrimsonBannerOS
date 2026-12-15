// SPDX-License-Identifier: GPL-3.0-or-later
// ODP is an exchange format. Keep imports separate from the editable native
// file and never re-save an approximation over the source.
namespace Utility.Odp {
    const string MIME = "application/vnd.oasis.opendocument.presentation";
    const string NS = "urn:oasis:names:tc:opendocument:xmlns:";
    const string DRAW = NS + "drawing:1.0";
    const string PRESENT = NS + "presentation:1.0";
    const string TEXT = NS + "text:1.0";
    const string OFFICE = NS + "office:1.0";

    bool element (Xml.Node* node, string ns, string name) {
        return node != null && node->type == Xml.ElementType.ELEMENT_NODE &&
            node->ns != null && node->ns->href == ns && node->name == name;
    }

    Xml.Doc* parse_part (Bytes bytes) throws Error {
        unowned uint8[] raw = bytes.get_data ();
        if (raw.length == 0 || !((string) raw).validate (raw.length))
            throw new IOError.INVALID_DATA ("Expected UTF-8 presentation XML.");
        string xml = wbytes_text (bytes);
        if (xml.contains ("<!DOCTYPE") || xml.contains ("<!ENTITY"))
            throw new IOError.INVALID_DATA ("Unsupported presentation XML.");
        var tree = Xml.Parser.read_memory (xml, xml.length, null, null,
            Xml.ParserOption.NONET | Xml.ParserOption.NOERROR | Xml.ParserOption.NOWARNING);
        if (tree == null) throw new IOError.INVALID_DATA ("Damaged presentation XML.");
        return tree;
    }

    double pixels (string? value, double fallback = 0) {
        if (value == null) return fallback;
        double v = OdtReader.length_pt (value) / 0.75;
        return v >= -100000 && v <= 100000 ? v : fallback;
    }

    string image_type (Bytes bytes) throws Error {
        int width, height;
        if (!wimage_size (bytes, out width, out height) || (int64) width * height > 64000000)
            throw new IOError.INVALID_DATA ("An image is damaged, unsupported or too large.");
        unowned uint8[] b = bytes.get_data ();
        return b[0] == 0x89 ? "image/png" : b[0] == 'G' ? "image/gif" : "image/jpeg";
    }

    class Reader : Object {
        HashTable<string, Bytes> files;
        SlidesDocument deck = new SlidesDocument ();
        HashTable<string, string> styles = new HashTable<string, string> (str_hash, str_equal);
        HashTable<string, string> images = new HashTable<string, string> (str_hash, str_equal);
        int spaces_left = 1000000;

        public Reader (HashTable<string, Bytes> files) {
            this.files = files;
            deck.slides.remove_element (0);
        }

        void read_styles (Xml.Node* root) {
            var layout = wfind (root, "page-layout-properties");
            if (layout != null) {
                int w = (int) Math.round (pixels (wattr (layout, "page-width")));
                int h = (int) Math.round (pixels (wattr (layout, "page-height")));
                if (w >= 100 && w <= 16384 && h >= 100 && h <= 16384) {
                    deck.root.set_int_member ("Width", w);
                    deck.root.set_int_member ("Height", h);
                }
            }
            foreach (var section in new string[] {"styles", "automatic-styles"}) {
                var group = wchild (root, section);
                if (group == null) continue;
                for (Xml.Node* s = group->children; s != null; s = s->next) {
                    if (s->type != Xml.ElementType.ELEMENT_NODE || s->name != "style") continue;
                    var name = wattr (s, "name");
                    if (name == null) continue;
                    for (Xml.Node* p = s->children; p != null; p = p->next) {
                        if (p->type != Xml.ElementType.ELEMENT_NODE) continue;
                        for (Xml.Attr* a = p->properties; a != null; a = a->next)
                            styles[name + "/" + a->name] = wattr (p, a->name) ?? "";
                    }
                }
            }
        }

        void inline_text (Xml.Node* n, StringBuilder result) throws Error {
            for (Xml.Node* c = n->children; c != null; c = c->next) {
                if (c->type == Xml.ElementType.TEXT_NODE || c->type == Xml.ElementType.CDATA_SECTION_NODE)
                    result.append (c->content);
                else if (element (c, TEXT, "s")) {
                    int count = int.parse (wattr (c, "c") ?? "1");
                    if (count < 1 || count > spaces_left) throw new IOError.INVALID_DATA ("Invalid space count.");
                    spaces_left -= count;
                    result.append (string.nfill (count, ' '));
                } else if (element (c, TEXT, "tab")) result.append_c ('\t');
                else if (element (c, TEXT, "line-break")) result.append_c ('\n');
                else if (c->type == Xml.ElementType.ELEMENT_NODE && !element (c, OFFICE, "annotation"))
                    inline_text (c, result);
            }
        }

        void paragraphs (Xml.Node* n, StringBuilder result, ref int lines) throws Error {
            for (Xml.Node* p = n->children; p != null; p = p->next) {
                if (element (p, TEXT, "p") || element (p, TEXT, "h")) {
                    if (lines++ > 0) result.append_c ('\n');
                    inline_text (p, result);
                } else if (p->type == Xml.ElementType.ELEMENT_NODE && !element (p, OFFICE, "annotation"))
                    paragraphs (p, result, ref lines);
            }
        }

        string words (Xml.Node* node) throws Error {
            var result = new StringBuilder ();
            int lines = 0;
            paragraphs (node, result, ref lines);
            return result.str;
        }

        void objects (Xml.Node* parent, Json.Object slide) throws Error {
            for (Xml.Node* n = parent->children; n != null; n = n->next) {
                if (element (n, PRESENT, "notes")) {
                    slide.set_string_member ("Notes", words (n));
                    continue;
                }
                if (element (n, DRAW, "g")) { objects (n, slide); continue; }
                bool frame = element (n, DRAW, "frame");
                if (!frame && !element (n, DRAW, "rect") && !element (n, DRAW, "ellipse") &&
                    !element (n, DRAW, "custom-shape")) continue;
                var image = wchild (n, "image");
                string kind = image != null ? "image" : frame ? "text" : "shape";
                var item = deck.item (kind, pixels (wattr (n, "x")), pixels (wattr (n, "y")),
                    pixels (wattr (n, "width"), 400), pixels (wattr (n, "height"), 100), words (n));
                if (image != null) {
                    string src = wattr (image, "href") ?? "";
                    if (src.has_prefix ("./")) src = src.substring (2);
                    // Only package members are read. Never fetch a linked file or URL.
                    var data = files.lookup (src);
                    if (data == null || src.contains (":") || src.has_prefix ("/") || ".." in src.split ("/"))
                        throw new IOError.NOT_SUPPORTED ("This presentation uses a linked or missing image. Embed it before opening.");
                    if (!images.contains (src)) {
                        image_type (data);
                        string id = Uuid.string_random ();
                        images[src] = id;
                        deck.images.set_string_member (id, Base64.encode (data.get_data ()));
                    }
                    item.set_string_member ("ImageId", images[src]);
                }
                if (kind == "shape") item.set_string_member ("Shape", n->name == "ellipse" ? "Oval" : "Rectangle");
                var g = (wattr (n, "style-name") ?? "") + "/";
                if (styles[g+"fill-color"] != null && styles[g+"fill"] != "none")
                    item.set_string_member ("Fill", styles[g+"fill-color"]);
                if (styles[g+"stroke-color"] != null && styles[g+"stroke"] != "none") {
                    item.set_string_member ("Stroke", styles[g+"stroke-color"]);
                    item.set_double_member ("StrokeW", pixels (styles[g+"stroke-width"], 2));
                }
                if (styles[g+"textarea-vertical-align"] != null)
                    item.set_string_member ("VAlign", styles[g+"textarea-vertical-align"]);
                var p = wfind (n, "p");
                if (p != null) {
                    var t = (wattr (p, "style-name") ?? "") + "/";
                    if (styles[t+"font-family"] != null) item.set_string_member ("Font", styles[t+"font-family"]);
                    if (styles[t+"color"] != null) item.set_string_member ("Color", styles[t+"color"]);
                    if (styles[t+"text-align"] != null) item.set_string_member ("Align", styles[t+"text-align"]);
                    item.set_double_member ("Size", pixels (styles[t+"font-size"], 32));
                    item.set_boolean_member ("Bold", styles[t+"font-weight"] == "bold");
                    item.set_boolean_member ("Italic", styles[t+"font-style"] == "italic");
                    item.set_boolean_member ("Underline", styles[t+"text-underline-style"] == "solid");
                }
                slide.get_array_member ("Items").add_object_element (item);
            }
        }

        public SlidesDocument read () throws Error {
            if (!files.contains ("mimetype") || files["mimetype"].compare (new Bytes (MIME.data)) != 0 || !files.contains ("content.xml"))
                throw new IOError.INVALID_DATA ("This is not an OpenDocument presentation.");
            if (files.contains ("styles.xml")) {
                Xml.Doc* styles_doc = parse_part (files["styles.xml"]);
                read_styles (styles_doc->get_root_element ());
                delete styles_doc;
            }
            Xml.Doc* doc = parse_part (files["content.xml"]);
            try {
                var root = doc->get_root_element ();
                read_styles (root);
                var body = wchild (wchild (root, "body"), "presentation");
                if (!element (body, OFFICE, "presentation")) throw new IOError.INVALID_DATA ("Missing presentation body.");
                for (Xml.Node* n = body->children; n != null; n = n->next) {
                    if (!element (n, DRAW, "page")) continue;
                    var slide = deck.make_slide ("Blank");
                    var bg = styles[(wattr (n, "style-name") ?? "") + "/fill-color"];
                    slide.set_string_member ("Background", bg ?? "#FFFFFF");
                    objects (n, slide);
                    deck.slides.add_object_element (slide);
                }
                if (deck.slides.get_length () == 0) throw new IOError.INVALID_DATA ("No slides found.");
                return deck;
            } finally { delete doc; }
        }
    }

    public SlidesDocument read (string path) throws Error {
        return new Reader (wzip_read (path)).read ();
    }

    string length (double px) {
        char[] buf = new char[64];
        return (px * 0.75).format (buf, "%.5f") + "pt";
    }

    string paragraphs (string text, string style = "") {
        var result = new StringBuilder ();
        foreach (string line in text.split ("\n")) {
            result.append ("<text:p" + (style == "" ? "" : " text:style-name=\"" + style + "\"") + ">");
            result.append (wesc (line).replace (" ", "<text:s/>").replace ("\t", "<text:tab/>"));
            result.append ("</text:p>");
        }
        return result.str;
    }

    string colour (Json.Object o, string key, string fallback = "") {
        string value = SlidesDocument.word (o, key);
        return Regex.match_simple ("^#[0-9a-fA-F]{6}$", value) ? value : fallback;
    }

    class Writer : Object {
        SlidesDocument deck;
        WZip zip;
        StringBuilder styles = new StringBuilder ();
        StringBuilder manifest = new StringBuilder ();
        HashTable<string, string> pictures = new HashTable<string, string> (str_hash, str_equal);
        int serial;

        public Writer (SlidesDocument deck, string path) throws Error {
            this.deck = deck;
            zip = new WZip (path);
        }

        void entry (string name, string type) {
            manifest.append ("<manifest:file-entry manifest:full-path=\"%s\" manifest:media-type=\"%s\"/>".printf (name, type));
        }

        string picture (string id) throws Error {
            if (pictures.contains (id)) return pictures[id];
            var bytes = new Bytes.take (Base64.decode (SlidesDocument.word (deck.images, id)));
            string mime = image_type (bytes);
            string name = "Pictures/%d.%s".printf (serial, wimage_ext (mime));
            entry (name, mime);
            zip.add (name, bytes.get_data (), true);
            pictures[id] = name;
            return name;
        }

        string render_item (Json.Object o) throws Error {
            serial++;
            string id = serial.to_string ();
            string kind = SlidesDocument.word (o, "Type", "text");
            string fill = colour (o, "Fill"), stroke = colour (o, "Stroke");
            string vertical = SlidesDocument.word (o, "VAlign");
            if (vertical != "bottom" && vertical != "middle") vertical = "top";
            string align = SlidesDocument.word (o, "Align");
            if (align != "right" && align != "center") align = "left";
            styles.append ("""<style:style style:name="g%s" style:family="graphic"><style:graphic-properties draw:textarea-vertical-align="%s" %s %s/></style:style>""".printf (
                id, vertical, fill == "" ? "draw:fill=\"none\"" : "draw:fill=\"solid\" draw:fill-color=\"" + fill + "\"",
                stroke == "" ? "draw:stroke=\"none\"" : "draw:stroke=\"solid\" svg:stroke-color=\"" + stroke +
                "\" svg:stroke-width=\"" + length (SlidesDocument.number (o, "StrokeW", 2)) + "\""));
            string bounds = """draw:style-name="g%s" svg:x="%s" svg:y="%s" svg:width="%s" svg:height="%s" """.printf (
                id, length (SlidesDocument.number (o, "X")), length (SlidesDocument.number (o, "Y")),
                length (SlidesDocument.number (o, "W", 400)), length (SlidesDocument.number (o, "H", 100)));
            if (kind == "image")
                return """<draw:frame %s><draw:image xlink:href="%s" xlink:type="simple" xlink:show="embed" xlink:actuate="onLoad"/></draw:frame>""".printf (
                    bounds, picture (SlidesDocument.word (o, "ImageId")));
            styles.append ("""<style:style style:name="p%s" style:family="paragraph"><style:paragraph-properties fo:text-align="%s"/><style:text-properties fo:font-size="%s" fo:font-family="%s" fo:color="%s" fo:font-weight="%s" fo:font-style="%s" style:text-underline-style="%s"/></style:style>""".printf (
                id, align, length (SlidesDocument.number (o, "Size", 32)), wesc (SlidesDocument.word (o, "Font", "Sans")),
                colour (o, "Color", "#1A1A1A"), SlidesDocument.flag (o, "Bold") ? "bold" : "normal",
                SlidesDocument.flag (o, "Italic") ? "italic" : "normal", SlidesDocument.flag (o, "Underline") ? "solid" : "none"));
            string text = SlidesDocument.word (o, "Text");
            if (SlidesDocument.flag (o, "Bullets")) text = "•  " + text.replace ("\n", "\n•  ");
            string content = paragraphs (text, "p" + id);
            if (kind == "text") return "<draw:frame " + bounds + "><draw:text-box>" + content + "</draw:text-box></draw:frame>";
            string shape = SlidesDocument.word (o, "Shape");
            string tag = shape == "Oval" || shape == "Ellipse" ? "draw:ellipse" : "draw:rect";
            return "<" + tag + " " + bounds + ">" + content + "</" + tag + ">";
        }

        public void write () throws Error {
            zip.add ("mimetype", MIME.data, true);
            manifest.append ("""<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.3">""");
            entry ("/", MIME);
            entry ("styles.xml", "text/xml");
            entry ("content.xml", "text/xml");
            string ns = ODF_NS + " xmlns:presentation=\"" + PRESENT + "\"";
            string masters = """<office:document-styles %s><office:automatic-styles>
<style:page-layout style:name="Layout"><style:page-layout-properties fo:page-width="%s" fo:page-height="%s" style:print-orientation="%s"/></style:page-layout>
</office:automatic-styles><office:master-styles><style:master-page style:name="Master" style:page-layout-name="Layout"/></office:master-styles></office:document-styles>""".printf (
                ns, length (deck.width), length (deck.height), deck.width >= deck.height ? "landscape" : "portrait");
            zip.add ("styles.xml", masters.data);
            var pages = new StringBuilder ();
            for (uint i = 0; i < deck.slides.get_length (); i++) {
                var slide = deck.slides.get_object_element (i);
                styles.append ("""<style:style style:name="bg%u" style:family="drawing-page"><style:drawing-page-properties draw:fill="solid" draw:fill-color="%s"/></style:style>""".printf (
                    i, colour (slide, "Background", "#FFFFFF")));
                pages.append ("""<draw:page draw:name="Slide %u" draw:style-name="bg%u" draw:master-page-name="Master">""".printf (i + 1, i));
                foreach (var n in slide.get_array_member ("Items").get_elements ())
                    pages.append (render_item (n.get_object ()));
                string notes = SlidesDocument.word (slide, "Notes");
                if (notes != "")
                    pages.append ("""<presentation:notes><draw:frame presentation:class="notes" svg:x="1cm" svg:y="10cm" svg:width="18cm" svg:height="10cm"><draw:text-box>%s</draw:text-box></draw:frame></presentation:notes>""".printf (paragraphs (notes)));
                pages.append ("</draw:page>");
            }
            string content = """<office:document-content %s><office:automatic-styles>%s</office:automatic-styles><office:body><office:presentation>%s</office:presentation></office:body></office:document-content>""".printf (ns, styles.str, pages.str);
            zip.add ("content.xml", content.data);
            manifest.append ("</manifest:manifest>");
            zip.add ("META-INF/manifest.xml", manifest.str.data);
            zip.close ();
        }
    }

    public void export_copy (SlidesDocument deck, string path) throws Error {
        string tmp = Path.build_filename (Path.get_dirname (path), ".slides-" + Uuid.string_random ());
        try {
            new Writer (deck, tmp).write ();
            File.new_for_path (tmp).move (File.new_for_path (path), FileCopyFlags.NONE);
        } finally { FileUtils.remove (tmp); }
    }
}
