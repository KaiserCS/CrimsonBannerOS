// SPDX-License-Identifier: GPL-3.0-or-later
// Files' views: a pane shows one place (a folder, the Trash, Recent, Starred, a tag or a search) as a list, a grid
// of pictures or columns (each folder opens in the next); a tab holds one pane, or two side by side. What every window
// shares (what Files remembers, Undo, the copies under way, the pictures made small) is the hub.
using Utility;

namespace Utility {

public const string TRASH = "trash:";
public const string RECENT = "recent:";
public const string STARRED = "starred:";
public const string SEARCH = "search:";
public const string TAG = "tag:";

public enum ViewMode { LIST, GRID, COLUMNS }

public string view_id (ViewMode v) {
    switch (v) { case ViewMode.GRID: return "grid"; case ViewMode.COLUMNS: return "columns"; default: return "list"; }
}

public ViewMode view_from (string id) {
    switch (id) { case "grid": return ViewMode.GRID; case "columns": return ViewMode.COLUMNS; default: return ViewMode.LIST; }
}

public bool is_folder_place (string loc) { return loc.has_prefix ("/"); }

private bool files_css_added;

public void files_css () {
    if (files_css_added) return;
    files_css_added = true;
    var css = new Gtk.CssProvider ();
    css.load_from_string ("""
        .fm-details { background-color: @panel; }
        .fm-side { padding: 18px 8px; }
        .fm-side button.nav { padding: 6px 10px; }
        .fm-side .group { margin: 14px 10px 4px 10px; }
        .fm-side .note { font-size: 11px; color: alpha(currentColor, 0.74); font-feature-settings: "tnum"; }
        .fm-side button.eject { padding: 2px; min-height: 0; min-width: 0; }
        .fm-side.rail { padding: 14px 6px; }
        .fm-side.rail button.nav { padding: 8px; }
        .fm-side.rail .group { margin: 10px 0 2px 0; min-height: 1px; }
        .fm-tabs box.deck-tab button.tab-select { border: none; background: none; box-shadow: none; padding: 5px 6px 5px 14px;
                                             min-height: 0; color: inherit; }
        .fm-tabs box.deck-tab button.tab-close { padding: 1px; margin-right: 6px; min-height: 0; min-width: 0; }
        .fm-tools .deck-seg > button { padding: 4px 8px; min-height: 0; }
        button.circle, menubutton.circle > button { border-radius: 8px; padding: 6px; min-width: 18px; min-height: 18px;
                                                    background: none; border: 1px solid transparent; box-shadow: none; }
        button.circle:hover, menubutton.circle > button:hover { background-color: @hover; }
        button.circle:disabled { opacity: 0.45; }
        .crumbs button { border: none; background: none; box-shadow: none; border-radius: 6px; padding: 4px 6px; min-height: 0;
                         font-size: 13px; font-weight: normal; }
        .crumbs button.here { font-weight: 600; }
        .crumbs .sep { color: alpha(currentColor, 0.6); }
        .crumbs entry { min-height: 0; padding: 2px 10px; }
        button.kchip { border-radius: 999px; padding: 2px 12px; min-height: 0; border: 1px solid @panel_border; background: none; color: @muted; font-size: 12px; font-weight: 600; }
        button.kchip:hover { background-color: @hover; }
        button.kchip.on { background-color: @hover; border-color: @border; color: @fg; }
        .fm-pane { border-radius: 12px; }
        .fm-pane.split { border: 1px solid @panel_border; padding: 6px; }
        .fm-pane.split.active { border-color: alpha(@accent, 0.8); }
        .pane-head { padding: 2px 6px 8px 6px; }
        .pane-bar { background-color: @panel; border: 1px solid @panel_border; border-radius: 10px; padding: 8px 12px; margin-bottom: 8px; }
        .fm-pane columnview, .fm-pane columnview > listview, .fm-pane gridview, .fm-pane listview.miller,
        .fm-pane scrolledwindow, .fm-pane scrolledwindow > viewport { background-color: transparent; }
        .fm-pane columnview > header { border-bottom: 1px solid @rule; margin-bottom: 4px; }
        .fm-pane columnview > header > button { font-size: 12px; font-weight: normal; color: @muted; padding: 4px 10px 6px 10px;
                                                background: none; border: none; box-shadow: none; border-radius: 0; }
        .fm-pane columnview > header > button:hover { color: @fg; }
        columnview > listview > row { border-radius: 6px; }
        /* the focus ring inside the row: outside it, the list's edge would cut it off */
        .fm-pane columnview > listview > row:focus:focus-visible, .fm-pane gridview > child:focus:focus-visible,
        .fm-pane listview.miller > row:focus:focus-visible { outline-offset: -2px; }
        columnview > listview > row > cell { padding: 6px 10px; }
        /* the name's own padding, so a file can be held anywhere in the row's height */
        columnview > listview > row > cell:first-child { padding: 0; }
        columnview > listview > row > cell:first-child > .name-cell { padding: 6px 10px; }
        columnview > listview > row:selected, columnview > listview > row.banded, gridview > child:selected, gridview > child.banded, listview.miller > row:selected, listview.miller > row.banded {
            background-color: @accent_soft; box-shadow: inset 0 0 0 1px alpha(@accent, 0.55); color: @fg; }
        columnview > listview > row:selected .muted { color: @fg; }
        gridview > child { border-radius: 12px; padding: 10px 6px; }
        gridview > child:hover:not(:selected):not(.banded), listview.miller > row:hover:not(:selected):not(.banded) { background-color: @hover; }
        listview.miller > row { border-radius: 6px; padding: 5px 8px; }
        .miller-col { border-right: 1px solid @rule; }
        .tile-pic { border-radius: 12px; background-color: @field; }
        .tile-pic picture { border-radius: 8px; }
        .figures { font-feature-settings: "tnum"; }
        .fm-pane *:drop(active) { outline: none; box-shadow: inset 0 0 0 1px alpha(@accent, 0.55); background-color: @accent_soft; border-radius: 6px; }
        /* a whole folder is only outlined: filled, it would look like a selection box round every file */
        .fm-pane stack:drop(active) { background-color: transparent; }
        .fm-pane .no-drop:drop(active) { background-color: transparent; box-shadow: none; }
        .dim { opacity: 0.6; }
        .star { color: @fg; }
        .tagdot { font-size: 9px; }
        .t-0 { color: @tag_rose; } .t-1 { color: @tag_amber; } .t-2 { color: @tag_green; } .t-3 { color: @tag_blue; }
        .t-4 { color: @tag_violet; } .t-5 { color: @tag_orange; } .t-6 { color: @tag_teal; }
        button.tag { border-radius: 999px; padding: 2px 6px 2px 10px; min-height: 0; font-size: 12px; background-color: transparent; border: 1px solid; color: @fg; }
        button.tag.t-0 { background-color: alpha(@tag_rose, 0.18); border-color: @tag_rose; }
        button.tag.t-1 { background-color: alpha(@tag_amber, 0.18); border-color: @tag_amber; }
        button.tag.t-2 { background-color: alpha(@tag_green, 0.18); border-color: @tag_green; }
        button.tag.t-3 { background-color: alpha(@tag_blue, 0.18); border-color: @tag_blue; }
        button.tag.t-4 { background-color: alpha(@tag_violet, 0.18); border-color: @tag_violet; }
        button.tag.t-5 { background-color: alpha(@tag_orange, 0.18); border-color: @tag_orange; }
        button.tag.t-6 { background-color: alpha(@tag_teal, 0.18); border-color: @tag_teal; }
        menubutton.add-tag > button { border-radius: 999px; padding: 2px 10px; min-height: 0; font-size: 12px; border: 1px dashed @border; background: none; color: @muted; }
        .fm-shelf { margin: 8px 14px 0 14px; padding: 8px 10px 8px 14px; border-radius: 12px 12px 0 0; background-color: @panel;
                    border: 1px solid @panel_border; border-bottom: none; }
        .fm-shelf.drop { background-color: @accent_soft; border: 1px dashed @accent; border-bottom: none; }
        .shelf-item { border-radius: 999px; padding: 2px 4px 2px 10px; background-color: @field; border: 1px solid @border; }
        .shelf-item button { padding: 1px; min-height: 0; min-width: 0; }
        .fm-status { margin: 10px 14px 12px 14px; padding: 7px 16px; border-radius: 12px; background-color: @lcd_glass; border: 1px solid @lcd_edge; }
        .fm-status.joined { margin-top: 0; border-radius: 0 0 12px 12px; }
        .fm-status .words { color: @lcd_text; font-size: 12.5px; }
        .fm-status .lcd-digits { font-size: 17px; }
        .fm-status .lcd-rule { min-width: 1px; min-height: 18px; background-color: alpha(@lcd_text, 0.12); }
        .fm-status progressbar > trough { background-color: alpha(@lcd_text, 0.12); min-width: 60px; }
        .fm-status progressbar > trough > progress { background-color: @lcd_digit; }
        .fm-status button { color: @lcd_text; }
        .dot { font-size: 10px; }
        .dot.ready { color: alpha(@lcd_text, 0.35); } .dot.busy { color: @warning; } .dot.problem { color: @danger; }
        .fm-details { border-left: 1px solid @rule; }
        .preview:focus { outline: none; }
        .preview { border-radius: 12px; background-color: @field; border: 1px solid @panel_border; }
        .preview-text { font-family: monospace; font-size: 10.5px; color: alpha(@fg, 0.8); }
        .fm-panel-title { font-size: 18px; font-weight: bold; }
        .fact-key { color: @muted; }
        .det-version button { padding: 2px 8px; min-height: 0; }
        .fm-empty .title { font-size: 16px; font-weight: 600; }
        .danger-text { color: @danger; }
        button.pill.danger { background-color: @danger; border-color: transparent; color: #FFFFFF; }
        button.pill.danger:disabled { opacity: 0.45; }
        .term-help { font-family: monospace; font-size: 12.5px; }
        .pkg-name { font-family: monospace; font-weight: 600; }

        /* Files' deck (DESIGN.md, "Deck keys"), made of the theme's own backdrop like the other restyled apps' keys so
           it follows dark and light: the tabs as raised pills with the open one pressed in, the toolbar and the
           filters as raised keys in a sunk tray, the chosen ones pressed in with an accent edge, the place in use
           pressed in the same way, folders and files as raised cards in the grid and pictures as prints, the Shelf a
           sunk tray and the status under glass in a bezel. High contrast flattens it to black and white. */
        /* Keep the spacing around the tab controls on the controls themselves. */
        window.files-window .fm-tabs { padding: 0; }
        /* the room for a tab's outline and glow is on the tab: the scroller cuts off what's past its edge */
        window.files-window .fm-tabs > scrolledwindow { margin: 6px 0 0 10px; }
        window.files-window .fm-tabs box.deck-tab { margin: 4px 1px 4px 3px; }
        window.files-window .fm-tabs > button { margin: 10px 14px 4px 0; }
        window.files-window .fm-tabs box.deck-tab button.tab-select { padding: 4px 6px 4px 16px; }
        /* A lone tab has no close button. Keep its width and center the folder name. */
        window.files-window .fm-tabs box.deck-tab:only-child button.tab-select { padding: 4px 11px; }
        window.files-window .fm-tabs box.deck-tab button.tab-close { border-radius: 999px; margin-right: 8px; }
        window.files-window .fm-tabs box.deck-tab button.tab-select { font-weight: 600; }
        window.files-window .fm-tools { padding: 12px 14px 8px 14px; }

        window.files-window button.circle, window.files-window menubutton.circle > button, window.files-window button.kchip,
        window.files-window .fm-shelf button.pill, window.files-window .fm-details button.pill, window.files-window .fm-details menubutton.pill > button {
            border: none; color: @fg; text-shadow: 0 1px alpha(@backdrop_top, 0.7);
            background-color: mix(@backdrop_top, @fg, 0.04);
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.03) 55%, rgba(0, 0, 0, 0.10));
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 2px rgba(0, 0, 0, 0.32), 0 3px 6px rgba(0, 0, 0, 0.22); }
        window.files-window button.circle { margin: 0 2px; }
        window.files-window button.circle:hover, window.files-window menubutton.circle > button:hover, window.files-window button.kchip:hover,
        window.files-window .fm-shelf button.pill:hover, window.files-window .fm-details button.pill:hover, window.files-window .fm-details menubutton.pill > button:hover {
            color: @fg; background-color: mix(@backdrop_top, @fg, 0.04); background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.22), rgba(255, 255, 255, 0.07) 55%, rgba(0, 0, 0, 0.06)); }
        window.files-window button.kchip.on { color: @fg; background-color: mix(@backdrop_top, @fg, 0.04);
            background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.18), rgba(0, 0, 0, 0.05));
            box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), inset 0 0 0 1px alpha(@accent, 0.70), 0 0 8px alpha(@accent, 0.30); }
        window.files-window button.circle:active, window.files-window button.kchip:active, window.files-window .fm-shelf button.pill:active,
        window.files-window .fm-details button.pill:active { background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.14), rgba(0, 0, 0, 0.04));
            box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), 0 0 0 1px rgba(0, 0, 0, 0.38); transform: translateY(1px); }
        window.files-window button.circle:disabled, window.files-window .fm-details button.pill:disabled { opacity: 0.45; }
        window.files-window button.kchip { border-radius: 999px; padding: 2px 12px; margin: 2px 1px 4px 1px; color: @muted; }
        window.files-window .fm-shelf button.pill.accent, window.files-window .fm-details button.pill.accent { background-color: @accent; color: #FFFFFF;
            text-shadow: 0 -1px rgba(0, 0, 0, 0.45);
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.30), rgba(255, 255, 255, 0.04) 55%, rgba(0, 0, 0, 0.22));
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.40), 0 0 0 1px shade(@accent, 0.45), 0 2px shade(@accent, 0.45), 0 3px 8px alpha(@accent, 0.40); }
        window.files-window .fm-shelf button.pill.accent:hover, window.files-window .fm-details button.pill.accent:hover { background-color: shade(@accent, 1.08); }

        /* how full a drive is: a groove sunk in the glass, as the fields are, filled with the glossy accent of the keys,
           or the warning colour when it's nearly full. High contrast uses the shared flat bars. */
        window.files-window:not(.high-contrast) .fm-side progressbar.fill > trough {
            min-height: 8px; border: none; border-radius: 999px; background-color: rgba(0, 0, 0, 0.35);
            box-shadow: inset 0 1px 3px rgba(0, 0, 0, 0.55), 0 1px rgba(255, 255, 255, 0.10); }
        window.files-window:not(.high-contrast) .fm-side progressbar.fill > trough > progress {
            min-height: 8px; border-radius: 999px; background-color: @accent;
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.38), rgba(255, 255, 255, 0.10) 50%, rgba(0, 0, 0, 0.18));
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.30), 0 0 6px alpha(@accent, 0.35); }
        window.files-window:not(.high-contrast) .fm-side progressbar.fill.full > trough > progress {
            background-color: @warning; box-shadow: inset 0 1px rgba(255, 255, 255, 0.30), 0 0 6px alpha(@warning, 0.35); }
        window.files-window columnview > listview > row:selected, window.files-window columnview > listview > row.banded, window.files-window listview.miller > row:selected, window.files-window listview.miller > row.banded {
            background-image: linear-gradient(to bottom, alpha(white, 0.10), alpha(white, 0.0) 55%, alpha(black, 0.08)); }

        /* in the grid, files are raised cards, pictures are prints, and folders stand on their own */
        window.files-window .tile-pic { border-radius: 10px; margin: 2px 2px 6px 2px; background-color: mix(@backdrop_top, @fg, 0.04);
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.03) 55%, rgba(0, 0, 0, 0.10));
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 2px rgba(0, 0, 0, 0.32), 0 3px 6px rgba(0, 0, 0, 0.22); }
        window.files-window .tile-pic.photo { border-radius: 2px; background-image: none; background-color: #FFFFFF;
            box-shadow: 0 0 0 1px rgba(0, 0, 0, 0.25), 0 3px 6px rgba(0, 0, 0, 0.35); }
        window.files-window .tile-pic.photo picture { border-radius: 0; }
        window.files-window .tile-pic.folder { background-color: transparent; background-image: none; box-shadow: none; }
        window.files-window gridview > child { border-radius: 12px; }
        window.files-window gridview > child:selected, window.files-window gridview > child.banded { background-color: alpha(@accent, 0.08); background-image: none;
            box-shadow: inset 0 0 0 2px alpha(@accent, 0.70); }

        /* the Shelf is a shelf: a recessed back wall in the theme's colours, and a ledge along its foot that the
           files and its keys stand on, each casting a shadow on the wall behind */
        window.files-window .fm-shelf { border: none; border-radius: 6px 6px 3px 3px; margin-bottom: 8px; padding: 14px 14px 26px 16px;
            background-color: mix(@backdrop_top, black, 0.18);
            background-image:
                linear-gradient(to bottom, rgba(0, 0, 0, 0.35), alpha(white, 0.10) 1px, mix(@backdrop_top, @fg, 0.24) 2px, mix(@backdrop_top, @fg, 0.17) 9px,
                    alpha(white, 0.35) 9px, rgba(0, 0, 0, 0.22) 10px, rgba(0, 0, 0, 0.40) 17px, rgba(0, 0, 0, 0.7) 17px, rgba(0, 0, 0, 0.7) 18px),
                linear-gradient(to bottom, rgba(0, 0, 0, 0.0), rgba(0, 0, 0, 0.0) 55%, rgba(0, 0, 0, 0.20)),
                linear-gradient(to bottom, rgba(0, 0, 0, 0.45), rgba(0, 0, 0, 0.0) 18px);
            background-size: 100% 18px, 100% 100%, 100% 100%; background-position: 0 100%, 0 0, 0 0; background-repeat: no-repeat;
            box-shadow: inset 8px 0 8px -5px rgba(0, 0, 0, 0.45), inset -8px 0 8px -5px rgba(0, 0, 0, 0.45), inset 0 0 0 1px rgba(0, 0, 0, 0.45),
                0 0 0 1px alpha(@fg, 0.06), 0 5px 8px rgba(0, 0, 0, 0.30); }
        window.files-window .fm-shelf.drop { background-color: @accent_soft; }
        window.files-window .fm-shelf label.heading { font-size: 15px; letter-spacing: 0.5px; }
        window.files-window .fm-shelf .shelf-item { border: none; border-radius: 5px 5px 2px 2px; padding-top: 6px; padding-bottom: 6px;
            background-color: mix(@backdrop_top, @fg, 0.04);
            background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.03) 55%, rgba(0, 0, 0, 0.10));
            box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 4px 3px -1px rgba(0, 0, 0, 0.55), 5px -3px 8px rgba(0, 0, 0, 0.30); }
        window.files-window .fm-shelf button.pill { box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 2px rgba(0, 0, 0, 0.32), 0 4px 3px -1px rgba(0, 0, 0, 0.45), 5px -3px 8px rgba(0, 0, 0, 0.25); }

        /* the status is a counter under glass, in a dark bezel */
        window.files-window .fm-status { border: none; background-image: linear-gradient(to bottom, alpha(white, 0.07), alpha(white, 0.0) 45%, alpha(black, 0.10));
            box-shadow: inset 0 1px 3px rgba(0, 0, 0, 0.65), 0 0 0 2px #1A1A1A, 0 0 0 3px #3A3A3A, 0 1px 0 3px alpha(white, 0.10); }
        window.files-window .fm-status.joined { margin-top: 8px; border-radius: 12px; }

        /* the details: the preview in a sunk well */
        window.files-window .fm-details .preview { border: none; background-color: alpha(@fg, 0.035);
            box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.07); }

        window.high-contrast.files-window button.kchip,
        window.high-contrast.files-window button.circle, window.high-contrast.files-window menubutton.circle > button, window.high-contrast.files-window .fm-shelf,
        window.high-contrast.files-window .fm-shelf .shelf-item, window.high-contrast.files-window .fm-shelf button.pill, window.high-contrast.files-window .fm-details button.pill,
        window.high-contrast.files-window .fm-details menubutton.pill > button, window.high-contrast.files-window .fm-side button.nav.on, window.high-contrast.files-window .tile-pic,
        window.high-contrast.files-window .fm-details .preview, window.high-contrast.files-window .fm-status {
            background: black; color: white; box-shadow: none; text-shadow: none; border: 1px solid white; transform: none; }
        window.high-contrast.files-window button.kchip.on,
        window.high-contrast.files-window .fm-side button.nav.on { border: 2px solid #FFD700; }
    """);
    Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
}

private FileMonitor? icons_monitor;
private uint icons_later;

/// The person's own icons (~/.local/share/icons) first and last in GTK's search, as the desktop has them: the shell
/// draws the folders there in the accent, and GTK 4 would show the installed crimson ones over them. Read again when
/// the shell has drawn them in another accent, which it marks in the theme's folder.
public void files_icons () {
    if (icons_monitor == null) {
        try {
            icons_monitor = File.new_build_filename (Environment.get_user_data_dir (), "icons", "CrimsonBanner", ".crimson-accent")
                .monitor_file (FileMonitorFlags.WATCH_MOVES);
            icons_monitor.changed.connect (() => {
                if (icons_later != 0) Source.remove (icons_later);
                icons_later = Timeout.add (500, () => { icons_later = 0; files_icons (); return Source.REMOVE; });
            });
        } catch (Error e) { }       // the folders then change the next time Files starts
    }
    var theme = Gtk.IconTheme.get_for_display (Gdk.Display.get_default ());
    var own = Path.build_filename (Environment.get_user_data_dir (), "icons");
    string[] path = { own };
    foreach (var d in theme.search_path) if (d != own) path += d;
    path += own;
    theme.search_path = path;
}

// ── what every window shares ──

/// Pictures of pictures (and of videos and PDFs, when another program has made a freedesktop.org thumbnail), made
/// small on a thread of their own, one at a time.
public class Thumbs : Object {
    private HashTable<string, Gdk.Texture> made = new HashTable<string, Gdk.Texture> (str_hash, str_equal);
    private GenericSet<string> asked = new GenericSet<string> (str_hash, str_equal);
    private AsyncQueue<string> queue = new AsyncQueue<string> ();
    private bool started;
    private Queue<string> videos = new Queue<string> ();
    private bool making;
    public signal void ready (string path, Gdk.Texture texture);

