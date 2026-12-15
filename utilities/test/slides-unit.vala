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
    return Test.run ();
}
