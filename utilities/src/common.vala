// SPDX-License-Identifier: GPL-3.0-or-later
// What the utilities share: starting as a GTK application on Crimson Banner's theme, their header with the app's
// picture, CI's screenshots, running a recording program, and asking the shell to open things.
//   PROGRAM [--sample] [--screenshot FILE] [--light] [FILE…]
//   --sample           an example state (screenshots; nothing saved where it would be kept)
//   --screenshot FILE  draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   --light            light, whatever the desktop says
//   FILE               for the ones that open files (Image Viewer): open it, in the running window if there is one
namespace Utility {

public interface LocationOpener : Object {
    public abstract void open_location (File location);
}

public delegate Gtk.Window Build (Gtk.Application app, bool sample);
private delegate Gtk.Window Made ();

/// A window that opens files given on the command line, or passed on from a second start.
public interface Opener : Object {
    public abstract void open_path (string path);
}

/// A window that takes every file it's opened with (Video: a playlist), not only the first.
public interface ManyOpener : Object {
    public abstract void open_paths (string[] paths);
}

/// Runs one of the utilities: once per person (a second start brings the window forward, with its files), unless
/// it's a sample.
public int run (string app_id, string[] args, owned Build build) {
    bool light = false, sample = false;
    string? shot = null;
    string[] pass = { args[0] };
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--light") light = true;
        else if (args[i] == "--sample") sample = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (!args[i].has_prefix ("--")) pass += args[i];
    }
    var flags = ApplicationFlags.HANDLES_OPEN;
    if (sample || shot != null) flags |= ApplicationFlags.NON_UNIQUE;
    var app = new Gtk.Application (app_id, flags);
    Gtk.Window? made = null;
    Made window = () => {
        var existing = app.get_active_window ();
        if (existing != null) return existing;
        if (made != null) return made;
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        add_css ();
        made = build (app, sample);
        if (shot != null) Timeout.add (2000, () => { Crimson.save_screenshot (made, shot); app.quit (); return GLib.Source.REMOVE; });
        return made;
    };
    app.activate.connect (() => window ().present ());
    app.open.connect ((files, hint) => {
        var w = window ();
        // A modal chart or other child may be active; send files to the document window.
        if (!(w is Opener) && !(w is ManyOpener) && !(w is LocationOpener) && made != null) w = made;
        w.present ();
        if (w is LocationOpener && files.length > 0) ((LocationOpener) w).open_location (files[0]);
        else if (w is ManyOpener) {
            string[] paths = {};
            foreach (var f in files) if (f.get_path () != null) paths += f.get_path ();
            if (paths.length > 0) ((ManyOpener) w).open_paths (paths);
        } else if (files.length > 0 && files[0].get_path () != null && w is Opener) ((Opener) w).open_path (files[0].get_path ());
    });
    return app.run (pass);
}

/// The app's picture, built in (the shell's own app pictures).
public Gdk.Paintable? picture (string id) {
    // GDK ends the program over a missing resource rather than throwing, so look first (an app without a picture)
    var path = "/org/redstaros/utilities/%s.png".printf (id);
    try {
        size_t size;
        uint32 flags;
        if (!resources_get_info (path, ResourceLookupFlags.NONE, out size, out flags)) return null;
        return Gdk.Texture.from_resource (path);
    } catch (Error e) { return null; }
}

/// The header at the top: picture, name, and the app's own actions on the right.
public Gtk.Box header (string id, string name, out Gtk.Box actions) {
    var h = Crimson.app_header (picture (id), name, null, out actions);
    h.margin_bottom = 14;
    return h;
}

/// The window's content, with the deck's margins.
public Gtk.Box body () {
    var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    b.margin_start = 18; b.margin_end = 18; b.margin_top = 16; b.margin_bottom = 18;
    return b;
}

/// A form row: its label in a column of 110, then the control.
public Gtk.Box form_row (string label, Gtk.Widget control) {
    var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    var l = new Gtk.Label (label);
    l.xalign = 0;
    l.width_request = 110;
    r.append (l);
    control.halign = Gtk.Align.START;
    r.append (control);
    return r;
}

/// A drop-down of fixed words.
public Gtk.DropDown choice (string[] words, int width = 200) {
    var d = new Gtk.DropDown.from_strings (words);
    d.width_request = width;
    return d;
}

/// One of the deck's raised keys (DESIGN.md, "Deck keys"), in sentence case; accent: the main one.
public Gtk.Button raised_key (string label, bool accent = false) {
    var b = new Gtk.Button.with_label (label);
    b.add_css_class ("raised-key");
    b.add_css_class ("word-key");
    if (accent) b.add_css_class ("accent");
    return b;
}

/// A status line under the controls.
public Gtk.Label status_line () {
    var l = new Gtk.Label ("");
    l.add_css_class ("caption");
    l.xalign = 0;
    l.wrap = true;
    // it takes no room while it has nothing to say
    l.visible = false;
    l.notify["label"].connect ((obj, spec) => { var me = (Gtk.Label) obj; me.visible = me.label != ""; });
    return l;
}

/// The theme and the utilities' shared look, for a program that makes its own Gtk.Application (Messenger).
public void prepare_look (bool light) {
    if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
    add_css ();
}

private bool css_added;