    private static string key (string path, int64 modified) { return path + ":" + modified.to_string (); }

    public Gdk.Texture? lookup (Entry e) { return made.lookup (key (e.path, e.modified)); }

    public void want (Entry e) {
        if (e.kind != FileKind.PICTURE && e.kind != FileKind.VIDEO && e.kind != FileKind.PDF) return;
        var k = key (e.path, e.modified);
        if (asked.contains (k)) return;
        asked.add (k);
        if (!started) { started = true; new Thread<void*> ("thumbnails", work); }
        queue.push ("%s\n%s\n%s\n%s".printf (e.path, e.modified.to_string (), e.kind == FileKind.PICTURE ? "p" : (e.kind == FileKind.VIDEO ? "v" : "o"), e.size.to_string ()));
    }

    private void* work () {
        while (true) {
            var job = queue.pop ();
            var parts = job.split ("\n");
            if (parts.length < 4) continue;
            var path = parts[0];
            Gdk.Pixbuf? pb = null;
            try {
                var md5 = Checksum.compute_for_string (ChecksumType.MD5, Filename.to_uri (path));
                foreach (var size in new string[] { "x-large", "large", "normal" }) {
                    var f = Path.build_filename (Environment.get_user_cache_dir (), "thumbnails", size, md5 + ".png");
                    if (!FileUtils.test (f, FileTest.EXISTS)) continue;
                    var kept = new Gdk.Pixbuf.from_file (f);
                    // one made before the file last changed shows what it was
                    var when = kept.get_option ("tEXt::Thumb::MTime");
                    if (when == null || when == parts[1]) { pb = kept; break; }
                }
            } catch (Error e) { pb = null; }
            if (pb == null && parts[2] == "p" && int64.parse (parts[3]) < 80 * 1024 * 1024) {
                try {
                    pb = new Gdk.Pixbuf.from_file_at_scale (path, 320, 320, true);
                    var turned = pb.apply_embedded_orientation ();
                    if (turned != null) pb = turned;
                } catch (Error e) { pb = null; }
            }
            if (pb == null && parts[2] == "v") {
                // once only: the job goes back in as "o" when its picture is made
                Idle.add (() => { videos.push_tail (job); if (!making) make_videos.begin (); return GLib.Source.REMOVE; });
            }
            if (pb == null) continue;
            var k = key (path, int64.parse (parts[1]));
            var done = pb;
            Idle.add (() => {
                var t = Gdk.Texture.for_pixbuf (done);
                made.insert (k, t);
                ready (path, t);
                return GLib.Source.REMOVE;
            });
        }
    }

