// SPDX-License-Identifier: GPL-3.0-or-later
// Terminal: tabs, each one or more panes split beside or below each other, on VTE (GNOME's terminal widget, the one
// GNOME Terminal and Console use), with the shell's profiles and colour schemes (terminalmodel.vala). A second start
// opens a new tab in the running window, in the folder it was given, or runs the command it was given.
//   crimson-terminal [--dir DIR] [--profile NAME] [--sample [window|profiles|find]] [--screenshot FILE] [--light] [-- CMD ARGS…]
using Utility;

namespace Utility {

// PCRE2's flags, as VTE's regexes take them
private const uint32 PCRE2_CASELESS = 0x00000008;
private const uint32 PCRE2_MULTILINE = 0x00000400;
private const uint32 PCRE2_UTF = 0x00080000;
private const uint32 PCRE2_NO_UTF_CHECK = 0x40000000;
private const string URL_PATTERN = "(https?|ftp|file)://[^\\s<>\"'`]*[^\\s<>\"'`.,;:!?)\\]}]";

private const string SHORTCUTS =
    "Ctrl+Shift+T  New tab\nCtrl+PageUp / PageDown  Previous / next tab\nAlt+1 … 9  Go to a tab\n" +
    "Ctrl+Shift+E  Split right\nCtrl+Shift+O  Split down\nAlt+Shift+arrows  Move between panes\n" +
    "Ctrl+Shift+Z  Maximise or restore the pane\nCtrl+Shift+W  Close the pane (the tab, when it's the last)\n" +
    "Ctrl+Shift+C / Ctrl+Insert  Copy\nCtrl+Shift+V / Shift+Insert  Paste\nCtrl+Shift+A  Select all\nCtrl+Shift+F  Find\n" +
    "Ctrl+,  Profiles and colours\nF1  This list\nCtrl+Shift+K  Clear the scrollback\nShift+PageUp / PageDown  Scroll\n" +
    "Ctrl+= / Ctrl+- / Ctrl+0  Bigger, smaller, normal size\nF11  Full screen\n\n" +
    "Mouse: double-click selects a word, triple-click a line; Ctrl+click opens a link; middle-click pastes the " +
    "selection; hold Shift to select in programs that use the mouse; drag the line between panes to resize them.";

public delegate void Thunk ();

private bool term_css_added;

private void term_css () {
    if (term_css_added) return;
    term_css_added = true;
    var css = new Gtk.CssProvider ();
    css.load_from_string ("""
        .term-tabs > header { padding: 6px 8px 0 8px; border-bottom: none;
            background-image: linear-gradient(to bottom, mix(@backdrop_top, @fg, 0.10), mix(@backdrop_top, @fg, 0.07)); }
        .term-tabs > stack { padding: 8px 12px 16px;
            background-image: linear-gradient(to bottom, mix(@backdrop_top, @fg, 0.07), mix(@backdrop_top, @fg, 0.04) 60%, mix(@backdrop_top, #000000, 0.10));
            box-shadow: inset 0 -1px rgba(0, 0, 0, 0.30); }
        .term-tabs > header tab { padding: 4px 6px 4px 12px; min-height: 26px; }
        .term-tabs > header tab label { font-size: 13px; }
        .term-tabs > header tab button { padding: 2px; min-height: 18px; min-width: 18px; }
        .term-tabs > header .bell { color: @accent_text; }
        .term-tabs > header tab, .term-tabs > header tab:hover { box-shadow: none; }
        .term-tabs > header tab { border-radius: 8px 8px 0 0; }
        .term-tabs > header tab:checked { background-color: mix(@backdrop_top, @fg, 0.03);
            box-shadow: inset 0 -2px @accent, inset 0 1px alpha(@fg, 0.10); }
        .term-tabs > header tab:hover { background-color: @hover; }
        .term-pane { border: 2px solid #000000; border-radius: 12px; background-color: #000000; }
        .term-pane vte-terminal { padding: 10px 14px 8px; }            /* the text clear of the screen's rounded corners */
        .term-pane.active { border-color: alpha(@accent, 0.75); }
        .term-pane.rang { border-color: @accent; }
        .term-glass { border-radius: 10px;
            background-image: linear-gradient(165deg, rgba(255, 255, 255, 0.07), rgba(255, 255, 255, 0.0) 34%),
                radial-gradient(ellipse at center, rgba(0, 0, 0, 0) 70%, rgba(0, 0, 0, 0.14));
            box-shadow: inset 0 0 14px rgba(0, 0, 0, 0.30), inset 0 2px 5px rgba(0, 0, 0, 0.45); }
        .term-pane.phosphor .term-glass {
            background-image: repeating-linear-gradient(to bottom, rgba(0, 0, 0, 0) 0px, rgba(0, 0, 0, 0) 2px, rgba(0, 0, 0, 0.13) 2px, rgba(0, 0, 0, 0.13) 3px),
                linear-gradient(165deg, rgba(255, 255, 255, 0.08), rgba(255, 255, 255, 0.0) 34%),
                radial-gradient(ellipse at center, rgba(92, 255, 138, 0.06), rgba(0, 0, 0, 0) 55%, rgba(0, 0, 0, 0.38));
            box-shadow: inset 0 0 40px rgba(92, 255, 138, 0.10), inset 0 0 14px rgba(0, 0, 0, 0.55), inset 0 2px 5px rgba(0, 0, 0, 0.5); }
        .term-pane.phosphor.amber .term-glass {
            background-image: repeating-linear-gradient(to bottom, rgba(0, 0, 0, 0) 0px, rgba(0, 0, 0, 0) 2px, rgba(0, 0, 0, 0.13) 2px, rgba(0, 0, 0, 0.13) 3px),
                linear-gradient(165deg, rgba(255, 255, 255, 0.08), rgba(255, 255, 255, 0.0) 34%),
                radial-gradient(ellipse at center, rgba(255, 184, 64, 0.07), rgba(0, 0, 0, 0) 55%, rgba(0, 0, 0, 0.38));
            box-shadow: inset 0 0 40px rgba(255, 184, 64, 0.10), inset 0 0 14px rgba(0, 0, 0, 0.55), inset 0 2px 5px rgba(0, 0, 0, 0.5); }
        .high-contrast .term-tabs > header, .high-contrast .term-tabs > stack { background-image: none; box-shadow: none; }
        .high-contrast .term-glass, .high-contrast .term-pane.phosphor .term-glass { background: none; box-shadow: none; }
        .high-contrast .term-pane { border-color: white; }
        .term-find { padding: 6px 10px; border-top: 1px solid @rule; }
        .term-help { font-family: monospace; font-size: 12.5px; }
        .scheme-swatch { border-radius: 4px; min-width: 18px; min-height: 18px; }
        .term-tabs paned > separator { min-width: 10px; min-height: 10px; background: none; }
    """);
    Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
}

private Gdk.RGBA rgba (uint32 c) {
    var r = Gdk.RGBA ();
    r.red = ((c >> 16) & 0xFF) / 255f;
    r.green = ((c >> 8) & 0xFF) / 255f;
    r.blue = (c & 0xFF) / 255f;
    r.alpha = 1;
    return r;
}

/// One terminal: VTE in a scrolled frame, the program it runs, and the profile it was opened with.
public class TermPane : Object {
    public Vte.Terminal term = new Vte.Terminal ();
    public Gtk.Overlay frame = new Gtk.Overlay ();                // the screen: the terminal under its glass
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    public TermProfile profile;
    public Pid pid;
    public bool rang;
    public bool closing;

