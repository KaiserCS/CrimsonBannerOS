// SPDX-License-Identifier: GPL-3.0-or-later
// Writes Slides' presentations as PowerPoint's (.pptx, Office Open XML): one plain master and layout, and every
// object with its own place and look, so a program that opens the file needs nothing from them.
namespace Utility.Pptx {
    const string OPEN_NS = "http://schemas.openxmlformats.org/";
    const string LINK_NS = OPEN_NS + "officeDocument/2006/relationships";
    const string XML_START = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n";
    const string SPACES = "xmlns:a=\"" + OPEN_NS + "drawingml/2006/main\" xmlns:r=\"" + LINK_NS + "\" xmlns:p=\"" + OPEN_NS + "presentationml/2006/main\"";
    const string NO_GROUP = "<p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"0\" cy=\"0\"/></a:xfrm></p:grpSpPr>";

    /// Text for XML 1.0, which has no place for control characters.
    string plain (string s) {
        var b = new StringBuilder ();
        unichar c;
        for (int i = 0; s.get_next_char (ref i, out c);)
            if ((c >= 0x20 || c == '\t' || c == '\n') && c != 0x7F && c != 0xFFFE && c != 0xFFFF) b.append_unichar (c);
        return wesc (b.str);
    }

    class Writer : Object {
        SlidesDocument deck;
        WZip zip;
        StringBuilder types = new StringBuilder ();
        HashTable<string, string> pictures = new HashTable<string, string> (str_hash, str_equal);
        double unit;   // EMU in one of the deck's pixels
        // the slide being written
        StringBuilder links;
        int serial;
        int linked_count;
        bool titled;

        public Writer (SlidesDocument deck, string path) throws Error {
            this.deck = deck;
            // PowerPoint's largest slide is 56 inches across; a larger deck is written smaller.
            unit = double.min (EMU, 51206400.0 / int.max (deck.width, deck.height));
            zip = new WZip (path);
        }

        string length (double px) { return ((int64) Math.round (px.clamp (-100000, 100000) * unit)).to_string (); }

        void put (string name, string xml, string type = "") throws Error {
            if (type != "") types.append ("<Override PartName=\"/%s\" ContentType=\"application/vnd.openxmlformats-%s+xml\"/>".printf (name, type));
            zip.add (name, (XML_START + xml).data);
        }

        static string link (string id, string kind, string target) {
            return "<Relationship Id=\"%s\" Type=\"%s/%s\" Target=\"%s\"/>".printf (id, LINK_NS, kind, target);
        }

        void put_links (string name, string items) throws Error {
            put (name, "<Relationships xmlns=\"" + OPEN_NS + "package/2006/relationships\">" + items + "</Relationships>");
        }

        string picture (string id) throws Error {
            if (!pictures.contains (id)) {
                var bytes = new Bytes.take (Base64.decode (SlidesDocument.word (deck.images, id)));
                string name = "image%u.%s".printf (pictures.size () + 1, wimage_ext (Odp.image_type (bytes)));
                zip.add ("ppt/media/" + name, bytes.get_data (), true);
                pictures[id] = name;
            }
            string link_id = "rId%d".printf (++linked_count);
            links.append (link (link_id, "image", "../media/" + pictures[id]));
            return link_id;
        }

        static string solid (string colour) { return "<a:solidFill><a:srgbClr val=\"%s\"/></a:solidFill>".printf (colour.substring (1).up ()); }