private void add_css () {
    if (css_added) return;
    css_added = true;
    var css = new Gtk.CssProvider ();
    css.load_from_string ("""
        /* The skeuomorphic deck, for the apps restyled one by one (DESIGN.md, "Deck keys"): Calculator, Clock and
           Voice Memos. Raised keys lit from above sit in a sunk tray and press in while held; a key that stays down
           while something runs (Record, Play) is .latched. The keys are made of the theme's own backdrop, so they
           follow dark and light. The display is the LCD under glass; the paper till roll keeps its colours in both
           themes, as Notes' paper does. High contrast flattens all of it. */
        .raised-key { border: none; padding: 7px 18px;
            background-color: mix(@backdrop_top, @fg, 0.04);
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.03) 55%, rgba(0, 0, 0, 0.10));
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 2px rgba(0, 0, 0, 0.32),
                0 3px 6px rgba(0, 0, 0, 0.22);
            color: @fg; text-shadow: 0 1px alpha(@backdrop_top, 0.7); transition: none; }
        .raised-key:hover { background-color: mix(@backdrop_top, @fg, 0.04);
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.22), rgba(255, 255, 255, 0.07) 55%, rgba(0, 0, 0, 0.06)); }
        .raised-key:active, .raised-key.latched { background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.14), rgba(0, 0, 0, 0.04));
            box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 1px alpha(@fg, 0.08);
            transform: translateY(1px); }
        .raised-key:disabled { opacity: 0.45; }
        .raised-key.fn { background-color: mix(@backdrop_top, @fg, 0.10); }
        .raised-key.accent { background-color: @accent; color: #FFFFFF; text-shadow: 0 -1px rgba(0, 0, 0, 0.45);
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.30), rgba(255, 255, 255, 0.04) 55%, rgba(0, 0, 0, 0.22));
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.40), 0 0 0 1px shade(@accent, 0.45), 0 2px shade(@accent, 0.45),
                0 3px 8px alpha(@accent, 0.40); }
        .raised-key.accent:hover { background-color: shade(@accent, 1.08); }
        .raised-key.accent:active, .raised-key.accent.latched { background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.22), rgba(0, 0, 0, 0.05));
            box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.45), 0 0 0 1px shade(@accent, 0.45), 0 0 10px alpha(@accent, 0.55); }
        .key-tray { padding: 8px; border-radius: 14px; background-color: alpha(@fg, 0.035);
            box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.07); }
        .lcd-glass { border: none; border-radius: 10px; padding: 12px 16px 10px;
            background-color: #0C0C0E;
            background-image: linear-gradient(170deg, rgba(255, 255, 255, 0.08), rgba(255, 255, 255, 0.0) 42%),
                linear-gradient(to bottom, #0A0A0C, #131317);
            box-shadow: inset 0 3px 8px rgba(0, 0, 0, 0.95), inset 0 0 0 1px #000000, 0 1px alpha(@fg, 0.10); }
        .lcd-glass .lcd-digits { text-shadow: 0 0 10px rgba(240, 32, 40, 0.70), 0 0 2px rgba(240, 32, 40, 0.5); }
        .lcd-glass .lcd-digits.huge { font-size: 54px; }
        .lit-pill { background-color: mix(@backdrop_top, @fg, 0.04); border-color: transparent;
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(0, 0, 0, 0.08));
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 2px rgba(0, 0, 0, 0.28); }
        .lit-pill.on { color: @accent_text; background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.18), rgba(0, 0, 0, 0.05));
            box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), inset 0 0 0 1px alpha(@accent, 0.70), 0 0 8px alpha(@accent, 0.35); }
        list.till-roll { border-radius: 3px; background-color: #FBF8EF; color: #2A2823;
            background-image: linear-gradient(to bottom, rgba(70, 50, 20, 0.12), rgba(70, 50, 20, 0) 10px);
            box-shadow: 0 1px 1px rgba(0, 0, 0, 0.25), 0 3px 8px rgba(0, 0, 0, 0.20); }
        list.till-roll > row { padding: 2px 4px; border-bottom: 1px dashed rgba(70, 60, 40, 0.30); background: none; }
        list.till-roll > row:hover { background-color: rgba(70, 50, 20, 0.06); }
        list.till-roll > row:selected { background-color: rgba(70, 50, 20, 0.10); box-shadow: inset 3px 0 @accent; }
        list.till-roll label { color: #2A2823; font-family: "DejaVu Sans Mono", "Liberation Mono", monospace; }
        list.till-roll label.dim-label, list.till-roll label.muted { color: #6B6350; opacity: 1; }
        /* A whole window on the deck (DESIGN.md, "Deck keys"), for the apps restyled after the first: mark the window
           .deck-look and its pills become raised keys (.accent the glossy one, .on pressed in with an accent edge),
           .deck-seg a sunk tray of keys, .deck-sunk a well, .deck-raised a raised panel and .deck-dome a glossy
           round (avatars, badges, lamps). Made of the theme's own backdrop, so it follows dark and light. */
        window.deck-look button.pill, window.deck-look menubutton.pill > button, window.deck-look .deck-seg > button, window.deck-look button.deck-key {
            border: none; color: @fg; text-shadow: 0 1px alpha(@backdrop_top, 0.7); transition: none;
            background-color: mix(@backdrop_top, @fg, 0.04);
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.03) 55%, rgba(0, 0, 0, 0.10));
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 2px rgba(0, 0, 0, 0.32), 0 3px 6px rgba(0, 0, 0, 0.22); }
        window.deck-look button.pill:hover, window.deck-look menubutton.pill > button:hover, window.deck-look .deck-seg > button:hover, window.deck-look button.deck-key:hover {
            background-color: mix(@backdrop_top, @fg, 0.04);
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.22), rgba(255, 255, 255, 0.07) 55%, rgba(0, 0, 0, 0.06)); }
        window.deck-look button.pill:active, window.deck-look .deck-seg > button:active, window.deck-look button.deck-key:active {
            background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.14), rgba(0, 0, 0, 0.04));
            box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 1px alpha(@fg, 0.08); transform: translateY(1px); }
        window.deck-look button.pill.on, window.deck-look .deck-seg > button.on, window.deck-look button.deck-key:checked, window.deck-look button.deck-key.on {
            color: @accent_text; background-color: mix(@backdrop_top, @fg, 0.04);
            background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.18), rgba(0, 0, 0, 0.05));
            box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), inset 0 0 0 1px alpha(@accent, 0.70), 0 0 8px alpha(@accent, 0.30); }
        window.deck-look button.pill.accent, window.deck-look button.deck-key.accent { background-color: @accent; color: #FFFFFF; text-shadow: 0 -1px rgba(0, 0, 0, 0.45);
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.30), rgba(255, 255, 255, 0.04) 55%, rgba(0, 0, 0, 0.22));
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.40), 0 0 0 1px shade(@accent, 0.45), 0 2px shade(@accent, 0.45), 0 3px 8px alpha(@accent, 0.40); }
        window.deck-look button.pill.accent:hover, window.deck-look button.deck-key.accent:hover { background-color: shade(@accent, 1.08); }
        window.deck-look button.pill.accent:active, window.deck-look button.deck-key.accent:active { background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.22), rgba(0, 0, 0, 0.05));
            box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.45), 0 0 0 1px shade(@accent, 0.45), 0 0 10px alpha(@accent, 0.55); }
        window.deck-look button.pill:disabled, window.deck-look button.deck-key:disabled { opacity: 0.45; }
        window.deck-look .deck-seg { padding: 4px; border-radius: 999px; border: none; background-color: alpha(@fg, 0.035);
            box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.07); }
        window.deck-look .deck-seg > button { border-radius: 999px; margin: 0 1px; }
        window.deck-look .deck-sunk { border: none; background-color: alpha(@fg, 0.035);
            box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.07); }
        window.deck-look .deck-raised { border: none; background-color: mix(@backdrop_top, @fg, 0.035);
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.07), rgba(255, 255, 255, 0.0) 40%, rgba(0, 0, 0, 0.05));
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.12), 0 0 0 1px rgba(0, 0, 0, 0.35), 0 2px 3px rgba(0, 0, 0, 0.25), 0 6px 14px rgba(0, 0, 0, 0.18); }
        window.deck-look .deck-dome { background-image: radial-gradient(ellipse at 50% 18%, rgba(255, 255, 255, 0.55), rgba(255, 255, 255, 0.0) 55%),
                linear-gradient(to bottom, rgba(255, 255, 255, 0.0) 50%, rgba(0, 0, 0, 0.25));
            box-shadow: inset 0 -1px 2px rgba(0, 0, 0, 0.35), 0 0 0 1px rgba(0, 0, 0, 0.35), 0 2px 3px rgba(0, 0, 0, 0.35); }
        .high-contrast window.deck-look button.pill, .high-contrast window.deck-look menubutton.pill > button, .high-contrast window.deck-look .deck-seg > button,
        .high-contrast window.deck-look button.deck-key, .high-contrast window.deck-look .deck-seg, .high-contrast window.deck-look .deck-sunk, .high-contrast window.deck-look .deck-raised {
            background-image: none; box-shadow: none; text-shadow: none; transform: none; border: 1px solid white; }
        .high-contrast window.deck-look button.pill.on, .high-contrast window.deck-look .deck-seg > button.on, .high-contrast window.deck-look button.deck-key:checked { border: 2px solid #FFD700; }
        .high-contrast window.deck-look .deck-dome { background-image: none; box-shadow: none; }
        .high-contrast .raised-key, .high-contrast .lit-pill, .high-contrast .key-tray, .high-contrast .lcd-glass {
            background-image: none; box-shadow: none; text-shadow: none; transform: none; }
        .high-contrast .raised-key.accent { background-color: black; border: 2px solid white; }
        .high-contrast .raised-key.latched, .high-contrast .lit-pill.on { border: 2px solid #FFD700; }
        .high-contrast list.till-roll { background: black; box-shadow: none; border: 1px solid white; }
        .high-contrast list.till-roll label, .high-contrast list.till-roll label.dim-label,
        .high-contrast list.till-roll label.muted { color: white; }
        /* Clock's keys and displays */
        .clock-key { border-radius: 10px; padding: 10px 18px; font-size: 14px; font-weight: 600; }
        .clock-lcd { min-width: 300px; padding: 10px 18px 12px; }
        /* The capture deck's keys (Screenshot, Screen Recorder, Voice Memos, Camera), and the memos and recordings
           as cassette labels (cream card, an accent band and a blue rule across the top) in both themes */
        .capture-deck .raised-key { border-radius: 10px; font-weight: 600; }
        .capture-deck .capture-go { padding: 12px 18px; font-size: 15px; }
        .cassette-well { border-radius: 14px; padding: 8px 8px 8px; background-color: alpha(@fg, 0.035);
            box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.07); }
        .high-contrast .cassette-well { background: none; box-shadow: none; }
        list.cassette-labels { background-color: transparent; }
        list.cassette-labels > row { margin: 4px 6px 6px 4px; padding: 7px 8px 3px; border-radius: 3px; color: #2A2823;
            border-left: 4px solid transparent;
            background-image: linear-gradient(to bottom, alpha(@accent, 0.85), alpha(@accent, 0.85) 3px, transparent 3px,
                    transparent 6px, rgba(60, 100, 170, 0.45) 6px, rgba(60, 100, 170, 0.45) 7px, transparent 7px),
                linear-gradient(to bottom, #FBF7EA, #F0E9D4);
            box-shadow: 0 1px 1px rgba(0, 0, 0, 0.30), 0 3px 7px rgba(0, 0, 0, 0.22); }
        list.cassette-labels > row:hover { background-color: transparent; }
        list.cassette-labels > row:selected, list.cassette-labels > row:selected:hover { border-left-color: @accent;
            background-color: transparent; box-shadow: 0 1px 1px rgba(0, 0, 0, 0.30), 0 5px 14px rgba(0, 0, 0, 0.34); }
        list.cassette-labels label { color: #2A2823; }
        list.cassette-labels label.heading { font-family: "DejaVu Sans Mono", "Liberation Mono", monospace; font-size: 13px; }
        list.cassette-labels label.muted { color: #675F4D; }
        .high-contrast list.cassette-labels > row { background: black; box-shadow: none; border: 1px solid white; }
        .high-contrast list.cassette-labels > row:selected { border-left: 4px solid #FFD700; }
        .high-contrast list.cassette-labels label, .high-contrast list.cassette-labels label.muted { color: white; }
        /* Calendar: a desk calendar. The month on a paper pad under a binding in the accent's leather with metal
           rings; the chosen day ringed in the accent as if with a pen, busy days washed; the day as the tear-off
           page of a block calendar; the events on a ruled agenda page with a red margin. Paper keeps its colours
           in both themes, as the notepad's does. */
        .desk-calendar { border-radius: 4px 4px 3px 3px; background-color: #FBF8EF;
            background-image: linear-gradient(to bottom, rgba(70, 50, 20, 0.10), rgba(70, 50, 20, 0) 14px);
            box-shadow: 0 2px 0 -1px #E9E1CB, 0 4px 0 -2px #DAD0B4, 0 10px 22px rgba(0, 0, 0, 0.38); }
        .desk-calendar-binding { min-height: 18px; border-radius: 4px 4px 0 0;
            background-image: radial-gradient(circle, #1A1410 0, #1A1410 2.5px, transparent 3px),
                linear-gradient(to bottom, shade(@accent, 0.92), shade(@accent, 0.62) 55%, shade(@accent, 0.46));
            background-size: 22px 18px, 100% 100%; background-position: 4px 3px, 0 0;
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.28), inset 0 -2px rgba(0, 0, 0, 0.35); }
        .desk-calendar calendar { padding: 6px 10px 10px; color: #2A2823; }
        .desk-calendar calendar > header { border-bottom: 1px solid rgba(110, 154, 204, 0.55); }
        .desk-calendar calendar > header > label { color: #2A2823; font-family: "Noto Serif", "DejaVu Serif", serif; font-size: 15px; }
        .desk-calendar calendar > header > button { color: #675F4D; }
        .desk-calendar calendar > header > button:hover { background-color: rgba(70, 50, 20, 0.08); }
        .desk-calendar calendar > grid > label.day-name { color: #8E2A30; font-size: 11px; font-weight: bold; }
        .desk-calendar calendar > grid > label.day-number { color: #2A2823; font-family: "Noto Serif", "DejaVu Serif", serif; }
        .desk-calendar calendar > grid > label.day-number.other-month { color: rgba(42, 40, 35, 0.35); }
        .desk-calendar calendar > grid > label.day-number:checked { background-color: alpha(@accent, 0.14); color: #2A2823; font-weight: bold; }
        .desk-calendar calendar > grid > label.day-number:selected { background-color: transparent; color: shade(@accent, 0.8);
            font-weight: bold; box-shadow: inset 0 0 0 2px @accent; }
        .day-page { min-width: 96px; border-radius: 4px; background-color: #FBF8EF;
            box-shadow: 0 2px 0 -1px #E9E1CB, 0 4px 0 -2px #DAD0B4, 0 6px 0 -3px #CBBF9F, 0 10px 18px rgba(0, 0, 0, 0.35); }
        .day-page-month { padding: 4px 8px; color: #FFFFFF; font-size: 11px; font-weight: bold; letter-spacing: 1px;
            background-image: linear-gradient(to bottom, shade(@accent, 1.05), shade(@accent, 0.70));
            text-shadow: 0 -1px rgba(0, 0, 0, 0.4); }
        .day-page-number { color: #2A2823; font-family: "Noto Serif", "DejaVu Serif", serif; font-size: 44px; font-weight: bold;
            margin-top: -2px; }
        .day-page-weekday { color: #675F4D; font-size: 11px; margin-bottom: 6px; }
        .agenda-paper { border-radius: 4px; background-color: #FBF8EF;
            background-image: linear-gradient(to right, transparent 62px, rgba(219, 84, 92, 0.55) 62px, rgba(219, 84, 92, 0.55) 63px,
                transparent 63px, transparent 65px, rgba(219, 84, 92, 0.55) 65px, rgba(219, 84, 92, 0.55) 66px, transparent 66px);
            box-shadow: 0 1px 1px rgba(0, 0, 0, 0.30), 0 6px 16px rgba(0, 0, 0, 0.28); }
        .agenda-paper label { color: #2A2823; }
        .agenda-paper label.caption, .agenda-paper label.muted, .agenda-paper .dim-label { color: #675F4D; opacity: 1; }
        .agenda-paper image { color: #8A8170; }
        list.agenda-page { background-color: transparent;
            background-image: repeating-linear-gradient(to bottom, transparent 0, transparent 35px,
                rgba(110, 154, 204, 0.50) 35px, rgba(110, 154, 204, 0.50) 36px); }
        list.agenda-page > row { min-height: 36px; padding: 0; background: none; }
        list.agenda-page > row:hover { background-color: rgba(70, 50, 20, 0.05); }
        list.agenda-page > row:selected { background-color: alpha(@accent, 0.14); }
        list.agenda-page label { font-family: "Noto Serif", "DejaVu Serif", serif; font-size: 14px; }
        list.agenda-page label.heading, list.agenda-page label.caption { font-family: "DejaVu Sans Mono", "Liberation Mono", monospace; font-size: 12px; }
        .cal-key { border-radius: 9px; padding: 6px 16px; font-weight: 600; }
        .high-contrast .desk-calendar, .high-contrast .day-page, .high-contrast .agenda-paper {
            background: black; box-shadow: none; border: 1px solid white; }
        .high-contrast .desk-calendar-binding, .high-contrast .day-page-month { background: none; border-bottom: 1px solid white; }
        .high-contrast .desk-calendar calendar, .high-contrast .desk-calendar calendar label, .high-contrast .day-page label,
        .high-contrast .agenda-paper label { color: white; }
        .high-contrast list.agenda-page { background: none; }
        .high-contrast .desk-calendar calendar > grid > label.day-number:selected { box-shadow: inset 0 0 0 2px #FFD700; }
        /* Camera: a camera body. The viewfinder sits in a metal bezel with a leatherette band; the shutter is the
           deck's glossy key; recent takes (here and in Screenshot) are prints with a white border, deeper at the foot. */
        .camera-bezel { padding: 10px; border-radius: 16px;
            background-image: linear-gradient(to bottom, #3C3C42, #18181B 30%, #0E0E10 70%, #26262B);
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.22), inset 0 -1px rgba(0, 0, 0, 0.6), 0 0 0 1px rgba(0, 0, 0, 0.7),
                0 6px 14px rgba(0, 0, 0, 0.35); }
        .camera-bezel .camera-frame { border-radius: 8px;
            box-shadow: 0 0 0 2px #0A0A0B, 0 0 0 3px rgba(255, 255, 255, 0.14), inset 0 2px 8px rgba(0, 0, 0, 0.8); }
        .capture-prints .thumb { border-radius: 2px; padding: 5px 5px 14px; background-color: #FBFAF6; background-image: none;
            border: none; box-shadow: 0 1px 1px rgba(0, 0, 0, 0.30), 0 4px 10px rgba(0, 0, 0, 0.28); }
        .capture-prints .thumb:hover { background-color: #FFFFFF; box-shadow: 0 1px 1px rgba(0, 0, 0, 0.30), 0 6px 14px rgba(0, 0, 0, 0.36); }
        .high-contrast .camera-bezel { background: black; box-shadow: none; border: 1px solid white; }
        .high-contrast .capture-prints .thumb { background: black; box-shadow: none; border: 1px solid white; }
        /* Task Manager and Disks: an instrument panel, dials with their figures under glass */
        .instrument .instrument-lcd { padding: 6px 12px; border-radius: 8px; }
        .instrument .lcd-digits { font-size: 18px; }
        .tm-key, .disks-key, .word-key { border-radius: 9px; padding: 6px 16px; font-weight: 600; }
        .disks-lcd, .backup-lcd { min-width: 120px; padding: 8px 14px; }
        .backup-lcd .lcd-digits { font-size: 20px; }
        .disks-lcd .lcd-digits { font-size: 20px; }
        /* Calculator's sizes */
        .calc-key { min-height: 52px; border-radius: 10px; font-size: 18px; padding: 0; }
        .calc-key.fn { font-size: 15px; }
        .calc-key.op { color: @accent_text; font-size: 21px; }
        .calc-keys.dense .calc-key { min-height: 40px; font-size: 16px; }
        .calc-keys.dense .calc-key.fn { font-size: 14px; }
        .calc-keys.dense .calc-key.op { font-size: 19px; }
        .calc-wide .lcd-digits { font-size: 40px; }
        .calc-wide .calc-key { font-size: 20px; }
        .calc-wide .calc-key.fn { font-size: 16px; }
        .calc-history-result { font-size: 17px; font-weight: 600; }
        .lcd-readout { font-family: "DejaVu Sans Mono", "Liberation Mono", monospace; }
        /* Notes: paper cards on the desk and a ruled notepad under a stitched binding (DESIGN.md, "Notepad"); the paper
           keeps its colours in both themes, as the LCD's glass does, and the binding is the accent's leather */
        list.note-cards { background: transparent; }
        .note-cards > row { margin: 3px 6px 7px 2px; padding: 8px 10px 9px 10px; border-radius: 3px;
            border-left: 4px solid transparent; color: #2A2823;
            background-image: linear-gradient(to bottom, #FBF7EA, #F0E9D4);
            box-shadow: 0 1px 1px rgba(0, 0, 0, 0.30), 0 3px 7px rgba(0, 0, 0, 0.22); }
        .note-cards > row:hover { background-image: linear-gradient(to bottom, #FFFCF3, #F4EEDB); }
        .note-cards > row:selected, .note-cards > row:selected:hover { border-left-color: @accent; color: #1E1D19;
            background-image: linear-gradient(to bottom, #FFFDF6, #F6F0DF);
            box-shadow: 0 1px 1px rgba(0, 0, 0, 0.30), 0 5px 14px rgba(0, 0, 0, 0.34); }
        .note-cards > row label { color: #2A2823; }
        .note-cards > row label.muted { color: #675F4D; }
        .note-cards > row image { color: @accent; }
        .notepad { border-radius: 7px 7px 3px 3px; background-color: #F6F0DC;
            box-shadow: 0 2px 0 -1px #E2D8BE, 0 4px 0 -2px #D3C8AB, 0 6px 0 -3px #C4B898, 0 12px 26px rgba(0, 0, 0, 0.42); }
        .notepad-binding { padding: 0 8px; border-radius: 7px 7px 0 0;
            background-image: linear-gradient(to bottom, shade(@accent, 0.92), shade(@accent, 0.62) 55%, shade(@accent, 0.46));
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.28), inset 0 -2px rgba(0, 0, 0, 0.35); }
        .notepad-stitch { margin: 5px 0; padding: 1px 0;
            border-top: 1px dashed rgba(255, 255, 255, 0.42); border-bottom: 1px dashed rgba(255, 255, 255, 0.42); }
        .notepad-binding button { color: #FFFFFF; text-shadow: 0 -1px rgba(0, 0, 0, 0.45); padding: 3px 10px; min-height: 0; }
        .notepad-binding button:hover { background-color: rgba(255, 255, 255, 0.16); }
        .notepad-binding button:active { background-color: rgba(0, 0, 0, 0.22); }
        .notepad-binding label { color: rgba(255, 255, 255, 0.82); font-size: 12px; text-shadow: 0 -1px rgba(0, 0, 0, 0.45); }
        .notepad-binding button label { color: #FFFFFF; font-size: inherit; }
        .notepad-page { background-image: linear-gradient(to bottom, rgba(70, 50, 20, 0.20), rgba(70, 50, 20, 0) 12px); }
        .notepad-page, .notepad-page > viewport { background-color: transparent; }
        .notes-editor, .notes-editor > text { background-color: transparent; color: #22303F; caret-color: #22303F;
            font-family: "Noto Serif", "DejaVu Serif", serif; font-size: 16px; }
        .notes-editor > text > selection { background-color: alpha(@accent, 0.26); color: #22303F; }
        .notes-editor:disabled > text { color: alpha(#22303F, 0.5); }
        .note-ribbon { color: @accent; }
        .notepad-foot { color: #756C58; font-family: "Noto Serif", "DejaVu Serif", serif; font-style: italic; font-size: 12px;
            padding: 3px 18px 9px; border-top: 1px solid rgba(110, 154, 204, 0.42); }
        .high-contrast .note-cards > row, .high-contrast .notepad { background: black; box-shadow: none; border: 1px solid white; }
        .high-contrast .note-cards > row label, .high-contrast .note-cards > row label.muted, .high-contrast .notepad-foot,
        .high-contrast .notes-editor > text { color: white; caret-color: white; }
        .high-contrast .note-cards > row:selected { border-left: 4px solid #FFD700; }
        .high-contrast .notepad-binding { background: black; box-shadow: none; border-bottom: 1px solid white; }
        .high-contrast .notepad-page { background: none; }
        .undo-bar { padding: 6px 12px; border-radius: 10px; background-color: @card; }
        .viewer-tools { padding: 6px 10px; border-bottom: 1px solid @rule; }
        .game-bar { padding: 10px 14px; border-bottom: 1px solid rgba(0, 0, 0, 0.35);
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.05), rgba(0, 0, 0, 0.06));
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.06); }
        .game-cabinet { padding: 10px; border-radius: 16px; background-color: #151518;
            background-image: linear-gradient(to bottom, #2C2C31, #16161A 55%, #0F0F11);
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.10), 0 0 0 1px rgba(0, 0, 0, 0.55), 0 3px 10px rgba(0, 0, 0, 0.35); }
        .game-cabinet > * { border-radius: 8px; background-color: @backdrop_top;
            box-shadow: inset 0 2px 8px rgba(0, 0, 0, 0.55), 0 0 0 1px #000000, 0 1px 0 1px rgba(255, 255, 255, 0.06); }
        .game-lcd { padding: 6px 12px 5px; border-radius: 8px; }
        .game-lcd .lcd-label { font-size: 9px; color: #8A8A92; text-shadow: none; }
        .game-lcd .lcd-digits { font-size: 24px; }
        .game-bar .game-lcd { padding: 3px 10px 2px; }
        .game-bar .game-lcd .lcd-digits { font-size: 17px; }
        .game-baize { background-color: #1F4A33;
            background-image: radial-gradient(ellipse at center, #2C6646, #1A3F2B 70%, #12301F),
                repeating-linear-gradient(45deg, rgba(255, 255, 255, 0.02) 0px, rgba(255, 255, 255, 0.02) 1px, rgba(0, 0, 0, 0.03) 1px, rgba(0, 0, 0, 0.03) 3px); }
        .high-contrast .game-bar { background-image: none; box-shadow: none; }
        .high-contrast .game-cabinet { background: black; box-shadow: none; border: 1px solid white; }
        .high-contrast .game-cabinet > * { box-shadow: none; }
        .high-contrast .game-baize { background: black; }
        .viewer-tools button { padding: 5px 9px; min-height: 0; }
        .viewer-tools .zoom { min-width: 56px; padding: 3px 8px 2px; border-radius: 6px; margin: 0 4px; }
        .viewer-tools .zoom .lcd-digits { font-size: 14px; }
        .viewer-stage { background-color: #23262A;
            background-image: radial-gradient(ellipse at center, rgba(255, 255, 255, 0.07), rgba(0, 0, 0, 0.30)),
                repeating-linear-gradient(45deg, rgba(255, 255, 255, 0.018) 0px, rgba(255, 255, 255, 0.018) 2px, rgba(0, 0, 0, 0.03) 2px, rgba(0, 0, 0, 0.03) 4px); }
        .high-contrast .viewer-stage { background: black; }
        .viewer-hint { color: #B0B0B0; font-size: 16px; }
        .viewer-strip { background-color: #17130E;
            background-image: repeating-linear-gradient(to right, transparent 0px, transparent 7px, #D9D2BF 7px, #D9D2BF 15px, transparent 15px, transparent 22px),
                repeating-linear-gradient(to right, transparent 0px, transparent 7px, #D9D2BF 7px, #D9D2BF 15px, transparent 15px, transparent 22px);
            background-size: 100% 6px, 100% 6px; background-position: 0 0, 0 100%; background-repeat: no-repeat;
            background-clip: padding-box; border-top: 4px solid #17130E; border-bottom: 4px solid #17130E; padding: 10px 6px; }
        .viewer-strip button { padding: 0; border-radius: 1px; border: 2px solid transparent; background-color: #2A2520; opacity: 0.82; }
        .viewer-strip button:hover { opacity: 1; }
        .viewer-strip button.on { border-color: @accent; opacity: 1; box-shadow: 0 0 8px alpha(@accent, 0.55); }
        .high-contrast .viewer-strip { background: black; }
        .high-contrast .viewer-strip button { opacity: 1; box-shadow: none; }
        .high-contrast .viewer-strip button.on { border-color: #FFD700; }
        .viewer-status { padding: 5px 12px; border-top: 1px solid @rule; }
        .camera-frame { background-color: #000000; border-radius: 12px; }
        .camera-frame .title { color: #FFFFFF; font-size: 17px; font-weight: 600; }
        .camera-frame .caption { color: rgba(255, 255, 255, 0.7); }
        .camera-frame image { color: rgba(255, 255, 255, 0.6); }
        .countdown { color: #FFFFFF; font-size: 120px; font-weight: 300; }
        .rec-badge { background-color: rgba(0, 0, 0, 0.7); border-radius: 12px; padding: 4px 10px; color: #FFFFFF; font-size: 13px; }
        .rec-dot { color: #E81123; }
        .thumb { padding: 0; border-radius: 8px; }
        .danger-text { color: @danger; }
        calendar { border: none; background-color: transparent; padding: 0; }
        calendar > header { border-bottom: 1px solid @rule; padding-bottom: 4px; margin-bottom: 4px; }
        calendar > header > button { background-color: transparent; border-color: transparent; min-height: 26px; min-width: 26px; padding: 2px; }
        calendar > header > button:hover { background-color: @hover; }
        calendar > header > label { font-weight: 600; }
        calendar > grid > label.day-number { border-radius: 999px; min-width: 30px; min-height: 30px; }
        calendar > grid > label.day-number:checked { background-color: @accent_soft; color: @accent_text; font-weight: 600; }
        calendar > grid > label.day-number:selected { background-color: @accent; color: #FFFFFF; }
        list.navigation-sidebar { background-color: transparent; }
        .viewer-tools menubutton > button { background-color: transparent; border-color: transparent; padding: 5px 9px; }
        .viewer-tools menubutton > button:hover { background-color: @hover; }
    """);
    Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
}

