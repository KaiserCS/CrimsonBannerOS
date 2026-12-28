// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

string links (string[] link) {
    return "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"%s\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/%s\" Target=\"%s\"/></Relationships>".printf (link[0], link[1], link[2]);
}

int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/slides/reject-truncated-input", () => {
        try {
            var dir = DirUtils.make_tmp ("slides-invalid-XXXXXX");
            var file = Path.build_filename (dir, "input.cbslides");
            FileUtils.set_data (file, { 65, 0, 66 });
            try { SlidesDocument.open (file); assert_not_reached (); }
            catch (IOError.INVALID_DATA e) { }
            FileUtils.remove (file);
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/slides/round-trip", () => {
        try {
            var dir = DirUtils.make_tmp ("crimson-slides-XXXXXX");
            var file = Path.build_filename (dir, "deck.cbslides");
            var deck = new SlidesDocument ();
            deck.root.set_int_member ("Width", 1920);
            deck.root.set_int_member ("Height", 1080);
            deck.root.set_string_member ("Vendor", "future editor");
            deck.images.set_string_member ("logo", "AQID");
            var slide = deck.make_slide ("Blank");
            slide.set_string_member ("Notes", "Résumé\nSecond line");
            slide.set_string_member ("Transition", "Fade");
            slide.set_boolean_member ("Extra", true);
            var item = deck.item ("Image", 12.5, 20, 40, 60);
            item.set_string_member ("ImageId", "logo");
            item.set_int_member ("FutureSetting", 7);
            slide.get_array_member ("Items").add_object_element (item);
            deck.slides.add_object_element (slide);
            deck.save (file);
            var edited = SlidesDocument.open (file);
            edited.slides.get_object_element (0).get_array_member ("Items").get_object_element (0)
                .set_string_member ("Text", "Edited");
            edited.save (file);
            var back = SlidesDocument.open (file);
            assert (back.width == 1920 && back.height == 1080 && back.slides.get_length () == 2);
            assert (back.root.get_string_member ("Vendor") == "future editor");
            assert (back.images.get_string_member ("logo") == "AQID");
            assert (back.slides.get_object_element (0).get_array_member ("Items").get_object_element (0)
                .get_string_member ("Text") == "Edited");
            var second = back.slides.get_object_element (1);
            assert (second.get_string_member ("Notes") == "Résumé\nSecond line");
            assert (second.get_string_member ("Transition") == "Fade" && second.get_boolean_member ("Extra"));
            var image = second.get_array_member ("Items").get_object_element (0);
            assert (image.get_string_member ("ImageId") == "logo");
            assert (image.get_int_member ("FutureSetting") == 7 && image.get_double_member ("X") == 12.5);
            FileUtils.remove (file);
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/slides/refuse-invalid-decks", () => {
        foreach (var data in new string[] {
            "[]", "{}", """{"Slides":[false]}""", """{"Slides":[{"Items":["invalid"]}]}""",
            """{"Slides":[{"Items":[]}],"Images":["lost"]}""",
            """{"Slides":[{"Items":[]}],"Width":99999}"""
        }) {
            try {
                SlidesDocument.parse (data);
                error ("Accepted malformed presentation %s", data);
            } catch (IOError.INVALID_DATA e) {
                assert (e.message.length > 0);
            } catch (Error e) { error ("%s", e.message); }
        }
    });
    Test.add_func ("/slides/odp-round-trip", () => {
        try {
            var dir = DirUtils.make_tmp ("odp-XXXXXX");
            var file = Path.build_filename (dir, "demo.odp");
            var deck = new SlidesDocument ();
            deck.root.set_int_member ("Width", 1600);
            deck.root.set_int_member ("Height", 900);
            var first = deck.slides.get_object_element (0);
            first.set_string_member ("Background", "#123456");
            first.set_string_member ("Notes", "Speaker & notes\n第二行");
            var title = first.get_array_member ("Items").get_object_element (0);
            string message = "  A & B <test>\n\nRésumé\t→  ";
            title.set_string_member ("Text", message);
            var second = deck.make_slide ("Blank");
            deck.slides.add_object_element (second);
            var items = second.get_array_member ("Items");
            var oval = deck.item ("shape", 12.5, 50, 80, 90);
            oval.set_string_member ("Shape", "Oval");
            oval.set_string_member ("Fill", "#C8102E");
            oval.set_string_member ("Stroke", "#ABCDEF");
            items.add_object_element (oval);
            var image = deck.item ("image", 10, 10, 80, 40);
            string png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=";
            deck.images.set_string_member ("logo", png);
            image.set_string_member ("ImageId", "logo");
            items.add_object_element (image);
            Odp.export_copy (deck, file);
            try {
                Odp.export_copy (new SlidesDocument (), file);
                error ("Overwrote an existing presentation");
            } catch (IOError.EXISTS e) {}
            var back = Odp.read (file);
            assert (back.width == 1600 && back.height == 900 && back.slides.get_length () == 2);
            var slide = back.slides.get_object_element (0);
            assert (slide.get_string_member ("Background") == "#123456");
            assert (slide.get_string_member ("Notes") == "Speaker & notes\n第二行");
            var text = slide.get_array_member ("Items").get_object_element (0);
            assert (text.get_string_member ("Text") == message);
            assert (text.get_boolean_member ("Bold") && text.get_string_member ("Align") == "center");
            assert (text.get_double_member ("Size") == title.get_double_member ("Size"));
            var objects = back.slides.get_object_element (1).get_array_member ("Items");
            var shape = objects.get_object_element (0);
            assert (shape.get_double_member ("X") == 12.5 && shape.get_string_member ("Shape") == "Oval");
            assert (shape.get_string_member ("Fill") == "#C8102E" && shape.get_string_member ("Stroke") == "#ABCDEF");
            assert (back.images.get_string_member (objects.get_object_element (1).get_string_member ("ImageId")) == png);
            FileUtils.remove (file);
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/slides/odp-invalid", () => {
        try {
            var dir = DirUtils.make_tmp ("bad-odp-XXXXXX");
            var file = Path.build_filename (dir, "invalid.odp");
            foreach (var xml in new string[] {
                "<broken", "<body/>", "<!DOCTYPE root><root/>",
                """<o:document-content xmlns:o="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:d="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" xmlns:x="http://www.w3.org/1999/xlink"><o:body><o:presentation><d:page><d:frame><d:image x:href="https://example.invalid/photo.png"/></d:frame></d:page></o:presentation></o:body></o:document-content>"""
            }) {
                var z = new WZip (file);
                z.add ("mimetype", "application/vnd.oasis.opendocument.presentation".data, true);
                z.add ("content.xml", xml.data);
                z.close ();
                try { Odp.read (file); error ("Accepted a damaged or linked presentation"); }
                catch (IOError e) { assert (e is IOError.INVALID_DATA || e is IOError.NOT_SUPPORTED); }
                FileUtils.remove (file);
            }
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/slides/pptx-round-trip", () => {
        try {
            var dir = DirUtils.make_tmp ("pptx-XXXXXX");
            var file = Path.build_filename (dir, "demo.pptx");
            var deck = new SlidesDocument ();
            deck.root.set_string_member ("Theme", "Ocean");
            var first = deck.slides.get_object_element (0);
            first.set_string_member ("Background", "#123456");
            first.set_string_member ("Transition", "Push");
            first.set_string_member ("Notes", "Speaker & notes\n\n第二行");
            var title = first.get_array_member ("Items").get_object_element (0);
            title.set_string_member ("Text", "  A & B <test>\n\nRésumé\t→  \x01");
            title.set_boolean_member ("Italic", true);
            title.set_boolean_member ("Underline", true);
            var second = deck.make_slide ("Title and content");
            second.set_string_member ("Transition", "Fade");
            deck.slides.add_object_element (second);
            var items = second.get_array_member ("Items");
            items.get_object_element (2).set_string_member ("Text", "One\nTwo\n\nThree");
            string[] shapes = {"Line", "Oval", "Rectangle", "Triangle", "Diamond"};
            foreach (var name in shapes) {
                var o = deck.item ("shape", 12.5, 50, 80, 90, name);
                o.set_string_member ("Shape", name);
                o.set_string_member ("Stroke", "#ABCDEF");
                o.set_double_member ("StrokeW", 3);
                if (name != "Line") o.set_string_member ("Fill", "#C8102E");
                o.set_double_member ("Rot", 30);
                items.add_object_element (o);
            }
            deck.images.set_string_member ("logo", "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=");
            for (int i = 0; i < 2; i++) {
                var image = deck.item ("image", 10, 10, 80, 40);
                image.set_string_member ("ImageId", "logo");
                items.add_object_element (image);
            }
            Pptx.save (new SlidesDocument (), file);
            Pptx.save (deck, file);   // over what's there
            var found = Pptx.read (file);
            assert (found.own && found.lost.length == 0);
            var back = found.deck;
            assert (back.width == 1280 && back.height == 720 && back.slides.get_length () == 2);
            assert (back.root.get_string_member ("Theme") == "Ocean" && back.images.get_size () == 1);
            title.set_string_member ("Text", "  A & B <test>\n\nRésumé\t→  ");   // XML has no control characters
            for (uint i = 0; i < 2; i++) {
                var was = deck.slides.get_object_element (i); var now = back.slides.get_object_element (i);
                foreach (var key in new string[] {"Background", "Notes", "Transition"}) assert (now.get_string_member (key) == was.get_string_member (key));
                var before = was.get_array_member ("Items"); var after = now.get_array_member ("Items");
                assert (before.get_length () == after.get_length ());
                for (uint k = 0; k < before.get_length (); k++) {
                    var a = before.get_object_element (k); var b = after.get_object_element (k);
                    foreach (var key in new string[] {"Type", "Shape", "Fill", "Stroke", "Placeholder"})
                        assert (SlidesDocument.word (a, key) == SlidesDocument.word (b, key));
                    foreach (var key in new string[] {"X", "Y", "W", "H", "Rot"})
                        assert (Math.fabs (SlidesDocument.number (a, key) - SlidesDocument.number (b, key)) < 0.01);
                    if (a.get_string_member ("Type") == "image") continue;
                    foreach (var key in new string[] {"Text", "Font", "Color", "Align", "VAlign"})
                        assert (SlidesDocument.word (a, key) == SlidesDocument.word (b, key));
                    foreach (var key in new string[] {"Bold", "Italic", "Underline", "Bullets"})
                        assert (SlidesDocument.flag (a, key) == SlidesDocument.flag (b, key));
                    assert (Math.fabs (SlidesDocument.number (a, "Size") - SlidesDocument.number (b, "Size")) < 0.02);
                }
            }
            FileUtils.remove (file);
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/slides/pptx-from-powerpoint", () => {
        // What a slide leaves to its layout, master and theme, as PowerPoint writes it.
        const string NS = """xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" """;
        try {
            var dir = DirUtils.make_tmp ("pptx-XXXXXX");
            var file = Path.build_filename (dir, "theirs.pptx");
            var z = new WZip (file);
            z.add ("ppt/presentation.xml", "<p:presentation %s><p:sldIdLst><p:sldId id=\"256\" r:id=\"rId7\"/></p:sldIdLst><p:sldSz cx=\"9144000\" cy=\"6858000\"/></p:presentation>".printf (NS).data);
            z.add ("ppt/_rels/presentation.xml.rels", links ({"rId7", "slide", "slides/slide1.xml"}).data);
            z.add ("ppt/slides/_rels/slide1.xml.rels", links ({"rId1", "slideLayout", "../slideLayouts/slideLayout1.xml"}).data);
            z.add ("ppt/slideLayouts/_rels/slideLayout1.xml.rels", links ({"rId1", "slideMaster", "../slideMasters/slideMaster1.xml"}).data);
            z.add ("ppt/slideMasters/_rels/slideMaster1.xml.rels", links ({"rId1", "theme", "/ppt/theme/theme1.xml"}).data);
            z.add ("ppt/theme/theme1.xml", """<a:theme %s><a:themeElements><a:clrScheme><a:dk1><a:sysClr val="windowText" lastClr="000000"/></a:dk1><a:lt1><a:srgbClr val="FFFFFF"/></a:lt1><a:accent1><a:srgbClr val="4472C4"/></a:accent1></a:clrScheme><a:fontScheme><a:majorFont><a:latin typeface="Georgia"/></a:majorFont><a:minorFont><a:latin typeface="Calibri"/></a:minorFont></a:fontScheme></a:themeElements></a:theme>""".printf (NS).data);
            z.add ("ppt/slideMasters/slideMaster1.xml", """<p:sldMaster %s><p:cSld><p:bg><p:bgPr><a:solidFill><a:schemeClr val="accent1"/></a:solidFill></p:bgPr></p:bg><p:spTree>
<p:sp><p:nvSpPr><p:cNvPr id="2" name="T"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x="952500" y="95250"/><a:ext cx="1905000" cy="952500"/></a:xfrm></p:spPr><p:txBody><a:bodyPr lIns="114300" tIns="114300" rIns="114300" bIns="114300" anchor="ctr"/><a:lstStyle/><a:p/></p:txBody></p:sp>
<p:sp><p:nvSpPr><p:cNvPr id="3" name="Bar"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="95250" cy="6858000"/></a:xfrm><a:prstGeom prst="rect"/><a:solidFill><a:schemeClr val="tx1"/></a:solidFill></p:spPr></p:sp>
</p:spTree></p:cSld><p:clrMap bg1="lt1" tx1="dk1"/><p:txStyles><p:titleStyle><a:lvl1pPr algn="ctr"><a:defRPr sz="4400" b="1"><a:solidFill><a:schemeClr val="bg1"/></a:solidFill><a:latin typeface="+mj-lt"/></a:defRPr></a:lvl1pPr></p:titleStyle></p:txStyles></p:sldMaster>""".printf (NS).data);
            z.add ("ppt/slideLayouts/slideLayout1.xml", """<p:sldLayout %s><p:cSld><p:spTree><p:sp><p:nvSpPr><p:cNvPr id="2" name="T"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr><p:spPr/><p:txBody><a:bodyPr/><a:lstStyle><a:lvl1pPr><a:defRPr sz="3000"/></a:lvl1pPr></a:lstStyle><a:p/></p:txBody></p:sp></p:spTree></p:cSld></p:sldLayout>""".printf (NS).data);
            z.add ("ppt/slides/slide1.xml", """<p:sld %s><p:cSld><p:spTree>
<p:sp><p:nvSpPr><p:cNvPr id="2" name="T"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr><p:spPr/><p:txBody><a:bodyPr/><a:p><a:r><a:rPr/><a:t>Housing</a:t></a:r></a:p></p:txBody></p:sp>
<p:grpSp><p:nvGrpSpPr><p:cNvPr id="4" name="G"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="952500" y="952500"/><a:ext cx="1905000" cy="1905000"/><a:chOff x="0" y="0"/><a:chExt cx="952500" cy="952500"/></a:xfrm></p:grpSpPr>
<p:cxnSp><p:nvCxnSpPr><p:cNvPr id="5" name="L"/><p:cNvCxnSpPr/><p:nvPr/></p:nvCxnSpPr><p:spPr><a:xfrm flipV="1"><a:off x="95250" y="0"/><a:ext cx="95250" cy="95250"/></a:xfrm><a:prstGeom prst="line"/><a:ln w="19050"><a:solidFill><a:schemeClr val="accent1"><a:lumMod val="50000"/></a:schemeClr></a:solidFill></a:ln></p:spPr></p:cxnSp></p:grpSp>
<p:sp><p:nvSpPr><p:cNvPr id="6" name="List"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="952500" cy="952500"/></a:xfrm><a:prstGeom prst="rect"/><a:noFill/></p:spPr><p:txBody><a:bodyPr/><a:p><a:r><a:t>Plan</a:t></a:r></a:p><a:p><a:pPr><a:buAutoNum type="arabicPeriod"/></a:pPr><a:r><a:t>Meet</a:t></a:r></a:p><a:p><a:pPr><a:buAutoNum type="arabicPeriod"/></a:pPr><a:r><a:t>Vote</a:t></a:r></a:p></p:txBody></p:sp>
<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="7" name="C"/></p:nvGraphicFramePr><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/chart"/></a:graphic></p:graphicFrame>
<p:pic><p:nvPicPr><p:cNvPr id="8" name="P"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr><p:blipFill><a:blip r:link="rId9"/></p:blipFill><p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="1" cy="1"/></a:xfrm></p:spPr></p:pic>
</p:spTree></p:cSld></p:sld>""".printf (NS).data);
            z.close ();
            var found = Pptx.read (file);
            string[] lost = {};
            foreach (var s in found.lost) lost += s;
            assert (!found.own && "charts" in lost && "grouping" in lost && "linked or missing pictures" in lost);
            assert (found.deck.width == 960 && found.deck.height == 720);
            var slide = found.deck.slides.get_object_element (0);
            assert (slide.get_string_member ("Background") == "#4472C4");
            var items = slide.get_array_member ("Items");
            assert (items.get_length () == 4);
            assert (items.get_object_element (0).get_string_member ("Fill") == "#000000");   // the master's bar, behind
            var title = items.get_object_element (1);
            assert (title.get_string_member ("Text") == "Housing" && title.get_string_member ("Font") == "Georgia");
            assert (title.get_string_member ("Color") == "#FFFFFF" && title.get_boolean_member ("Bold"));
            assert (title.get_string_member ("Align") == "center" && title.get_string_member ("VAlign") == "middle");
            assert (title.get_double_member ("Size") == 40 && title.get_double_member ("X") == 100 && title.get_double_member ("W") == 200);
            var line = items.get_object_element (2);
            assert (line.get_string_member ("Shape") == "Line" && line.get_string_member ("Stroke") == "#203864");
            assert (line.get_double_member ("X") == 120 && line.get_double_member ("Y") == 100 && line.get_double_member ("W") == 20);
            assert (line.get_double_member ("Rot") == -90 && line.get_double_member ("StrokeW") == 2);
            assert (items.get_object_element (3).get_string_member ("Text") == "Plan\n1.  Meet\n2.  Vote");
            FileUtils.remove (file);
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/slides/pptx-invalid", () => {
        try {
            var dir = DirUtils.make_tmp ("bad-pptx-XXXXXX");
            var file = Path.build_filename (dir, "invalid.pptx");
            foreach (var xml in new string[] {"<broken", "<document/>", "<!DOCTYPE root><presentation/>", "<presentation/>",
                "<presentation><sldIdLst><sldId id=\"256\"/></sldIdLst></presentation>"}) {
                var z = new WZip (file);
                z.add ("ppt/presentation.xml", xml.data);
                z.close ();
                try { Pptx.read (file); error ("Accepted a damaged presentation"); }
                catch (IOError.INVALID_DATA e) {}
                FileUtils.remove (file);
            }
            uint8[] old = {0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1};
            FileUtils.set_data (file, old);
            try { Pptx.read (file); error ("Accepted a presentation with a password"); }
            catch (IOError.NOT_SUPPORTED e) {}
            FileUtils.remove (file);
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });
    return Test.run ();
}
