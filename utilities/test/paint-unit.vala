// SPDX-License-Identifier: GPL-3.0-or-later
// No display or user documents required.
int main () {
    var image = new Cairo.ImageSurface (Cairo.Format.ARGB32, 3, 2);
    var ink = new Cairo.Context (image);
    ink.set_source_rgb (1, 0, 0.5);
    ink.rectangle (2, 1, 1, 1);
    ink.fill ();
    for (int i = 0; i < 100; i++) {
        var colour = PaintDocument.sample (image, 2, 1);
        assert (colour != null && colour.red == 1 && colour.green == 0 && (colour.blue - 0.5).abs () < 0.01);
    }
    assert (PaintDocument.sample (image, -1, 0) == null);
    assert (PaintDocument.sample (image, 3, 1) == null);
    assert (PaintDocument.sample (image, 0, 2) == null);

    var bigger = new Cairo.ImageSurface (Cairo.Format.ARGB32, 7, 5);
    var cr = new Cairo.Context (bigger);
    cr.set_source_rgb (1, 1, 1);
    cr.paint ();
    cr.scale (2, 2);
    PaintDocument.copy_pixels (cr, image);
    var pixels = Gdk.pixbuf_get_from_surface (bigger, 0, 0, 7, 5);
    unowned uint8[] data = pixels.get_pixels_with_length ();
    assert (data[3] == 0);
    assert (data[3 * pixels.rowstride + 5 * 4 + 3] == 255);
    assert (data[6 * 4] == 255 && data[6 * 4 + 3] == 255);

    var dir = File.new_for_path ("/example");
    var chosen = dir.get_child ("Painting");
    assert (PaintDocument.save_target (chosen).equal (dir.get_child ("Painting.png")));
    var jpg = dir.get_child ("Painting.jpg");
    assert (PaintDocument.save_target (jpg).equal (jpg));
    return 0;
}
