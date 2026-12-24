// SPDX-License-Identifier: GPL-3.0-or-later
// One extension's icon on the bar: small, in colour where it works, grey and faint where it doesn't.
namespace Online.Ext {

public class Icon : Gtk.Button {
    public const int SIZE = 16;
    public Extension ext { get; construct; }
    /// Asked for by a right click, the Menu key or Shift+F10: what it may do here.
    public signal void about ();
    /// Its manifest when this was made: another after it was reloaded or updated, perhaps with another picture.
    public Manifest of;
    private Gtk.Label count = new Gtk.Label ("");

    public Icon (Extension x) {
        Object (ext: x);
        of = x.manifest;
        add_css_class ("extension-icon");
        add_css_class ("flat");
        valign = Gtk.Align.CENTER;
        count.add_css_class ("extension-count");
        count.halign = Gtk.Align.END;
        count.valign = Gtk.Align.END;
        count.can_target = false;
        var both = new Gtk.Overlay ();
        var image = picture (x, SIZE);
        image.halign = image.valign = Gtk.Align.CENTER;         // or it's drawn as large as the button
        both.child = image;
        both.add_overlay (count);
        child = both;
        var second = new Gtk.GestureClick ();
        second.button = Gdk.BUTTON_SECONDARY;
        second.pressed.connect ((g, n, px, py) => { g.set_state (Gtk.EventSequenceState.CLAIMED); about (); });
        add_controller (second);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((key, code, mods) => {
            if (key != Gdk.Key.Menu && !(key == Gdk.Key.F10 && (mods & Gdk.ModifierType.SHIFT_MASK) != 0)) return false;
            about ();
            return true;
        });
        add_controller (keys);
    }

    /// What it's doing on the page at `url`, in words: the colour alone wouldn't say it.
    public void show_at (string url) {
        string state;
        bool works = works_at (ext, url, out state);
        if (works) remove_css_class ("away"); else add_css_class ("away");
        count.label = ext.badge;
        count.visible = ext.badge != "";
        // its own title may be about the page, and doesn't always say whose it is
        var words = ext.name;
        if (ext.title.has_prefix (words)) words = ext.title;
        else if (ext.title != "") words = "%s: %s".printf (words, ext.title);
        if (tooltip_text == words + "\n" + state && spoken == ext.badge) return;
        spoken = ext.badge;
        tooltip_text = words + "\n" + state;
        update_property (Gtk.AccessibleProperty.LABEL, ext.badge == "" ? ext.name : "%s, %s".printf (ext.name, ext.badge), -1);
        update_property (Gtk.AccessibleProperty.DESCRIPTION, state, -1);
    }
    private string? spoken;

    private static bool works_at (Extension x, string url, out string state) {
        var places = x.manifest.sites ();
        state = "Ready when you press it";
        if (places.length == 0) return true;
        bool asks = false;
        for (int i = 0; i < places.length; i++) if (places[i].matches (url)) asks = true;
        bool may = asks && x.choice.may_see (x.manifest, url);
        if (may) state = "On for this site";
        else if (asks) state = "Not allowed on this site";
        else state = "Nothing to do on this page";
        return may;
    }
}
}