        string paragraphs (Json.Object o) {
            string align = SlidesDocument.word (o, "Align"), font = plain (SlidesDocument.word (o, "Font", "DejaVu Sans"));
            align = align == "center" ? "ctr" : align == "right" ? "r" : "l";
            double size = SlidesDocument.number (o, "Size", 32);
            // Sizes are in hundredths of a point, from 1 to 4000 points.
            int points = (int) Math.round (size * unit / 127).clamp (100, 400000);
            string look = "lang=\"en-US\" sz=\"%d\" b=\"%d\" i=\"%d\" u=\"%s\" dirty=\"0\"".printf (points, (int) SlidesDocument.flag (o, "Bold"),
                (int) SlidesDocument.flag (o, "Italic"), SlidesDocument.flag (o, "Underline") ? "sng" : "none");
            string inside = solid (Odp.colour (o, "Color", "#1A1A1A")) + "<a:latin typeface=\"%s\"/><a:ea typeface=\"%s\"/><a:cs typeface=\"%s\"/>".printf (font, font, font);
            string paragraph;
            if (SlidesDocument.flag (o, "Bullets")) {
                string hang = length (size * 0.9);
                paragraph = "<a:pPr marL=\"%s\" indent=\"-%s\" algn=\"%s\">%s<a:buFont typeface=\"Arial\"/><a:buChar char=\"•\"/></a:pPr>".printf (hang, hang, align, SPACING);
            } else paragraph = "<a:pPr marL=\"0\" indent=\"0\" algn=\"%s\">%s<a:buNone/></a:pPr>".printf (align, SPACING);
            var b = new StringBuilder ();
            foreach (string line in SlidesDocument.word (o, "Text").split ("\n")) {
                b.append ("<a:p>" + paragraph);
                string[] pieces = line.split ("\u2028");
                for (int i = 0; i < pieces.length; i++) {
                    if (i > 0) b.append ("<a:br><a:rPr " + look + ">" + inside + "</a:rPr></a:br>");
                    if (pieces[i] != "") b.append ("<a:r><a:rPr " + look + ">" + inside + "</a:rPr><a:t>" + plain (pieces[i]) + "</a:t></a:r>");
                }
                b.append ("<a:endParaRPr " + look + ">" + inside + "</a:endParaRPr></a:p>");
            }
            // split() gives nothing for no text, and a text body needs a paragraph
            if (b.len == 0) b.append ("<a:p>" + paragraph + "<a:endParaRPr " + look + ">" + inside + "</a:endParaRPr></a:p>");
            return b.str;
        }

        const string SPACING = "<a:lnSpc><a:spcPct val=\"100000\"/></a:lnSpc><a:spcBef><a:spcPts val=\"0\"/></a:spcBef><a:spcAft><a:spcPts val=\"0\"/></a:spcAft>";

