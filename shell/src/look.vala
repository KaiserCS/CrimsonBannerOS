// SPDX-License-Identifier: GPL-3.0-or-later
// The desktop's own pieces in Crimson Banner's look (DESIGN.md: graphite, one crimson signal, quiet until needed),
// on top of crimson-gtk's theme; and programs' icons, from the icon theme or a file.
namespace Shell {

namespace Icons {
    /// A program's icon (its Icon= name, or a file), else one for the window's app id, else a generic one.
    public Gtk.Image image (string? icon, int size, string? app_id = null) {
        Gtk.Image img;
        var theme = Gtk.IconTheme.get_for_display (Gdk.Display.get_default ());
        if (icon != null && icon.has_prefix ("/") && FileUtils.test (icon, FileTest.EXISTS)) img = new Gtk.Image.from_file (icon);
        else if (icon != null && icon != "" && theme.has_icon (icon)) img = new Gtk.Image.from_icon_name (icon);
        else if (app_id != null && app_id != "" && theme.has_icon (app_id)) img = new Gtk.Image.from_icon_name (app_id);
        else if (app_id != null && app_id != "" && theme.has_icon (app_id.down ())) img = new Gtk.Image.from_icon_name (app_id.down ());
        else img = new Gtk.Image.from_icon_name ("application-x-executable");
        img.pixel_size = size;
        return img;
    }
}

namespace Look {
    private bool added = false;

    public void add () {
        if (added) return;
        added = true;
        var css = new Gtk.CssProvider ();
        css.load_from_string ("""
            window.crimson-desktop, .crimson-desktop { background-color: #1B0A0D; }
            .crimson-desktop.plain, window.crimson-desktop.plain { background-image: radial-gradient(ellipse at 30% 20%, #6E0F1E, #2A0B11 60%, #120709); }
            .desktop-icon { border-radius: 8px; padding: 6px 2px; color: #FFFFFF; }
            .desktop-icon label { text-shadow: 0 1px 3px rgba(0, 0, 0, 0.9); font-size: 12px; }
            .desktop-icon:hover { background-color: rgba(255, 255, 255, 0.10); }
            .desktop-icon:focus-within, .desktop-icon:focus { background-color: alpha(@accent, 0.35); outline: 1px solid alpha(@accent, 0.8); }

            window.crimson-taskbar { background-color: transparent; }
            .taskbar { background-color: rgba(22, 22, 24, 0.94); border-top: 1px solid rgba(255, 255, 255, 0.07); padding: 0 4px; color: #F2F2F2; }
            .taskbar button { background-color: transparent; border: none; box-shadow: none; color: inherit; border-radius: 6px; min-height: 0; }
            .taskbar button:hover { background-color: rgba(255, 255, 255, 0.08); }
            .taskbar button:active, .taskbar button:checked { background-color: rgba(255, 255, 255, 0.13); }
            .taskbar .start > button { padding: 6px 9px; }
            .taskbar button.task { padding: 5px 9px 2px 9px; min-width: 30px; }
            .taskbar .runbar { min-height: 3px; min-width: 0; border-radius: 2px; background-color: transparent; }
            .taskbar button.running .runbar { min-width: 6px; background-color: rgba(255, 255, 255, 0.55); }
            .taskbar button.running.many .runbar { min-width: 12px; }
            .taskbar button.active { background-color: rgba(255, 255, 255, 0.10); }
            .taskbar button.active .runbar { min-width: 18px; background-color: @accent; }
            .taskbar button.status { padding: 2px 10px; }
            .taskbar .time { font-size: 13px; font-weight: 600; font-feature-settings: "tnum"; }
            .taskbar .date, .taskbar .small { font-size: 11px; opacity: 0.75; }
            .taskbar button.show-desktop { min-width: 6px; padding: 0; margin-left: 4px; border-radius: 0;
                                           border-left: 1px solid rgba(255, 255, 255, 0.12); }

            popover.start-menu > contents, .start-menu-inline { padding: 16px; border-radius: 12px; }
            .start-menu-inline { background-color: @menu; border: 1px solid @panel_border; box-shadow: 0 10px 30px rgba(0, 0, 0, 0.5); }
            .start-body button.pin { padding: 8px 2px; border-radius: 8px; }
            .start-list { background-color: transparent; }
            .start-list row { border-radius: 6px; padding: 5px 8px; }
            .start-list .group-head { font-size: 12px; font-weight: 700; color: @accent_text; margin: 10px 8px 2px 8px; }
            .start-foot { border-top: 1px solid @rule; padding-top: 8px; }
            .dim { opacity: 0.7; }
            .small { font-size: 11px; }
            popover.menu > contents { padding: 4px; }
            popover.menu button { padding: 6px 10px; }
            popover.menu .heading { font-weight: 700; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
    }
}

}