    /// Pictures of videos, made one at a time by Video's own program, which keeps them where every program looks.
    private async void make_videos () {
        making = true;
        var exe = which ("crimson-video");
        while (exe != null && !videos.is_empty ()) {
            var job = videos.pop_head ();
            var parts = job.split ("\n");
            string said;
            if ((yield run_to_end ({ exe, "--thumbnail", parts[0] }, 20, out said)) == 0) queue.push ("%s\n%s\no\n%s".printf (parts[0], parts[1], parts[3]));
        }
        making = false;
    }
}

/// What every window of Files shares.
public class Hub : Object {
    public FilesStore store;
    public Bookmarks pins;
    public History history = new History ();
    public Thumbs thumbs = new Thumbs ();
    public string home;
    public bool sample;
    public GenericArray<Transfer> waiting = new GenericArray<Transfer> ();
    public Transfer? running;
    public string? note;                       // the last thing done, for the status strip
    private int64 last_tick;
    public signal void transfers_changed ();
    public signal void transfer_done (Transfer t);
    public signal void pins_changed ();
    public signal void touched (string dir);   // something changed in a folder Files changed itself

    public Hub (bool sample, string home, string store_file) {
        this.sample = sample;
        this.home = home;
        bool first = !exists (store_file);
        store = FilesStore.load (store_file);
        string text = "";
        if (!sample) { try { FileUtils.get_contents (bookmarks_file (), out text); } catch (Error e) { } }
        pins = Bookmarks.parse (text ?? "");      // there's no file until something is pinned: reading it leaves null
        history.moved_back.connect ((from, to) => follow (from, to));
        if (first && !sample) {
            store.import_shell (Path.build_filename (Environment.get_user_config_dir (), "redstaros", "settings.json"), pins);
            store.save ();
            save_pins ();
        }
    }

    public void save_pins () {
        if (!sample) {
            try {
                DirUtils.create_with_parents (Path.get_dirname (bookmarks_file ()), 0700);
                FileUtils.set_contents (bookmarks_file (), pins.to_text ());
            } catch (Error e) { warning ("%s", e.message); }
        }
        pins_changed ();
    }

    /// What's kept by path (stars, tags, the Shelf, pins, earlier versions) goes with files that moved.
    public void follow (string[] from, string[] to) {
        for (int i = 0; i < from.length; i++) {
            store.moved (from[i], to[i]);
            pins.moved (from[i], to[i]);
            versions_moved (from[i], to[i]);
        }
        save_pins ();
    }

    public void toggle_pin (string path) {
        if (pins.has (path)) pins.remove (path); else pins.add (path);
        save_pins ();
    }

    public void start (Transfer t) {
        t.keep_versions = store.versions;
        waiting.add (t);
        next ();
    }

    private void next () {
        if (running != null || waiting.length == 0) { transfers_changed (); return; }
        var t = waiting[0];
        waiting.remove_index (0);
        running = t;
        t.progress.connect (() => {
            var now = get_monotonic_time ();
            if (t.finished || now - last_tick > 150000) { last_tick = now; transfers_changed (); }
        });
        transfers_changed ();
        t.run.begin ((o, r) => {
            t.run.end (r);
            running = null;
            done (t);
            next ();
        });
    }

    private void done (Transfer t) {
        if (t.made_to.length > 0) {
            var s = new Step (t.move ? Did.MOVED : Did.COPIED, t.label);
            s.from = t.made_from.data;
            s.to = t.made_to.data;
            history.record (s);
            if (t.move) follow (t.made_from.data, t.made_to.data);
        }
        if (t.from_shelf) {
            // what didn't go (skipped, stopped or failed) goes back on the Shelf
            string[] left = {};
            foreach (var s in t.sources)
                if (!t.made_from.find_with_equal_func (s, str_equal) && Path.get_dirname (s) != t.dest && exists (s)) left += s;
            if (left.length > 0) store.shelve (left);
        }
        if (t.cancel.is_cancelled ()) note = "Stopped: " + t.label.down ();
        else if (t.errors.length == 0) note = t.label.replace ("Copying", "Copied").replace ("Moving", "Moved");
        else note = null;
        transfer_done (t);
        touched (t.dest);
        foreach (var s in t.made_from) touched (Path.get_dirname (s));
        foreach (var s in t.replaced) touched (Path.get_dirname (s));
    }

    /// Copies or moves things into a folder, after asking what to do about any already there. False when the person
    /// cancelled, so nothing was started. `from_shelf`: they leave the Shelf as they go. (`paths` is owned: the caller's
    /// own array is gone by the time a question has been answered.)
    public async bool send (Gtk.Window parent, owned string[] paths, string dest, bool move, bool from_shelf = false) {
        if (paths.length == 0) return false;
        var c = clashes (paths, dest);
        var t = new Transfer (paths, dest, move);
        t.remember_conflicts (c);
        var clash = Clash.KEEP_BOTH;
        if (c.length > 0) {
            int answer = yield Crimson.ask (parent, c.length == 1 ? "“%s” is already in %s".printf (c[0], Path.get_basename (dest))
                                                                  : "%d items are already in %s".printf (c.length, Path.get_basename (dest)),
                                            "Replacing puts what's there now in the Trash" + (store.versions ? ", and documents are kept as earlier versions." : "."),
                                            { "Cancel", "Skip", "Replace", "Keep both" }, 0, 3);
            if (answer == 2) answer = 3; else if (answer == 3) answer = 2;   // the buttons' order: the safe choice last
            if (answer == 0) return false;
            clash = answer == 1 ? Clash.SKIP : (answer == 2 ? Clash.KEEP_BOTH : Clash.REPLACE);
        }
        t.clash = clash;
        t.label = "%s %s to %s".printf (move ? "Moving" : "Copying", paths.length == 1 ? "“%s”".printf (Path.get_basename (paths[0])) : items_text (paths.length), Path.get_basename (dest));
        t.from_shelf = from_shelf;
        if (from_shelf) foreach (var p in paths) store.unshelve (p);
        start (t);
        return true;
    }

    /// What the status strip says about the copy under way.
    public string running_text () {
        var t = running;
        if (t == null) return "";
        int n = int.min (t.done_items + 1, t.total_items);
        return "%s %d of %d to %s".printf (t.move ? "Moving" : "Copying", n, t.total_items, Path.get_basename (t.dest));
    }
}

// ── the views ──

/// Marks the files a selection box is over while it's being drawn, as GTK selects them only when it's let go.
/// `view` is the list or grid that holds the rows.
private void show_band (Gtk.Widget view) {
    uint ticking = 0;
    var moves = new Gtk.EventControllerMotion ();
    moves.propagation_phase = Gtk.PropagationPhase.CAPTURE;
    moves.motion.connect ((x, y) => {
        if (ticking != 0 || (moves.get_current_event_state () & Gdk.ModifierType.BUTTON1_MASK) == 0) return;
        int without = 0;
        // every frame, as the box also grows while the view scrolls under a still pointer
        ticking = view.add_tick_callback (() => {
            Gtk.Widget? band = null;
            for (var c = view.get_first_child (); c != null; c = c.get_next_sibling ()) if (c.get_type ().name () == "GtkGizmo") band = c;   // (GTK gives the box no name here)
            Graphene.Rect box = {}, at = {};
            bool drawn = band != null && band.compute_bounds (view, out box);
            for (var c = view.get_first_child (); c != null; c = c.get_next_sibling ()) {
                if (c == band) continue;
                if (drawn && c.get_mapped () && c.compute_bounds (view, out at) && at.intersection (box, null)) c.add_css_class ("banded");
                else c.remove_css_class ("banded");
            }
            without = band != null ? 0 : without + 1;
            if (without < 3) return GLib.Source.CONTINUE;   // (the box comes a little after the first move)
            ticking = 0;
            return GLib.Source.REMOVE;
        });
    });
    view.add_controller (moves);
}

/// A file's row or tile, and the part of it that drags the file at any time.
private class FileHold : Object {
    public unowned Gtk.Widget w;
    public unowned Gtk.ListItem li;
    public unowned Gtk.Widget handle;         // its picture, with its name beside or below; or all of it, in columns
    public weak Miller? m;

    /// Whether the point is on the picture or the written name.
    public bool on_handle (double x, double y) {
        Graphene.Rect r;
        if (!handle.compute_bounds (w, out r)) return false;
        var name = handle.get_next_sibling () as Gtk.Label;
        Graphene.Point at = {};
        if (handle != w && name != null) {
            int tx, ty;
            name.get_layout_offsets (out tx, out ty);
            // a centred or wrapped name begins where its lines do
            Pango.Rectangle ink, lines;
            name.get_layout ().get_pixel_extents (out ink, out lines);
            Graphene.Point from = { tx + lines.x, ty + lines.y };
            if (name.compute_point (w, from, out at)) {
                Graphene.Rect text = Graphene.Rect () { origin = at, size = { lines.width, lines.height } };
                r = r.union (text);
            }
        }
        r = r.inset_r (-8, -8);               // a little round them too, for short names
        return r.contains_point ({ (float) x, (float) y });
    }
}

/// One folder in the columns view.
public class Miller : Object {
    public string dir;
    public GLib.ListStore store = new GLib.ListStore (typeof (Entry));
    public Gtk.MultiSelection sel;
    public Gtk.ListView view;
    public Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    public int filling;                       // the latest reading of the folder: an older one that ends later is dropped
    public bool quiet;                        // selection set by Files, not the person

    public Miller (string dir) {
        this.dir = dir;
        sel = new Gtk.MultiSelection (store);
    }

    /// The folder's files as they are now; what hasn't changed stays where it is.
    public void fill (GenericArray<Entry> now) {
        quiet = true;
        update_entries (store, now, true);
        quiet = false;
    }

    public GenericArray<Entry> chosen () {
        var l = new GenericArray<Entry> ();
        for (uint i = 0; i < store.get_n_items (); i++) if (sel.is_selected (i)) l.add ((Entry) store.get_item (i));
        return l;
    }