        string object (Json.Object o) throws Error {
            string id = (++serial).to_string ();
            string kind = SlidesDocument.word (o, "Type", "text");
            double turned = Math.fmod (SlidesDocument.number (o, "Rot"), 360);
            if (turned < 0) turned += 360;
            string place = "<a:xfrm%s><a:off x=\"%s\" y=\"%s\"/><a:ext cx=\"%s\" cy=\"%s\"/></a:xfrm>".printf (
                turned == 0 ? "" : " rot=\"%d\"".printf ((int) Math.round (turned * 60000)),
                length (SlidesDocument.number (o, "X")), length (SlidesDocument.number (o, "Y")),
                length (double.max (0, SlidesDocument.number (o, "W", 400))), length (double.max (0, SlidesDocument.number (o, "H", 100))));
            string fill = Odp.colour (o, "Fill"), stroke = Odp.colour (o, "Stroke");
            string shape = kind == "shape" ? SlidesDocument.word (o, "Shape", "Rectangle") : "";
            if (shape == "Line") {
                if (stroke == "") stroke = fill == "" ? "#000000" : fill;
                fill = "";
            }
            string pen = stroke == "" ? "<a:ln><a:noFill/></a:ln>" :
                "<a:ln w=\"%s\">%s</a:ln>".printf (length (SlidesDocument.number (o, "StrokeW", 2).clamp (1, 1000)), solid (stroke));
            if (kind == "image") {
                string image = SlidesDocument.word (o, "ImageId");
                if (SlidesDocument.word (deck.images, image) == "") return "";
                return """<p:pic><p:nvPicPr><p:cNvPr id="%s" name="Picture %s"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr><p:blipFill><a:blip r:embed="%s"/><a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr>%s<a:prstGeom prst="rect"><a:avLst/></a:prstGeom>%s</p:spPr></p:pic>""".printf (
                    id, id, picture (image), place, pen);
            }
            string preset = "rect";
            switch (shape) {
            case "Oval": case "Ellipse": preset = "ellipse"; break;
            case "Triangle": preset = "triangle"; break;
            case "Diamond": preset = "diamond"; break;
            case "Line": preset = "line"; break;
            }
            string hint = SlidesDocument.word (o, "Placeholder"), name = shape != "" ? shape : hint != "" ? hint : "Text", role = "";
            // A slide's title is what PowerPoint lists it by and what a screen reader says first.
            if (kind != "shape" && !titled && hint.down ().contains ("title") && !hint.down ().contains ("subtitle")) {
                role = "<p:ph type=\"title\"/>";
                titled = true;
            }
            string vertical = SlidesDocument.word (o, "VAlign");
            vertical = vertical == "middle" ? "ctr" : vertical == "bottom" ? "b" : "t";
            string inset = length (12);
            return """<p:sp><p:nvSpPr><p:cNvPr id="%s" name="%s"/><p:cNvSpPr%s/><p:nvPr>%s</p:nvPr></p:nvSpPr><p:spPr>%s<a:prstGeom prst="%s"><a:avLst/></a:prstGeom>%s%s</p:spPr>""".printf (
                    id, plain (shape != "" || hint == "" ? name + " " + id : name), kind != "shape" && role == "" ? " txBox=\"1\"" : "", role, place, preset, fill == "" ? "<a:noFill/>" : solid (fill), pen) +
                """<p:txBody><a:bodyPr vert="horz" wrap="square" lIns="%s" tIns="%s" rIns="%s" bIns="%s" rtlCol="0" anchor="%s"><a:noAutofit/></a:bodyPr><a:lstStyle/>%s</p:txBody></p:sp>""".printf (
                    inset, inset, inset, inset, vertical, paragraphs (o));
        }

        void write_slide (int number, Json.Object slide) throws Error {
            links = new StringBuilder (link ("rId1", "slideLayout", "../slideLayouts/slideLayout1.xml"));
            linked_count = 1; serial = 1; titled = false;
            var b = new StringBuilder ("<p:sld " + SPACES + "><p:cSld><p:bg><p:bgPr>" + solid (Odp.colour (slide, "Background", "#FFFFFF")) +
                "<a:effectLst/></p:bgPr></p:bg><p:spTree>" + NO_GROUP);
            foreach (var n in slide.get_array_member ("Items").get_elements ()) b.append (object (n.get_object ()));
            b.append ("</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>");
            string transition = SlidesDocument.word (slide, "Transition");
            if (transition == "Fade") b.append ("<p:transition><p:fade/></p:transition>");
            else if (transition == "Push") b.append ("<p:transition><p:push dir=\"l\"/></p:transition>");
            b.append ("</p:sld>");
            string notes = SlidesDocument.word (slide, "Notes");
            if (notes != "") {
                links.append (link ("rId%d".printf (++linked_count), "notesSlide", "../notesSlides/notesSlide%d.xml".printf (number)));
                write_notes (number, notes);
            }
            put ("ppt/slides/slide%d.xml".printf (number), b.str, "officedocument.presentationml.slide");
            put_links ("ppt/slides/_rels/slide%d.xml.rels".printf (number), links.str);
        }

        const string PICTURE_OF_SLIDE = """<p:sp><p:nvSpPr><p:cNvPr id="2" name="Slide"/><p:cNvSpPr><a:spLocks noGrp="1" noRot="1" noChangeAspect="1"/></p:cNvSpPr><p:nvPr><p:ph type="sldImg"%s/></p:nvPr></p:nvSpPr><p:spPr>%s</p:spPr></p:sp>""";

