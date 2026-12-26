// SPDX-License-Identifier: GPL-3.0-or-later
// The desktop's own pieces in Crimson Banner's look (DESIGN.md: graphite, one crimson signal, quiet until needed),
// on top of crimson-gtk's theme; and programs' icons, from the icon theme or a file.
namespace Shell {

namespace Icons {
    /// A program's icon: ours as their own pictures (compiled in, as in the C# shell), else its Icon= name or file,
    /// else one for the window's app id, else its initial on the graphite plate our pictures are drawn on.
    public Gtk.Image app (Session.App? app, int size, string? app_id = null, string? name = null) {
        if (app != null && app.builtin != "") {
            var tinted = accent_picture (app.builtin);
            if (tinted != null) {
                var img = new Gtk.Image.from_file (tinted);
                img.pixel_size = size;
                return img;
            }
            var res = "/org/redstaros/shell/apps/" + app.builtin + ".png";
            if (has_resource (res)) {
                var img = new Gtk.Image.from_resource (res);
                img.pixel_size = size;
                return img;
            }
        }
        return image (app != null ? app.icon : null, size, app_id, app != null ? app.name : name);
    }

    /// The icon theme's copy with our pictures in the person's accent (IconTiles), while there is one in that accent.
    public string? accent_pictures_dir = null;
    /// The accent they're in.
    public string? accent_pictures_in = null;

    /// One of our pictures in the person's accent (the icon theme's crimson-NAME at 128), or null: the compiled-in
    /// crimson one then.
    public string? accent_picture (string builtin) {
        if (accent_pictures_dir == null) return null;
        var p = Path.build_filename (accent_pictures_dir, "128x128", "apps", "crimson-" + builtin + ".png");
        return FileUtils.test (p, FileTest.IS_REGULAR) ? p : null;
    }

    /// An icon by its name or file, else one for the window's app id, else the plate with <name>'s initial.
    public Gtk.Image image (string? icon, int size, string? app_id = null, string? name = null) {
        Gtk.Image img;
        var theme = Gtk.IconTheme.get_for_display (Gdk.Display.get_default ());
        if (icon != null && icon.has_prefix ("/") && FileUtils.test (icon, FileTest.EXISTS)) img = new Gtk.Image.from_file (icon);
        else if (icon != null && icon != "" && theme.has_icon (icon)) img = new Gtk.Image.from_icon_name (icon);
        else if (app_id != null && app_id != "" && theme.has_icon (app_id)) img = new Gtk.Image.from_icon_name (app_id);
        else if (app_id != null && app_id != "" && theme.has_icon (app_id.down ())) img = new Gtk.Image.from_icon_name (app_id.down ());
        else img = new Gtk.Image.from_paintable (plate (initial (name ?? app_id ?? ""), size * 2));
        img.pixel_size = size;
        return img;
    }

    public bool has_resource (string path) {
        size_t n;
        uint32 flags;
        try { return resources_get_info (path, ResourceLookupFlags.NONE, out n, out flags); }
        catch (Error e) { return false; }
    }

    private string initial (string name) {
        var t = name.strip ();
        if (t == "") return "•";
        return t.get_char (0).to_string ().up ();
    }

    /// The key itself, filling a px × px square: graphite from #404047 through #2A2A2F to #0C0C0E, a gloss over its
    /// upper half, a fine light rim inside a dark edge, corners of 54 on a 240 tile in a 256 canvas.
    public void key (Cairo.Context cr, int px) {
        double inner = px * 240.0 / 256, o = (px - inner) / 2, r = inner * 0.225, lw = double.max (1, px / 128.0);
        rounded (cr, o, o, inner, inner, r);
        var g = new Cairo.Pattern.linear (0, o, 0, o + inner);
        g.add_color_stop_rgb (0, 0x40 / 255.0, 0x40 / 255.0, 0x47 / 255.0);
        g.add_color_stop_rgb (0.45, 0x2A / 255.0, 0x2A / 255.0, 0x2F / 255.0);
        g.add_color_stop_rgb (1, 0x0C / 255.0, 0x0C / 255.0, 0x0E / 255.0);
        cr.set_source (g);
        cr.fill_preserve ();
        var gloss = new Cairo.Pattern.linear (0, o, 0, o + inner);
        gloss.add_color_stop_rgba (0, 1, 1, 1, 0.17);
        gloss.add_color_stop_rgba (0.42, 1, 1, 1, 0.05);
        gloss.add_color_stop_rgba (0.5, 1, 1, 1, 0);
        cr.set_source (gloss);
        cr.fill ();
        rounded (cr, o + lw * 1.5, o + lw * 1.5, inner - lw * 3, inner - lw * 3, r - lw * 1.5);
        var rim = new Cairo.Pattern.linear (0, o, 0, o + inner);
        rim.add_color_stop_rgba (0, 1, 1, 1, 0.42);
        rim.add_color_stop_rgba (0.18, 1, 1, 1, 0.10);
        rim.add_color_stop_rgba (1, 1, 1, 1, 0.06);
        cr.set_source (rim);
        cr.set_line_width (lw * 2);
        cr.stroke ();
        rounded (cr, o + lw / 2, o + lw / 2, inner - lw, inner - lw, r - lw / 2);
        cr.set_source_rgba (0, 0, 0, 0.75);
        cr.set_line_width (lw);
        cr.stroke ();
    }

    /// A letter, white, on the plate: the deck's glossy graphite key the app icons stand on (branding/deck_art.py):
    /// lit from the top with a gloss over its upper half, a fine light rim inside a dark edge (a 240/256 tile).
    public Gdk.Texture plate (string letter, int px) {
        var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, px, px);
        var cr = new Cairo.Context (surface);
        key (cr, px);
        var layout = Pango.cairo_create_layout (cr);
        var font = Pango.FontDescription.from_string ("Sans Bold");
        font.set_absolute_size (px * 0.42 * Pango.SCALE);
        layout.set_font_description (font);
        layout.set_text (letter, -1);
        int w, h;
        layout.get_pixel_size (out w, out h);
        cr.move_to ((px - w) / 2.0, (px - h) / 2.0);
        cr.set_source_rgb (1, 1, 1);
        Pango.cairo_show_layout (cr, layout);
        return texture (surface, px, px);
    }

    public void rounded (Cairo.Context cr, double x, double y, double w, double h, double r) {
        cr.new_sub_path ();
        cr.arc (x + w - r, y + r, r, -Math.PI / 2, 0);
        cr.arc (x + w - r, y + h - r, r, 0, Math.PI / 2);
        cr.arc (x + r, y + h - r, r, Math.PI / 2, Math.PI);
        cr.arc (x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
        cr.close_path ();
    }

    /// A drawn surface as a texture (Cairo's ARGB32 is premultiplied BGRA in memory on little-endian machines).
    public Gdk.Texture texture (Cairo.ImageSurface surface, int w, int h) {
        surface.flush ();
        int stride = surface.get_stride ();
        var buf = new uint8[stride * h];
        Memory.copy (buf, surface.get_data (), buf.length);
        return new Gdk.MemoryTexture (w, h, Gdk.MemoryFormat.B8G8R8A8_PREMULTIPLIED, new Bytes (buf), stride);
    }

    /// A picture as a print, in a px × px square: on a white mount with a thin dark edge and a short shadow, a sheen
    /// across its upper half. The mount is a sixteenth of the square.
    public Gdk.Texture print (Gdk.Pixbuf picture, int px) {
        double mount = double.max (2, Math.round (px / 16.0)), foot = double.max (1, Math.round (px / 24.0));
        double k = double.min ((px - 2 * mount - 2) / picture.width, (px - 2 * mount - foot - 1) / picture.height);
        double w = double.max (1, Math.round (picture.width * k)), h = double.max (1, Math.round (picture.height * k));
        double fw = w + 2 * mount, fh = h + 2 * mount, x = Math.floor ((px - fw) / 2), y = Math.floor ((px - fh - foot) / 2);
        var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, px, px);
        var cr = new Cairo.Context (surface);
        for (int i = 1; i <= (int) foot; i++) {
            rounded (cr, x, y + i, fw, fh, 2);
            cr.set_source_rgba (0, 0, 0, 0.45 / foot);
            cr.fill ();
        }
        rounded (cr, x, y, fw, fh, 2);
        cr.set_source_rgb (0.97, 0.97, 0.98);
        cr.fill_preserve ();
        cr.set_source_rgba (0, 0, 0, 0.55);
        cr.set_line_width (1);
        cr.stroke ();
        cr.save ();
        cr.rectangle (x + mount, y + mount, w, h);
        cr.clip ();
        cr.save ();
        cr.translate (x + mount, y + mount);
        cr.scale (w / picture.width, h / picture.height);
        Gdk.cairo_set_source_pixbuf (cr, picture, 0, 0);
        cr.paint ();
        cr.restore ();
        // the light from above, its foot sloping across the print
        cr.move_to (x + mount, y + mount);
        cr.rel_line_to (w, 0);
        cr.rel_line_to (0, h * 0.34);
        cr.rel_line_to (-w, h * 0.22);
        cr.close_path ();
        var sheen = new Cairo.Pattern.linear (0, y + mount, 0, y + mount + h * 0.56);
        sheen.add_color_stop_rgba (0, 1, 1, 1, 0.34);
        sheen.add_color_stop_rgba (1, 1, 1, 1, 0.08);
        cr.set_source (sheen);
        cr.fill ();
        cr.restore ();
        return texture (surface, px, px);
    }

