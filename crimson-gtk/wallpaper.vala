// SPDX-License-Identifier: GPL-3.0-or-later
// A single repeat node keeps even a tiny tile cheap. Preview textures are
// downsampled, so position them using the original image and desktop sizes.
public class Crimson.Wallpaper : Object, Gdk.Paintable {
    private Gdk.Paintable image;
    private string mode;
    private int w;
    private int h;
    private int screen_w;
    private int screen_h;

    public Wallpaper (Gdk.Paintable image, string mode, int w, int h, int screen_w = 0, int screen_h = 0) {
        this.image = image;
        this.mode = mode;
        this.w = w;
        this.h = h;
        this.screen_w = screen_w;
        this.screen_h = screen_h;
    }

    public void snapshot (Gdk.Snapshot snapshot, double width, double height) {
        if (w <= 0 || h <= 0 || mode == "stretch") {
            image.snapshot (snapshot, width, height);
            return;
        }
        var s = (Gtk.Snapshot) snapshot;
        var bounds = Graphene.Rect ().init (0, 0, (float) width, (float) height);
        double x = screen_w > 0 ? width * w / screen_w : w;
        double y = screen_h > 0 ? height * h / screen_h : h;
        if (mode == "tile") {
            s.push_repeat (bounds, Graphene.Rect ().init (0, 0, (float) x, (float) y));
        } else {
            if (mode == "center") {
                Gdk.RGBA back = {};
                back.parse ("#1B0A0D");
                s.append_color (back, bounds);
            } else {
                double scale = double.max (width / w, height / h);
                x = w * scale;
                y = h * scale;
            }
            s.push_clip (bounds);
            s.translate ({ (float) Math.floor ((width - x) / 2), (float) Math.floor ((height - y) / 2) });
        }
        image.snapshot (snapshot, x, y);
        s.pop ();
    }
}