        void write_notes (int number, string notes) throws Error {
            var b = new StringBuilder ("<p:notes " + SPACES + "><p:cSld><p:spTree>" + NO_GROUP + PICTURE_OF_SLIDE.printf ("", ""));
            b.append ("""<p:sp><p:nvSpPr><p:cNvPr id="3" name="Notes"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph type="body" idx="1"/></p:nvPr></p:nvSpPr><p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/>""");
            foreach (string line in notes.split ("\n"))
                b.append (line == "" ? "<a:p/>" : "<a:p><a:r><a:rPr lang=\"en-US\"/><a:t>" + plain (line) + "</a:t></a:r></a:p>");
            b.append ("</p:txBody></p:sp></p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:notes>");
            put ("ppt/notesSlides/notesSlide%d.xml".printf (number), b.str, "officedocument.presentationml.notesSlide");
            put_links ("ppt/notesSlides/_rels/notesSlide%d.xml.rels".printf (number),
                link ("rId1", "notesMaster", "../notesMasters/notesMaster1.xml") + link ("rId2", "slide", "../slides/slide%d.xml".printf (number)));
        }

        string theme () {
            string name = SlidesDocument.word (deck.root, "Theme", "Crimson Banner");
            string paper = "#FFFFFF", ink = "#1A1A1A", accent = "#C8102E";
            // The theme's own colours are those its layouts are made with.
            var title = deck.make_slide ("Title slide");
            paper = Odp.colour (title, "Background", paper);
            ink = Odp.colour (title.get_array_member ("Items").get_object_element (0), "Color", ink);
            accent = Odp.colour (title.get_array_member ("Items").get_object_element (1), "Fill", accent);
            var b = new StringBuilder ("<a:theme xmlns:a=\"" + OPEN_NS + "drawingml/2006/main\" name=\"" + plain (name) + "\"><a:themeElements><a:clrScheme name=\"" + plain (name) + "\">");
            string[] colours = {"dk1", ink, "lt1", paper, "dk2", ink, "lt2", paper, "accent1", accent, "accent2", "#1E6FD9", "accent3", "#2F855A", "accent4", "#DD6B20",
                "accent5", "#6B46C1", "accent6", "#0B7285", "hlink", "#1E6FD9", "folHlink", "#6B46C1"};
            for (int i = 0; i < colours.length; i += 2) b.append ("<a:%s><a:srgbClr val=\"%s\"/></a:%s>".printf (colours[i], colours[i + 1].substring (1).up (), colours[i]));
            b.append ("</a:clrScheme><a:fontScheme name=\"Slides\">");
            foreach (string font in new string[] {"majorFont", "minorFont"})
                b.append ("<a:%s><a:latin typeface=\"DejaVu Sans\"/><a:ea typeface=\"\"/><a:cs typeface=\"\"/></a:%s>".printf (font, font));
            string own = "<a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill>";
            b.append ("</a:fontScheme><a:fmtScheme name=\"Slides\"><a:fillStyleLst>" + own + own + own + "</a:fillStyleLst><a:lnStyleLst>");
            for (int i = 1; i <= 3; i++) b.append ("<a:ln w=\"%d\">%s</a:ln>".printf (i * 9525, own));
            b.append ("</a:lnStyleLst><a:effectStyleLst>");
            for (int i = 0; i < 3; i++) b.append ("<a:effectStyle><a:effectLst/></a:effectStyle>");
            b.append ("</a:effectStyleLst><a:bgFillStyleLst>" + own + own + own + "</a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>");
            return b.str;
        }

        const string COLOUR_MAP = """<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>""";

