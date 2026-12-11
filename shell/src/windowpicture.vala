// SPDX-License-Identifier: GPL-3.0-or-later
// A picture of one window, for Task View's cards and the taskbar's previews: the program's icon at first, then what
// the window shows, from redstar-comp ("thumb", Session.Comp.thumbnail) at the screen's own pixel density. Without
// redstar-comp (or for a window that hasn't drawn anything yet) the icon stays.
namespace Shell {

public class WindowPicture : Gtk.Box {
    private Gtk.Widget icon;
    private int width;
    private int height;

    public WindowPicture (Desk desk, Session.Win w, int width, int height, Gtk.Widget icon) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        this.width = width;
        this.height = height;
        this.icon = icon;
        add_css_class ("tv-picture");
        set_size_request (width, height);
        overflow = Gtk.Overflow.HIDDEN;
        icon.halign = icon.valign = Gtk.Align.CENTER;
        icon.vexpand = true;
        append (icon);
        if (w.minimized) opacity = 0.55;
        if (desk.comp.connected) fetch.begin (desk, w.id);
    }

    private async void fetch (Desk desk, uint64 id) {
        // asked once it's on a screen, so the screen's scale is known
        if (!get_realized ()) {
            ulong h = 0;
            h = realize.connect (() => { disconnect (h); fetch.callback (); });
            yield;
        }
        int scale = int.max (1, scale_factor);
        int pw, ph;
        var px = yield desk.comp.thumbnail (id, width * scale, height * scale, out pw, out ph);
        if (px == null || get_root () == null) return;
        var texture = new Gdk.MemoryTexture (pw, ph, Gdk.MemoryFormat.B8G8R8A8_PREMULTIPLIED, px, (size_t) pw * 4);
        var picture = new Gtk.Picture.for_paintable (texture);
        picture.content_fit = Gtk.ContentFit.CONTAIN;
        picture.can_shrink = true;
        picture.hexpand = picture.vexpand = true;
        remove (icon);
        append (picture);
    }
}

}