/// A notification, through the desktop's notification server (the shell's own, in a Crimson Banner session).
public void tell (Gtk.Application app, string title, string body) {
    var n = new Notification (title);
    n.set_body (body);
    app.send_notification (null, n);
}

// ── the shell ──

/// Asks the shell (org.redstaros.Shell on the session bus) to do something; false when it isn't there.
public bool shell_call (string method, Variant parameters) {
    try {
        var bus = Bus.get_sync (BusType.SESSION);
        bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", method, parameters,
                       null, DBusCallFlags.NO_AUTO_START, 3000);
        return true;
    } catch (Error e) {
        return false;
    }
}

/// One of the shell's apps, with a file or folder for it (Paint with a picture, File Manager with a folder).
public bool shell_open_app (string id, string? path = null) {
    string[] args = {};
    if (path != null) args += path;
    return shell_call ("OpenApp", new Variant.tuple ({ new Variant.string (id), new Variant.strv (args) }));
}

/// Opens a file in its Crimson Banner app (the shell's choice), else in the desktop's default program.
public void open_file (Gtk.Window? parent, string path) {
    if (shell_call ("OpenFile", new Variant ("(s)", path))) return;
    new Gtk.FileLauncher (File.new_for_path (path)).launch.begin (parent, null);
}

/// Opens a link (a web page, mailto:, …) the way the shell does, in the browser chosen in Settings → Apps → Default
/// apps; without the shell, in the desktop's default program. A launcher's error comes to done.
public void open_link (Gtk.Window? parent, string uri, owned ErrorFunc? done = null) {
    if (shell_call ("OpenUri", new Variant ("(s)", uri))) return;
    new Gtk.UriLauncher (uri).launch.begin (parent, null, (o, r) => {
        try { ((Gtk.UriLauncher) o).launch.end (r); }
        catch (Error e) { if (done != null) done (e); }
    });
}

