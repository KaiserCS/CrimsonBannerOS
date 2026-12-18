// SPDX-License-Identifier: GPL-3.0-or-later
// A picture of one window, for Task View's cards and the taskbar's previews: the program's icon at first, then what
// the window shows, from redstar-comp ("thumb", Session.Comp.thumbnail) at the screen's own pixel density, kept up to
// date while it's on screen (every `every` ms; a window that hasn't drawn since costs redstar-comp nothing). Without
// redstar-comp (or for a window that hasn't drawn anything yet) the icon stays.
namespace Shell {

public class WindowPicture : Gtk.Box {
    private Gtk.Overlay layers = new Gtk.Overlay ();
    private unowned Desk desk;
    private uint64 id;
    private Gtk.Widget icon;
    private Gtk.Picture? picture = null;
    private int width;
    private int height;
    private uint every;
    private uint drawn = 0;
    private bool asking = false;
    private uint timer = 0;
    private Gtk.Box base_box;

    /// Take the window's own shape once its picture comes, fitted inside width × height, rather than keeping the
    /// whole box (Alt+Tab's Stack style, where each window stands at its own shape).
    public bool own_shape { get; set; default = false; }

    /// A new picture came.
    public signal void updated ();

    public WindowPicture (Desk desk, Session.Win w, int width, int height, Gtk.Widget icon, uint every = 1000) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        this.desk = desk;
        this.id = w.id;
        this.width = width;
        this.height = height;
        this.icon = icon;
        this.every = every;
        add_css_class ("tv-picture");
        overflow = Gtk.Overflow.HIDDEN;
        // the size is this box's, whatever the picture's shape: the picture is laid over it, so a window taller than
        // the card is fitted into it rather than making the card taller
        base_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        base_box.set_size_request (width, height);
        icon.halign = icon.valign = Gtk.Align.CENTER;
        icon.vexpand = true;
        base_box.append (icon);
        layers.child = base_box;
        append (layers);
        if (w.minimized) opacity = 0.55;
        // asked for once on a screen (so its scale is known), and again and again while it stays there
        map.connect (() => {
            if (!desk.comp.connected) return;
            fetch.begin ();
            if (timer == 0 && every > 0)
                timer = Timeout.add (every, () => { fetch.begin (); return Source.CONTINUE; });
        });
        unmap.connect (stop);
        destroy.connect (stop);
    }

    private void stop () {
        if (timer != 0) { Source.remove (timer); timer = 0; }
    }

    private async void fetch () {
        if (asking) return;                    // the last question is still out
        asking = true;
        int scale = int.max (1, scale_factor);
        int pw, ph;
        uint now;
        var px = yield desk.comp.thumbnail (id, width * scale, height * scale, drawn, picture != null, out pw, out ph, out now);
        asking = false;
        if (px == null || get_root () == null) return;     // none, unchanged, or the card has gone
        drawn = now;
        var texture = new Gdk.MemoryTexture (pw, ph, Gdk.MemoryFormat.B8G8R8A8_PREMULTIPLIED, px, (size_t) pw * 4);
        if (picture == null) {
            picture = new Gtk.Picture ();
            picture.content_fit = Gtk.ContentFit.CONTAIN;
            picture.can_shrink = true;
            icon.opacity = 0;
            layers.add_overlay (picture);
        }
        picture.paintable = texture;
        if (own_shape && pw > 0 && ph > 0) {
            double k = double.min ((double) width / pw, (double) height / ph);
            base_box.set_size_request (int.max (1, (int) (pw * k)), int.max (1, (int) (ph * k)));
        }
        updated ();
    }
}

}