    /// Chooses these and nothing else, as Files does it itself.
    public void select_named (string[] paths) {
        var want = new GenericSet<string> (str_hash, str_equal);
        foreach (var p in paths) want.add (p);
        bool same = true;
        for (uint i = 0; i < store.get_n_items (); i++) if (sel.is_selected (i) != want.contains (((Entry) store.get_item (i)).path)) same = false;
        if (same) return;
        quiet = true;
        sel.unselect_all ();
        bool seen = false;
        for (uint i = 0; i < store.get_n_items (); i++) {
            if (!want.contains (((Entry) store.get_item (i)).path)) continue;
            sel.select_item (i, false);
            if (!seen) view.scroll_to (i, Gtk.ListScrollFlags.NONE, null);
            seen = true;
        }
        quiet = false;
    }
}

/// One place shown: a folder, the Trash, Recent, Starred, a tag or a search; as a list, a grid or columns.
public class Pane : Object {
    public weak FilesWindow win;
    public Hub hub;
    public string location = "";
    public string search_root = "";
    public string search_query = "";
    public ViewMode mode = ViewMode.LIST;
    public GenericArray<string> back = new GenericArray<string> ();
    public GenericArray<string> forward = new GenericArray<string> ();
    public GLib.ListStore store = new GLib.ListStore (typeof (Entry));
    public Gtk.FilterListModel filtered;
    public Gtk.SortListModel sorted;
    public Gtk.MultiSelection selection;
    private Gtk.CustomFilter filter;
    public KindGroup group = KindGroup.ALL;
    public bool active;
    public string? problem;
    public bool loaded;

    public Gtk.Box widget = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    public Gtk.Box head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.Label head_name = new Gtk.Label ("");
    private Gtk.Label head_place = new Gtk.Label ("");
    public Gtk.Box bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
    private Gtk.Stack stack = new Gtk.Stack ();
    public Gtk.ColumnView list;
    public Gtk.GridView grid;
    private Gtk.Box millers_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.ScrolledWindow millers_scroll = new Gtk.ScrolledWindow ();
    public GenericArray<Miller> millers = new GenericArray<Miller> ();
    public GenericArray<Entry> picks = new GenericArray<Entry> ();   // the columns view's choice
    public bool own_view;                    // the second of two side by side: the folders' views don't change it
    private bool through_columns;            // going where a column was clicked: the view stays
    public SearchLimits limits = new SearchLimits ();
    private string typed = "";               // the start of a name, typed to go to it
    private uint typed_id;
    private Gtk.ColumnViewColumn col_name;
    private Gtk.ColumnViewColumn col_kind;
    private Gtk.ColumnViewColumn col_size;
    private Gtk.ColumnViewColumn col_mod;
    private Gtk.Box empty = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Image empty_icon = new Gtk.Image ();
    private Gtk.Label empty_title = new Gtk.Label ("");
    private Gtk.Label empty_body = new Gtk.Label ("");
    private Gtk.PopoverMenu menu;
    private GenericArray<FileMonitor> monitors = new GenericArray<FileMonitor> ();
    private string shown = "";               // the place whose files are in the list now
    private uint reload_id;
    private Cancellable? loading;
    private HashTable<string, Entry> by_path = new HashTable<string, Entry> (str_hash, str_equal);
    private bool setting_sort;
    private bool splitting;
    private bool split_now;
    private uint width_id;
    private Gtk.ScrolledWindow list_scroll = new Gtk.ScrolledWindow ();
    public signal void changed ();
    public signal void selection_updated ();
    public signal void picked_here ();

    public Pane (FilesWindow win, string start, ViewMode mode, bool own_view = false) {
        this.own_view = own_view;
        this.win = win;
        hub = win.hub;
        this.mode = mode;
        widget.add_css_class ("fm-pane");
        widget.hexpand = true;
        widget.vexpand = true;

        head.add_css_class ("pane-head");
        head_name.add_css_class ("heading");
        head_name.ellipsize = Pango.EllipsizeMode.END;
        head_place.add_css_class ("caption");
        head_place.ellipsize = Pango.EllipsizeMode.START;
        head_place.hexpand = true;
        head_place.xalign = 0;
        head.append (head_name);
        head.append (head_place);
        head.visible = false;
        widget.append (head);
        bar.add_css_class ("pane-bar");
        bar.visible = false;
        widget.append (bar);

        filter = new Gtk.CustomFilter ((o) => keep ((Entry) o));
        filtered = new Gtk.FilterListModel (store, filter);
        build_list ();
        var multi = new Gtk.MultiSorter ();
        multi.append (new Gtk.CustomSorter ((a, b) => folders_first ((Entry) a, (Entry) b)));
        multi.append (list.sorter);
        sorted = new Gtk.SortListModel (filtered, multi);
        selection = new Gtk.MultiSelection (sorted);
        list.model = selection;
        build_grid ();
        grid.model = selection;
        selection.selection_changed.connect (() => selection_updated ());
        list.sorter.changed.connect (() => {
            if (setting_sort || !is_folder_place (this.location)) return;
            var cs = list.sorter as Gtk.ColumnViewSorter;
            if (cs == null || cs.primary_sort_column == null) return;
            var c = cs.primary_sort_column;
            hub.store.sort = c == col_kind ? "kind" : (c == col_size ? "size" : (c == col_mod ? "modified" : "name"));
            hub.store.descending = cs.primary_sort_order == Gtk.SortType.DESCENDING;
            hub.store.save ();
        });
        apply_sort ();

        millers_scroll.child = millers_box;
        millers_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        millers_scroll.add_css_class ("miller-scroll");

        empty.add_css_class ("fm-empty");
        empty.focusable = true;                  // so the keys (paste, undo) work in an empty folder too
        empty.halign = Gtk.Align.CENTER;
        empty.valign = Gtk.Align.CENTER;
        empty_icon.pixel_size = 40;
        empty_icon.add_css_class ("dim");
        empty_title.add_css_class ("title");
        empty_body.add_css_class ("caption");
        empty_body.wrap = true;
        empty_body.justify = Gtk.Justification.CENTER;
        empty_body.max_width_chars = 46;
        empty.append (empty_icon);
        empty.append (empty_title);
        empty.append (empty_body);

        list_scroll.child = list;
        list_scroll.hadjustment.notify["page-size"].connect (() => fit_columns ());
        var grid_scroll = new Gtk.ScrolledWindow ();
        grid_scroll.child = grid;
        stack.add_named (list_scroll, "list");
        stack.add_named (grid_scroll, "grid");
        stack.add_named (millers_scroll, "columns");
        stack.add_named (empty, "empty");
        stack.vexpand = true;
        widget.append (stack);
        foreach (var s in new Gtk.Widget[] { list_scroll, grid_scroll, empty }) background_menu (s);

        menu = new Gtk.PopoverMenu.from_model (null);
        menu.has_arrow = false;
        menu.halign = Gtk.Align.START;
        menu.set_parent (widget);

        // a click anywhere in the pane makes it the one the toolbar works on
        var take = new Gtk.GestureClick ();
        take.button = 0;
        take.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        take.pressed.connect (() => picked_here ());
        // Observe focus without competing with GTK’s native selection gestures.
        var focus = new Gtk.EventControllerFocus ();
        focus.enter.connect (() => picked_here ());
        widget.add_controller (focus);
        widget.add_controller (take);

        // dropped on the pane: into the folder it shows
        var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY | Gdk.DragAction.MOVE);
        drop.preload = true;
        drop.enter.connect ((x, y) => preferred_action (drop, this.location));
        drop.motion.connect ((x, y) => preferred_action (drop, this.location));
        drop.drop.connect ((v, x, y) => dropped (drop, v, this.location));
        stack.add_controller (drop);
        // A press that can drag a file never starts a selection box: GTK's own would begin with the drag, and stay
        // on the screen while the file is moved.
        var press = new Gtk.GestureClick ();
        press.button = Gdk.BUTTON_PRIMARY;
        press.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        press.pressed.connect ((n, x, y) => {
            bool boxes = !drags_at (x, y, press.get_current_event_state ());
            if (list.enable_rubberband != boxes) list.enable_rubberband = boxes;
            if (grid.enable_rubberband != boxes) grid.enable_rubberband = boxes;
            foreach (var m in millers) if (m.view.enable_rubberband != boxes) m.view.enable_rubberband = boxes;
        });
        stack.add_controller (press);

        hub.touched.connect ((dir) => { if (dir == this.location || (this.location == TRASH && dir == trash_home ())) reload_soon (); });
        hub.thumbs.ready.connect ((path, t) => {
            var e = by_path.lookup (path);
            if (e != null) { e.thumb = t; e.changed (); }
        });
        hub.store.changed.connect (() => { if (group == KindGroup.TAGGED || this.location.has_prefix (TAG) || this.location == STARRED) reload_soon (); });
        typing ();
        go (start, false);
    }

    // ── what it shows ──

    public string title {
        owned get {
            if (location == TRASH) return "Trash";
            if (location == RECENT) return "Recent";
            if (location == STARRED) return "Starred";
            if (location == SEARCH) return "“%s”".printf (search_query);
            if (location.has_prefix (TAG)) return location.substring (TAG.length);
            if (location == hub.home) return "Home";
            if (location == "/") return "This computer";
            string? top;
            var arch = archive_source (location, out top);
            if (arch != null && location == top) return Path.get_basename (arch);
            return Path.get_basename (location);
        }
    }

    /// The folder new things go into: the place shown, when it's a folder.
    public string? folder { owned get { return is_folder_place (location) ? location : null; } }

    private bool keep (Entry e) {
        bool all = location == TRASH || location == RECENT || location == STARRED || location.has_prefix (TAG);
        if (e.hidden && !hub.store.show_hidden && !all) return false;
        if (group == KindGroup.ALL) return true;
        if (group == KindGroup.TAGGED) return hub.store.tagged (e.path);
        return group_of (e.kind) == group;
    }

    /// How many of each kind there are here (hidden files counted only when shown).
    public int[] counts () {
        var n = new int[KIND_GROUPS];
        bool all = location == TRASH || location == RECENT || location == STARRED || location.has_prefix (TAG);
        for (uint i = 0; i < store.get_n_items (); i++) {
            var e = (Entry) store.get_item (i);
            if (e.hidden && !hub.store.show_hidden && !all) continue;
            n[KindGroup.ALL]++;
            n[group_of (e.kind)]++;
            if (hub.store.tagged (e.path)) n[KindGroup.TAGGED]++;
        }
        return n;
    }

    public void set_group (KindGroup g) {
        group = g;
        filter.changed (Gtk.FilterChange.DIFFERENT);
        show_view ();
        if (mode == ViewMode.COLUMNS) rebuild_millers ();
        changed ();
    }

    public void refilter () {
        filter.changed (Gtk.FilterChange.DIFFERENT);
        show_view ();
        if (mode == ViewMode.COLUMNS) rebuild_millers ();
        changed ();
    }

    public void apply_sort () {
        setting_sort = true;
        var by = sort_from_id (hub.store.sort);
        var c = by == SortBy.KIND ? col_kind : (by == SortBy.SIZE ? col_size : (by == SortBy.MODIFIED ? col_mod : col_name));
        list.sort_by_column (c, hub.store.descending ? Gtk.SortType.DESCENDING : Gtk.SortType.ASCENDING);
        setting_sort = false;
        if (loaded && mode == ViewMode.COLUMNS) rebuild_millers ();
    }

    /// What's chosen: the columns view's pick, else the selection.
    public GenericArray<Entry> selected () {
        var l = new GenericArray<Entry> ();
        if (mode == ViewMode.COLUMNS && is_folder_place (location)) {
            foreach (var e in picks) l.add (e);
            return l;
        }
        // Snapshot owned entries; a model change can leave a selected position without an item.
        for (uint i = 0; i < sorted.get_n_items (); i++) {
            if (!selection.is_selected (i)) continue;
            var entry = sorted.get_item (i) as Entry;
            if (entry != null) l.add (entry);
        }
        return l;
    }

    public void select_all () {
        if (mode == ViewMode.COLUMNS && is_folder_place (location)) { if (millers.length > 0) millers[millers.length - 1].sel.select_all (); }
        else selection.select_all ();
    }

    public void unselect () {
        if (mode == ViewMode.COLUMNS && is_folder_place (location)) { if (millers.length > 0) millers[millers.length - 1].sel.unselect_all (); }
        else selection.unselect_all ();
    }

