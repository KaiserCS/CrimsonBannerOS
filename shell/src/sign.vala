// SPDX-License-Identifier: GPL-3.0-or-later
// The sign shown for a moment after switching desktops (the C# shell's DesktopWindow.DesktopSign): the desktop's
// name, and a dot for each desktop, the one shown wider. redstar-comp centres it and leaves the keyboard where it was
// (role sign); it takes no clicks.
namespace Shell {

public class DesktopSign : Gtk.Window {
    public const string TITLE = "Crimson Banner desktop sign";
    private unowned Desk desk;
    private Gtk.Label title_label = new Gtk.Label ("");
    private Gtk.Box dots = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
    private uint later = 0;

    public DesktopSign (Desk desk) {
        Object (application: desk, title: TITLE, decorated: false, resizable: false);
        this.desk = desk;
        add_css_class ("desk-sign-window");
        can_target = false;
        can_focus = false;
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        box.add_css_class ("desk-sign");
        title_label.add_css_class ("desk-sign-name");
        box.append (title_label);
        dots.halign = Gtk.Align.CENTER;
        box.append (dots);
        child = box;
        // clicks go through to what's under it
        ((Gtk.Widget) this).realize.connect (() => get_surface ().set_input_region (new Cairo.Region ()));
    }

    public void show_for (int desktop) {
        var d = desk.comp.desktops;
        title_label.label = d.name (desktop);
        Gtk.Widget? c;
        while ((c = dots.get_first_child ()) != null) dots.remove (c);
        if (d.count <= 12) for (int i = 0; i < d.count; i++) {
            var dot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            dot.add_css_class (i == desktop ? "desk-dot-on" : "desk-dot");
            dot.set_size_request (i == desktop ? 18 : 7, 7);
            dot.valign = Gtk.Align.CENTER;
            dots.append (dot);
        }
        if (!visible) {
            if (desk.comp.connected) desk.comp.role ("sign", TITLE);
            present ();
        }
        if (later != 0) Source.remove (later);
        later = Timeout.add (900, () => { later = 0; hide (); return Source.REMOVE; });
    }
}

}
