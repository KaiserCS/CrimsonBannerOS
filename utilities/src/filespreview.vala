// SPDX-License-Identifier: GPL-3.0-or-later
// A large look at a file without opening its program: Space in Files. Pictures, the start of a text, sound and video
// playing; the rest shows its thumbnail, or its kind's icon. The arrow keys go to the files beside it.
using Utility;

namespace Utility {

private const int64 PREVIEW_TEXT = 256 * 1024;
private const int PREVIEW_SIDE = 2400;
private const int64 PREVIEW_PICTURE = 200 * 1024 * 1024;

public class PreviewWindow : Gtk.Window {
    private FilesWindow files;
    private Pane pane;
    private GenericArray<Entry> several = new GenericArray<Entry> ();   // more than one selected: the arrows stay in them
    private int at;
    private Entry? entry;
    private int turn;                         // the latest file shown: one read more slowly is dropped
    private bool reads_text;                  // Up and Down scroll it
    private Gtk.MediaFile? media;
    private Gtk.Box well = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Label name_of = new Gtk.Label ("");
    private Gtk.Label about = new Gtk.Label ("");
    private Gtk.Button open_btn;

    public PreviewWindow (FilesWindow files, Pane pane) {
        this.files = files;
        this.pane = pane;
        transient_for = files;
        modal = true;
        default_width = 900;
        default_height = 660;
        var chosen = pane.selected ();
        if (chosen.length > 1) several = chosen;

        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        page.margin_start = 18; page.margin_end = 18; page.margin_top = 18; page.margin_bottom = 18;
        well.add_css_class ("preview");
        well.overflow = Gtk.Overflow.HIDDEN;
        well.vexpand = true;
        well.focusable = true;
        page.append (well);

        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.hexpand = true;
        words.valign = Gtk.Align.CENTER;
        name_of.add_css_class ("heading");
        about.add_css_class ("caption");
        foreach (var l in new Gtk.Label[] { name_of, about }) {
            l.xalign = 0;
            l.ellipsize = Pango.EllipsizeMode.MIDDLE;
            words.append (l);
        }
        foot.append (words);
        var steps = new Crimson.KeyTray ();
        steps.add_css_class ("small");
        steps.append (step_key ("go-previous-symbolic", "Previous file", "Left", -1));
        steps.append (step_key ("go-next-symbolic", "Next file", "Right", 1));
        foot.append (steps);
        open_btn = Crimson.word_key ("Open");
        open_btn.clicked.connect (() => open_it ());
        var act = new Crimson.KeyTray ();       // a tray of its own, so its rim lines up with the arrows'
        act.add_css_class ("small");
        act.append (open_btn);
        foot.append (act);
        page.append (foot);
        child = Crimson.glass_page (this, page, null, foot);

        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((key, code, state) => {
            if ((state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK | Gdk.ModifierType.SUPER_MASK)) != 0) return false;
            switch (key) {
            case Gdk.Key.Escape: close (); return true;
            case Gdk.Key.space:
                if (get_focus () is Gtk.Button) return false;     // (a key reached with Tab is pressed)
                close ();
                return true;
            case Gdk.Key.Left: step (-1); return true;
            case Gdk.Key.Right: step (1); return true;
            case Gdk.Key.Up: if (reads_text) return false; step (-1); return true;
            case Gdk.Key.Down: if (reads_text) return false; step (1); return true;
            default: return false;
            }
        });
        ((Gtk.Widget) this).add_controller (keys);
        close_request.connect (() => { turn++; stop (); return false; });
        if (chosen.length > 0) show_entry (chosen[0]);
    }

    private Gtk.Button step_key (string icon, string name, string key, int way) {
        var b = Crimson.icon_key (icon, name, key);
        b.clicked.connect (() => step (way));
        return b;
    }

    private void open_it () {
        if (entry == null) return;
        var e = entry;
        close ();
        files.open_entries ({ e }, pane);
    }

    private void step (int way) {
        if (several.length > 0) {
            at = (at + way + several.length) % several.length;
            show_entry (several[at]);
            return;
        }
        var e = pane.choose_beside (way);
        if (e != null) show_entry (e);
    }

    private void stop () {
        if (media != null) { media.playing = false; media.clear (); media = null; }
    }

    private void put (Gtk.Widget w) {
        for (var c = well.get_first_child (); c != null; c = well.get_first_child ()) well.remove (c);
        w.vexpand = true;
        w.hexpand = true;
        well.append (w);
    }