        string pattern (int id, string type, double x, double y, double w, double h, string words) {
            return """<p:sp><p:nvSpPr><p:cNvPr id="%d" name="%s"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph type="%s"%s/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x="%s" y="%s"/><a:ext cx="%s" cy="%s"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr lang="en-US"/><a:t>%s</a:t></a:r></a:p></p:txBody></p:sp>""".printf (
                id, words, type, type == "body" ? " idx=\"1\"" : "", length (x), length (y), length (w), length (h), words);
        }

        void write_master () throws Error {
            double w = deck.width / 1280.0, h = deck.height / 720.0;
            string title = pattern (2, "title", 80 * w, 40 * h, 1120 * w, 110 * h, "Click to add title");
            put ("ppt/slideMasters/slideMaster1.xml", "<p:sldMaster " + SPACES + "><p:cSld><p:bg><p:bgRef idx=\"1001\"><a:schemeClr val=\"bg1\"/></p:bgRef></p:bg><p:spTree>" + NO_GROUP + title +
                pattern (3, "body", 80 * w, 190 * h, 1120 * w, 480 * h, "Click to add text") + "</p:spTree></p:cSld>" + COLOUR_MAP +
                "<p:sldLayoutIdLst><p:sldLayoutId id=\"2147483649\" r:id=\"rId1\"/></p:sldLayoutIdLst><p:txStyles><p:titleStyle><a:lvl1pPr algn=\"l\"><a:buNone/><a:defRPr sz=\"3400\" b=\"1\"><a:solidFill><a:schemeClr val=\"tx1\"/></a:solidFill><a:latin typeface=\"+mj-lt\"/></a:defRPr></a:lvl1pPr></p:titleStyle>" +
                "<p:bodyStyle><a:lvl1pPr marL=\"285750\" indent=\"-285750\" algn=\"l\"><a:buFont typeface=\"Arial\"/><a:buChar char=\"•\"/><a:defRPr sz=\"2200\"><a:solidFill><a:schemeClr val=\"tx1\"/></a:solidFill><a:latin typeface=\"+mn-lt\"/></a:defRPr></a:lvl1pPr></p:bodyStyle>" +
                "<p:otherStyle><a:lvl1pPr algn=\"l\"><a:defRPr sz=\"1800\"><a:solidFill><a:schemeClr val=\"tx1\"/></a:solidFill><a:latin typeface=\"+mn-lt\"/></a:defRPr></a:lvl1pPr></p:otherStyle></p:txStyles></p:sldMaster>",
                "officedocument.presentationml.slideMaster");
            put_links ("ppt/slideMasters/_rels/slideMaster1.xml.rels", link ("rId1", "slideLayout", "../slideLayouts/slideLayout1.xml") + link ("rId2", "theme", "../theme/theme1.xml"));
            put ("ppt/slideLayouts/slideLayout1.xml", "<p:sldLayout " + SPACES + " type=\"titleOnly\" preserve=\"1\"><p:cSld name=\"Title Only\"><p:spTree>" + NO_GROUP + title +
                "</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>", "officedocument.presentationml.slideLayout");
            put_links ("ppt/slideLayouts/_rels/slideLayout1.xml.rels", link ("rId1", "slideMaster", "../slideMasters/slideMaster1.xml"));
            put ("ppt/theme/theme1.xml", theme (), "officedocument.theme");
        }

        void write_notes_master () throws Error {
            string frame = "<a:xfrm><a:off x=\"685800\" y=\"685800\"/><a:ext cx=\"5486400\" cy=\"%d\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom>".printf (
                (int) double.min (4000000, 5486400.0 * deck.height / deck.width));
            put ("ppt/notesMasters/notesMaster1.xml", "<p:notesMaster " + SPACES + "><p:cSld><p:bg><p:bgPr>" + solid ("#FFFFFF") + "<a:effectLst/></p:bgPr></p:bg><p:spTree>" + NO_GROUP + PICTURE_OF_SLIDE.printf (" idx=\"2\"", frame) +
                """<p:sp><p:nvSpPr><p:cNvPr id="3" name="Notes"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph type="body" sz="quarter" idx="1"/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x="685800" y="4800600"/><a:ext cx="5486400" cy="3600450"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr><p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr lang="en-US"/><a:t>Notes</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld>""" +
                COLOUR_MAP + "<p:notesStyle><a:lvl1pPr algn=\"l\"><a:defRPr sz=\"1200\">" + solid ("#1A1A1A") + "<a:latin typeface=\"+mn-lt\"/></a:defRPr></a:lvl1pPr></p:notesStyle></p:notesMaster>",
                "officedocument.presentationml.notesMaster");
            put_links ("ppt/notesMasters/_rels/notesMaster1.xml.rels", link ("rId1", "theme", "../theme/theme2.xml"));
            put ("ppt/theme/theme2.xml", theme (), "officedocument.theme");
        }

