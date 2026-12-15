// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/slides/round-trip", () => {
        try {
            var dir = DirUtils.make_tmp ("crimson-slides-XXXXXX");
            var file = Path.build_filename (dir, "deck.rsslides");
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
            string text;
            FileUtils.get_contents (file, out text);
            var edited = SlidesDocument.parse (text);
            edited.slides.get_object_element (0).get_array_member ("Items").get_object_element (0)
                .set_string_member ("Text", "Edited");
            edited.save (file);
            FileUtils.get_contents (file, out text);
            var back = SlidesDocument.parse (text);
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
    return Test.run ();
}