public delegate void ErrorFunc (Error e);

/// Shows a folder in File Manager (the shell's), else in the desktop's file manager.
public void show_folder (Gtk.Window? parent, string folder) {
    DirUtils.create_with_parents (folder, 0755);
    if (shell_open_app ("files", folder)) return;
    new Gtk.FileLauncher (File.new_for_path (folder)).launch.begin (parent, null);
}

// ── recording programs ──

/// A recording or playing program, run until it's stopped: SIGINT first, so a recording's file is finished
/// properly (gst-launch's -e, wf-recorder and FFmpeg all finish on it), and a kill if it's still there a few seconds
/// later. Its messages go to a log in ~/.config/redstaros.
public class Run : Object {
    public Subprocess? proc;
    public int64 started;
    public signal void ended (int code);

    public bool start (string[] argv, string log_name) {
        try {
            var l = new SubprocessLauncher (SubprocessFlags.STDIN_PIPE);
            var log = Path.build_filename (config_dir (), log_name);
            DirUtils.create_with_parents (config_dir (), 0700);
            l.set_stdout_file_path (log);
            l.set_stderr_file_path (log);
            var p = l.spawnv (argv);
            proc = p;
            started = get_monotonic_time ();
            p.wait_async.begin (null, (o, r) => {
                try { p.wait_async.end (r); } catch (Error e) { }
                int code = p.get_if_exited () ? p.get_exit_status () : -1;
                if (proc == p) proc = null;
                ended (code);
            });
            return true;
        } catch (Error e) { warning ("%s", e.message); return false; }
    }

