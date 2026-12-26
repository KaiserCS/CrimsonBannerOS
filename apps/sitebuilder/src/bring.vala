// SPDX-License-Identifier: GPL-3.0-or-later
// What's shown while a recording is made ready for the site (recording.vala): how far it is, and a way to stop.
namespace SiteBuilder {

public class BringWindow : Gtk.Window {
    public BringWindow (Gtk.Window over, Recording made) {
        Object (transient_for: over, modal: true, resizable: false, title: made.film ? "Adding the Video" : "Adding the Recording", default_width: 420);
        var words = new Gtk.Label ("A smaller copy is being made for the site. A long one can take a few minutes.");
        words.wrap = true;
        words.xalign = 0;
        var bar = new Gtk.ProgressBar ();
        bar.update_property (Gtk.AccessibleProperty.LABEL, title, -1);
        made.moved.connect ((part) => { if (part >= 0) bar.fraction = part; else bar.pulse (); });
        var stop = Crimson.pill ("Cancel");
        stop.clicked.connect (() => made.stop.cancel ());
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        foot.halign = Gtk.Align.END;
        foot.append (stop);
        var all = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        all.margin_start = all.margin_end = 18;
        all.margin_top = all.margin_bottom = 16;
        all.append (words);
        all.append (bar);
        all.append (foot);
        child = Crimson.glass_page (this, all, null, foot);
        var keys = new Gtk.ShortcutController ();
        keys.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string ("Escape"), new Gtk.CallbackAction (() => { made.stop.cancel (); return true; })));
        ((Gtk.Widget) this).add_controller (keys);
        close_request.connect (() => { made.stop.cancel (); return true; });     // (it goes when the work has stopped)
        stop.grab_focus ();
    }
}

}