    public TermPane (TermProfile profile) {
        this.profile = profile;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = term;
        frame.child = scroll;
        frame.overflow = Gtk.Overflow.HIDDEN;
        // the curve of the glass and its sheen, over the text and letting the pointer through
        var glass = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        glass.add_css_class ("term-glass");
        glass.can_target = false;
        frame.add_overlay (glass);
        frame.add_css_class ("term-pane");
        frame.hexpand = true;
        frame.vexpand = true;
        term.allow_hyperlink = true;
        term.pointer_autohide = true;
        // VTE's GTK4 widget needs an application-side file drop target.
        // Paste quoted paths, not commands; a drop must never send Enter.
        var files = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY);
        files.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        files.drop.connect ((value, x, y) => {
            unowned Gdk.FileList? list = (Gdk.FileList?) value.get_boxed ();
            if (list == null || !term.get_input_enabled ()) return false;
            var words = new StringBuilder ();
            foreach (var file in list.get_files ()) {
                var path = file.get_path ();
                if (path == null) path = file.get_uri ();
                // Reject control characters rather than sending terminal keystrokes.
                for (int i = 0; i < path.length; i++)
                    if (((uint8) path[i]) < 32 || path[i] == 127) return false;
                if (words.len > 0) words.append_c (' ');
                words.append (Shell.quote (path));
            }
            if (words.len == 0) return false;
            term.grab_focus ();
            term.paste_text (words.str);
            return true;
        });
        term.add_controller (files);
        try {
            var url = new Vte.Regex.for_match (URL_PATTERN, -1, PCRE2_MULTILINE | PCRE2_UTF | PCRE2_CASELESS);
            int tag = term.match_add_regex (url, 0);
            term.match_set_cursor_name (tag, "pointer");
        } catch (Error e) { }
    }

    /// Its folder: what the shell told VTE (OSC 7), else where its program is.
    public string? cwd () {
        var uri = term.get_current_directory_uri ();
        if (uri != null) {
            try { return Filename.from_uri (uri); } catch (ConvertError e) { }
        }
        if ((int) pid <= 0) return null;
        try { return FileUtils.read_link ("/proc/%d/cwd".printf ((int) pid)); } catch (FileError e) { return null; }
    }

    /// Whether something other than its shell is running in it.
    public bool busy () {
        if ((int) pid <= 0) return false;
        try {
            string stat;
            FileUtils.get_contents ("/proc/%d/stat".printf ((int) pid), out stat);
            return term_busy (stat);
        } catch (FileError e) { return false; }
    }

    public string title () {
        var t = term.get_window_title ();
        if (t != null && t.strip ().length > 0) return t.strip ();
        var d = cwd ();
        if (d != null) return d == Environment.get_home_dir () ? "~" : Path.get_basename (d);
        return profile.name;
    }
}

/// A tab: its panes, the one in use, and the one maximised (if any).
public class TermTab : Object {
    public Gtk.Box root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    public GenericArray<TermPane> panes = new GenericArray<TermPane> ();
    public TermPane active;
    public TermPane? zoomed;
    public Gtk.Label label = new Gtk.Label ("Terminal");
    public Gtk.Label bell = new Gtk.Label ("●");
    public TermTab () {
        root.hexpand = true;
        root.vexpand = true;
        label.ellipsize = Pango.EllipsizeMode.END;
        label.width_chars = 14;
        label.max_width_chars = 24;
        bell.add_css_class ("bell");
        bell.visible = false;
    }
    public bool rang () { foreach (var p in panes) if (p.rang) return true; return false; }
}

public class TermWindow : Gtk.ApplicationWindow {
    private TermSettings settings;
    private Gtk.Notebook tabs = new Gtk.Notebook ();
    private Gtk.Revealer find_bar = new Gtk.Revealer ();
    private Gtk.SearchEntry find_entry = new Gtk.SearchEntry ();
    private Gtk.Label find_note = new Gtk.Label ("");
    private GenericArray<TermTab> all = new GenericArray<TermTab> ();
    private bool light;
    private string accent = Crimson.Theme.DEFAULT_ACCENT;
    private bool sample;
    private bool asked_to_close;

    public TermWindow (Gtk.Application app, bool light, bool sample) {
        Object (application: app, title: "Terminal");
        this.sample = sample;
        set_default_size (940, 600);
        term_css ();
        Crimson.Mode mode;
        Crimson.Theme.from_settings (out mode, out accent);
        this.light = light || (mode == Crimson.Mode.LIGHT && !sample);
        settings = sample ? sample_settings () : TermSettings.load (term_settings_file ());

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        tabs.add_css_class ("term-tabs");
        tabs.scrollable = true;
        tabs.show_border = false;
        tabs.vexpand = true;
        tabs.switch_page.connect ((w, n) => {
            Idle.add (() => { var t = current (); if (t != null) { t.active.rang = false; refresh (t); t.active.term.grab_focus (); } return GLib.Source.REMOVE; });
        });
        tabs.page_reordered.connect (() => reorder ());
        tabs.set_action_widget (end_actions (), Gtk.PackType.END);
        box.append (tabs);
        box.append (find_row ());
        child = box;

        add_actions (app);
        close_request.connect (() => {
            if (asked_to_close || sample) return false;
            int running = 0;
            foreach (var t in all) foreach (var p in t.panes) if (p.busy ()) running++;
            if (running == 0) return false;
            ask.begin ("Close Terminal?", "%d program%s still running here, and will stop.".printf (running, running == 1 ? " is" : "s are"), "Close Terminal", (o, r) => {
                if (ask.end (r)) { asked_to_close = true; close (); }
            });
            return true;
        });
    }