    /// Chooses the file before or after the one that's chosen (`way` -1 or 1), for the preview: it, or null at the end.
    public Entry? choose_beside (int way) {
        ListModel files = sorted;
        Miller? m = null;
        if (mode == ViewMode.COLUMNS && is_folder_place (location)) {
            // a folder that's open is chosen in the column before
            if (picks.length == 0) return null;
            var dir = Path.get_dirname (picks[0].path);
            foreach (var each in millers) if (each.dir == dir) m = each;
            if (m == null) return null;
            files = m.store;
        }
        int now = -1;
        for (uint i = 0; i < files.get_n_items () && now < 0; i++) if (m != null ? m.sel.is_selected (i) : selection.is_selected (i)) now = (int) i;
        int to = now + way;
        if (now < 0 || to < 0 || to >= files.get_n_items ()) return null;
        var e = (Entry) files.get_item (to);
        if (m == null) show_at (to);
        else {
            if (m.dir != location) { through_columns = true; go (m.dir); through_columns = false; }
            picks = new GenericArray<Entry> ();
            picks.add (e);
            m.select_named ({ e.path });
            changed ();
        }
        return e;
    }

    /// Selects the file at `pos` in the list or grid, scrolled to, with the keys.
    private void show_at (uint pos) {
        var how = Gtk.ListScrollFlags.FOCUS | Gtk.ListScrollFlags.SELECT;
        if (mode == ViewMode.GRID) grid.scroll_to (pos, how, null);
        else list.scroll_to (pos, null, how, null);
    }

