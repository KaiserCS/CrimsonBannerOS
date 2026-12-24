// SPDX-License-Identifier: GPL-3.0-or-later
// The first page: the language, the keyboard and the time zone, with the world above them and what the computer lacks,
// if anything, below.
namespace Installer {

public class RegionPage : Gtk.Box {
    private Plan plan;
    private bool live;                       // the keyboard chosen is the live desktop's too
    private GenericArray<Choice> locales;
    private GenericArray<Choice> keyboards;
    private GenericArray<Choice> zones;
    private Gtk.DropDown locale_menu;
    private Gtk.DropDown keyboard_menu;
    private Gtk.DropDown zone_menu;
    private WorldMap map;
    private Gtk.Widget lacks;
    private Gtk.Label lacks_text;

    public RegionPage (Plan plan, string version, GenericArray<Choice> locales, GenericArray<Choice> keyboards,
                       GenericArray<Choice> zones, string zone, bool live) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        this.plan = plan;
        this.live = live;
        this.locales = locales;
        this.keyboards = keyboards;
        this.zones = zones;
        var p = Parts.page ();
        p.append (Parts.heading ("Install Crimson Banner OS" + (version != "" ? " " + version : ""),
                                 "Nothing on this computer changes until you press Install on the last step."));
        lacks = Parts.warning (out lacks_text);
        lacks.visible = false;
        p.append (lacks);
        map = new WorldMap ();
        p.append (map);

        var g = Parts.two_columns ();
        zone_menu = Parts.menu (zones);
        g.attach (Parts.labelled ("Time zone", zone_menu), 0, 0);
        locale_menu = Parts.menu (locales);
        locale_menu.tooltip_text = "Crimson Banner OS itself is in English for now";
        g.attach (Parts.labelled ("Language for dates, numbers and other programs", locale_menu), 1, 0);
        keyboard_menu = Parts.menu (keyboards);
        g.attach (Parts.labelled ("Keyboard", keyboard_menu), 0, 1);
        var trial = Parts.entry ();
        trial.placeholder_text = "Type here to check the layout";
        g.attach (Parts.labelled ("Try your keyboard", trial), 1, 1);
        p.append (g);
        append (Parts.scrolled (p));
        get_first_child ().vexpand = true;

        locale_menu.notify["selected"].connect (() => plan.locale = locales[(int) locale_menu.selected].id);
        keyboard_menu.selected = int.max (0, Regions.find (keyboards, plan.keyboard));
        keyboard_menu.notify["selected"].connect (() => {
            var c = keyboards[(int) keyboard_menu.selected];
            plan.keyboard = c.id;
            plan.keyboard_label = c.label;
            if (this.live) try_keyboard (c.id);
        });
        zone_menu.selected = int.max (0, Regions.find (zones, zone));
        zone_menu.notify["selected"].connect (on_zone);
        on_zone ();
        map.pressed.connect ((latitude, longitude) => {
            int i = Regions.nearest (zones, latitude, longitude);
            if (i >= 0) zone_menu.selected = i;
        });
    }

    private void on_zone () {
        var z = zones[(int) zone_menu.selected];
        plan.timezone = z.id;
        if (z is Zone) map.show_zone ((Zone) z);
    }

    public string zone_label { get { return zones[(int) zone_menu.selected].label; } }
    public string locale_label { get { return locales[(int) locale_menu.selected].label; } }

    /// Chooses by id, as a test plan does; null leaves one as it is. False when one isn't in the lists.
    public bool pick (string? locale, string? keyboard, string? zone) {
        int l = locale == null ? (int) locale_menu.selected : Regions.find (locales, locale);
        int k = keyboard == null ? (int) keyboard_menu.selected : Regions.find (keyboards, keyboard);
        int z = zone == null ? (int) zone_menu.selected : Regions.find (zones, zone);
        if (l < 0 || k < 0 || z < 0) return false;
        locale_menu.selected = l;
        keyboard_menu.selected = k;
        zone_menu.selected = z;
        return true;
    }

    /// What this computer lacks, "" when it has all it needs.
    public void say_lacks (string what) {
        lacks_text.label = what;
        lacks.visible = what != "";
    }

    // the live desktop's keyboard follows the choice, so the trial field shows it (the shell's own setting)
    private void try_keyboard (string id) {
        try {
            var bus = Bus.get_sync (BusType.SESSION);
            bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "SetKeyboardLayouts",
                           new Variant ("(as)", new string[] { id }), null, DBusCallFlags.NO_AUTO_START, 3000);
        } catch (Error e) { }
    }
}

}