        public void write () throws Error {
            int count = (int) deck.slides.get_length ();
            bool noted = false;
            var ids = new StringBuilder ();
            string main = link ("rId1", "slideMaster", "slideMasters/slideMaster1.xml") + link ("rId2", "theme", "theme/theme1.xml");
            for (int i = 0; i < count; i++) {
                var slide = deck.slides.get_object_element (i);
                write_slide (i + 1, slide);
                noted |= SlidesDocument.word (slide, "Notes") != "";
                ids.append ("<p:sldId id=\"%d\" r:id=\"rId%d\"/>".printf (256 + i, i + 4));
                main += link ("rId%d".printf (i + 4), "slide", "slides/slide%d.xml".printf (i + 1));
            }
            write_master ();
            if (noted) {
                write_notes_master ();
                main += link ("rId3", "notesMaster", "notesMasters/notesMaster1.xml");
            }
            put ("ppt/presentation.xml", "<p:presentation " + SPACES + "><p:sldMasterIdLst><p:sldMasterId id=\"2147483648\" r:id=\"rId1\"/></p:sldMasterIdLst>" +
                (noted ? "<p:notesMasterIdLst><p:notesMasterId r:id=\"rId3\"/></p:notesMasterIdLst>" : "") + "<p:sldIdLst>" + ids.str + "</p:sldIdLst><p:sldSz cx=\"" + length (deck.width) + "\" cy=\"" + length (deck.height) +
                "\"/><p:notesSz cx=\"6858000\" cy=\"9144000\"/></p:presentation>", "officedocument.presentationml.presentation.main");
            put_links ("ppt/_rels/presentation.xml.rels", main);
            put ("docProps/app.xml", "<Properties xmlns=\"" + OPEN_NS + "officeDocument/2006/extended-properties\"><Application>" + APPLICATION + "</Application><Slides>%d</Slides></Properties>".printf (count),
                "officedocument.extended-properties");
            put_links ("_rels/.rels", link ("rId1", "officeDocument", "ppt/presentation.xml") + link ("rId2", "extended-properties", "docProps/app.xml"));
            put ("[Content_Types].xml", "<Types xmlns=\"" + OPEN_NS + "package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" +
                "<Default Extension=\"xml\" ContentType=\"application/xml\"/><Default Extension=\"png\" ContentType=\"image/png\"/><Default Extension=\"jpg\" ContentType=\"image/jpeg\"/><Default Extension=\"gif\" ContentType=\"image/gif\"/>" +
                types.str + "</Types>");
            zip.close ();
        }
    }

    /// Saves over what's there only once the whole file has been made, as SlidesDocument.save does.
    public void save (SlidesDocument deck, string path) throws Error {
        string dir = DirUtils.make_tmp ("slides-XXXXXX"), made = Path.build_filename (dir, "deck.pptx");
        try {
            new Writer (deck, made).write ();
            uint8[] data;
            FileUtils.get_data (made, out data);
            File.new_for_path (path).replace_contents (data, null, false, FileCreateFlags.NONE, null, null);
        } finally {
            FileUtils.remove (made);
            DirUtils.remove (dir);
        }
    }
}