    // ── the window's parts ──

    private Gtk.Widget end_actions () {
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        b.margin_end = 4;
        var plus = new Gtk.Button.from_icon_name ("list-add-symbolic");
        plus.add_css_class ("flat");
        plus.tooltip_text = "New tab (Ctrl+Shift+T)";
        plus.action_name = "win.newtab";
        b.append (plus);
        var more = new Gtk.MenuButton ();
        more.icon_name = "open-menu-symbolic";
        more.has_frame = false;
        more.tooltip_text = "Menu";
        more.menu_model = window_menu ();
        b.append (more);
        return b;
    }

    private Menu window_menu () {
        var m = new Menu ();
        var a = new Menu ();
        a.append ("New tab", "win.newtab");
        var with_menu = new Menu ();
        foreach (var p in settings.profiles)
            with_menu.append (p.name + (p.name == settings.default_name ? " (the default)" : ""), "win.newtab-with('%s')".printf (p.name.replace ("'", "\\'")));
        a.append_submenu ("New tab with", with_menu);
        a.append ("Split right", "win.split-right");
        a.append ("Split down", "win.split-down");
        a.append ("Maximise or restore the pane", "win.zoom-pane");
        a.append ("Close the pane", "win.close-pane");
        a.append ("Close the tab", "win.close-tab");
        m.append_section (null, a);
        var e = new Menu ();
        e.append ("Copy", "win.copy");
        e.append ("Paste", "win.paste");
        e.append ("Select all", "win.select-all");
        e.append ("Find…", "win.find");
        m.append_section (null, e);
        var v = new Menu ();
        v.append ("Bigger", "win.zoom-in");
        v.append ("Smaller", "win.zoom-out");
        v.append ("Normal size", "win.zoom-reset");
        v.append ("Full screen", "win.fullscreen");
        m.append_section (null, v);
        var t = new Menu ();
        t.append ("Clear the scrollback", "win.clear");
        t.append ("Reset the terminal", "win.reset");
        t.append ("Open the folder in Files", "win.files");
        m.append_section (null, t);
        var s = new Menu ();
        s.append ("Profiles and colours…", "win.profiles");
        s.append ("Keyboard shortcuts", "win.help");
        m.append_section (null, s);
        return m;
    }