    private void show_entry (Entry e) {
        turn++;
        stop ();
        reads_text = false;
        entry = e;
        title = e.name;
        name_of.label = e.name;
        about.label = e.is_dir ? kind_name (e.kind) : "%s · %s".printf (kind_name (e.kind), file_size_text (e.size));
        open_btn.sensitive = pane.location != TRASH;
        put_icon (e);
        // the focus stays off the buttons, so Space closes the preview
        well.grab_focus ();
        switch (e.kind) {
        case FileKind.PICTURE: show_picture.begin (e, turn); break;
        case FileKind.TEXT:
        case FileKind.CODE: show_text.begin (e, turn); break;
        case FileKind.AUDIO:
        case FileKind.VIDEO: play (e, turn); break;
        default: break;
        }
    }

    /// What can't be shown larger: its thumbnail, when there is one, or its kind's icon.
    private void put_icon (Entry e) {
        var tx = (e.thumb as Gdk.Texture) ?? files.hub.thumbs.lookup (e);
        if (tx != null) { put (picture_of (tx, e)); return; }
        var img = new Gtk.Image ();
        img.pixel_size = 96;
        Pane.picture_into (img, e, files.hub.home);
        put (img);
    }

    private Gtk.Picture picture_of (Gdk.Paintable p, Entry e) {
        var pic = new Gtk.Picture.for_paintable (p);
        pic.content_fit = Gtk.ContentFit.SCALE_DOWN;
        pic.can_shrink = true;
        pic.alternative_text = e.name;
        pic.margin_start = 8; pic.margin_end = 8; pic.margin_top = 8; pic.margin_bottom = 8;
        return pic;
    }

    private async void show_picture (Entry e, int mine) {
        if (e.size > PREVIEW_PICTURE) return;
        Gdk.Pixbuf? got = null;
        int w = 0, h = 0;
        var path = e.path;
        new Thread<void*> ("preview", () => {
            try {
                Gdk.Pixbuf.get_file_info (path, out w, out h);
                var pb = w > PREVIEW_SIDE || h > PREVIEW_SIDE ? new Gdk.Pixbuf.from_file_at_scale (path, PREVIEW_SIDE, PREVIEW_SIDE, true) : new Gdk.Pixbuf.from_file (path);
                got = pb.apply_embedded_orientation () ?? pb;
            } catch (Error err) { got = null; }
            Idle.add (show_picture.callback);
            return null;
        });
        yield;
        if (mine != turn || got == null) return;
        put (picture_of (Gdk.Texture.for_pixbuf (got), e));
        if (w > 0 && h > 0) about.label += " · %d × %d".printf (w, h);
    }

    private async void show_text (Entry e, int mine) {
        string text;
        bool more = false;
        try {
            var s = yield File.new_for_path (e.path).read_async (Priority.DEFAULT, null);
            var data = new uint8[PREVIEW_TEXT + 1];
            size_t n;
            yield s.read_all_async (data[0:PREVIEW_TEXT], Priority.DEFAULT, null, out n);
            data[n] = 0;
            more = e.size > (int64) n;
            text = ((string) data).make_valid ();
        } catch (Error err) { return; }
        if (mine != turn) return;
        var view = new Gtk.TextView ();
        view.editable = false;
        view.cursor_visible = false;
        view.monospace = true;
        view.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        view.left_margin = 16; view.right_margin = 16; view.top_margin = 14; view.bottom_margin = 14;
        view.buffer.text = text;
        Gtk.TextIter start;
        view.buffer.get_start_iter (out start);
        view.buffer.place_cursor (start);
        view.update_property (Gtk.AccessibleProperty.LABEL, e.name, -1);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.child = view;
        put (scroll);
        reads_text = true;
        view.grab_focus ();
        if (more) about.label += " · only the start is shown";
    }

    private void play (Entry e, int mine) {
        media = Gtk.MediaFile.for_filename (e.path);
        var m = media;
        m.notify["error"].connect (() => {
            if (mine != turn || m.error == null) return;
            stop ();
            put_icon (e);
            about.label += " · can't be played here";
        });
        if (e.kind == FileKind.VIDEO) {
            var v = new Gtk.Video ();
            v.autoplay = true;
            v.media_stream = m;
            v.focusable = false;
            put (v);
        } else {
            var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 24);
            var img = new Gtk.Image ();
            img.pixel_size = 96;
            Pane.icon_into (img, e);
            img.vexpand = true;
            img.valign = Gtk.Align.END;
            b.append (img);
            var c = new Gtk.MediaControls (m);
            c.vexpand = true;
            c.valign = Gtk.Align.START;
            c.margin_start = 40; c.margin_end = 40;
            b.append (c);
            put (b);
            m.playing = true;
        }
    }
}

}
