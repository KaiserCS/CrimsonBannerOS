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

/// The sign shown for a moment when the volume keys (or the scroll wheel over the taskbar's status) change the
/// volume, or the keyboard light keys its light: an icon, the level as a bar and its number, or Muted. Raised glass like the desktop's sign, above the
/// taskbar by its status button (a sign with the taskbar's panel anchor, as the sidebar is placed); no clicks, and the
/// keyboard stays where it was.
public class LevelSign : Gtk.Window {
    public const string TITLE = "Crimson Banner level sign";
    private unowned Desk desk;
    private Gtk.Image icon = new Gtk.Image ();
    private Gtk.LevelBar level = new Gtk.LevelBar.for_interval (0, 100);
    private Gtk.Label amount = new Gtk.Label ("");
    private uint later = 0;
    private int placed_at = -1;

    public LevelSign (Desk desk) {
        Object (application: desk, title: TITLE, decorated: false, resizable: false);
        this.desk = desk;
        add_css_class ("desk-sign-window");
        can_target = false;
        can_focus = false;
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        box.add_css_class ("desk-sign");
        box.add_css_class ("volume-sign");
        icon.pixel_size = 20;
        box.append (icon);
        level.mode = Gtk.LevelBarMode.CONTINUOUS;
        // no low/high/full colours: the level is the accent throughout
        level.remove_offset_value (Gtk.LEVEL_BAR_OFFSET_LOW);
        level.remove_offset_value (Gtk.LEVEL_BAR_OFFSET_HIGH);
        level.remove_offset_value (Gtk.LEVEL_BAR_OFFSET_FULL);
        level.set_size_request (160, -1);
        level.valign = Gtk.Align.CENTER;
        box.append (level);
        amount.add_css_class ("volume-sign-amount");
        amount.width_chars = 5;
        amount.xalign = 1;
        box.append (amount);
        child = box;
        ((Gtk.Widget) this).realize.connect (() => get_surface ().set_input_region (new Cairo.Region ()));
    }

    /// volume: 0–100 (more when it's been raised past 100), or -1 when it couldn't be read (nothing shown).
    public void show_volume (int volume, bool muted) {
        if (volume < 0) return;
        show_level ("Volume", Session.Status.volume_icon (volume, muted), volume, muted ? "Muted" : null);
    }

    /// percent: 0–100.
    public void show_keyboard_light (int percent) {
        show_level ("Keyboard light", "keyboard-brightness-symbolic", percent, percent == 0 ? "Off" : null);
    }

    /// off: the word in place of the number when there's no level to show.
    private void show_level (string name, string icon_name, int percent, string? off) {
        icon.icon_name = icon_name;
        level.value = off != null ? 0 : percent.clamp (0, 100);
        level.sensitive = off == null;
        level.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        amount.label = off ?? "%d".printf (percent);
        update_property (Gtk.AccessibleProperty.LABEL, off != null ? name + " " + off.down () : "%s %d%%".printf (name, percent), -1);
        int anchor, height;
        desk.here ().panel_place (out anchor, out height);
        if (!visible || anchor != placed_at) {
            if (visible) hide ();
            if (desk.comp.connected) desk.comp.role ("sign", TITLE, anchor);
            placed_at = anchor;
            present ();
        }
        if (later != 0) Source.remove (later);
        later = Timeout.add (1500, () => { later = 0; hide (); return Source.REMOVE; });
    }
}

}