    private Gtk.Widget find_row () {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        row.add_css_class ("term-find");
        find_entry.placeholder_text = "Find in the scrollback";
        find_entry.hexpand = true;
        find_entry.activate.connect (() => find (false));
        find_entry.search_changed.connect (() => set_search ());
        find_entry.stop_search.connect (() => close_find ());
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if ((k == Gdk.Key.Return || k == Gdk.Key.KP_Enter) && (m & Gdk.ModifierType.SHIFT_MASK) != 0) { find (true); return true; }
            return false;
        });
        find_entry.add_controller (keys);
        row.append (find_entry);
        find_note.add_css_class ("caption");
        row.append (find_note);
        foreach (var spec in new string[] { "go-up-symbolic|Previous (Shift+Enter)|up", "go-down-symbolic|Next (Enter)|down", "window-close-symbolic|Close (Escape)|close" }) {
            var parts = spec.split ("|");
            var b = new Gtk.Button.from_icon_name (parts[0]);
            b.add_css_class ("flat");
            b.tooltip_text = parts[1];
            var what = parts[2];
            b.clicked.connect (() => { if (what == "close") close_find (); else find (what == "up"); });
            row.append (b);
        }
        find_bar.child = row;
        find_bar.reveal_child = false;
        return find_bar;
    }

    private void add_actions (Gtk.Application app) {
        string[,] list = {
            { "newtab", "<Control><Shift>t" }, { "split-right", "<Control><Shift>e" }, { "split-down", "<Control><Shift>o" },
            { "zoom-pane", "<Control><Shift>z" }, { "close-pane", "<Control><Shift>w" }, { "close-tab", "" },
            { "copy", "<Control><Shift>c" }, { "paste", "<Control><Shift>v" }, { "select-all", "<Control><Shift>a" },
            { "find", "<Control><Shift>f" }, { "zoom-in", "<Control>equal" }, { "zoom-out", "<Control>minus" },
            { "zoom-reset", "<Control>0" }, { "fullscreen", "F11" }, { "clear", "<Control><Shift>k" }, { "reset", "" },
            { "files", "" }, { "profiles", "<Control>comma" }, { "help", "F1" }, { "next-tab", "<Control>Page_Down" },
            { "previous-tab", "<Control>Page_Up" }, { "pane-left", "<Alt><Shift>Left" }, { "pane-right", "<Alt><Shift>Right" },
            { "pane-up", "<Alt><Shift>Up" }, { "pane-down", "<Alt><Shift>Down" }
        };
        for (int i = 0; i < list.length[0]; i++) {
            var name = list[i, 0];
            var act = new SimpleAction (name, null);
            act.activate.connect (() => run_action (name));
            add_action (act);
            if (list[i, 1].length > 0) {
                string[] accels = { list[i, 1] };
                if (name == "copy") accels += "<Control>Insert";
                if (name == "zoom-in") accels += "<Control>plus";
                app.set_accels_for_action ("win." + name, accels);
            }
        }
        var with_act = new SimpleAction ("newtab-with", VariantType.STRING);
        with_act.activate.connect ((a, v) => new_tab (null, null, v.get_string ()));
        add_action (with_act);
        for (int n = 1; n <= 9; n++) {
            int at = n - 1;
            var go = new SimpleAction ("tab-%d".printf (n), null);
            go.activate.connect (() => { if (at < tabs.get_n_pages ()) tabs.page = at; });
            add_action (go);
            app.set_accels_for_action ("win.tab-%d".printf (n), { "<Alt>%d".printf (n) });
        }
    }

    private void run_action (string name) {
        var t = current ();
        var p = t != null ? t.active : null;
        switch (name) {
        case "newtab": new_tab (null, null, null); return;
        case "split-right": split (true); return;
        case "split-down": split (false); return;
        case "zoom-pane": if (t != null) toggle_zoom (t); return;
        case "close-pane": if (t != null && p != null) close_pane.begin (t, p, true); return;
        case "close-tab": if (t != null) close_tab.begin (t); return;
        case "copy": if (p != null) p.term.copy_clipboard_format (Vte.Format.TEXT); break;
        case "paste": if (p != null) p.term.paste_clipboard (); break;
        case "select-all": if (p != null) p.term.select_all (); break;
        case "find": find_bar.reveal_child = true; find_entry.grab_focus (); return;
        case "zoom-in": set_zoom (settings.zoom + 1); break;
        case "zoom-out": set_zoom (settings.zoom - 1); break;
        case "zoom-reset": set_zoom (0); break;
        case "fullscreen": if (fullscreened) unfullscreen (); else fullscreen (); break;
        case "clear": if (p != null) { p.term.reset (false, true); p.term.feed_child ("\x0c".data); } break;
        case "reset": if (p != null) { p.term.reset (true, true); p.term.feed_child ("\x0c".data); } break;
        case "files":
            if (p != null) { var d = p.cwd () ?? Environment.get_home_dir (); show_folder (this, d); }
            break;
        case "profiles": new TermProfilesWindow (this, settings).present (); return;
        case "help": help (); return;
        case "next-tab": tabs.page = (tabs.page + 1) % int.max (1, tabs.get_n_pages ()); return;
        case "previous-tab": tabs.page = (tabs.page + tabs.get_n_pages () - 1) % int.max (1, tabs.get_n_pages ()); return;
        case "pane-left": move_focus (-1, 0); return;
        case "pane-right": move_focus (1, 0); return;
        case "pane-up": move_focus (0, -1); return;
        case "pane-down": move_focus (0, 1); return;
        }
        if (p != null) p.term.grab_focus ();
    }

    // ── tabs and panes ──

    public TermTab? current () {
        int n = tabs.page;
        if (n < 0) return null;
        var w = tabs.get_nth_page (n);
        foreach (var t in all) if (t.root == w) return t;
        return null;
    }

    private void reorder () {
        var sorted = new GenericArray<TermTab> ();
        for (int i = 0; i < tabs.get_n_pages (); i++) {
            var w = tabs.get_nth_page (i);
            foreach (var t in all) if (t.root == w) sorted.add (t);
        }
        all = sorted;
    }

    /// A new tab with a profile's shell (or the command given), in the folder given, else where the profile says.
    public void new_tab (string? dir, string[]? command, string? profile_name) {
        var t = new TermTab ();
        var prof = settings.get_or_default (profile_name);
        var cur = current ();
        string? here = cur != null ? cur.active.cwd () : null;
        var p = new_pane (t, prof, term_start_dir (prof, dir, here, Environment.get_home_dir ()), command);
        t.root.append (p.frame);
        t.active = p;
        all.add (t);
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        head.append (t.bell);
        head.append (t.label);
        var x = new Gtk.Button.from_icon_name ("window-close-symbolic");
        x.add_css_class ("flat");
        x.tooltip_text = "Close the tab";
        x.clicked.connect (() => close_tab.begin (t));
        head.append (x);
        int at = tabs.append_page (t.root, head);
        tabs.set_tab_reorderable (t.root, true);
        tabs.show_tabs = true;
        tabs.page = at;
        refresh (t);
        p.term.grab_focus ();
    }

    private TermPane new_pane (TermTab t, TermProfile prof, string dir, string[]? command) {
        var p = new TermPane (prof);
        apply (p);
        t.panes.add (p);
        p.term.window_title_changed.connect (() => refresh (t));
        p.term.current_directory_uri_changed.connect (() => refresh (t));
        p.term.bell.connect (() => ring (t, p));
        p.term.child_exited.connect ((status) => { if (!p.closing) close_pane.begin (t, p, false); });
        var focus = new Gtk.EventControllerFocus ();
        focus.enter.connect (() => { t.active = p; p.rang = false; refresh (t); });
        p.term.add_controller (focus);
        // Ctrl+click opens a link; the right button, the pane's menu
        var click = new Gtk.GestureClick ();
        click.button = 0;
        click.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        click.pressed.connect ((n, x, y) => {
            var state = click.get_current_event_state ();
            uint b = click.get_current_button ();
            if (b == 1 && (state & Gdk.ModifierType.CONTROL_MASK) != 0) {
                string? uri = p.term.check_hyperlink_at (x, y);
                if (uri == null) { int tag; uri = p.term.check_match_at (x, y, out tag); }
                if (uri != null) {
                    open_link (this, uri);
                    click.set_state (Gtk.EventSequenceState.CLAIMED);
                }
            } else if (b == 3 && (state & Gdk.ModifierType.SHIFT_MASK) == 0) {
                t.active = p;
                pane_menu (p, x, y);
                click.set_state (Gtk.EventSequenceState.CLAIMED);
            }
        });
        p.term.add_controller (click);
        spawn (p, dir, command);
        return p;
    }

    private void spawn (TermPane p, string dir, string[]? command) {
        string[] argv = command != null && command.length > 0 ? command : term_argv (p.profile, Environment.get_variable ("SHELL"));
        if (sample) argv = { "/bin/sh", "-c", sample_text () + "exec sleep 600" };
        string[] env = Environ.get ();
        foreach (var k in new string[] { "APPIMAGE", "APPDIR", "ARGV0", "OWD" }) env = Environ.unset_variable (env, k);
        env = Environ.set_variable (env, "TERM", "xterm-256color", true);
        env = Environ.set_variable (env, "COLORTERM", "truecolor", true);
        env = Environ.set_variable (env, "TERM_PROGRAM", "crimson-terminal", true);
        p.term.spawn_async (Vte.PtyFlags.DEFAULT, dir, argv, env, SpawnFlags.SEARCH_PATH, null, -1, null, (term, pid, err) => {
            if (err != null) {
                p.term.feed (("\r\n  %s couldn't be started: %s\r\n").printf (argv[0], err.message).data);
                return;
            }
            p.pid = pid;
        });
    }

    /// A profile's look on a pane: font and size (plus the window's zoom), colours, cursor, scrollback, bell.
    public void apply (TermPane p) {
        var prof = p.profile;
        var font = Pango.FontDescription.from_string ((prof.font_family.strip ().length > 0 ? prof.font_family : DEFAULT_FONTS) + " 12");
        font.set_size ((int) (double.max (5, prof.font_size + settings.zoom) * 0.75 * Pango.SCALE));   // points from pixels
        p.term.set_font (font);
        var s = term_scheme (prof.scheme);
        Gdk.RGBA[] palette = {};
        uint32[] ansi = s.follows_theme ? (light ? TERM_LIGHT : TERM_DARK) : s.ansi;
        foreach (var c in ansi) palette += rgba (c);
        uint32 fg = s.follows_theme ? (light ? 0x1A1A1A : 0xE6E6E6) : s.fg;
        uint32 bg = s.follows_theme ? (light ? 0xFFFFFF : 0x1C1C1F) : s.bg;
        p.term.set_colors (rgba (fg), rgba (bg), palette);
        Gdk.RGBA cursor = Gdk.RGBA ();
        if (s.follows_theme) cursor.parse (accent);
        else cursor = rgba (s.cursor >= 0 ? (uint32) s.cursor : fg);
        p.term.set_color_cursor (cursor);
        // a phosphor scheme's screen: scan lines and the phosphor's glow under the glass
        if (s.phosphor) p.frame.add_css_class ("phosphor"); else p.frame.remove_css_class ("phosphor");
        if (s.name == "Amber Phosphor") p.frame.add_css_class ("amber"); else p.frame.remove_css_class ("amber");
        p.term.cursor_shape = prof.cursor_shape == "Bar" ? Vte.CursorShape.IBEAM : prof.cursor_shape == "Underline" ? Vte.CursorShape.UNDERLINE : Vte.CursorShape.BLOCK;
        p.term.cursor_blink_mode = prof.cursor_blink ? Vte.CursorBlinkMode.ON : Vte.CursorBlinkMode.OFF;
        p.term.scrollback_lines = prof.scrollback;
        p.term.audible_bell = !prof.visual_bell;
        p.term.bold_is_bright = prof.bold_is_bright;
    }

    /// The profiles changed (the profiles window): every pane takes its profile's new look.
    public void profiles_changed () {
        settings.save (term_settings_file ());
        foreach (var t in all) foreach (var p in t.panes) {
            var now = settings.find (p.profile.name);
            if (now != null) p.profile = now;
            apply (p);
        }
        tabs.set_action_widget (end_actions (), Gtk.PackType.END);     // the "New tab with" menu, again
    }

    private void set_zoom (double z) {
        settings.zoom = double.max (-8, double.min (24, z));
        if (!sample) settings.save (term_settings_file ());
        foreach (var t in all) foreach (var p in t.panes) apply (p);
    }

    private void ring (TermTab t, TermPane p) {
        if (p.profile.visual_bell) {
            p.frame.add_css_class ("rang");
            Timeout.add (180, () => { p.frame.remove_css_class ("rang"); return GLib.Source.REMOVE; });
        }
        if (current () != t || !is_active || t.active != p) { p.rang = true; refresh (t); }
    }

    /// A tab's label (the active pane's title) and bell mark, the panes' frames, and the window's title.
    private void refresh (TermTab t) {
        t.label.label = t.active.title ();
        t.bell.visible = t.rang ();
        foreach (var p in t.panes) {
            if (p == t.active && t.panes.length > 1) p.frame.add_css_class ("active"); else p.frame.remove_css_class ("active");
        }
        if (current () == t) title = t.label.label + " — Terminal";
    }

    /// The active pane split in two: the new one beside it (right) or below it, in the same folder.
    private void split (bool side) {
        var t = current ();
        if (t == null) return;
        if (t.zoomed != null) toggle_zoom (t);
        var old = t.active;
        var parent = old.frame.get_parent ();
        var dir = old.cwd () ?? Environment.get_home_dir ();
        var q = new_pane (t, old.profile, dir, null);
        var paned = new Gtk.Paned (side ? Gtk.Orientation.HORIZONTAL : Gtk.Orientation.VERTICAL);
        paned.resize_start_child = true;
        paned.resize_end_child = true;
        paned.shrink_start_child = false;
        paned.shrink_end_child = false;
        int size = side ? old.frame.get_width () : old.frame.get_height ();
        replace (parent, old.frame, paned);
        paned.start_child = old.frame;
        paned.end_child = q.frame;
        if (size > 0) paned.position = size / 2;
        t.active = q;
        refresh (t);
        q.term.grab_focus ();
    }

    /// Puts `by` where `w` was, in a tab's box or a split.
    private static void replace (Gtk.Widget? parent, Gtk.Widget w, Gtk.Widget by) {
        if (parent is Gtk.Paned) {
            var pp = (Gtk.Paned) parent;
            if (pp.start_child == w) { pp.start_child = null; pp.start_child = by; }
            else { pp.end_child = null; pp.end_child = by; }
        } else if (parent is Gtk.Box) {
            var b = (Gtk.Box) parent;
            b.remove (w);
            b.append (by);
        }
    }

    private async void close_pane (TermTab t, TermPane p, bool asked) {
        if (p.closing) return;
        if (asked && p.busy () && !sample) {
            if (!(yield ask ("Close this pane?", "A program is still running in it, and will stop.", "Close the pane"))) return;
        }
        p.closing = true;
        if (t.zoomed != null) toggle_zoom (t);
        t.panes.remove (p);
        if (t.panes.length == 0) { remove_tab (t); return; }
        var parent = p.frame.get_parent ();
        if (parent is Gtk.Paned) {
            var paned = (Gtk.Paned) parent;
            var other = paned.start_child == p.frame ? paned.end_child : paned.start_child;
            paned.start_child = null;
            paned.end_child = null;
            replace (paned.get_parent (), paned, other);
        }
        if (t.active == p) t.active = t.panes[t.panes.length - 1];
        refresh (t);
        t.active.term.grab_focus ();
        if ((int) p.pid > 0) Posix.kill ((Posix.pid_t) (int) p.pid, Posix.Signal.HUP);
    }

    private async void close_tab (TermTab t) {
        int running = 0;
        foreach (var p in t.panes) if (p.busy ()) running++;
        if (running > 0 && !sample) {
            if (!(yield ask ("Close this tab?", "%d program%s still running in it, and will stop.".printf (running, running == 1 ? " is" : "s are"), "Close the tab"))) return;
        }
        foreach (var p in t.panes) {
            p.closing = true;
            if ((int) p.pid > 0) Posix.kill ((Posix.pid_t) (int) p.pid, Posix.Signal.HUP);
        }
        remove_tab (t);
    }

    private void remove_tab (TermTab t) {
        int n = tabs.page_num (t.root);
        if (n >= 0) tabs.remove_page (n);
        all.remove (t);
        if (all.length == 0) { asked_to_close = true; close (); }
    }

    /// One pane fills its tab, or all are shown again: the panes beside it, all the way up, hidden or shown.
    private void toggle_zoom (TermTab t) {
        if (t.panes.length < 2) return;
        bool zoom = t.zoomed == null;
        Gtk.Widget w = zoom ? t.active.frame : t.zoomed.frame;
        var parent = w.get_parent ();
        while (parent is Gtk.Paned) {
            var pp = (Gtk.Paned) parent;
            var other = pp.start_child == w ? pp.end_child : pp.start_child;
            if (other != null) other.visible = !zoom;
            w = pp;
            parent = pp.get_parent ();
        }
        t.zoomed = zoom ? t.active : null;
        t.active.term.grab_focus ();
    }

    /// To the pane beside the active one (Alt+Shift+arrows): the nearest whose middle lies that way.
    private void move_focus (int dx, int dy) {
        var t = current ();
        if (t == null || t.panes.length < 2) return;
        Graphene.Rect from;
        if (!t.active.frame.compute_bounds (t.root, out from)) return;
        float fx = from.origin.x + from.size.width / 2, fy = from.origin.y + from.size.height / 2;
        TermPane? best = null;
        float best_d = float.MAX;
        foreach (var p in t.panes) {
            if (p == t.active || !p.frame.get_mapped ()) continue;
            Graphene.Rect r;
            if (!p.frame.compute_bounds (t.root, out r)) continue;
            float x = r.origin.x + r.size.width / 2 - fx, y = r.origin.y + r.size.height / 2 - fy;
            if ((dx != 0 && x * dx <= 0) || (dy != 0 && y * dy <= 0)) continue;
            float d = x * x + y * y;
            if (d < best_d) { best_d = d; best = p; }
        }
        if (best != null) best.term.grab_focus ();
    }

    private void pane_menu (TermPane p, double x, double y) {
        var m = new Menu ();
        var a = new Menu ();
        a.append ("Copy", "win.copy");
        a.append ("Paste", "win.paste");
        a.append ("Select all", "win.select-all");
        m.append_section (null, a);
        var b = new Menu ();
        b.append ("Split right", "win.split-right");
        b.append ("Split down", "win.split-down");
        b.append ("Close the pane", "win.close-pane");
        m.append_section (null, b);
        var c = new Menu ();
        c.append ("Open the folder in Files", "win.files");
        m.append_section (null, c);
        var pop = new Gtk.PopoverMenu.from_model (m);
        pop.set_parent (p.term);
        pop.has_arrow = false;
        Gdk.Rectangle at = { (int) x, (int) y, 1, 1 };
        pop.pointing_to = at;
        pop.closed.connect (() => Idle.add (() => { pop.unparent (); return GLib.Source.REMOVE; }));
        pop.popup ();
    }

    // ── find ──

    private void set_search () {
        var t = current ();
        if (t == null) return;
        var text = find_entry.text;
        find_note.label = "";
        if (text.length == 0) { t.active.term.search_set_regex (null, 0); return; }
        try {
            var re = new Vte.Regex.for_search (Regex.escape_string (text), -1, PCRE2_CASELESS | PCRE2_MULTILINE | PCRE2_UTF | PCRE2_NO_UTF_CHECK);
            t.active.term.search_set_regex (re, 0);
            t.active.term.search_set_wrap_around (true);
        } catch (Error e) { find_note.label = e.message; }
    }

    private void find (bool backwards) {
        var t = current ();
        if (t == null) return;
        set_search ();
        bool found = backwards ? t.active.term.search_find_previous () : t.active.term.search_find_next ();
        find_note.label = found || find_entry.text.length == 0 ? "" : "Not found";
    }

    private void close_find () {
        find_bar.reveal_child = false;
        var t = current ();
        if (t != null) { t.active.term.search_set_regex (null, 0); t.active.term.grab_focus (); }
    }

    // ── asking ──

    private async bool ask (string question, string detail, string action) {
        return (yield Crimson.ask (this, question, detail, { "Cancel", action }, 0, 1, true)) == 1;
    }

    private void help () {
        var w = new Gtk.Window ();
        w.transient_for = this;
        w.modal = true;
        w.title = "Keyboard shortcuts";
        var b = body ();
        var l = new Gtk.Label (SHORTCUTS);
        l.add_css_class ("term-help");
        l.xalign = 0;
        l.wrap = true;
        l.max_width_chars = 70;
        l.selectable = true;
        b.append (l);
        var ok = Crimson.pill ("Close", true);
        ok.halign = Gtk.Align.END;
        ok.margin_top = 14;
        ok.clicked.connect (() => w.close ());
        b.append (ok);
        w.child = b;
        w.present ();
    }

    // ── the sample: what CI draws ──

    private static TermSettings sample_settings () {
        var s = new TermSettings ();
        s.profiles.add (new TermProfile ());
        var srv = new TermProfile ();
        srv.name = "Server";
        srv.scheme = "Solarized Dark";
        srv.command = "ssh admin@branch-office";
        s.profiles.add (srv);
        return s;
    }

    private static string sample_text () {
        return "printf '\\033]0;~/projects/planner\\007\\033[1;32mcomrade@crimson\\033[0m:\\033[1;34m~/projects/planner\\033[0m$ ls\\n" +
            "\\033[1;34mdata\\033[0m  \\033[1;34msrc\\033[0m  \\033[1;34mtest\\033[0m  meson.build  README.md  \\033[1;32mbuild.sh\\033[0m\\n" +
            "\\033[1;32mcomrade@crimson\\033[0m:\\033[1;34m~/projects/planner\\033[0m$ git status --short\\n" +
            " \\033[31mM\\033[0m src/plan.vala\\n \\033[31mM\\033[0m src/targets.vala\\n\\033[31m??\\033[0m test/balance.vala\\n" +
            "\\033[1;32mcomrade@crimson\\033[0m:\\033[1;34m~/projects/planner\\033[0m$ meson test -C build\\n" +
            "1/3 targets        \\033[32mOK\\033[0m   0.04s\\n2/3 balance        \\033[32mOK\\033[0m   0.11s\\n3/3 inputs         \\033[32mOK\\033[0m   0.02s\\n\\n" +
            "Ok:                 3\\nFail:               0\\n" +
            "\\033[1;32mcomrade@crimson\\033[0m:\\033[1;34m~/projects/planner\\033[0m$ '; ";
    }

    public void show_sample (string which) {
        new_tab (Environment.get_home_dir (), null, null);
        new_tab (Environment.get_home_dir (), null, null);
        split (true);
        if (which == "find") Timeout.add (600, () => { run_action ("find"); find_entry.text = "OK"; find (false); return GLib.Source.REMOVE; });
    }
}