    /// The five-pointed star (24 × 24 units), as the banner and the Start tab draw it.
    public void star (Cairo.Context cr, double x, double y, double size) {
        const double[] P = { 12, 2.2, 14.6, 9.3, 22.2, 9.5, 16.2, 14.1, 18.3, 21.4, 12, 17.1, 5.7, 21.4, 7.8, 14.1, 1.8, 9.5, 9.4, 9.3 };
        double k = size / 24.0;
        cr.move_to (x + P[0] * k, y + P[1] * k);
        for (int i = 2; i < P.length; i += 2) cr.line_to (x + P[i] * k, y + P[i + 1] * k);
        cr.close_path ();
    }

    /// The distribution's logo (os-release's LOGO=), for Start's Linux tab; a terminal when it has none.
    public Gtk.Image distro_logo (int size) {
        var theme = Gtk.IconTheme.get_for_display (Gdk.Display.get_default ());
        string[] names = {};
        foreach (var f in new string[] { "/etc/os-release", "/usr/lib/os-release" }) {
            string text;
            try { if (!FileUtils.get_contents (f, out text)) continue; } catch (Error e) { continue; }
            foreach (var line in text.split ("\n"))
                if (line.has_prefix ("LOGO=")) names += line.substring (5).strip ().replace ("\"", "").replace ("'", "");
            break;
        }
        names += "distributor-logo";
        Gtk.Image img = new Gtk.Image.from_icon_name ("utilities-terminal-symbolic");
        foreach (var n in names) if (n != "" && theme.has_icon (n)) { img = new Gtk.Image.from_icon_name (n); break; }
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
            /* an icon under the pointer lifts on a small pane of clear glass; a chosen one's pane is washed in the
               accent, lit from above, its words over a dark shadow on any wallpaper */
            .desktop-icon { border-radius: 10px; padding: 6px 2px 2px 2px; border: 1px solid transparent; color: #FFFFFF; }
            .desktop-icon label { text-shadow: 0 1px 1px rgba(0, 0, 0, 0.85), 0 0 3px rgba(0, 0, 0, 0.95), 0 0 3px rgba(0, 0, 0, 0.95), 0 1px 5px rgba(0, 0, 0, 0.70); font-size: 12.5px; }
            .desktop-icon.small label { font-size: 11.5px; }
            .desktop-icon:hover, .desktop-icon.selected, .desktop-icon.drop-target {
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.26), rgba(255, 255, 255, 0.08) 45%, rgba(255, 255, 255, 0.0) 46%, rgba(255, 255, 255, 0.06));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.42), inset 0 0 0 1px rgba(255, 255, 255, 0.14), 0 2px 5px rgba(0, 0, 0, 0.35); }
            .desktop-icon:hover { background-color: rgba(16, 16, 20, 0.40); border-color: rgba(0, 0, 0, 0.45); }
            .desktop-icon.selected { background-color: alpha(shade(@accent, 0.80), 0.62); border-color: shade(@accent, 0.45);
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.50), inset 0 0 0 1px alpha(mix(@accent, #FFFFFF, 0.35), 0.75), 0 2px 6px rgba(0, 0, 0, 0.40); }
            .desktop-icon.selected:hover { background-color: alpha(shade(@accent, 0.90), 0.72); }
            .desktop-icon:focus-visible { outline: 2px solid rgba(255, 255, 255, 0.80); outline-offset: -4px; }
            .desktop-icon entry.desktop-rename { min-height: 0; padding: 1px 3px; font-size: 12px; }
            .desktop-icon.drop-target { background-color: alpha(@accent, 0.72); border-color: #FFFFFF; }
            .desktop-band { border-radius: 6px; background-color: alpha(@accent, 0.15); border: 1px solid shade(@accent, 0.45);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.10), rgba(255, 255, 255, 0.02) 60%);
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.45), inset 0 0 0 1px alpha(mix(@accent, #FFFFFF, 0.35), 0.80); }
            .high-contrast .desktop-icon:hover, .high-contrast .desktop-icon.selected, .high-contrast .desktop-icon.drop-target {
                background-image: none; background-color: #000000; box-shadow: none; border-color: #FFFFFF; }
            .high-contrast .desktop-icon.selected, .high-contrast .desktop-icon.drop-target { border-color: #FFD700; box-shadow: inset 0 0 0 1px #FFD700; }
            .high-contrast .desktop-icon:focus-visible { outline-color: #FFD700; }
            .high-contrast .desktop-band { background-image: none; background-color: transparent; border: 2px solid #FFD700; box-shadow: none; }

            window.crimson-taskbar { background-color: transparent; background-image: none; }
            .taskbar { background-color: rgba(22, 22, 26, 0.92); border-top: 1px solid rgba(255, 255, 255, 0.18); padding: 0 8px; color: #FFFFFF; }
            .taskbar button { background-color: transparent; border: none; box-shadow: none; color: inherit; border-radius: 8px; min-height: 0; }
            .taskbar button:hover { background-color: rgba(255, 255, 255, 0.15); }
            .taskbar button:active, .taskbar button:checked { background-color: rgba(255, 255, 255, 0.086); }
            .taskbar menubutton.start > button { padding: 0; margin: 0; background: none; box-shadow: none; border-radius: 0; }
            .taskbar menubutton.start > button:hover, .taskbar menubutton.start > button:checked { background: none; }
            .taskbar button.task { padding: 0 8px; min-height: 40px; min-width: 26px; }
            .taskbar button.task-view { padding: 0; min-width: 0; }
            /* tablet mode: every button 54 px, a finger's size; the room between the program buttons is the row's */
            .taskbar.tablet button.task { min-height: 54px; min-width: 38px; }
            .taskbar.tablet button.status-area { min-height: 54px; }
            .taskbar.tablet popover.menu button.flat { min-height: 32px; }
            .taskbar.tablet button.tray-icon { min-width: 44px; min-height: 44px; }
            .taskbar.tablet .time { font-size: 16px; }
            .taskbar.tablet .date, .taskbar.tablet .small { font-size: 12px; }
            .taskbar.tablet.vertical .time { font-size: 14px; }
            .taskbar button.running { background-color: rgba(255, 255, 255, 0.08); }
            .taskbar button.active { background-color: rgba(255, 255, 255, 0.2); }
            /* a pin being dragged: a raised key of the same glass, lit from above with an accent edge, its shadow cast on the bar */
            .taskbar button.task.held { background-color: rgba(255, 255, 255, 0.16);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.26), rgba(255, 255, 255, 0.06) 50%, rgba(0, 0, 0, 0.0) 51%, rgba(0, 0, 0, 0.12));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.40), inset 0 0 0 1px alpha(@accent, 0.75), 0 0 0 1px rgba(0, 0, 0, 0.55),
                    0 0 10px alpha(@accent, 0.35), 0 4px 10px rgba(0, 0, 0, 0.55); }
            .high-contrast .taskbar button.task.held { background-image: none; box-shadow: none; border: 2px solid #FFD700; }
            .taskbar button:focus:focus-visible, .start-body button:focus:focus-visible, .start-body row:focus:focus-visible {
                outline: 2px solid currentColor; outline-offset: -3px; }
            /* as tall as the task buttons, so their highlights line up; its padding is the row's margins (taskbar.vala) */
            .taskbar button.status-area { padding: 0; min-height: 40px; }
            .lock-scrim { background-color: rgba(8, 8, 10, 0.62); }
            .lock-clock { font-size: 88px; font-weight: 300; color: #ffffff; font-feature-settings: "tnum"; }
            .lock-ampm { font-size: 34px; font-weight: 400; color: #ffffff; }
            .lock-date { font-size: 22px; font-weight: 500; color: rgba(255, 255, 255, 0.86); }
            .lock-name { font-size: 20px; font-weight: 600; color: #ffffff; margin-top: 12px; }
            .lock-entry { min-height: 40px; border-radius: 10px; background-color: rgba(20, 20, 24, 0.78);
                          border: 1px solid rgba(255, 255, 255, 0.16); color: #ffffff; padding: 0 12px; }
            button.lock-go { min-width: 40px; min-height: 40px; border-radius: 10px; background-color: @accent; color: #ffffff; }
            .lock-error { color: #ff9aa9; font-weight: 600; }
            .lock-caps { color: rgba(255, 255, 255, 0.72); font-size: 13px; }
            button.lock-power { min-width: 40px; min-height: 40px; border-radius: 20px; background-color: rgba(20, 20, 24, 0.6);
                                color: #ffffff; }
            .taskbar button.tray-icon { padding: 0; min-width: 30px; min-height: 30px; border-radius: 6px; }
            .taskbar button.tray-icon.attention { box-shadow: inset 0 -2px @accent; }
            .taskbar .time { font-size: 14px; font-weight: 600; font-feature-settings: "tnum"; }
            .taskbar .date, .taskbar .small { font-size: 11px; font-weight: 400; opacity: 0.75; }
            .taskbar .unread-dot { background-color: @accent; border-radius: 4px; min-width: 7px; min-height: 7px; margin: 0; padding: 0; }
            window.crimson-toast { background: none; }
            /* the pop-up follows the theme as the sidebar it belongs to does: its buttons are the theme's */
            window.crimson-toast .toast { background-color: @menu; border: 1px solid @border; border-radius: 12px; padding: 14px;
                                          color: @fg; }
            window.crimson-toast .toast-app { font-size: 12px; color: @muted; }
            window.crimson-toast .toast-title { font-weight: 600; }
            /* a 28 px square whose cross sits on the padding's edge, so it doesn't make the top row taller */
            window.crimson-toast button.toast-close { min-width: 28px; min-height: 28px; padding: 0; margin: -6px -6px -6px 0;
                                                      border: none; border-radius: 6px; background: none; box-shadow: none;
                                                      color: @fg; opacity: 0.7; }
            window.crimson-toast button.toast-close:hover { background-color: @hover; opacity: 1; }
            popover.taskbar-tip > contents { background-color: rgba(28, 28, 32, 0.96); padding: 6px 10px; border-radius: 6px;
                                             border: 1px solid rgba(255, 255, 255, 0.12); }
            popover.taskbar-tip label { font-size: 12px; font-weight: 400; color: #ffffff; }
            .taskbar button.show-desktop { min-width: 14px; padding: 0; margin-left: 6px; margin-right: -8px; border-radius: 0;
                                           border-left: 1px solid rgba(255, 255, 255, 0.18); }
            /* on another edge (TaskbarPosition): the hairline on the side facing the screen; down a side, a column
               with its padding at the foot, Show desktop a sliver across it */
            .taskbar.edge-top { border-top: none; border-bottom: 1px solid rgba(255, 255, 255, 0.18); }
            .taskbar.edge-left { border-top: none; border-right: 1px solid rgba(255, 255, 255, 0.18); padding: 0 0 8px 0; }
            .taskbar.edge-right { border-top: none; border-left: 1px solid rgba(255, 255, 255, 0.18); padding: 0 0 8px 0; }
            .taskbar.tablet button.show-desktop { min-width: 26px; }
            .taskbar.vertical button.show-desktop { min-width: 0; min-height: 14px; margin: 6px 0 -8px 0; border-left: none;
                                                    border-top: 1px solid rgba(255, 255, 255, 0.18); }
            .taskbar.vertical .time { font-size: 13px; }

            popover.start-menu > contents { padding: 0; background: none; border: none; box-shadow: none; }
            /* Start: the theme's plastic here, the taskbar's glass below (and in CI's picture, start-menu-inline) */
            .start-panel, .start-menu-inline { border-radius: 14px; background-color: @menu; border: 1px solid @border; }
            .start-panel { box-shadow: 0 4px 14px rgba(0, 0, 0, 0.45); }
            .start-menu-inline { box-shadow: 0 10px 30px rgba(0, 0, 0, 0.5); }
            .start-search { min-height: 40px; font-size: 14px; border-radius: 10px; padding: 0 12px; }
            .start-head { font-size: 13px; font-weight: 600; color: alpha(@fg, 0.72); margin-left: 4px; }
            .start-title { font-size: 15px; font-weight: 600; }
            button.start-more { padding: 4px 10px; border-radius: 8px; font-size: 13px; min-height: 0; }
            .start-tabs { background-color: alpha(@fg, 0.06); border-radius: 9px; padding: 3px; }
            .start-tabs button.section { background: none; border: none; box-shadow: none; border-radius: 6px; padding: 4px 12px;
                                         font-size: 13px; min-height: 0; }
            .start-tabs button.section:hover { background-color: alpha(@fg, 0.08); }
            .start-tabs button.section:checked { background-color: @accent; color: #FFFFFF; }
            .start-rail { background: transparent; }
            .start-rail row { border-radius: 8px; padding: 8px 12px; margin: 2px 0; min-height: 20px; font-size: 14px; }
            .start-rail row:selected { background-color: alpha(@accent, 0.22); color: inherit; }
            .start-rail row:selected label { color: inherit; }
            .start-rule { background-color: @rule; margin: 4px 0; min-width: 1px; }
            .start-list { background: transparent; }
            .start-list row { border-radius: 10px; padding: 0 8px 0 6px; margin: 2px 8px 2px 0; }
            .start-list row.head-row, .start-list row.head-row:hover { background: none; padding: 0; }
            .start-list .list-head { margin: 12px 0 4px 6px; font-size: 13px; font-weight: 600; color: alpha(@fg, 0.6); }
            .start-list row:selected { background-color: alpha(@fg, 0.08); color: inherit; }
            .start-list row:selected label { color: inherit; }
            .start-list row.tophit, .start-list row.tophit:selected { background-color: alpha(@accent, 0.18); }
            .start-row { min-height: 48px; }
            .start-row .row-title { font-size: 14px; }
            .start-row.small { min-height: 42px; }
            .start-row.small .row-title { font-size: 13px; }
            .keycap { border: 1px solid @rule; border-radius: 5px; padding: 1px 6px; font-size: 11px; margin-left: 10px; }
            .glyph-plate { border-radius: 8px; border: 1px solid rgba(255, 255, 255, 0.12);
                           background-image: linear-gradient(to bottom, #2A2A2F, #0C0C0E); color: #FFFFFF; }
            button.start-full { padding: 6px; min-width: 0; min-height: 0; border-radius: 8px; }
            button.tile { padding: 0; min-width: 0; min-height: 0; border-radius: 6px; box-shadow: none;
                          background-image: linear-gradient(160deg, #2E2E34, #18181C); border: 1px solid alpha(#FFFFFF, 0.06); }
            button.tile:hover { background-image: linear-gradient(160deg, #3A3A41, #202025); border-color: alpha(#FFFFFF, 0.14); }
            button.tile:focus-visible { outline: 2px solid #FFFFFF; outline-offset: -2px; }
            button.tile > overlay { padding: 8px 9px 6px 9px; }
            button.tile.small > overlay { padding: 0; }
            button.tile.small { opacity: 1; }     /* Start opens from the taskbar, whose .small is faint */
            button.tile.stationary > overlay { padding: 0; }
            button.tile.stationary .tile-name {
                color: white; font-size: 11px; font-weight: 600; padding: 2px 3px 3px;
                background-image: linear-gradient(to bottom, #414149, #202026);
                border-top: 1px solid #08080A; box-shadow: inset 0 1px rgba(255,255,255,0.30);
                text-shadow: 0 1px 1px black;
            }
            button.tile.stationary.large .tile-name { font-size: 14px; padding: 5px; }
            button.tile.stationary:hover { filter: brightness(1.12); border-color: rgba(255,255,255,0.5); }
            button.tile.stationary:active > overlay { transform: translateY(2px) scale(0.96); }
            button.tile.stationary:active { filter: brightness(0.85); box-shadow: inset 0 2px 4px black; }
            button.tile.stationary:focus-visible { box-shadow: 0 0 0 2px white; }
            .high-contrast button.tile.stationary { border-color: white; }
            .high-contrast button.tile.stationary .tile-name {
                background-image: none; background-color: black; box-shadow: none; border-color: white;
            }
            .high-contrast button.tile.stationary:focus-visible { outline-color: #FFD700; }
            button.tile.object-tile > overlay { padding: 0; }
            button.tile.object-tile .tile-art { color: @accent; }
            button.tile.object-tile:hover { filter: brightness(1.08); }
            button.tile.object-tile:focus-visible { outline-offset: -3px; box-shadow: 0 0 0 2px #FFFFFF; }
            .high-contrast button.tile.object-tile { border-color: white; }
            .high-contrast button.tile.object-tile:focus-visible { outline-color: #FFD700; }
            /* Notes' stitched binding and the edges of the pages below the top sheet. */
            button.tile.notepad > overlay { padding: 0; }
            button.tile.notepad:hover { filter: brightness(1.06); }
            button.tile.notepad:focus-visible { outline-color: #17599A; outline-offset: -3px; }
            .notepad .note-binding { padding: 3px 4px;
                background-image: linear-gradient(to bottom, shade(@accent, 0.92), shade(@accent, 0.62) 55%, shade(@accent, 0.46));
                box-shadow: inset 0 1px rgba(255,255,255,0.28), inset 0 -2px rgba(0,0,0,0.35); }
            .notepad .note-stitch { min-height: 6px; border-top: 1px dashed rgba(255,255,255,0.52);
                                     border-bottom: 1px dashed rgba(255,255,255,0.52); }
            .notepad.small .note-stitch { min-height: 0; border-top: none; }
            .notepad.large .note-stitch { min-height: 12px; }
            .notepad .note-page { color: #22303F; font-family: "Noto Serif", "DejaVu Serif", serif; font-size: 11px;
                background-color: #F6F0DC; background-image: linear-gradient(to bottom, rgba(70,50,20,0.22), transparent 8px);
                box-shadow: inset 0 -1px #C4B898, inset 0 -2px #F6F0DC, inset 0 -3px #D3C8AB; }
            .notepad.wide .note-page { font-size: 12px; }
            .notepad.large .note-page { font-size: 15px; }
            .high-contrast .notepad .note-page, .high-contrast .notepad .note-binding { background: black; color: white; box-shadow: none; }
            .high-contrast button.tile.notepad { border-color: white; }
            .high-contrast button.tile.notepad:focus-visible { outline-color: #FFD700; }
            /* the Weather tile; its skies' colours are Weather's own (Weather.sky_css) */
            button.tile.sky > overlay { padding: 0; }
            button.tile.sky:hover { filter: brightness(1.1); }
            button.tile.sky { border-color: alpha(#000000, 0.45);
                              box-shadow: inset 0 1px alpha(#FFFFFF, 0.38), inset 0 -1px alpha(#000000, 0.30), 0 2px 5px alpha(#000000, 0.35); }
            button.tile.sky label { text-shadow: 0 1px 2px alpha(#000000, 0.55); }
            button.tile.sky.large .live-big { font-size: 44px; }
            /* its coming hours on a pane of glass over the sky, as Weather's own instruments are; its colour is
               taskbar_glass's */
        """ + Crimson.glass_css ("button.tile .live-hours", 21) + """
            button.tile .live-hours { padding: 6px 2px 5px 2px; border-radius: 7px; }
            .high-contrast button.tile.sky label { color: white; }
            .high-contrast button.tile .live-hours { background: black; box-shadow: none; border: 1px solid white; }
            button.tile .live-hour { font-size: 10.5px; color: #FFFFFF; }
            button.tile .live-hour-temp { font-size: 12.5px; font-weight: 600; color: #FFFFFF; }
            button.tile.sky .live-big { font-size: 24px; font-weight: 300; }
        """ + Weather.sky_css ("button.tile") + """
            button.tile .live-kicker { font-size: 11px; font-weight: 500; color: alpha(#FFFFFF, 0.72); }
            button.tile .live-big { font-size: 14px; font-weight: 600; color: #FFFFFF; }
            button.tile.large .live-big { font-size: 18px; }
            button.tile .live-small { font-size: 11.5px; color: alpha(#FFFFFF, 0.82); }
            button.tile.sky .live-kicker, button.tile.sky .live-small { color: #FFFFFF; }
            button.tile .tile-badge { background-color: @accent; color: #FFFFFF; border-radius: 9px; min-width: 18px; min-height: 18px;
                                      font-size: 11px; font-weight: 600; padding: 0 5px; }
            button.tile .tile-badge.dot { min-width: 8px; min-height: 8px; padding: 0; border-radius: 4px; margin: 4px; }
            button.group-name { padding: 2px 4px; min-height: 0; font-size: 13px; font-weight: 600; color: alpha(@fg, 0.8); }
            entry.group-entry { min-height: 26px; font-size: 13px; }
            .new-group { border: 1px dashed alpha(@fg, 0.3); border-radius: 6px; color: alpha(@fg, 0.6); font-size: 12px; }
            .start-foot { border-top: 1px solid @rule; padding: 9px 20px; margin-top: 14px; border-radius: 0 0 13px 13px; }
            .start-body.compact .start-foot { padding: 8px; }
            .start-body.compact .start-foot button.footer, .start-body.compact .start-foot menubutton.footer > button { padding: 4px 7px; }
            .recent-side { padding: 5px; border-radius: 11px; }
            .recent-side .recent-title { padding: 6px 10px 8px; font-size: 13px; font-weight: 600; margin-bottom: 4px; }
            .recent-side .start-list row { margin: 1px 2px; padding: 0 6px; border-radius: 7px; }
            .recent-side .caption { font-size: 11px; }
            button.recent-all { padding: 7px 10px; font-weight: 600; }
            button.group-fold { padding: 2px; min-width: 22px; min-height: 22px; border-radius: 6px; }
            .group-rule { min-height: 1px; }
            .high-contrast .recent-side { border: 1px solid white; }
            .high-contrast .group-rule { background-color: white; }
            .start-foot button.account { padding: 4px 12px 4px 4px; border-radius: 22px; }
            .start-foot .avatar { border-radius: 18px; background-color: alpha(@fg, 0.1); }
            .start-foot button.footer, .start-foot menubutton.footer > button { padding: 6px 12px; background: none; border: none; box-shadow: none; }
            .start-foot button.footer:hover, .start-foot menubutton.footer > button:hover,
            .start-foot menubutton.footer > button:checked { background-color: alpha(@fg, 0.08); }
            .switch-frame { background-color: rgba(24, 24, 28, 0.88); border-radius: 14px; padding: 14px; color: #FFFFFF;
                            border: 1px solid rgba(255, 255, 255, 0.08); }
            .snap-heading { font-size: 15px; font-weight: 600; }

            .tv-picture { border-radius: 6px; background-color: rgba(255, 255, 255, 0.133); }
            .task-number { min-width: 8px; min-height: 16px; padding: 0 4px; margin-bottom: -2px; border-radius: 4px; background: rgba(244,244,246,0.95); color: #16161A; font-size: 10.5px; font-weight: bold; }
            popover.task-preview > contents { padding: 6px; border-radius: 10px; background-color: #1E1E23;
                                              border: 1px solid rgba(255, 255, 255, 0.20); color: #FFFFFF; }
            button.preview-card { padding: 8px 10px 10px 10px; border-radius: 8px; background: none; border: none;
                                  box-shadow: none; color: #FFFFFF; }
            button.preview-card:hover, button.preview-card.active { background-color: rgba(255, 255, 255, 0.10); }
            .preview-title { font-size: 12.5px; }
            window.desk-sign-window { background: none; }
            .desk-sign { padding: 18px 28px; border-radius: 12px; background-color: rgba(30, 30, 35, 0.92);
                         border: 1px solid rgba(255, 255, 255, 0.20); color: #FFFFFF; }
            .desk-sign-name { font-size: 18px; font-weight: 600; }
            .volume-sign { padding: 12px 18px; }
            .volume-sign levelbar trough { min-height: 6px; padding: 0; border-radius: 999px; background-color: rgba(255, 255, 255, 0.16); border: none; }
            .volume-sign levelbar block.filled { min-height: 6px; border-radius: 999px; background-color: @accent; border: none; }
            .volume-sign levelbar block.empty { background: none; border: none; }
            .volume-sign levelbar:disabled block.filled { background-color: rgba(255, 255, 255, 0.35); }
            .volume-sign-amount { font-feature-settings: "tnum"; font-weight: 600; }
            .desk-dot { border-radius: 4px; background-color: rgba(255, 255, 255, 0.40); }
            .desk-dot-on { border-radius: 4px; background-color: @accent; }
            button.cardclose { min-width: 28px; min-height: 28px; padding: 0; border-radius: 6px; background: none;
                               border: none; box-shadow: none; color: #FFFFFF; opacity: 0.75; }
            button.cardclose:hover { background-color: @accent; opacity: 1; }
            /* Task View, Alt+Tab and Snap Assist (DESIGN.md, "The desktop": the multiviewer). Always dark, as the taskbar
               is: a window is a monitor in a raised graphite bezel (WindowCard), its picture sunk under it and a label
               strip below with a tally lamp lit in the accent for the window that was in front; the desktops raised
               keys in a sunk tray, the one shown pressed in with an accent edge, the one in use with its lamp lit. */
            window.crimson-taskview { background-color: rgba(14, 14, 17, 0.94); color: #FFFFFF;
                background-image: radial-gradient(ellipse at 50% 35%, rgba(255, 255, 255, 0.035), rgba(255, 255, 255, 0) 70%); }
            .tv-stage { margin: 36px 64px 18px 64px; }
            .tv-heading { font-size: 21px; font-weight: 600; }
            .tv-count { font-size: 13px; color: #969AA0; }
            .tv-empty-icon { opacity: 0.55; }
            .tv-empty-title { font-size: 15px; font-weight: 600; }
            .tv-empty-caption { font-size: 13px; color: #969AA0; }
            .tv-hints { font-size: 12px; color: #969AA0; margin-bottom: 14px; }
            .tv-hints .keycap { color: #E9E9EE; font-size: 11.5px; font-weight: 600; border-radius: 5px; background-color: #34343A;
                background-image: linear-gradient(to bottom, #45454C, #2C2C32);
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.50), 0 2px rgba(0, 0, 0, 0.35); }
            button.wcard-body { padding: 7px 7px 0 7px; min-height: 0; min-width: 0; border: none; border-radius: 12px; color: #FFFFFF;
                background-color: #222227; background-image: linear-gradient(to bottom, #36363D, #1F1F24 60%, #18181C);
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.16), inset 0 -1px rgba(0, 0, 0, 0.40), 0 0 0 1px rgba(0, 0, 0, 0.65), 0 6px 18px rgba(0, 0, 0, 0.45); }
            button.wcard-body:hover { background-image: linear-gradient(to bottom, #41414A, #26262C 60%, #1D1D22); }
            button.wcard-body:active { background-image: linear-gradient(to bottom, #1D1D22, #26262B);
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.60), 0 0 0 1px rgba(0, 0, 0, 0.65); }
            button.wcard-body:focus-visible, button.dkey:focus-visible { outline: 2px solid @accent; outline-offset: 3px; }
            .wcard-screen { border-radius: 6px; background-color: #0A0A0C;
                box-shadow: inset 0 2px 6px rgba(0, 0, 0, 0.80), 0 0 0 1px rgba(0, 0, 0, 0.70), 0 1px rgba(255, 255, 255, 0.08); }
            .wcard-strip { min-height: 38px; padding: 0 6px 0 8px; }
            .wcard-title { font-size: 13px; font-weight: 600; text-shadow: 0 -1px rgba(0, 0, 0, 0.80); }
            .wcard-note { font-size: 12px; color: #969AA0; }
            .tally { min-width: 9px; min-height: 9px; border-radius: 999px; background-color: #2E1015;
                background-image: radial-gradient(circle at 40% 35%, #4A2228, #22090D);
                box-shadow: inset 0 1px 1px rgba(0, 0, 0, 0.70), 0 1px rgba(255, 255, 255, 0.08); }
            .tally.on { background-color: @accent; background-image: radial-gradient(circle at 40% 32%, rgba(255, 255, 255, 0.85), rgba(255, 255, 255, 0) 40%);
                box-shadow: 0 0 6px 1px alpha(@accent, 0.75), 0 0 0 1px rgba(0, 0, 0, 0.50); }
            button.wcard-close { min-width: 26px; min-height: 26px; padding: 0; border: none; border-radius: 999px; color: #FFFFFF; opacity: 0;
                background-color: #34343A; background-image: linear-gradient(to bottom, #4A4A52, #2A2A30);
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.22), 0 0 0 1px rgba(0, 0, 0, 0.60), 0 2px 2px rgba(0, 0, 0, 0.40); }
            .wcard:hover button.wcard-close, .wcard:focus-within button.wcard-close,
            .dkey-wrap:hover button.wcard-close, .dkey-wrap:focus-within button.wcard-close { opacity: 1; }
            button.wcard-close:hover { background-image: none; background-color: #E81123; }
            button.wcard-close:focus-visible { opacity: 1; outline: 2px solid @accent; outline-offset: 2px; }
            button.wcard-close.ondesk { min-width: 22px; min-height: 22px; }
            .wcard.source button.wcard-body { padding: 6px; border-radius: 10px; }
            .wcard.source.chosen button.wcard-body { background-image: linear-gradient(to bottom, #1D1D22, #26262B);
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.60), inset 0 0 0 2px alpha(@accent, 0.90), 0 0 12px alpha(@accent, 0.35); }
            .wcard-badge { -gtk-icon-shadow: 0 2px 3px rgba(0, 0, 0, 0.70); }
            .tv-tray { margin: 0 24px 22px 24px; padding: 14px 16px 12px 16px; border-radius: 16px; background-color: rgba(0, 0, 0, 0.36);
                box-shadow: inset 0 3px 8px rgba(0, 0, 0, 0.65), inset 0 0 0 1px rgba(0, 0, 0, 0.50), 0 1px rgba(255, 255, 255, 0.07); }
            button.dkey { padding: 7px 7px 0 7px; min-height: 0; border: none; border-radius: 12px; color: #FFFFFF;
                background-color: #2C2C32; background-image: linear-gradient(to bottom, #3A3A41, #24242A);
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.18), 0 0 0 1px rgba(0, 0, 0, 0.60), 0 3px 4px rgba(0, 0, 0, 0.45); }
            button.dkey:hover { background-image: linear-gradient(to bottom, #45454D, #2A2A31); }
            button.dkey.shown, button.dkey:active { background-image: linear-gradient(to bottom, #1D1D22, #26262B);
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.60), inset 0 0 0 1px alpha(@accent, 0.85), 0 0 10px alpha(@accent, 0.28); }
            button.dkey.drop { background-image: none; background-color: alpha(@accent, 0.30); }
            .dkey-label { min-height: 34px; padding: 0 4px 0 6px; }
            .dkey-name { font-size: 12.5px; font-weight: 600; }
            .dkey-count { font-size: 12px; color: #969AA0; font-feature-settings: "tnum"; }
            .tv-mini { border-radius: 6px; background-color: #2A2A2F; }
            .tv-mini.plain { background-image: radial-gradient(ellipse at 30% 20%, shade(@accent, 0.55), shade(@accent, 0.22) 60%, #120709); }
            .tv-more { font-weight: 600; }
            .tv-new { border-radius: 6px; color: #C9C9CF; background-color: rgba(0, 0, 0, 0.18);
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.50), inset 0 0 0 1px rgba(0, 0, 0, 0.40); }
            window.crimson-switcher { background-color: transparent; background-image: none; color: #FFFFFF; }
            window.crimson-switcher.stack { background-color: rgba(8, 8, 10, 0.55); }
            .switch-frame.sw-standard { padding: 14px 14px 0 14px; border-radius: 16px; background-color: rgba(20, 20, 24, 0.96); }
            .sw-bus { padding: 10px; border-radius: 12px; background-color: rgba(0, 0, 0, 0.38);
                box-shadow: inset 0 3px 7px rgba(0, 0, 0, 0.60), inset 0 0 0 1px rgba(0, 0, 0, 0.45), 0 1px rgba(255, 255, 255, 0.07); }
            .sw-fade.start { border-radius: 12px 0 0 12px; background-image: linear-gradient(to right, rgba(10, 10, 12, 0.95), rgba(10, 10, 12, 0)); }
            .sw-fade.end { border-radius: 0 12px 12px 0; background-image: linear-gradient(to left, rgba(10, 10, 12, 0.95), rgba(10, 10, 12, 0)); }
            .sw-readout { min-height: 52px; padding: 0 6px; }
            .sw-title { font-size: 15px; font-weight: 600; }
            .sw-where, .sw-pos { font-size: 13px; color: #969AA0; }
            .sw-pos { font-feature-settings: "tnum"; }
            .sw-readout.pill { min-height: 44px; padding: 0 18px; border-radius: 999px; background-color: rgba(20, 20, 24, 0.92);
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.18), 0 0 0 1px rgba(0, 0, 0, 0.60), 0 6px 18px rgba(0, 0, 0, 0.50); }
            button.stack-card { padding: 0; min-height: 0; border: none; border-radius: 10px 10px 0 0; color: #DDDDE2; background-color: #1C1C1F;
                background-image: none; box-shadow: 0 0 0 1px rgba(0, 0, 0, 0.70), 0 30px 60px rgba(0, 0, 0, 0.55); }
            .stack-bar { min-height: 30px; padding: 0 10px; font-size: 12px; font-weight: 600; border-radius: 10px 10px 0 0;
                border-top: 2px solid transparent; background-image: linear-gradient(to bottom, #3A3A40, #232328); }
            button.stack-card.chosen .stack-bar { border-top-color: @accent; color: #FFFFFF; }
            .stack-screen { border-radius: 0; background-color: #0A0A0C; }
            .stack-dim { background-color: #000000; }
            .snap-card button.wcard-body { padding: 6px 6px 0 6px; }
            window.high-contrast.crimson-taskview, window.high-contrast.crimson-switcher.stack { background-color: #000000; background-image: none; }
            .high-contrast button.wcard-body, .high-contrast button.dkey, .high-contrast .tv-tray, .high-contrast button.wcard-close,
            .high-contrast .tv-hints .keycap, .high-contrast .sw-bus, .high-contrast .sw-readout.pill, .high-contrast .wcard-screen,
            .high-contrast button.stack-card, .high-contrast .stack-bar, .high-contrast .tally, .high-contrast .tv-new {
                background-color: #000000; background-image: none; box-shadow: none; border: 1px solid #FFFFFF; }
            .high-contrast .tally.on { background-color: #FFD700; border-color: #FFD700; }
            .high-contrast button.dkey.shown, .high-contrast .wcard.source.chosen button.wcard-body, .high-contrast button.stack-card.chosen,
            .high-contrast button.dkey.drop { border: 2px solid #FFD700; }
            .high-contrast button.wcard-body:focus-visible, .high-contrast button.dkey:focus-visible { outline-color: #FFD700; }
            .high-contrast .tv-count, .high-contrast .tv-hints, .high-contrast .dkey-count, .high-contrast .wcard-note,
            .high-contrast .sw-where, .high-contrast .sw-pos, .high-contrast .tv-empty-caption { color: #FFFFFF; }
            .high-contrast .sw-fade { background-image: none; }
            .dim { opacity: 0.7; }
            .small { font-size: 11px; }
            popover.menu > contents { padding: 4px; }
            popover.menu button { padding: 6px 10px; }
            popover.menu .heading { font-weight: 700; }

            /* The desktop on the deck (DESIGN.md, "Deck keys"), as the restyled apps are: the taskbar a bar of smoked glass
               with a sheen along its top, running programs' icons on plates of glass, the one in front lit at its foot; Start a raised
               panel of the theme's plastic with its search sunk, its tabs as keys in a sunk tray and the chosen row pressed
               in; the tiles glazed; the lock screen's field sunk glass and its keys glossy domes; the switcher, Task View
               and the pop-ups as raised glass. */
            /* the same glass as Start, the sidebar and glass title bars: a faint frost, the sheen from the top, and long
               soft reflections leaning across it every 220 px: only the wide one, and fainter than the title bars', so the long bar
               doesn't shimmer (asked 20 Dec 2026) */
            .taskbar { background-color: rgba(16, 16, 20, 0.60);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.12), rgba(255, 255, 255, 0.03) 45%, rgba(0, 0, 0, 0.0) 55%, rgba(0, 0, 0, 0.12)),
                    repeating-linear-gradient(122deg, rgba(255, 255, 255, 0.0) 0px, rgba(255, 255, 255, 0.0) 16px, rgba(255, 255, 255, 0.03) 40px,
                        rgba(255, 255, 255, 0.0) 64px, rgba(255, 255, 255, 0.0) 220px),
                    linear-gradient(rgba(255, 255, 255, 0.05), rgba(255, 255, 255, 0.05));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.30), inset 0 2px rgba(255, 255, 255, 0.06), inset 0 0 0 1px rgba(255, 255, 255, 0.06), 0 -1px rgba(0, 0, 0, 0.62); }
            .taskbar button:hover { background-color: rgba(255, 255, 255, 0.10);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.14), rgba(255, 255, 255, 0.0));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.18), 0 0 0 1px rgba(0, 0, 0, 0.35); }
            .taskbar button.active { background-color: rgba(0, 0, 0, 0.28); background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.30), rgba(255, 255, 255, 0.05));
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.55), inset 0 0 0 1px rgba(0, 0, 0, 0.45), 0 1px rgba(255, 255, 255, 0.10); }
            /* behind its icon, how far a program's work has got (tasklight.vala draws it in this colour), and the sign of work that stopped */
            .task-light { color: @accent; }
            .task-light.paused, .task-sign { color: @warning; }
            .task-light.failed, .task-sign.failed { color: @danger; }
            popover.task-preview .preview-work { margin: 8px 6px 2px 6px; font-size: 12px; font-feature-settings: "tnum"; }
            /* a running program's icon stands on a plate of glass, a second one's edge behind it for several windows; the one in
               front is brighter, with the accent's light at its foot */
            window:not(.high-contrast) .taskbar button.task.running {
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.17), rgba(255, 255, 255, 0.07) 48%, rgba(255, 255, 255, 0.02) 52%, rgba(255, 255, 255, 0.06));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.22), inset 0 0 0 1px rgba(255, 255, 255, 0.10), 0 0 0 1px rgba(0, 0, 0, 0.40); }
            window:not(.high-contrast) .taskbar button.task.running.many {
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.22), inset 0 0 0 1px rgba(255, 255, 255, 0.10), 3px 0 rgba(255, 255, 255, 0.30), 1px 0 rgba(0, 0, 0, 0.60), 0 0 0 1px rgba(0, 0, 0, 0.40); }
            window:not(.high-contrast) .taskbar button.task.running.active { background-color: rgba(255, 255, 255, 0.05);
                background-image: radial-gradient(ellipse 68% 50% at 50% 100%, alpha(@accent, 0.95), alpha(@accent, 0.35) 55%, alpha(@accent, 0.0)),
                    linear-gradient(to bottom, rgba(255, 255, 255, 0.30), rgba(255, 255, 255, 0.14) 48%, rgba(255, 255, 255, 0.06) 52%, rgba(255, 255, 255, 0.10));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.40), inset 0 -1px alpha(mix(@accent, white, 0.45), 0.95), inset 0 0 0 1px rgba(255, 255, 255, 0.18), 0 0 0 1px rgba(0, 0, 0, 0.45); }
            window:not(.high-contrast) .taskbar button.task.running.many.active {
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.40), inset 0 -1px alpha(mix(@accent, white, 0.45), 0.95), inset 0 0 0 1px rgba(255, 255, 255, 0.18),
                    3px 0 rgba(255, 255, 255, 0.45), 1px 0 rgba(0, 0, 0, 0.60), 0 0 0 1px rgba(0, 0, 0, 0.45); }
            /* Task View's glyph on a glazed plate the size of the apps' icons */
            .voice-panel .voice-status { font-size: 19px; font-weight: 700; font-feature-settings: "tnum"; }
            .voice-panel scrolledwindow { padding: 12px; border-radius: 8px; background-color: @field; }
            window .voice-panel.start-panel .start-foot button.footer.voice-action {
                background-color: @accent;
                background-image: linear-gradient(to bottom, alpha(white, 0.32), alpha(white, 0.04) 48%, alpha(black, 0.14) 52%, alpha(black, 0.02)); }
            window .voice-panel.start-panel .start-foot button.footer.voice-action:hover { background-color: shade(@accent, 1.15); }
            .taskbar .tv-plate { padding: 3px; border-radius: 7px; background-color: #34343C;
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.18), rgba(255, 255, 255, 0.0) 50%, rgba(0, 0, 0, 0.22));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.24), 0 0 0 1px rgba(0, 0, 0, 0.50), 0 2px 2px rgba(0, 0, 0, 0.40); }
            .taskbar .unread-dot { background-image: radial-gradient(ellipse at 50% 15%, rgba(255, 255, 255, 0.55), rgba(255, 255, 255, 0.0) 55%), linear-gradient(to bottom, rgba(255, 255, 255, 0.0) 50%, rgba(0, 0, 0, 0.25)); box-shadow: 0 0 6px alpha(@accent, 0.80); }
            .taskbar menubutton.start > button:hover, .taskbar menubutton.start > button:checked { background: none; box-shadow: none; }
            .start-panel, .start-menu-inline { border: none; background-color: @menu;
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.07), rgba(255, 255, 255, 0.0) 30%, rgba(0, 0, 0, 0.04)); }
            .start-panel { box-shadow: inset 0 1px rgba(255, 255, 255, 0.14), 0 0 0 1px rgba(0, 0, 0, 0.45), 0 6px 18px rgba(0, 0, 0, 0.50); }
            .start-menu-inline { box-shadow: inset 0 1px rgba(255, 255, 255, 0.14), 0 0 0 1px rgba(0, 0, 0, 0.45), 0 10px 30px rgba(0, 0, 0, 0.55); }
            entry.start-search { border: none; background-color: alpha(@fg, 0.04);
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.35), inset 0 0 0 1px rgba(0, 0, 0, 0.25), 0 1px alpha(@fg, 0.07); }
            entry.start-search:focus-within { box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.35), inset 0 0 0 1px alpha(@accent, 0.85); outline: none; }
            .start-tabs { background-color: alpha(@fg, 0.035);
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.07); }
            .start-tabs button.section:checked { color: @accent_text; background-color: mix(@backdrop_top, @fg, 0.04);
                background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.18), rgba(0, 0, 0, 0.05));
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), inset 0 0 0 1px alpha(@accent, 0.70), 0 0 8px alpha(@accent, 0.30); }
            .start-rail row:selected, .start-list row:selected, .start-list row.tophit, .start-list row.tophit:selected {
                background-color: mix(@backdrop_top, @fg, 0.04); background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.18), rgba(0, 0, 0, 0.05));
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), inset 0 0 0 1px alpha(@accent, 0.60); }
            .keycap { border: none; padding: 1px 7px 2px; background-color: mix(@backdrop_top, @fg, 0.04);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(0, 0, 0, 0.10));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 2px rgba(0, 0, 0, 0.30); }
            .glyph-plate { box-shadow: inset 0 1px rgba(255, 255, 255, 0.25), 0 1px 2px rgba(0, 0, 0, 0.45); }
            button.tile {
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.22), inset 0 -1px rgba(0, 0, 0, 0.30),
                    0 0 0 1px rgba(0, 0, 0, 0.40), 0 0 5px alpha(@accent, 0.24), 0 2px 4px rgba(0, 0, 0, 0.35); }
            button.tile > overlay { background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.10), rgba(255, 255, 255, 0.0) 45%); }
            button.tile:active { box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.50), 0 0 0 1px rgba(0, 0, 0, 0.40); }
            .start-foot { border-top: none; box-shadow: inset 0 1px rgba(0, 0, 0, 0.35), inset 0 2px alpha(@fg, 0.06); }
            .start-foot .avatar { box-shadow: 0 0 0 1px rgba(0, 0, 0, 0.40), 0 2px 3px rgba(0, 0, 0, 0.35); }
            /* Settings and Power as raised keys of Start's plastic, pressed in while Power's menu is open */
            .start-foot button.footer, .start-foot menubutton.footer > button { padding: 4px 14px; min-height: 0; border-radius: 999px; background-color: mix(@menu, @fg, 0.05);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.10), rgba(0, 0, 0, 0.08));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.14), 0 0 0 1px rgba(0, 0, 0, 0.40), 0 2px 2px rgba(0, 0, 0, 0.30); }
            .start-foot button.footer:hover, .start-foot menubutton.footer > button:hover { background-color: mix(@menu, @fg, 0.09); }
            .start-foot button.footer:active, .start-foot menubutton.footer > button:checked { background-color: mix(@menu, @fg, 0.03);
                background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.18), rgba(0, 0, 0, 0.05));
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), inset 0 0 0 1px alpha(@accent, 0.60); }
            /* Recent with nothing yet: a sunk well */
            .recent-well { padding: 22px 12px; border-radius: 10px; background-color: alpha(@fg, 0.03);
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.06); }
            .recent-well .recent-pic { opacity: 0.35; }
            .start-foot .avatar-gloss, .avatar-gloss.lock-face { border-radius: 18px;
                background-image: radial-gradient(ellipse at 50% 12%, rgba(255, 255, 255, 0.50), rgba(255, 255, 255, 0.0) 50%), linear-gradient(to bottom, rgba(255, 255, 255, 0.0) 55%, rgba(0, 0, 0, 0.22));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.35), inset 0 -1px 2px rgba(0, 0, 0, 0.30); }
            .lock-entry { border: none; background-color: rgba(10, 10, 12, 0.70);
                background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.35), rgba(255, 255, 255, 0.03));
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.70), inset 0 0 0 1px rgba(0, 0, 0, 0.60), 0 1px rgba(255, 255, 255, 0.18); }
            button.lock-go, button.lock-power { background-image: radial-gradient(ellipse at 50% 15%, rgba(255, 255, 255, 0.55), rgba(255, 255, 255, 0.0) 55%), linear-gradient(to bottom, rgba(255, 255, 255, 0.0) 50%, rgba(0, 0, 0, 0.25));
                box-shadow: inset 0 -1px 2px rgba(0, 0, 0, 0.35), 0 0 0 1px rgba(0, 0, 0, 0.55), 0 2px 4px rgba(0, 0, 0, 0.45); }
            .avatar-gloss.lock-face { border-radius: 48px; box-shadow: inset 0 1px rgba(255, 255, 255, 0.35), inset 0 -2px 4px rgba(0, 0, 0, 0.30), 0 0 0 1px rgba(0, 0, 0, 0.45); }
            /* the keys round domes 40 px across, the field as tall */
            button.lock-go, button.lock-power { padding: 0; min-width: 40px; min-height: 40px; border-radius: 999px; }
            button.lock-power.lock-switch { padding: 0 18px; }
            .lock-entry { min-height: 40px; }
            button.lock-go { border-radius: 999px; box-shadow: inset 0 -1px 2px rgba(0, 0, 0, 0.35), 0 0 0 1px shade(@accent, 0.45), 0 2px 8px alpha(@accent, 0.50); }
            .lock-clock { text-shadow: 0 2px 10px rgba(0, 0, 0, 0.55); }
            .switch-frame, .desk-sign, popover.task-preview > contents, popover.taskbar-tip > contents {
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.10), rgba(255, 255, 255, 0.0) 40%);
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.55), 0 8px 24px rgba(0, 0, 0, 0.50); }
            window.crimson-toast .toast { border: none;
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.08), rgba(255, 255, 255, 0.0) 40%, rgba(0, 0, 0, 0.04));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.14), 0 0 0 1px rgba(0, 0, 0, 0.45), 0 6px 18px rgba(0, 0, 0, 0.45); }
            /* Start in the taskbar's glass, as the sidebar and the pop-up are (its tint and opacity from taskbar_glass):
               lit from above with reflections leaning across it, white words in the light theme as in the dark, the
               search, tabs and Recent sunk into the glass, the chosen row and the foot's keys raised glass */
            window:not(.high-contrast) .start-panel, window:not(.high-contrast) .start-menu-inline { color: #FFFFFF; border: 1px solid rgba(0, 0, 0, 0.62);
                background-image: linear-gradient(to bottom, rgba(255,255,255,0.22), rgba(255,255,255,0.05) 72px, transparent 190px),
                    linear-gradient(123deg, transparent 6%, rgba(255,255,255,0.045) 25%, transparent 25.2%,
                        transparent 67%, rgba(255,255,255,0.036) 80%, transparent 94%),
                    linear-gradient(160deg, rgba(65,68,79,0.30), rgba(13,14,19,0.32)); }
            window:not(.high-contrast) .start-panel, window:not(.high-contrast) .start-menu-inline { box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.16), inset 0 1px rgba(255, 255, 255, 0.44), 0 8px 24px rgba(0, 0, 0, 0.50); }
            window:not(.high-contrast) .start-panel label, window:not(.high-contrast) .start-menu-inline label, window:not(.high-contrast) .start-panel image, window:not(.high-contrast) .start-menu-inline image, window:not(.high-contrast) .start-panel entry, window:not(.high-contrast) .start-menu-inline entry, window:not(.high-contrast) .start-panel button, window:not(.high-contrast) .start-menu-inline button { color: #FFFFFF; }
            window:not(.high-contrast) .start-panel label, window:not(.high-contrast) .start-menu-inline label { text-shadow: 0 1px 2px rgba(0, 0, 0, 0.55); }
            window:not(.high-contrast) .start-panel .start-head, window:not(.high-contrast) .start-menu-inline .start-head, window:not(.high-contrast) .start-panel .list-head, window:not(.high-contrast) .start-menu-inline .list-head, window:not(.high-contrast) .start-panel .caption, window:not(.high-contrast) .start-menu-inline .caption, window:not(.high-contrast) .start-panel .dim, window:not(.high-contrast) .start-menu-inline .dim, window:not(.high-contrast) .start-panel .recent-well label, window:not(.high-contrast) .start-menu-inline .recent-well label { color: rgba(255, 255, 255, 0.72); }
            window:not(.high-contrast) .start-panel entry.start-search, window:not(.high-contrast) .start-menu-inline entry.start-search, window:not(.high-contrast) .start-panel .start-tabs, window:not(.high-contrast) .start-menu-inline .start-tabs, window:not(.high-contrast) .start-panel .recent-well, window:not(.high-contrast) .start-menu-inline .recent-well { background-color: rgba(0, 0, 0, 0.28);
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.45), inset 0 0 0 1px rgba(0, 0, 0, 0.35), 0 1px rgba(255, 255, 255, 0.10); }
            window:not(.high-contrast) .start-panel entry.start-search:focus-within, window:not(.high-contrast) .start-menu-inline entry.start-search:focus-within { box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.45), inset 0 0 0 1px alpha(@accent, 0.90), 0 0 7px alpha(@accent, 0.40); }
            window:not(.high-contrast) .start-panel entry.start-search text placeholder, window:not(.high-contrast) .start-menu-inline entry.start-search text placeholder { color: rgba(255, 255, 255, 0.60); }
            window:not(.high-contrast) .start-panel .start-rule, window:not(.high-contrast) .start-menu-inline .start-rule { background-color: rgba(0, 0, 0, 0.40); box-shadow: 1px 0 rgba(255, 255, 255, 0.08); }
            window:not(.high-contrast) .start-body .recent-side {
                background-image: linear-gradient(to bottom, rgba(0,0,0,0.44), rgba(0,0,0,0.26));
                box-shadow: inset 0 0 0 1px rgba(0,0,0,0.48), inset 0 3px 7px rgba(0,0,0,0.48),
                    0 1px rgba(255,255,255,0.20); }
            window:not(.high-contrast) .start-body .recent-title {
                border-bottom: 1px solid rgba(0,0,0,0.60); box-shadow: 0 1px rgba(255,255,255,0.12); }
            window:not(.high-contrast) .start-body button.recent-all,
            window:not(.high-contrast) .start-body button.start-full {
                background-image: linear-gradient(to bottom, rgba(255,255,255,0.16), rgba(255,255,255,0.045));
                box-shadow: inset 0 1px rgba(255,255,255,0.24), 0 0 0 1px rgba(0,0,0,0.65), 0 1px 2px rgba(0,0,0,0.4); }
            window:not(.high-contrast) .start-body button.start-full:checked {
                background-image: none; background-color: rgba(0,0,0,0.28);
                box-shadow: inset 0 2px 4px rgba(0,0,0,0.55), 0 1px rgba(255,255,255,0.24); }
            window:not(.high-contrast) .start-body .group-rule {
                background-image: linear-gradient(to right, rgba(255,255,255,0.30), rgba(255,255,255,0.08));
                box-shadow: 0 1px rgba(0,0,0,0.55); }
            window:not(.high-contrast) .start-body .start-foot {
                background-image: repeating-linear-gradient(to bottom, rgba(255,255,255,0.026) 0px, transparent 1px, transparent 3px),
                    linear-gradient(to bottom, #494950, #303036 46%, #26262B 53%, #19191D);
                box-shadow: inset 0 1px black, inset 0 2px rgba(255,255,255,0.32), inset 0 -1px rgba(255,255,255,0.12),
                    0 -3px 8px rgba(0,0,0,0.24); }
            window:not(.high-contrast) .start-body .start-foot button.account {
                background-color: rgba(0,0,0,0.24);
                box-shadow: inset 0 1px 4px rgba(0,0,0,0.60), 0 1px rgba(255,255,255,0.25); }
            window:not(.high-contrast) .start-body .start-foot .avatar {
                box-shadow: 0 0 0 1px rgba(255,255,255,0.55), 0 2px 4px rgba(0,0,0,0.64); }
            window:not(.high-contrast) .start-panel .start-rail row:hover, window:not(.high-contrast) .start-menu-inline .start-rail row:hover, window:not(.high-contrast) .start-panel .start-list row:hover, window:not(.high-contrast) .start-menu-inline .start-list row:hover, window:not(.high-contrast) .start-panel .start-tabs button.section:hover, window:not(.high-contrast) .start-menu-inline .start-tabs button.section:hover, window:not(.high-contrast) .start-panel button.flat:hover, window:not(.high-contrast) .start-menu-inline button.flat:hover, window:not(.high-contrast) .start-panel button.start-more:hover, window:not(.high-contrast) .start-menu-inline button.start-more:hover, window:not(.high-contrast) .start-panel button.start-full:hover, window:not(.high-contrast) .start-menu-inline button.start-full:hover { background-color: rgba(255, 255, 255, 0.10); }
            window:not(.high-contrast) .start-panel .start-tabs button.section:checked, window:not(.high-contrast) .start-menu-inline .start-tabs button.section:checked, window:not(.high-contrast) .start-panel .start-rail row:selected, window:not(.high-contrast) .start-menu-inline .start-rail row:selected, window:not(.high-contrast) .start-panel .start-list row:selected, window:not(.high-contrast) .start-menu-inline .start-list row:selected, window:not(.high-contrast) .start-panel .start-list row.tophit, window:not(.high-contrast) .start-menu-inline .start-list row.tophit, window:not(.high-contrast) .start-panel .start-list row.tophit:selected, window:not(.high-contrast) .start-menu-inline .start-list row.tophit:selected {
                color: #FFFFFF; background-color: alpha(@accent, 0.30);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.14), rgba(255, 255, 255, 0.0));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), inset 0 0 0 1px alpha(@accent, 0.80), 0 0 8px alpha(@accent, 0.30); }
            window:not(.high-contrast) .start-panel .start-foot button.footer, window:not(.high-contrast) .start-menu-inline .start-foot button.footer, window:not(.high-contrast) .start-panel .start-foot menubutton.footer > button, window:not(.high-contrast) .start-menu-inline .start-foot menubutton.footer > button, window:not(.high-contrast) .start-panel .keycap, window:not(.high-contrast) .start-menu-inline .keycap { color: #FFFFFF; background-color: rgba(255, 255, 255, 0.10);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.20), rgba(255, 255, 255, 0.04) 50%, rgba(0, 0, 0, 0.0) 51%, rgba(0, 0, 0, 0.10));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.30), 0 0 0 1px rgba(0, 0, 0, 0.50), 0 2px 3px rgba(0, 0, 0, 0.30); }
            window:not(.high-contrast) .start-panel .start-foot button.footer:hover, window:not(.high-contrast) .start-menu-inline .start-foot button.footer:hover, window:not(.high-contrast) .start-panel .start-foot menubutton.footer > button:hover, window:not(.high-contrast) .start-menu-inline .start-foot menubutton.footer > button:hover { background-color: rgba(255, 255, 255, 0.16); }
            window:not(.high-contrast) .start-panel .start-foot button.footer:active, window:not(.high-contrast) .start-menu-inline .start-foot button.footer:active, window:not(.high-contrast) .start-panel .start-foot menubutton.footer > button:checked, window:not(.high-contrast) .start-menu-inline .start-foot menubutton.footer > button:checked { background-color: rgba(0, 0, 0, 0.22);
                background-image: none; box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.50), 0 0 0 1px rgba(0, 0, 0, 0.50); }
            window:not(.high-contrast) .start-panel button.account:hover, window:not(.high-contrast) .start-menu-inline button.account:hover { background-color: rgba(255, 255, 255, 0.10); }
            /* the pop-up as the sidebar it belongs to: the taskbar's glass (its tint and opacity from taskbar_glass), lit
               from above, white text and glass keys in the light theme as in the dark; high contrast keeps it solid */
            window.crimson-toast:not(.high-contrast) .toast { color: #FFFFFF; border: 1px solid rgba(0, 0, 0, 0.62);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.14), rgba(255, 255, 255, 0.03) 40%, rgba(255, 255, 255, 0.0) 60%),
                    linear-gradient(148deg, rgba(255, 255, 255, 0.0) 30%, rgba(255, 255, 255, 0.03) 38%, rgba(255, 255, 255, 0.0) 46%),
                    linear-gradient(rgba(255, 255, 255, 0.05), rgba(255, 255, 255, 0.05));
                box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.16), inset 0 1px rgba(255, 255, 255, 0.30); }
            window.crimson-toast:not(.high-contrast) .toast label { color: #FFFFFF; text-shadow: 0 1px 2px rgba(0, 0, 0, 0.55); }
            window.crimson-toast:not(.high-contrast) .toast label.toast-app { color: rgba(255, 255, 255, 0.74); }
            window.crimson-toast:not(.high-contrast) .toast button.toast-close { color: #FFFFFF; }
            window.crimson-toast:not(.high-contrast) .toast button.toast-close:hover { background-color: rgba(255, 255, 255, 0.12); }
            window.crimson-toast:not(.high-contrast) .toast button:not(.toast-close) { color: #FFFFFF; border: none; background-color: rgba(255, 255, 255, 0.10);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.20), rgba(255, 255, 255, 0.04) 50%, rgba(0, 0, 0, 0.0) 51%, rgba(0, 0, 0, 0.10));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.30), 0 0 0 1px rgba(0, 0, 0, 0.50), 0 2px 3px rgba(0, 0, 0, 0.30); }
            window.crimson-toast:not(.high-contrast) .toast button:not(.toast-close):hover { background-color: rgba(255, 255, 255, 0.16); }
            window.crimson-toast:not(.high-contrast) .toast button:not(.toast-close):active { background-color: rgba(0, 0, 0, 0.22);
                background-image: none; box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.50), 0 0 0 1px rgba(0, 0, 0, 0.50); }
            /* the window previews above a taskbar button in the same glass as the pop-up and Start (its tint and opacity from
               taskbar_glass): a faint frost, lit from above with a calm reflection leaning across it, a lit edge; the
               window in front's card raised in the accent as Start's chosen row is; high contrast keeps it solid */
            window:not(.high-contrast) popover.task-preview > contents { color: #FFFFFF; border: 1px solid rgba(0, 0, 0, 0.62);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.14), rgba(255, 255, 255, 0.03) 40%, rgba(255, 255, 255, 0.0) 60%),
                    linear-gradient(148deg, rgba(255, 255, 255, 0.0) 30%, rgba(255, 255, 255, 0.03) 38%, rgba(255, 255, 255, 0.0) 46%),
                    linear-gradient(rgba(255, 255, 255, 0.05), rgba(255, 255, 255, 0.05));
                box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.16), inset 0 1px rgba(255, 255, 255, 0.44), 0 8px 24px rgba(0, 0, 0, 0.50); }
            window:not(.high-contrast) popover.task-preview .preview-title { text-shadow: 0 1px 2px rgba(0, 0, 0, 0.55); }
            window:not(.high-contrast) popover.task-preview button.preview-card.active { background-color: alpha(@accent, 0.30);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.14), rgba(255, 255, 255, 0.0));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), inset 0 0 0 1px alpha(@accent, 0.80), 0 0 8px alpha(@accent, 0.30); }
            window:not(.high-contrast) popover.task-preview .tv-picture { box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.45), 0 1px rgba(255, 255, 255, 0.10); }
            .high-contrast popover.task-preview > contents { background-image: none; box-shadow: none; }
            .high-contrast .taskbar, .high-contrast .start-panel, .high-contrast .start-menu-inline, .high-contrast entry.start-search,
            .high-contrast .start-tabs, .high-contrast .keycap, .high-contrast button.tile, .high-contrast .lock-entry,
            .high-contrast button.lock-go, .high-contrast button.lock-power, .high-contrast .switch-frame, window.high-contrast.crimson-toast .toast {
                background-image: none; box-shadow: none; }
            .taskbar button.listening .tv-plate { background-color: @accent; box-shadow: 0 0 8px alpha(@accent, 0.75); }
            .high-contrast .taskbar button.listening .tv-plate { background-color: #FFD700; color: #000000; }
            .high-contrast .taskbar .tv-plate, .high-contrast .avatar-gloss, .high-contrast .recent-well,
            .high-contrast .start-foot button.footer, .high-contrast .start-foot menubutton.footer > button { background-image: none; box-shadow: none; }
            /* (GTK draws the first outer shadow lowest, unlike the web) */
            .high-contrast .taskbar button.task.running { background-color: transparent; box-shadow: inset 0 0 0 1px #FFFFFF; }
            .high-contrast .taskbar button.task.running.many { box-shadow: inset 0 0 0 1px #FFFFFF, 3px 0 #FFFFFF, 2px 0 #000000; }
            .high-contrast .taskbar button.task:hover, .high-contrast .taskbar button.task.running.many:hover { background-color: #333333; background-image: none; box-shadow: inset 0 0 0 2px #FFFFFF; }
            .high-contrast .taskbar button.task.running.active { box-shadow: none; }
            .high-contrast .taskbar button.task.running.many.active { box-shadow: 3px 0 #FFD700, 2px 0 #000000; }
            .high-contrast .taskbar .tv-plate { background-color: #000000; border: 1px solid #FFFFFF; }
            .high-contrast .taskbar button.active, .high-contrast .start-tabs button.section:checked, .high-contrast .start-rail row:selected,
            .high-contrast .start-list row:selected { background-image: none; box-shadow: none; border: 2px solid #FFD700; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
    }

    private Gtk.CssProvider? glass = null;
    private string? glass_now = null;

    /// The taskbar's glass: how much of it shows (Settings → Appearance → Glass, TaskbarOpacity, 30–100%; 60 at first)
    /// and its tint (TaskbarTint: "" the smoked glass, "accent", or any #RRGGBB, deepened by Crimson.Theme.taskbar_tint
    /// so the labels stay readable). The notification pop-up, Start and the window previews are the same glass. High contrast keeps them solid.
    public void taskbar_glass (int percent, string tint, string accent) {
        percent = percent.clamp (Session.ShellSettings.TASKBAR_OPACITY_MIN, 100);
        int r, g, b;
        Crimson.Theme.taskbar_tint (tint, accent, out r, out g, out b);
        // written out by hand: printf's %f would follow the locale and give "0,60"
        var alpha = percent == 100 ? "1" : "0.%02d".printf (percent);
        var css = "window:not(.high-contrast) .taskbar { background-color: rgba(%d, %d, %d, %s); }".printf (r, g, b, alpha);
        // the notification pop-up and Start in the same glass, as opaque as the sidebar's (Panels.glass_alpha: halfway to solid,
        // so its text reads over any wallpaper)
        int toast = percent + (100 - percent) / 2;
        var panel_alpha = toast >= 100 ? "1" : "0.%02d".printf (toast);
        css += "\nwindow.crimson-toast:not(.high-contrast) .toast { background-color: rgba(%d, %d, %d, %s); }".printf (r, g, b, panel_alpha);
        // Start too
        css += "\nwindow:not(.high-contrast) .start-panel, window:not(.high-contrast) .start-menu-inline { background-color: rgba(%d, %d, %d, %s); }".printf (
            r, g, b, panel_alpha);
        // and the window previews above the taskbar's buttons
        css += "\nwindow:not(.high-contrast) popover.task-preview > contents { background-color: rgba(%d, %d, %d, %s); }".printf (
            r, g, b, panel_alpha);
        // and the Weather tile's coming hours
        css += "\nwindow:not(.high-contrast) button.tile .live-hours { background-color: %s; }".printf (Crimson.glass_colour (r, g, b, percent));
        if (css == glass_now) return;
        glass_now = css;
        if (glass == null) {
            glass = new Gtk.CssProvider ();
            Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), glass, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
        }
        glass.load_from_string (css);
    }
}


/// A picture drawn at a size of its own, cropped to fill it (a wallpaper, someone's photo): Gtk.Picture asks for the
/// picture's own size, so a large one made the Start menu's avatar and Task View's desktops as big as the file.
public class Cover : Gtk.Widget {
    private Gdk.Paintable? picture;
    private int width;
    private int height;
    private float radius;

    public Cover (int width, int height, float radius = 0) {
        this.width = width;
        this.height = height;
        this.radius = radius;
        overflow = Gtk.Overflow.HIDDEN;
    }

    public Gdk.Paintable? paintable {
        get { return picture; }
        set {
            if (picture != null) SignalHandler.disconnect_by_data (picture, this);
            picture = value;
            if (picture != null) picture.invalidate_contents.connect (queue_draw);
            queue_draw ();
        }
    }

    public void set_file (string path) {
        try { paintable = Gdk.Texture.from_filename (path); } catch (Error e) { paintable = null; }
    }

    public void set_resource (string path) { paintable = Gdk.Texture.from_resource (path); }

    public override Gtk.SizeRequestMode get_request_mode () { return Gtk.SizeRequestMode.CONSTANT_SIZE; }

    public override void measure (Gtk.Orientation o, int for_size, out int min, out int nat, out int min_base, out int nat_base) {
        min = nat = o == Gtk.Orientation.HORIZONTAL ? width : height;
        min_base = nat_base = -1;
    }

    public override void snapshot (Gtk.Snapshot s) {
        if (picture == null) return;
        float w = get_width (), h = get_height ();
        double pw = picture.get_intrinsic_width (), ph = picture.get_intrinsic_height ();
        if (pw <= 0 || ph <= 0) { pw = w; ph = h; }
        double scale = double.max (w / pw, h / ph);
        float dw = (float) (pw * scale), dh = (float) (ph * scale);
        var box = Graphene.Rect ().init (0, 0, w, h);
        var corner = Graphene.Size ().init (radius, radius);
        var round = Gsk.RoundedRect ().init (box, corner, corner, corner, corner);
        s.push_rounded_clip (round);
        s.save ();
        s.translate (Graphene.Point ().init ((w - dw) / 2, (h - dh) / 2));
        picture.snapshot (s, dw, dh);
        s.restore ();
        s.pop ();
    }
}
}