    /// Typing goes to the file whose name begins with it; Space looks at what's selected.
    private void typing () {
        var keys = new Gtk.EventControllerKey ();
        // before the views, which select with Space
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((key, code, state) => {
            if ((state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK | Gdk.ModifierType.SUPER_MASK)) != 0) return false;
            unichar c = Gdk.keyval_to_unicode (key);
            if (c == 0 || !c.isprint () || !win.files_have_keys ()) return false;
            for (var w = win.get_focus (); w != null && w != stack; w = w.get_parent ()) if (w.get_css_name () == "header") return false;
            // a space is part of a name only where one goes on that way
            if (c == ' ' && (typed == "" || !type_ahead (typed + " "))) { typed = ""; win.preview (this); return true; }
            typed += c.to_string ();
            if (typed_id != 0) GLib.Source.remove (typed_id);
            typed_id = Timeout.add (1000, () => { typed_id = 0; typed = ""; return GLib.Source.REMOVE; });
            if (c != ' ') type_ahead (typed);
            return true;
        });
        stack.add_controller (keys);
    }

    /// Goes to the next file whose name begins with `text`; false when there's none.
    private bool type_ahead (string text) {
        ListModel files = sorted;
        Gtk.SelectionModel sel = selection;
        Miller? m = null;
        if (mode == ViewMode.COLUMNS && is_folder_place (location)) {
            var has = win.get_focus ();
            foreach (var each in millers) { m = each; if (has != null && has.is_ancestor (each.view)) break; }
            if (m == null) return false;
            files = m.store;
            sel = m.sel;
        }
        uint from = 0;
        for (uint i = 0; i < files.get_n_items (); i++) if (sel.is_selected (i)) { from = text.char_count () == 1 ? i + 1 : i; break; }
        uint pos = jump_to (files, text, from);
        if (pos == uint.MAX) return false;
        if (m != null) m.view.scroll_to (pos, Gtk.ListScrollFlags.FOCUS | Gtk.ListScrollFlags.SELECT, null);
        else show_at (pos);
        return true;
    }

    public string[] selected_paths () {
        string[] p = {};
        foreach (var e in selected ()) p += e.path;
        return p;
    }

    /// The columns view's choice, when it's in this folder.
    private string[] picks_in (string dir) {
        string[] p = {};
        foreach (var e in picks) if (Path.get_dirname (e.path) == dir) p += e.path;
        return p;
    }

    /// The list's selection, put back after the files were read again, without moving the view.
    private void reselect (string[] paths) {
        var now = selected_paths ();
        var want = new GenericSet<string> (str_hash, str_equal);
        foreach (var p in paths) if (by_path.contains (p)) want.add (p);
        bool same = now.length == want.length;
        foreach (var p in now) if (!want.contains (p)) same = false;
        if (same) return;
        selection.unselect_all ();
        for (uint i = 0; i < sorted.get_n_items (); i++)
            if (want.contains (((Entry) sorted.get_item (i)).path)) selection.select_item (i, false);
    }

    public void select_paths (string[] paths) {
        if (mode == ViewMode.COLUMNS && is_folder_place (location) && paths.length > 0) {
            var found = new GenericArray<Entry> ();
            foreach (var p in paths) { var e = by_path.lookup (p); if (e != null) found.add (e); }
            if (found.length == 0) return;
            picks = found;
            if (millers.length > 0) millers[millers.length - 1].select_named (picks_in (location));
            changed ();
            return;
        }
        var want = new GenericSet<string> (str_hash, str_equal);
        foreach (var p in paths) want.add (p);
        selection.unselect_all ();
        uint first = Gtk.INVALID_LIST_POSITION;
        for (uint i = 0; i < sorted.get_n_items (); i++) {
            if (want.contains (((Entry) sorted.get_item (i)).path)) {
                selection.select_item (i, false);
                if (first == Gtk.INVALID_LIST_POSITION) first = i;
            }
        }
        if (first != Gtk.INVALID_LIST_POSITION) {
            if (mode == ViewMode.GRID) grid.scroll_to (first, Gtk.ListScrollFlags.FOCUS, null);
            else list.scroll_to (first, null, Gtk.ListScrollFlags.FOCUS, null);
        }
    }

    // ── going places ──

    public void go (string loc, bool remember = true, string? select = null) {
        if (remember && location != "" && location != loc) {
            back.add (location);
            forward.remove_range (0, forward.length);
        }
        var was = location;
        location = loc;
        if (loc != was) {
            group = KindGroup.ALL;
            if (loc != SEARCH) { limits = new SearchLimits (); if (!own_view) mode = view_for (loc, was); }
            if (!(mode == ViewMode.COLUMNS && picks.length == 1 && picks[0].path == loc)) picks = new GenericArray<Entry> ();
            setting_sort = true;
            if (loc == TRASH || loc == RECENT) list.sort_by_column (col_mod, Gtk.SortType.DESCENDING);
            else if (!is_folder_place (was) && was != "") apply_sort ();
            setting_sort = false;
            if (loc == SEARCH || loc == RECENT || loc == STARRED || loc.has_prefix (TAG)) { col_kind.title = "In"; col_mod.title = loc == RECENT ? "Used" : "Modified"; }
            else if (loc == TRASH) { col_kind.title = "Was in"; col_mod.title = "Deleted"; }
            else { col_kind.title = "Kind"; col_mod.title = "Modified"; }
        }
        load.begin (select);
    }

    /// The view a place opens in: its own, if one was chosen there, else the usual one. In columns the folders above
    /// and below stay in columns.
    private ViewMode view_for (string loc, string was) {
        if (through_columns) return mode;
        var own = hub.store.view_of (loc);
        if (own != null) return view_from (own);
        if (mode == ViewMode.COLUMNS && is_folder_place (loc) && is_folder_place (was) &&
            (loc.has_prefix (was == "/" ? was : was + "/") || was.has_prefix (loc == "/" ? loc : loc + "/"))) return mode;
        return view_from (hub.store.view);
    }

    /// The view the person chose, kept for this place.
    public void choose_view (ViewMode m) {
        set_mode (m);
        if (!own_view && location != SEARCH) hub.store.set_view (location, view_id (m));
    }

    public void go_back () {
        if (back.length == 0) return;
        forward.add (location);
        var to = back[back.length - 1];
        back.remove_index (back.length - 1);
        go (to, false);
    }

    public void go_forward () {
        if (forward.length == 0) return;
        back.add (location);
        var to = forward[forward.length - 1];
        forward.remove_index (forward.length - 1);
        go (to, false);
    }

    public void go_up () {
        if (location == SEARCH) { go (search_root); return; }
        if (!is_folder_place (location) || location == "/") return;
        string? top;
        var arch = archive_source (location, out top);
        if (arch != null && location == top) { go (Path.get_dirname (arch), true, arch); return; }
        go (Path.get_dirname (location), true, location);
    }

    public void search (string q) {
        var text = q.strip ();
        if (text == "") {
            if (location == SEARCH) go (search_root, false);
            return;
        }
        if (location != SEARCH) {
            if (!is_folder_place (location)) return;
            search_root = location;
        }
        search_query = text;
        if (location == SEARCH) load.begin (null);
        else go (SEARCH);
    }

    public void reload_soon () {
        if (reload_id != 0) return;
        reload_id = Timeout.add (250, () => { reload_id = 0; load.begin (null); return GLib.Source.REMOVE; });
    }

    public async void load (string? select) {
        if (loading != null) loading.cancel ();
        var c = new Cancellable ();
        loading = c;
        var keep_selected = select != null ? new string[] { select } : selected_paths ();
        GenericArray<Entry> got = new GenericArray<Entry> ();
        string? trouble = null;
        if (location == TRASH) got = yield list_trash ();
        else if (location == RECENT) got = recent_entries ();
        else if (location == STARRED) got = paths_entries (hub.store.starred.data);
        else if (location.has_prefix (TAG)) got = tagged_entries (location.substring (TAG.length));
        else if (location == SEARCH) {
            try { got = yield search_below (search_root, search_query, hub.store.show_hidden, 2000, c, limits); }
            catch (Error e) { if (e is IOError.CANCELLED) return; trouble = e.message; }
        } else {
            try { got = yield list_folder (location, c); }
            catch (Error e) { if (e is IOError.CANCELLED) return; trouble = e.message; }
        }
        if (c.is_cancelled ()) return;
        problem = trouble;
        foreach (var e in got) {
            var t = hub.thumbs.lookup (e);
            if (t != null) e.thumb = t;
        }
        // the same place read again changes only what's different, so the view stays where it was scrolled to
        var place = location == SEARCH ? "%s%s\n%s\n%d %d".printf (SEARCH, search_root, search_query, limits.age, limits.size) : location;
        bool again = loaded && place == shown;
        shown = place;
        // the files have the keys: they keep them in the new place, rather than some button beside them
        var has = win.get_focus ();
        bool mine = !again && (has == null || has.is_ancestor (stack) || (!loaded && win.active == this && !(has is Gtk.Editable)));
        if (again) update_entries (store, got, false);
        else store.splice (0, store.get_n_items (), got.data);
        by_path.remove_all ();
        for (uint i = 0; i < store.get_n_items (); i++) {
            var e = (Entry) store.get_item (i);
            by_path.insert (e.path, e);
        }
        var still = new GenericArray<Entry> ();
        foreach (var e in picks) {
            var now = Path.get_dirname (e.path) == location ? by_path.lookup (e.path) : e;
            if (now != null) still.add (now);
        }
        picks = still;
        loaded = true;
        watch ();
        update_bar ();
        show_view ();
        if (mode == ViewMode.COLUMNS) rebuild_millers ();
        if (select == null && again) reselect (keep_selected);
        else select_paths (keep_selected);
        // once the new rows are laid out, as there's nothing to give the keys to before
        if (mine) Idle.add (() => {
            var now = win.get_focus ();
            if (now == null || !(now is Gtk.Editable || now.is_ancestor (stack))) take_keys ();
            return GLib.Source.REMOVE;
        }, Priority.LOW);
        if (location == hub.home + "/Downloads" || location == Environment.get_user_special_dir (UserDirectory.DOWNLOAD)) {
            hub.store.downloads_seen = new DateTime.now_utc ().to_unix ();
            hub.store.save ();
        }
        changed ();
    }

    private GenericArray<Entry> paths_entries (string[] paths) {
        var l = new GenericArray<Entry> ();
        foreach (var p in paths) {
            if (!exists (p)) continue;
            var e = Entry.for_path (p);
            e.place = Path.get_dirname (p);
            l.add (e);
        }
        return l;
    }

    private GenericArray<Entry> tagged_entries (string tag) {
        string[] paths = {};
        foreach (var k in hub.store.tags.get_keys ()) if (hub.store.has_tag (k, tag)) paths += k;
        return paths_entries (paths);
    }

    private GenericArray<Entry> recent_entries () {
        var l = new GenericArray<Entry> ();
        if (hub.sample) return paths_entries (hub.store.starred.data);
        foreach (var info in Gtk.RecentManager.get_default ().get_items ()) {
            var uri = info.get_uri ();
            if (!uri.has_prefix ("file://")) continue;
            string path;
            try { path = Filename.from_uri (uri); } catch (Error e) { continue; }
            if (!exists (path)) continue;
            var e = Entry.for_path (path);
            e.place = Path.get_dirname (path);
            var when = info.get_modified ();
            if (when != null) e.modified = when.to_unix ();
            l.add (e);
            if (l.length >= 200) break;
        }
        return l;
    }

    private void watch () {
        foreach (var m in monitors) m.cancel ();
        monitors.remove_range (0, monitors.length);
        if (hub.sample) return;
        if (is_folder_place (location)) watch_folder (location);
        else if (location == TRASH) foreach (var t in trash_dirs ()) watch_folder (Path.build_filename (t, "files"));
    }

    private void watch_folder (string dir) {
        try {
            var monitor = File.new_for_path (dir).monitor_directory (FileMonitorFlags.WATCH_MOVES, null);
            monitor.changed.connect ((f, other, ev) => {
                if (ev == FileMonitorEvent.CHANGES_DONE_HINT && hub.store.versions && f.get_path () != null) {
                    var e = Entry.for_path (f.get_path ());
                    if (versionable (e)) keep_version.begin (e.path, (o, r) => { try { keep_version.end (r); } catch (Error err) { } });
                }
                reload_soon ();
            });
            monitors.add (monitor);
        } catch (Error e) { }
    }

    public void set_mode (ViewMode m) {
        mode = m;
        if (m == ViewMode.COLUMNS) rebuild_millers ();
        show_view ();
        changed ();
    }

    private void show_view () {
        if (!loaded) return;
        if (filtered.get_n_items () == 0 && !(mode == ViewMode.COLUMNS && is_folder_place (location))) {
            fill_empty ();
            stack.visible_child_name = "empty";
            return;
        }
        if (mode == ViewMode.COLUMNS && is_folder_place (location)) stack.visible_child_name = "columns";
        else stack.visible_child_name = mode == ViewMode.GRID ? "grid" : "list";
    }

    private void take_keys () {
        switch (stack.visible_child_name) {
        case "empty": empty.grab_focus (); break;
        case "grid": grid.grab_focus (); break;
        case "columns": if (millers.length > 0) millers[millers.length - 1].view.grab_focus (); break;
        default: list.grab_focus (); break;
        }
    }

    private void fill_empty () {
        string icon = "folder-symbolic";
        string t;
        string b;
        if (problem != null) { icon = "dialog-warning-symbolic"; t = "Couldn't open this"; b = problem; }
        else if (group != KindGroup.ALL) { t = "No %s here".printf (group_name (group).down ()); b = "Choose All above to see everything in this folder."; }
        else if (location == TRASH) { icon = "user-trash-symbolic"; t = "The Trash is empty"; b = "What you delete waits here until the Trash is emptied."; }
        else if (location == RECENT) { icon = "document-open-recent-symbolic"; t = "Nothing opened lately"; b = "Files you open show here, newest first."; }
        else if (location == STARRED) { icon = "starred-symbolic"; t = "Nothing starred"; b = "Star a file or folder from its menu, and it's here wherever it lives."; }
        else if (location.has_prefix (TAG)) { icon = "tag-symbolic"; t = "Nothing tagged “%s”".printf (location.substring (TAG.length)); b = "Tag files from the panel on the right."; }
        else if (location == SEARCH && !limits.any) { icon = "system-search-symbolic"; t = "Nothing like that"; b = "Choose another date or size above to see more."; }
        else if (location == SEARCH) { icon = "system-search-symbolic"; t = "Nothing called “%s”".printf (search_query); b = "Searched %s and every folder in it.".printf (Path.get_basename (search_root)); }
        else { t = "This folder is empty"; b = "Drop files here, or make a folder with Ctrl+Shift+N."; }
        empty_icon.icon_name = icon;
        empty_title.label = t;
        empty_body.label = b;
    }

    /// The line above the files for places with things of their own to do.
    private void update_bar () {
        var c = bar.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); bar.remove (c); c = n; }
        string? top;
        var arch = is_folder_place (location) ? archive_source (location, out top) : null;
        var words = new Gtk.Label ("");
        words.hexpand = true;
        words.xalign = 0;
        words.wrap = true;
        bar.append (words);
        if (location == TRASH) {
            int n = (int) store.get_n_items ();
            words.label = n == 0 ? "The Trash is empty." : "%s in the Trash. They're deleted for good when it's emptied.".printf (items_text (n));
            var r = Crimson.pill ("Restore");
            r.action_name = "win.restore";
            bar.append (r);
            var e = Crimson.pill ("Empty Trash");
            e.add_css_class ("danger");          // it destroys: the danger colour, not the accent (DESIGN.md)
            e.action_name = "win.empty-trash";
            e.sensitive = n > 0;
            bar.append (e);
        } else if (location == RECENT) {
            words.label = "Files you've opened, newest first.";
            var r = Crimson.pill ("Clear Recent");
            r.action_name = "win.clear-recent";
            bar.append (r);
        } else if (location == SEARCH) {
            int n = (int) store.get_n_items ();
            words.label = "%s below %s%s".printf (n == 0 ? "Nothing found" : "%s found".printf (n == 1 ? "1" : n.to_string ()),
                                                  search_root == hub.home ? "Home" : Path.get_basename (search_root), n >= 500 ? " (the first 500)" : "");
        } else if (arch != null) {
            words.label = "Inside %s. Changes here stay here: extract it to keep them.".printf (Path.get_basename (arch));
            var x = Crimson.pill ("Extract here", true);
            x.clicked.connect (() => win.extract_archive.begin (arch, Path.get_dirname (arch)));
            bar.append (x);
            var y = Crimson.pill ("Extract to…");
            y.clicked.connect (() => win.extract_archive.begin (arch, null));
            bar.append (y);
        } else {
            bar.visible = false;
            return;
        }
        bar.visible = true;
    }

    public void set_split (bool split) {
        head.visible = split;
        split_now = split;
        splitting = true;
        col_name.fixed_width = split ? int.min (hub.store.name_width, 260) : hub.store.name_width;
        splitting = false;
        col_kind.visible = !split;
        col_mod.fixed_width = split ? 130 : 150;
        col_size.fixed_width = split ? 84 : 100;
        fit_columns ();
        if (split) widget.add_css_class ("split"); else widget.remove_css_class ("split");
    }

    /// The name keeps the width it was dragged to while everything fits; in less room it gives way, so the other
    /// columns stay in sight.
    private void fit_columns () {
        int page = (int) list_scroll.hadjustment.page_size;
        if (page <= 0) return;
        int others = (col_kind.visible ? col_kind.fixed_width : 0) + col_size.fixed_width + col_mod.fixed_width + 30;
        int want = split_now ? int.min (hub.store.name_width, 260) : hub.store.name_width;
        int w = int.max (140, int.min (want, page - others));
        if (w == col_name.fixed_width) return;
        splitting = true;
        col_name.fixed_width = w;
        splitting = false;
    }

    public void set_active (bool on) {
        active = on;
        if (on) widget.add_css_class ("active"); else widget.remove_css_class ("active");
    }

    public void update_head () {
        head_name.label = title;
        head_place.label = is_folder_place (location) ? place_text (Path.get_dirname (location), hub.home) : "";
    }

    // ── the list ──

    private Gtk.ColumnViewColumn column (string title, owned Gtk.CustomSorter sorter, bool expand, owned SetupCell setup, owned BindCell bind) {
        var f = new Gtk.SignalListItemFactory ();
        f.setup.connect ((o) => {
            var li = (Gtk.ListItem) o;
            var w = setup ();
            // Only the name cell's icon starts a file drag; other cells remain selection surfaces.
            wire (w, li, null, title == "Name" ? w.get_first_child () : null);
            li.child = w;
        });
        f.bind.connect ((o) => {
            var li = (Gtk.ListItem) o;
            var e = (Entry) li.item;
            var w = li.child;
            bind (w, e);
            ulong id = e.changed.connect (() => bind (w, e));
            w.set_data<ulong> ("changed", id);
            w.set_data<Entry> ("entry", e);
        });
        f.unbind.connect ((o) => {
            var li = (Gtk.ListItem) o;
            var w = li.child;
            var e = w.get_data<Entry> ("entry");
            ulong id = w.get_data<ulong> ("changed");
            if (e != null && id != 0) SignalHandler.disconnect (e, id);
            w.set_data<Entry> ("entry", null);
        });
        var c = new Gtk.ColumnViewColumn (title, f);
        c.sorter = sorter;
        c.expand = expand;
        c.resizable = true;
        return c;
    }

    private void build_list () {
        list = new Gtk.ColumnView (null);
        list.show_row_separators = false;
        list.show_column_separators = false;
        list.enable_rubberband = true;
        list.reorderable = false;
        col_name = column ("Name", new Gtk.CustomSorter ((a, b) => compare_entries ((Entry) a, (Entry) b, SortBy.NAME)), false,
            () => {
                var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
                row.add_css_class ("name-cell");
                var img = new Gtk.Image ();
                img.pixel_size = 18;
                row.append (img);
                var l = new Gtk.Label ("");
                l.xalign = 0;
                l.ellipsize = Pango.EllipsizeMode.END;
                l.hexpand = true;
                l.width_chars = 6;
                row.append (l);
                var tags = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
                row.append (tags);
                var star = new Gtk.Image.from_icon_name ("starred-symbolic");
                star.pixel_size = 12;
                star.add_css_class ("star");
                row.append (star);
                return row;
            }, (w, e) => name_cell ((Gtk.Box) w, e, 18));
        col_kind = column ("Kind", new Gtk.CustomSorter ((a, b) => compare_entries ((Entry) a, (Entry) b, SortBy.KIND)), false,
            () => muted_label (), (w, e) => {
                var l = (Gtk.Label) w;
                if (e.place != null && location != SEARCH) l.label = place_text (e.place, hub.home);
                else if (e.place != null) l.label = e.place == search_root ? "Here" : e.place.substring (int.min (search_root.length + 1, e.place.length)).replace ("/", " › ");
                else l.label = kind_name (e.kind) + (e.is_link ? " (link)" : "");
            });
        col_size = column ("Size", new Gtk.CustomSorter ((a, b) => compare_entries ((Entry) a, (Entry) b, SortBy.SIZE)), false,
            () => muted_label (true), (w, e) => {
                var l = (Gtk.Label) w;
                if (!e.is_dir) { l.label = file_size_text (e.size); return; }
                if (e.items >= 0) { l.label = items_text (e.items); return; }
                l.label = "";
                if (e.items == -1) {
                    e.items = -2;
                    count_items.begin (e.path, hub.store.show_hidden, null, (o, r) => { e.items = count_items.end (r); e.changed (); });
                }
            });
        col_mod = column ("Modified", new Gtk.CustomSorter ((a, b) => compare_entries ((Entry) a, (Entry) b, SortBy.MODIFIED)), false,
            () => muted_label (true), (w, e) => { ((Gtk.Label) w).label = when_text (e.modified); });
        col_kind.fixed_width = 170;
        col_size.fixed_width = 100;
        col_mod.fixed_width = 150;
        // the name has a width of its own, dragged and kept; the last column takes what's left
        col_name.fixed_width = hub.store.name_width;
        col_mod.expand = true;
        col_name.notify["fixed-width"].connect (() => {
            if (splitting || col_name.fixed_width <= 0) return;
            if (width_id != 0) GLib.Source.remove (width_id);
            width_id = Timeout.add (400, () => {
                width_id = 0;
                if (hub.store.name_width != col_name.fixed_width && !split_now) { hub.store.name_width = col_name.fixed_width; hub.store.save (); }
                return GLib.Source.REMOVE;
            });
        });
        list.append_column (col_name);
        list.append_column (col_kind);
        list.append_column (col_size);
        list.append_column (col_mod);
        list.activate.connect ((pos) => open_at (pos));
        show_band (list.get_last_child ());
    }

    /// A quiet cell; figures (sizes, times) in tabular digits, so a column of them lines up.
    private Gtk.Widget muted_label (bool figures = false) {
        var l = new Gtk.Label ("");
        l.xalign = 0;
        l.add_css_class ("muted");
        if (figures) l.add_css_class ("figures");
        l.ellipsize = Pango.EllipsizeMode.END;
        return l;
    }

    /// A file's picture, name, tags and star, in a row.
    public void name_cell (Gtk.Box row, Entry e, int size) {
        var img = (Gtk.Image) row.get_first_child ();
        var l = (Gtk.Label) img.get_next_sibling ();
        var tags = (Gtk.Box) l.get_next_sibling ();
        var star = tags.get_next_sibling ();
        icon_into (img, e);
        img.pixel_size = size;
        l.label = e.name;
        if (e.hidden) l.add_css_class ("dim"); else l.remove_css_class ("dim");
        var c = tags.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); tags.remove (c); c = n; }
        foreach (var t in hub.store.tags_of (e.path)) {
            var dot = new Gtk.Label ("●");
            dot.add_css_class ("tagdot");
            dot.add_css_class ("t-%d".printf (hub.store.tag_colour (t)));
            dot.tooltip_text = t;
            tags.append (dot);
        }
        star.visible = hub.store.is_starred (e.path);
    }

    /// A kind's symbolic picture in its colour.
    public static void icon_into (Gtk.Image img, Entry e) {
        img.icon_name = e.is_link && e.kind == FileKind.OTHER ? "emblem-symbolic-link-symbolic" : kind_icon (e.kind);
        var old = img.get_data<string> ("kind");
        if (old != null) img.remove_css_class (old);
        var k = kind_class (e.kind);
        img.add_css_class (k);
        img.set_data<string> ("kind", k);
    }

    /// The same for a file shown large, where a folder has its full picture.
    public static void picture_into (Gtk.Image img, Entry e, string home) {
        icon_into (img, e);
        if (e.kind == FileKind.FOLDER) img.gicon = new ThemedIcon.from_names (folder_pictures (e.path, home));
    }

    // ── the grid ──

    private void build_grid () {
        var f = new Gtk.SignalListItemFactory ();
        f.setup.connect ((o) => {
            var li = (Gtk.ListItem) o;
            var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            var frame = new Gtk.Overlay ();
            frame.add_css_class ("tile-pic");
            frame.set_size_request (96, 84);
            frame.halign = Gtk.Align.CENTER;
            var img = new Gtk.Image ();
            img.pixel_size = 44;
            img.halign = Gtk.Align.CENTER;
            img.valign = Gtk.Align.CENTER;
            frame.child = img;
            var pic = new Gtk.Picture ();
            pic.content_fit = Gtk.ContentFit.COVER;
            pic.can_shrink = true;
            pic.margin_start = 4; pic.margin_end = 4; pic.margin_top = 4; pic.margin_bottom = 4;
            frame.add_overlay (pic);
            b.append (frame);
            var l = new Gtk.Label ("");
            l.wrap = true;
            l.wrap_mode = Pango.WrapMode.WORD_CHAR;
            l.lines = 2;
            l.ellipsize = Pango.EllipsizeMode.MIDDLE;
            l.justify = Gtk.Justification.CENTER;
            l.max_width_chars = 14;
            l.width_chars = 12;
            b.append (l);
            var tags = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
            tags.halign = Gtk.Align.CENTER;
            b.append (tags);
            // The picture and name drag the file; the margins start a selection box until the file is selected.
            wire (b, li, null, frame);
            li.child = b;
        });
        f.bind.connect ((o) => {
            var li = (Gtk.ListItem) o;
            var e = (Entry) li.item;
            var b = (Gtk.Box) li.child;
            tile (b, e);
            ulong id = e.changed.connect (() => tile (b, e));
            b.set_data<ulong> ("changed", id);
            b.set_data<Entry> ("entry", e);
        });
        f.unbind.connect ((o) => {
            var li = (Gtk.ListItem) o;
            var b = li.child;
            var e = b.get_data<Entry> ("entry");
            ulong id = b.get_data<ulong> ("changed");
            if (e != null && id != 0) SignalHandler.disconnect (e, id);
            b.set_data<Entry> ("entry", null);
        });
        grid = new Gtk.GridView (null, f);
        grid.max_columns = 24;
        grid.min_columns = 2;
        grid.enable_rubberband = true;
        grid.activate.connect ((pos) => open_at (pos));
        show_band (grid);
    }

    private void tile (Gtk.Box b, Entry e) {
        var frame = (Gtk.Overlay) b.get_first_child ();
        var img = (Gtk.Image) frame.child;
        var pic = (Gtk.Picture) img.get_next_sibling ();
        var l = (Gtk.Label) frame.get_next_sibling ();
        var tags = (Gtk.Box) l.get_next_sibling ();
        picture_into (img, e, hub.home);
        img.pixel_size = e.kind == FileKind.FOLDER ? 76 : 44;
        var t = e.thumb as Gdk.Texture;
        if (t == null) hub.thumbs.want (e);
        // the tile's paper: none for a folder, which is a picture of its own, a print for a picture, a sheet for the rest
        if (e.kind == FileKind.FOLDER) frame.add_css_class ("folder"); else frame.remove_css_class ("folder");
        if (t != null) frame.add_css_class ("photo"); else frame.remove_css_class ("photo");
        pic.paintable = t;
        pic.visible = t != null;
        img.visible = t == null;
        l.label = e.name;
        if (e.hidden) l.add_css_class ("dim"); else l.remove_css_class ("dim");
        var c = tags.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); tags.remove (c); c = n; }
        if (hub.store.is_starred (e.path)) {
            var s = new Gtk.Image.from_icon_name ("starred-symbolic");
            s.pixel_size = 10;
            s.add_css_class ("star");
            tags.append (s);
        }
        foreach (var tg in hub.store.tags_of (e.path)) {
            var dot = new Gtk.Label ("●");
            dot.add_css_class ("tagdot");
            dot.add_css_class ("t-%d".printf (hub.store.tag_colour (tg)));
            tags.append (dot);
        }
        tags.visible = tags.get_first_child () != null;
    }

    // ── the columns ──

    private void rebuild_millers () {
        if (!is_folder_place (location)) return;
        var top = (location == hub.home || location.has_prefix (hub.home + "/")) ? hub.home : "/";
        var chain = new GenericArray<string> ();
        foreach (var c in crumbs (location, hub.home)) if (c.path.length >= top.length) chain.add (c.path);
        int keep = 0;
        while (keep < millers.length && keep < chain.length && millers[keep].dir == chain[keep]) keep++;
        while (millers.length > keep) {
            millers_box.remove (millers[millers.length - 1].scroll);
            millers.remove_index (millers.length - 1);
        }
        for (int i = 0; i < chain.length; i++) {
            string? next = i + 1 < chain.length ? chain[i + 1] : null;
            if (i < keep) { fill_miller.begin (millers[i], next); continue; }
            var m = new_miller (chain[i]);
            millers.add (m);
            millers_box.append (m.scroll);
            fill_miller.begin (m, next);
        }
        if (keep < chain.length) Idle.add (() => {
            var adj = millers_scroll.hadjustment;
            adj.value = adj.upper - adj.page_size;
            return GLib.Source.REMOVE;
        });
    }

    private Miller new_miller (string dir) {
        var m = new Miller (dir);
        var f = new Gtk.SignalListItemFactory ();
        f.setup.connect ((o) => {
            var li = (Gtk.ListItem) o;
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            var img = new Gtk.Image ();
            row.append (img);
            var l = new Gtk.Label ("");
            l.xalign = 0;
            l.ellipsize = Pango.EllipsizeMode.END;
            l.hexpand = true;
            row.append (l);
            var tags = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
            row.append (tags);
            var star = new Gtk.Image.from_icon_name ("starred-symbolic");
            star.pixel_size = 10;
            star.add_css_class ("star");
            row.append (star);
            var more = new Gtk.Image.from_icon_name ("go-next-symbolic");
            more.pixel_size = 12;
            more.add_css_class ("dim");
            row.append (more);
            wire (row, li, m, row);
            li.child = row;
        });
        f.bind.connect ((o) => {
            var li = (Gtk.ListItem) o;
            var e = (Entry) li.item;
            var row = (Gtk.Box) li.child;
            name_cell (row, e, 16);
            row.get_last_child ().visible = e.is_dir;
        });
        m.view = new Gtk.ListView (m.sel, f);
        m.view.add_css_class ("miller");
        m.scroll.child = m.view;
        m.scroll.width_request = 250;
        m.scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        m.scroll.add_css_class ("miller-col");
        background_menu (m.scroll);
        m.sel.selection_changed.connect (() => {
            if (m.quiet) return;
            var chosen = m.chosen ();
            // several are shown together; a folder on its own opens in the next column
            through_columns = true;
            if (chosen.length == 1 && chosen[0].is_dir) {
                picks = chosen;
                go (chosen[0].path);
            } else {
                if (m.dir != location) go (m.dir);
                picks = chosen;
                changed ();
            }
            through_columns = false;
        });
        m.view.enable_rubberband = true;
        show_band (m.view);
        m.view.activate.connect ((pos) => {
            var e = (Entry) m.store.get_item (pos);
            win.open_entries ({ e }, this);
        });
        return m;
    }

    private async void fill_miller (Miller m, string? select) {
        GenericArray<Entry> got;
        int turn = ++m.filling;
        try { got = yield list_folder (m.dir, null); } catch (Error e) { got = new GenericArray<Entry> (); }
        if (turn != m.filling) return;
        // the kinds chosen above narrow the folder they count, the last column; the ones before it are the way there
        var listed = new GenericArray<Entry> ();
        foreach (var e in got) if (m.dir == location ? keep (e) : (!e.hidden || hub.store.show_hidden)) listed.add (e);
        var by = sort_from_id (hub.store.sort);
        int way = hub.store.descending ? -1 : 1;
        listed.sort_with_data ((a, b) => { int r = folders_first (a, b); return r != 0 ? r : way * compare_entries (a, b, by); });
        m.fill (listed);
        // the last column's file may have been chosen since the folder was asked for
        if (m.dir == location) m.select_named (picks_in (m.dir));
        else m.select_named (select != null ? new string[] { select } : new string[0]);
    }

    // ── opening, menus, dragging and dropping ──

    private void open_at (uint pos) {
        var e = (Entry) sorted.get_item (pos);
        if (e == null) return;
        var sel = selected ();
        bool in_sel = false;
        foreach (var s in sel) if (s == e) in_sel = true;
        if (!in_sel || sel.length == 1) { win.open_entries ({ e }, this); return; }
        Entry[] all = {};
        foreach (var s in sel) all += s;
        win.open_entries (all, this);
    }

    /// Whether a drag from this point of the views takes files with it.
    private bool drags_at (double x, double y, Gdk.ModifierType state) {
        for (var w = stack.pick (x, y, Gtk.PickFlags.DEFAULT); w != null && w != stack; w = w.get_parent ()) {
            var hold = w.get_data<FileHold> ("hold");
            if (hold == null) continue;
            Graphene.Point at;
            return stack.compute_point (w, { (float) x, (float) y }, out at) && drags_from (hold, at.x, at.y, state);
        }
        return false;
    }

    private bool drags_from (FileHold hold, double x, double y, Gdk.ModifierType state) {
        if (!(hold.li.item is Entry) || (state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK)) != 0) return false;
        if (hold.m != null) return true;
        if (hold.li.position == Gtk.INVALID_LIST_POSITION || hold.li.position >= sorted.get_n_items ()) return false;
        return selection.is_selected (hold.li.position) || hold.on_handle (x, y);
    }

    /// The right button, dragging out and dropping in, on one file's row or tile. `drag_handle`, its picture, and the
    /// name after it drag the file at any time; the rest of `w` does once it's selected, and starts a selection box
    /// until then.
    private void wire (Gtk.Widget w, Gtk.ListItem li, Miller? m = null, Gtk.Widget? drag_handle = null) {
        var click = new Gtk.GestureClick ();
        click.button = Gdk.BUTTON_SECONDARY;
        click.pressed.connect ((n, x, y) => {
            click.set_state (Gtk.EventSequenceState.CLAIMED);
            if (m != null) {
                var e = li.item as Entry;
                if (e == null) return;
                if (!m.sel.is_selected (li.position)) m.select_named ({ e.path });
                picks = m.chosen ();
                changed ();
            } else {
                if (li.item == null || li.position == Gtk.INVALID_LIST_POSITION || li.position >= sorted.get_n_items ()) return;
                if (!selection.is_selected (li.position)) selection.select_item (li.position, true);
            }
            popup (w, x, y, false);
        });
        w.add_controller (click);

        if (drag_handle != null) {
            var hold = new FileHold ();
            hold.w = w;
            hold.li = li;
            hold.handle = drag_handle;
            hold.m = m;
            w.set_data<FileHold> ("hold", hold);
            var drag = new Gtk.DragSource ();
            drag.propagation_phase = Gtk.PropagationPhase.CAPTURE;
            drag.actions = Gdk.DragAction.COPY | Gdk.DragAction.MOVE;
            drag.prepare.connect ((x, y) => {
                var e = li.item as Entry;
                if (e == null || !drags_from (hold, x, y, drag.get_current_event_state ())) return null;
                string[] paths;
                if (m != null) {
                    paths = {};
                    if (m.sel.is_selected (li.position)) foreach (var each in m.chosen ()) paths += each.path;
                    else paths += e.path;
                }
                else {
                    if (!selection.is_selected (li.position)) selection.select_item (li.position, true);
                    paths = selected_paths ();
                }
                return paths.length > 0 ? files_content (paths, false) : null;
            });
            drag.drag_begin.connect ((d) => {
                var e = li.item as Entry;
                if (e != null) drag.set_icon (Gtk.IconTheme.get_for_display (w.get_display ()).lookup_icon (kind_icon (e.kind), null, 32, 1, Gtk.TextDirection.NONE, (Gtk.IconLookupFlags) 0), 0, 0);
            });
            w.add_controller (drag);
        }

        var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY | Gdk.DragAction.MOVE);
        drop.preload = true;
        drop.accept.connect ((d) => {
            var e = li.item as Entry;
            return e != null && e.is_dir && location != TRASH;
        });
        drop.enter.connect ((x, y) => { var e = li.item as Entry; return e != null ? preferred_action (drop, e.path) : (Gdk.DragAction) 0; });
        drop.motion.connect ((x, y) => { var e = li.item as Entry; return e != null ? preferred_action (drop, e.path) : (Gdk.DragAction) 0; });
        drop.drop.connect ((v, x, y) => { var e = li.item as Entry; return e != null && dropped (drop, v, e.path); });
        w.add_controller (drop);
    }

    private void background_menu (Gtk.Widget w) {
        var click = new Gtk.GestureClick ();
        click.button = Gdk.BUTTON_SECONDARY;
        click.pressed.connect ((n, x, y) => {
            unselect ();
            popup (w, x, y, true);
        });
        w.add_controller (click);
        // Observe a completed background click without claiming GTK's selection gestures.
        // A press on a file, header or scrollbar is never a background click.
        var observer = new Gtk.EventControllerLegacy ();
        observer.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        bool background_pressed = false;
        double start_x = 0, start_y = 0;
        observer.event.connect ((event) => {
            var type = event.get_event_type ();
            if (type != Gdk.EventType.BUTTON_PRESS && type != Gdk.EventType.BUTTON_RELEASE &&
                type != Gdk.EventType.MOTION_NOTIFY) return false;
            double sx, sy;
            if (!event.get_position (out sx, out sy)) { background_pressed = false; return false; }
            if (type == Gdk.EventType.MOTION_NOTIFY) {
                if (background_pressed && (Math.fabs (sx - start_x) > 4 || Math.fabs (sy - start_y) > 4))
                    background_pressed = false;
                return false;
            }
            var button = (Gdk.ButtonEvent) event;
            if (button.get_button () != Gdk.BUTTON_PRIMARY) return false;
            var modifiers = event.get_modifier_state ();
            bool plain = (modifiers & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK)) == 0;
            bool blank = false;
            var root = w.get_root () as Gtk.Widget;
            if (root != null) {
                Graphene.Point point = { (float) sx, (float) sy };
                Graphene.Point local;
                if (root.compute_point (w, point, out local)) {
                    var hit = w.pick (local.x, local.y, Gtk.PickFlags.DEFAULT);
                    // GTK's list/grid background is the view itself (ColumnView also
                    // has an internal listview). Rows, tiles and scrollbars are children.
                    blank = hit == grid || hit == list || hit == empty || (hit != null && hit.has_css_class ("miller")) ||
                        (hit != null && hit.get_css_name () == "listview" && hit.get_ancestor (typeof (Gtk.ColumnView)) == list);
                }
            }
            if (type == Gdk.EventType.BUTTON_PRESS) {
                background_pressed = plain && blank;
                start_x = sx; start_y = sy;
            } else {
                bool clear = background_pressed && plain && blank &&
                    Math.fabs (sx - start_x) <= 4 && Math.fabs (sy - start_y) <= 4;
                background_pressed = false;
                if (clear) unselect ();
            }
            return false;
        });
        w.add_controller (observer);
    }

    private void popup (Gtk.Widget w, double x, double y, bool background) {
        picked_here ();
        menu.menu_model = background ? win.background_menu (this) : win.item_menu (this);
        Graphene.Point at = { (float) x, (float) y };
        Graphene.Point p;
        if (!w.compute_point (widget, at, out p)) p = at;
        Gdk.Rectangle r = { (int) p.x, (int) p.y, 1, 1 };
        menu.pointing_to = r;
        menu.popup ();
    }

    /// What a drop would do here. Nothing for files that are there already, and then nothing lights up.
    private Gdk.DragAction preferred_action (Gtk.DropTarget drop, string? dest) {
        var action = action_for (drop, dest);
        if (action == 0) drop.widget.add_css_class ("no-drop"); else drop.widget.remove_css_class ("no-drop");
        return action;
    }

    /// Moving when it stays on the same drive, copying when it goes to another; Ctrl copies, Shift moves.
    private Gdk.DragAction action_for (Gtk.DropTarget drop, string? dest) {
        if (dest == null || !is_folder_place (dest)) return (Gdk.DragAction) 0;
        var state = drop.get_current_event_state ();
        if ((state & Gdk.ModifierType.CONTROL_MASK) != 0) return Gdk.DragAction.COPY;
        bool move = (state & Gdk.ModifierType.SHIFT_MASK) != 0;
        var v = drop.get_value ();
        if (v == null) return Gdk.DragAction.MOVE;
        unowned Gdk.FileList? fl = (Gdk.FileList?) v.get_boxed ();
        if (fl == null) return move ? Gdk.DragAction.MOVE : Gdk.DragAction.COPY;
        bool there = true;
        foreach (var f in fl.get_files ()) {
            var p = f.get_path ();
            if (p == null || (p != dest && Path.get_dirname (p) != dest)) there = false;
        }
        if (there) return (Gdk.DragAction) 0;
        if (move) return Gdk.DragAction.MOVE;
        foreach (var f in fl.get_files ()) {
            if (f.get_path () == null || !same_drive (f.get_path (), dest)) return Gdk.DragAction.COPY;
        }
        return Gdk.DragAction.MOVE;
    }

    private bool dropped (Gtk.DropTarget drop, Value v, string? dest) {
        if (dest == null || !is_folder_place (dest)) return false;
        unowned Gdk.FileList? fl = (Gdk.FileList?) v.get_boxed ();
        if (fl == null) return false;
        string[] paths = {};
        foreach (var f in fl.get_files ()) if (f.get_path () != null && f.get_path () != dest) paths += f.get_path ();
        if (paths.length == 0) return false;
        var action = preferred_action (drop, dest);
        win.hub.send.begin (win, paths, dest, action == Gdk.DragAction.MOVE);
        return true;
    }
}