/// Profiles and colours: each profile's font, colours, cursor, what it starts and where, its scrollback and bell;
/// changes take effect at once in every pane that uses the profile.
public class TermProfilesWindow : Gtk.Window {
    private TermWindow? owner;
    private TermSettings settings;
    private TermProfile prof;
    private Gtk.DropDown which = new Gtk.DropDown.from_strings ({});
    private Gtk.Box form = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private bool filling;

    public TermProfilesWindow (TermWindow? owner, TermSettings settings) {
        this.owner = owner;
        this.settings = settings;
        if (owner != null) transient_for = owner;
        title = "Profiles and colours";
        set_default_size (620, 640);
        prof = settings.default_profile;
        var b = body ();
        Gtk.Box actions;
        b.append (Crimson.app_header (picture ("terminal"), "Profiles and colours", "What each new tab or pane looks like and starts", out actions));
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        top.margin_top = 12;
        which.width_request = 220;
        which.notify["selected"].connect (() => {
            if (filling) return;
            var i = (int) which.selected;
            if (i >= 0 && i < settings.profiles.length) { prof = settings.profiles[i]; fill (); }
        });
        top.append (which);
        foreach (var spec in new string[] { "New", "Copy", "Delete", "Make it the default" }) {
            var bt = Crimson.pill (spec);
            var what = spec;
            bt.clicked.connect (() => profile_action (what));
            top.append (bt);
        }
        b.append (top);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.vexpand = true;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        form.margin_top = 14;
        scroll.child = form;
        b.append (scroll);
        child = b;
        fill ();
    }

