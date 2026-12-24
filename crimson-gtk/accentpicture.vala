// SPDX-License-Identifier: GPL-3.0-or-later
// The wallpapers that follow the accent: the nebulae (branding/photos.py), Folds, and Ember, Threads and Porcelain
// (branding/abstracts.py) are crimson on greys, and shown in whatever accent the person has chosen, a theme pack's own too. The desktop and Wallpapers share
// this, so the print in Wallpapers is the picture the desktop shows. The files themselves are never changed.
namespace Crimson.AccentPicture {

/// The ones in the collection that follow the accent. Any other picture is shown as it is: Banner, Deck and Daylight
/// show the emblem, which is crimson whatever the accent (DESIGN.md, `@brand`), and the rest have colours of their own.
public const string[] FILES = { "cone-nebula-4k.jpg", "blazing-starbirth-4k.jpg", "prawn-nebula-4k.jpg", "crimson-folds-4k.jpg",
                                "ember-4k.jpg", "threads-4k.jpg", "porcelain-4k.jpg" };

/// Whether the picture at `path` is one of them, in the `collection` folder: a file of the person's own with the same
/// name is left alone.
public bool follows (string path, string collection) {
    return Path.get_dirname (path) == collection && Path.get_basename (path) in FILES;
}

/// The picture in the accent. Each point is taken as a grey with some crimson over it: the grey stays, and the crimson
/// becomes as much of the accent. A dim accent (Gray, Purple) gives a dimmer light, but never as dim as the accent.
/// With the crimson the pictures are drawn in, or a colour that can't be read, it's the picture itself.
public Gdk.Pixbuf tinted (Gdk.Pixbuf picture, string accent) {
    var c = Gdk.RGBA ();
    if (accent.down () == Theme.DEFAULT_ACCENT.down () || !Theme.is_colour (accent) || !c.parse (accent)) return picture;
    float most = float.max (c.red, float.max (c.green, c.blue));
    if (most <= 0) return picture;
    // how much of each colour the crimson turns into, in 1/256ths
    float strength = (0.5f + most * 255 / 400) / most * 256;
    int r = (int) (c.red * strength), g = (int) (c.green * strength), b = (int) (c.blue * strength);
    var made = picture.copy ();
    if (made == null) return picture;
    int width = made.width, height = made.height, stride = made.rowstride, step = made.n_channels;
    uint8* pixels = made.get_pixels ();
    for (int y = 0; y < height; y++) {
        uint8* p = pixels + (size_t) y * stride;
        for (int x = 0; x < width; x++, p += step) {
            int grey = (p[1] + p[2]) / 2;
            int crimson = int.max (0, p[0] - grey);
            p[0] = (uint8) int.min (255, grey + (crimson * r >> 8));
            p[1] = (uint8) int.min (255, grey + (crimson * g >> 8));
            p[2] = (uint8) int.min (255, grey + (crimson * b >> 8));
        }
    }
    return made;
}

}