public delegate Gtk.Widget SetupCell ();
public delegate void BindCell (Gtk.Widget w, Entry e);

/// Whether two paths are on the same filesystem (a move there is a rename).
public bool same_drive (string a, string b) {
    try {
        var fa = File.new_for_path (a).query_info (FileAttribute.ID_FILESYSTEM, FileQueryInfoFlags.NONE);
        var fb = File.new_for_path (b).query_info (FileAttribute.ID_FILESYSTEM, FileQueryInfoFlags.NONE);
        return fa.get_attribute_string (FileAttribute.ID_FILESYSTEM) == fb.get_attribute_string (FileAttribute.ID_FILESYSTEM);
    } catch (Error e) { return false; }
}

/// Files on the clipboard or in a drag: as other file managers put them (GNOME's copied-files list, a URI list),
/// and as plain paths for text.
public Gdk.ContentProvider files_content (string[] paths, bool cut) {
    var uris = new StringBuilder ();
    var gnome = new StringBuilder (cut ? "cut" : "copy");
    var plain = new StringBuilder ();
    File[] files = {};
    foreach (var p in paths) {
        string uri;
        try { uri = Filename.to_uri (p); } catch (Error e) { continue; }
        uris.append (uri); uris.append ("\r\n");
        gnome.append_c ('\n'); gnome.append (uri);
        if (plain.len > 0) plain.append_c (' ');
        plain.append (Shell.quote (p));
        files += File.new_for_path (p);
    }
    var file_list = new Gdk.FileList.from_array (files);
    Value file_value = Value (typeof (Gdk.FileList));
    file_value.set_boxed (file_list);
    Gdk.ContentProvider[] parts = {
        new Gdk.ContentProvider.for_value (file_value),
        new Gdk.ContentProvider.for_bytes ("x-special/gnome-copied-files", new Bytes (gnome.str.data)),
        new Gdk.ContentProvider.for_bytes ("text/uri-list", new Bytes (uris.str.data)),
        new Gdk.ContentProvider.for_bytes ("text/plain;charset=utf-8", new Bytes (plain.str.data))
    };
    return new Gdk.ContentProvider.union (parts);
}

/// One tab: a pane, or two side by side.
public class FTab : Object {
    public Pane[] panes = {};
    public int active;
    public Gtk.Paned paned = new Gtk.Paned (Gtk.Orientation.HORIZONTAL);
    public Gtk.Box widget = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    public Gtk.Box head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);  // the tab in the strip: button, then close
    public Gtk.Button button = new Gtk.Button ();
    public Gtk.Label label = new Gtk.Label ("");
    public Gtk.Button close = new Gtk.Button.from_icon_name ("window-close-symbolic");

    public bool split { get { return panes.length > 1; } }
    public Pane pane { get { return panes[active]; } }
}

}