    private void profile_action (string what) {
        if (what == "New") { var p = new TermProfile (); p.name = settings.unique_name ("Profile"); settings.profiles.add (p); prof = p; }
        else if (what == "Copy") { var p = prof.copy_as (settings.unique_name (prof.name)); settings.profiles.add (p); prof = p; }
        else if (what == "Delete") {
            if (settings.profiles.length <= 1) return;
            settings.profiles.remove (prof);
            if (settings.default_name == prof.name) settings.default_name = settings.profiles[0].name;
            prof = settings.default_profile;
        } else settings.default_name = prof.name;
        changed ();
        fill ();
    }

    private void changed () {
        if (filling) return;
        if (owner != null) owner.profiles_changed (); else settings.save (term_settings_file ());
    }

    private void fill () {
        filling = true;
        string[] names = {};
        uint sel = 0;
        for (int i = 0; i < settings.profiles.length; i++) {
            var p = settings.profiles[i];
            names += p.name + (p.name == settings.default_name ? " (the default)" : "");
            if (p == prof) sel = i;
        }
        which.model = new Gtk.StringList (names);
        which.selected = sel;
        for (var c = form.get_first_child (); c != null; c = form.get_first_child ()) form.remove (c);

        form.append (Crimson.kicker ("Profile"));
        var name = new Gtk.Entry ();
        name.text = prof.name;
        name.width_chars = 24;
        name.changed.connect (() => {
            var n = name.text.strip ();
            if (n.length == 0 || (settings.find (n) != null && settings.find (n) != prof)) return;
            if (settings.default_name == prof.name) settings.default_name = n;
            prof.name = n;
            changed ();
        });
        form.append (form_row ("Name", name));

        form.append (Crimson.kicker ("Text"));
        var font = new Gtk.FontDialogButton (new Gtk.FontDialog ());
        font.level = Gtk.FontLevel.FAMILY;
        font.font_desc = Pango.FontDescription.from_string (prof.font_family.length > 0 ? prof.font_family : "DejaVu Sans Mono");
        font.notify["font-desc"].connect (() => { if (font.font_desc != null && !filling) { prof.font_family = font.font_desc.get_family () ?? ""; changed (); } });
        var font_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        font_row.append (font);
        var reset_font = Crimson.pill ("The usual");
        reset_font.tooltip_text = DEFAULT_FONTS;
        reset_font.clicked.connect (() => { prof.font_family = ""; changed (); fill (); });
        font_row.append (reset_font);
        form.append (form_row ("Font", font_row));
        var size = new Gtk.SpinButton.with_range (6, 72, 1);
        size.value = prof.font_size;
        size.value_changed.connect (() => { prof.font_size = size.value; changed (); });
        form.append (form_row ("Size", size));
        var bold = new Gtk.Switch ();
        bold.active = prof.bold_is_bright;
        bold.notify["active"].connect (() => { prof.bold_is_bright = bold.active; changed (); });
        form.append (form_row ("Bright bold", bold));

        form.append (Crimson.kicker ("Colours"));
        var all = term_schemes ();
        string[] scheme_names = {};
        uint s_at = 0;
        for (int i = 0; i < all.length; i++) {
            scheme_names += all[i].name == "Crimson Banner" ? "Crimson Banner (follows the theme)" : all[i].name;
            if (all[i].name == term_scheme (prof.scheme).name) s_at = i;
        }
        var scheme = choice (scheme_names, 260);
        scheme.selected = s_at;
        scheme.notify["selected"].connect (() => { prof.scheme = all[(int) scheme.selected].name; changed (); fill (); });
        form.append (form_row ("Scheme", scheme));
        form.append (form_row ("", swatches (term_scheme (prof.scheme))));

        form.append (Crimson.kicker ("Cursor"));
        string[] shapes = { "Block", "Underline", "Bar" };
        var shape = choice (shapes, 160);
        shape.selected = prof.cursor_shape == "Bar" ? 2 : prof.cursor_shape == "Underline" ? 1 : 0;
        shape.notify["selected"].connect (() => { prof.cursor_shape = shapes[shape.selected]; changed (); });
        form.append (form_row ("Shape", shape));
        var blink = new Gtk.Switch ();
        blink.active = prof.cursor_blink;
        blink.notify["active"].connect (() => { prof.cursor_blink = blink.active; changed (); });
        form.append (form_row ("Blinks", blink));

        form.append (Crimson.kicker ("Starting"));
        var cmd = new Gtk.Entry ();
        cmd.text = prof.command;
        cmd.placeholder_text = "Your shell (%s)".printf (Path.get_basename (Environment.get_variable ("SHELL") ?? "sh"));
        cmd.width_chars = 32;
        cmd.changed.connect (() => { prof.command = cmd.text; changed (); });
        form.append (form_row ("Command", cmd));
        string[] places = { "The folder of the tab it's opened from", "Home", "A folder of its own" };
        var start = choice (places, 300);
        start.selected = prof.start_in == "Home" ? 1 : prof.start_in == "Custom" ? 2 : 0;
        start.notify["selected"].connect (() => { prof.start_in = start.selected == 1 ? "Home" : start.selected == 2 ? "Custom" : "Current"; changed (); fill (); });
        form.append (form_row ("Opens in", start));
        if (prof.start_in == "Custom") {
            var dir_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            var dir = new Gtk.Entry ();
            dir.text = prof.custom_dir;
            dir.width_chars = 26;
            dir.changed.connect (() => { prof.custom_dir = dir.text; changed (); });
            dir_row.append (dir);
            var pick = Crimson.pill ("Choose…");
            pick.clicked.connect (() => {
                var d = new Gtk.FileDialog ();
                d.title = "The folder it opens in";
                d.select_folder.begin (this, null, (o, r) => {
                    try { var f = d.select_folder.end (r); if (f != null && f.get_path () != null) dir.text = f.get_path (); } catch (Error e) { }
                });
            });
            dir_row.append (pick);
            form.append (form_row ("Folder", dir_row));
        }

        form.append (Crimson.kicker ("Scrollback and bell"));
        var lines = new Gtk.SpinButton.with_range (0, 1000000, 1000);
        lines.value = prof.scrollback;
        lines.value_changed.connect (() => { prof.scrollback = (int) lines.value; changed (); });
        form.append (form_row ("Lines kept", lines));
        var bell = new Gtk.Switch ();
        bell.active = prof.visual_bell;
        bell.notify["active"].connect (() => { prof.visual_bell = bell.active; changed (); });
        form.append (form_row ("Bell flashes", bell));
        filling = false;
    }