    public bool running { get { return proc != null; } }

    public void stop (uint grace_ms = 4000) {
        var p = proc;
        if (p == null) return;
        p.send_signal (2);
        Timeout.add (grace_ms, () => { if (proc == p) p.force_exit (); return GLib.Source.REMOVE; });
    }
}

/// Runs a program to its end (at most `seconds`); its exit code, and what it said on stderr.
public async int run_to_end (string[] argv, int seconds, out string said) {
    said = "";
    try {
        var p = new Subprocess.newv (argv, SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_PIPE);
        uint timer = Timeout.add_seconds (seconds, () => { p.force_exit (); return GLib.Source.REMOVE; });
        string? outs, err;
        yield p.communicate_utf8_async (null, null, out outs, out err);
        GLib.Source.remove (timer);
        said = (err ?? "").strip ();
        return p.get_if_exited () ? p.get_exit_status () : -1;
    } catch (Error e) {
        said = e.message;
        return -1;
    }
}

/// Waits, without blocking the window.
public async void pause (uint ms) {
    Timeout.add (ms, () => { pause.callback (); return GLib.Source.REMOVE; });
    yield;
}

/// A picture made for the samples: a soft sky, hills, and a sun, in the given hues.
public Gdk.Pixbuf sample_picture (int w, int h, double hue) {
    var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, w, h);
    var cr = new Cairo.Context (surface);
    var sky = new Cairo.Pattern.linear (0, 0, 0, h);
    double r, g, b;
    hsv (hue, 0.45, 0.95, out r, out g, out b);
    sky.add_color_stop_rgb (0, r, g, b);
    hsv (hue + 0.08, 0.25, 1.0, out r, out g, out b);
    sky.add_color_stop_rgb (1, r, g, b);
    cr.set_source (sky);
    cr.paint ();
    cr.set_source_rgb (1, 0.93, 0.7);
    cr.arc (w * 0.72, h * 0.3, h * 0.11, 0, 2 * Math.PI);
    cr.fill ();
    for (int layer = 0; layer < 3; layer++) {
        hsv (hue + 0.3 + layer * 0.04, 0.5, 0.55 - layer * 0.13, out r, out g, out b);
        cr.set_source_rgb (r, g, b);
        cr.move_to (0, h);
        double base_y = h * (0.58 + layer * 0.12);
        for (int x = 0; x <= w; x += 8) cr.line_to (x, base_y + Math.sin (x / (w * 0.12) + layer * 2) * h * 0.06);
        cr.line_to (w, h);
        cr.close_path ();
        cr.fill ();
    }
    surface.flush ();
    return Gdk.pixbuf_get_from_surface (surface, 0, 0, w, h);
}

private void hsv (double h, double s, double v, out double r, out double g, out double b) {
    h = (h - Math.floor (h)) * 6;
    int i = (int) Math.floor (h);
    double f = h - i, p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f));
    switch (i % 6) {
    case 0: r = v; g = t; b = p; break;
    case 1: r = q; g = v; b = p; break;
    case 2: r = p; g = v; b = t; break;
    case 3: r = p; g = q; b = v; break;
    case 4: r = t; g = p; b = v; break;
    default: r = v; g = p; b = q; break;
    }
}

}