    /// The scheme's 16 colours on its background, with a line of its text.
    private Gtk.Widget swatches (TermScheme s) {
        bool light = false;
        Crimson.Mode mode;
        string accent;
        Crimson.Theme.from_settings (out mode, out accent);
        light = mode == Crimson.Mode.LIGHT;
        uint32[] ansi = s.follows_theme ? (light ? TERM_LIGHT : TERM_DARK) : s.ansi;
        uint32 bg = s.follows_theme ? (light ? 0xFFFFFF : 0x1C1C1F) : s.bg;
        uint32 fg = s.follows_theme ? (light ? 0x1A1A1A : 0xE6E6E6) : s.fg;
        var area = new Gtk.DrawingArea ();
        area.content_width = 360;
        area.content_height = 64;
        area.set_draw_func ((a, cr, w, h) => {
            Gdk.cairo_set_source_rgba (cr, rgba (bg));
            cr.rectangle (0, 0, w, h);
            cr.fill ();
            for (int i = 0; i < 16; i++) {
                Gdk.cairo_set_source_rgba (cr, rgba (ansi[i]));
                cr.rectangle (8 + (i % 8) * 22, 8 + (i / 8) * 22, 18, 18);
                cr.fill ();
            }
            Gdk.cairo_set_source_rgba (cr, rgba (fg));
            var layout = a.create_pango_layout ("comrade@crimson:~$ ls");
            layout.set_font_description (Pango.FontDescription.from_string ("monospace 10"));
            cr.move_to (196, 22);
            Pango.cairo_show_layout (cr, layout);
        });
        var frame = new Gtk.Frame (null);
        frame.child = area;
        return frame;
    }
}

}

int main (string[] args) {
    var a = TermArgs.parse (args);
    bool sample = a.sample != null || a.shot != null;
    var app = new Gtk.Application ("org.redstaros.Terminal", sample ? ApplicationFlags.NON_UNIQUE : ApplicationFlags.HANDLES_COMMAND_LINE);
    TermWindow? win = null;
    Gtk.Window? shown = null;
    bool themed = false;
    Utility.Thunk theme = () => {
        if (!themed) { if (a.light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply (); themed = true; }
    };
    app.activate.connect (() => {
        theme ();
        if (shown != null) { shown.present (); return; }
        if (a.sample == "profiles") {
            var settings = new TermSettings ();
            settings.profiles.add (new TermProfile ());
            var srv = new TermProfile ();
            srv.name = "Server"; srv.scheme = "Solarized Dark"; srv.command = "ssh admin@branch-office";
            settings.profiles.add (srv);
            var pw = new TermProfilesWindow (null, settings);
            pw.application = app;
            shown = pw;
        } else {
            win = new TermWindow (app, a.light, sample);
            shown = win;
            if (sample) win.show_sample (a.sample ?? "window");
            else win.new_tab (a.dir, a.command.length > 0 ? a.command : null, a.profile);
        }
        shown.present ();
        if (a.shot != null) Timeout.add (2500, () => { Crimson.save_screenshot (shown, a.shot); app.quit (); return GLib.Source.REMOVE; });
    });
    // another start while it's open: a new tab in the running window
    app.command_line.connect ((cl) => {
        var x = TermArgs.parse (cl.get_arguments ());
        theme ();
        if (win == null) {
            win = new TermWindow (app, a.light, false);
            shown = win;
        }
        string? dir = x.dir;
        if (dir == null && x.command.length > 0) dir = cl.get_cwd ();
        win.new_tab (dir, x.command.length > 0 ? x.command : null, x.profile);
        win.present ();
        return 0;
    });
    if (sample) { string[] only = { args[0] }; return app.run (only); }
    return app.run (args);
}
