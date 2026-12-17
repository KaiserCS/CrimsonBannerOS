// SPDX-License-Identifier: GPL-3.0-or-later
// The capture deck: the one layout Screenshot, Screen Recorder, Voice Memos and Camera share, so learning one
// teaches the others. The stage (what you got: a picture, the camera, a list of takes) on the left, the actions on
// the take and the status under it, the newest takes below; on the right a column with the readout, the one main
// button, what to capture and its options. In a narrow window the column moves under the stage.
//
//   ┌ stage ───────────────────────┐ ┌ readout ───┐
//   │                              │ │      0:00  │
//   │                              │ └────────────┘
//   │                              │  [ Record  ]
//   └──────────────────────────────┘  Take
//    Copy  Save as…  Open             (Whole screen)(An area)
//    status                           When  [Now ▾]
//    RECENT  ▢ ▢ ▢ ▢                  hint
//
// Its buttons are in sentence case, as Design asks (Crimson.pill writes its labels in capitals).
namespace Utility {

public class CaptureDeck : Gtk.Widget {
    /// Under this width the column moves under the stage.
    public const int NARROW = 640;
    public const int COLUMN = 232;

    /// The one main action (Take screenshot, Record): the deck's only accent fill.
    public Gtk.Button go { get; private set; }
    /// The readout's figure (a time, a size).
    public Gtk.Label readout { get; private set; }
    /// The line under the stage: what just happened, or what's wrong.
    public Gtk.Label status { get; private set; }

    // the deck's two halves, side by side or one above the other (a Gtk.Box has a layout manager, which keeps GTK from
    // asking it to size_allocate, so the deck is a widget of its own around one)
    private Gtk.Box inner = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 18);
    private Gtk.Box main = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Box column = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Box stage_slot = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Box take_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.Box options = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
    private Gtk.Box hints = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Label readout_name;
    private bool narrow;
    private uint relayout;

    public CaptureDeck (string readout_label, string readout_value, string go_label) {
        add_css_class ("capture-deck");
        hexpand = true;
        inner.set_parent (this);
        vexpand = true;

        main.hexpand = true;
        main.vexpand = true;
        stage_slot.vexpand = true;
        main.append (stage_slot);
        take_row.margin_top = 10;
        take_row.visible = false;
        main.append (take_row);
        status = status_line ();
        status.margin_top = 8;
        main.append (status);
        inner.append (main);

        column.width_request = COLUMN;
        column.hexpand = false;             // the mode pills expand within it, not it within the window
        column.add_css_class ("capture-column");
        var lcd = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        lcd.add_css_class ("lcd");
        // the deck's skeuomorphic pieces (DESIGN.md, "Deck keys"): the readout under glass, the main button the
        // glossy key that stays down while it runs, the modes lit pills, the take's actions raised keys, the
        // recent takes prints
        lcd.add_css_class ("lcd-glass");
        readout_name = new Gtk.Label (readout_label.up ());
        readout_name.add_css_class ("lcd-label");
        readout_name.xalign = 1;
        readout = new Gtk.Label (readout_value);
        readout.add_css_class ("lcd-digits");
        readout.xalign = 1;
        readout.ellipsize = Pango.EllipsizeMode.START;
        lcd.append (readout_name);
        lcd.append (readout);
        column.append (lcd);
        go = deck_button (go_label, true);
        go.remove_css_class ("pill");
        go.add_css_class ("raised-key");
        go.add_css_class ("capture-go");
        go.margin_top = 12;
        column.append (go);
        options.margin_top = 20;
        column.append (options);
        var spacer = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        spacer.vexpand = true;
        column.append (spacer);
        hints.margin_top = 14;
        hints.visible = false;
        column.append (hints);
        inner.append (column);
    }

    /// A button in the deck's style: a pill, in sentence case; accent: the main one.
    public static Gtk.Button deck_button (string label, bool accent = false) {
        var b = new Gtk.Button.with_label (label);
        b.add_css_class ("pill");
        if (accent) b.add_css_class ("accent");
        return b;
    }

    /// What the stage shows. framed: on a panel (a picture, a list); false for something with its own frame (Camera).
    public void set_stage (Gtk.Widget w, bool framed = true) {
        Gtk.Widget? c;
        while ((c = stage_slot.get_first_child ()) != null) stage_slot.remove (c);
        w.vexpand = true;
        w.hexpand = true;
        if (!framed) { stage_slot.append (w); return; }
        var panel = Crimson.panel ();
        panel.add_css_class ("capture-stage");
        panel.overflow = Gtk.Overflow.HIDDEN;
        panel.vexpand = true;
        panel.append (w);
        stage_slot.append (panel);
    }

    /// An action on the take (Copy, Play, Delete), in the row under the stage.
    public Gtk.Button add_take_action (string label, owned ActionFunc act) {
        var b = new Gtk.Button.with_label (label);
        b.add_css_class ("raised-key");
        b.clicked.connect (() => act ());
        take_row.append (b);
        return b;
    }

    /// Shows or hides the actions on the take (hidden while there's nothing to act on).
    public bool take_actions_shown {
        get { return take_row.visible; }
        set { take_row.visible = value; }
    }

    /// The readout's name, in the display's small capitals.
    public void set_readout_label (string label) { readout_name.label = label.up (); }

    /// The main button's words, as what pressing it now does (Record, Stop).
    public void set_go_label (string label) { go.label = label; }

    /// Something is running (recording, a countdown): the main key stays down.
    public bool running {
        get { return go.has_css_class ("latched"); }
        set { if (value) go.add_css_class ("latched"); else go.remove_css_class ("latched"); }
    }

    /// A choice of what to capture, as pills of which one is on; `changed` gets the new one's index.
    public Gtk.ToggleButton[] add_modes (string label, string[] modes, int active, owned ModeFunc changed) {
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        box.add_css_class ("capture-modes");
        Gtk.ToggleButton[] made = {};
        Gtk.ToggleButton? first = null;
        for (int i = 0; i < modes.length; i++) {
            var t = new Gtk.ToggleButton.with_label (modes[i]);
            t.add_css_class ("pill");
            t.add_css_class ("lit-pill");
            t.hexpand = true;
            if (first == null) first = t; else t.group = first;
            int me = i;
            t.toggled.connect (() => {
                if (t.active) t.add_css_class ("on"); else t.remove_css_class ("on");
                if (t.active) changed (me);
            });
            box.append (t);
            made += t;
        }
        if (active >= 0 && active < made.length) { made[active].active = true; made[active].add_css_class ("on"); }
        add_option (label, box);
        return made;
    }

    /// An option under the main button: its name above it.
    public Gtk.Box add_option (string? label, Gtk.Widget control) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        if (label != null) {
            var l = new Gtk.Label (label);
            l.add_css_class ("caption");
            l.xalign = 0;
            box.append (l);
            l.mnemonic_widget = control;
            control.update_relation (Gtk.AccessibleRelation.LABELLED_BY, l, null, -1);
        }
        control.halign = Gtk.Align.FILL;
        box.append (control);
        options.append (box);
        return box;
    }

    /// A line at the foot of the column: where takes are kept, a shortcut.
    public Gtk.Label add_hint (string text) {
        var l = Crimson.muted (text);
        l.add_css_class ("caption");
        l.max_width_chars = 30;
        hints.append (l);
        hints.visible = true;
        return l;
    }

    /// The newest takes, as pictures in a row under the stage.
    public RecentStrip add_recent (string label, string empty) {
        var strip = new RecentStrip (label, empty);
        strip.add_css_class ("capture-prints");
        strip.margin_top = 14;
        main.append (strip);
        return strip;
    }

    public override void measure (Gtk.Orientation o, int for_size, out int minimum, out int natural,
                                  out int minimum_baseline, out int natural_baseline) {
        inner.measure (o, for_size, out minimum, out natural, out minimum_baseline, out natural_baseline);
    }

    public override Gtk.SizeRequestMode get_request_mode () { return inner.get_request_mode (); }

    public override void size_allocate (int width, int height, int baseline) {
        bool want = width < NARROW;
        if (want != narrow && relayout == 0) {
            // not while GTK is allocating: on the next turn of the loop
            relayout = Idle.add (() => { relayout = 0; set_narrow (get_width () < NARROW); return GLib.Source.REMOVE; });
        }
        inner.allocate (width, height, baseline, null);
    }

    private void set_narrow (bool n) {
        if (n == narrow) return;
        narrow = n;
        inner.orientation = n ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL;
        column.width_request = n ? -1 : COLUMN;
        column.vexpand = false;
        if (n) column.add_css_class ("narrow"); else column.remove_css_class ("narrow");
    }

    public override void dispose () {
        if (relayout != 0) { GLib.Source.remove (relayout); relayout = 0; }
        inner.unparent ();
        base.dispose ();
    }
}

public delegate void ActionFunc ();
public delegate void ModeFunc (int index);

/// The newest takes as small pictures: pressing one hands its file to `picked`.
public class RecentStrip : Gtk.Box {
    public signal void picked (string path);

    private Gtk.Box row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.Label empty;

    public RecentStrip (string label, string empty_text) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 6);
        append (Crimson.kicker (label));
        var scroll = new Gtk.ScrolledWindow ();
        scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.height_request = 92;
        var holder = new Gtk.Overlay ();
        holder.child = row;
        empty = Crimson.muted (empty_text);
        empty.add_css_class ("caption");
        empty.valign = Gtk.Align.CENTER;
        holder.add_overlay (empty);
        scroll.child = holder;
        append (scroll);
    }

    public void clear () {
        Gtk.Widget? c;
        while ((c = row.get_first_child ()) != null) row.remove (c);
        empty.visible = true;
    }

    /// One picture; file null for a sample (nothing to open).
    public void add (Gdk.Pixbuf pb, string? file) {
        var pic = new Gtk.Picture.for_paintable (Gdk.Texture.for_pixbuf (pb));
        pic.content_fit = Gtk.ContentFit.COVER;
        pic.width_request = 120;
        pic.height_request = 80;
        var btn = new Gtk.Button ();
        btn.add_css_class ("thumb");
        btn.overflow = Gtk.Overflow.HIDDEN;
        btn.child = pic;
        if (file != null) {
            var name = Path.get_basename (file);
            btn.tooltip_text = name;
            btn.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
            btn.clicked.connect (() => picked (file));
        }
        row.append (btn);
        empty.visible = false;
    }

    /// The newest `limit` files in `folder` that `wanted` accepts, newest first.
    public void fill (string folder, NameFilter wanted, int limit = 12) {
        clear ();
        foreach (var f in newest_files (folder, wanted, limit)) {
            Gdk.Pixbuf? pb = null;
            try { pb = new Gdk.Pixbuf.from_file_at_scale (f, 240, 160, true); } catch (Error e) { continue; }
            add (pb, f);
        }
    }
}

public delegate bool NameFilter (string name);

/// The files in `folder` whose names `wanted` accepts, newest first, at most `limit` (0: all).
public string[] newest_files (string folder, NameFilter wanted, int limit = 0) {
    var found = new GenericArray<DatedFile> ();
    try {
        var d = Dir.open (folder);
        string? n;
        while ((n = d.read_name ()) != null) {
            if (!wanted (n)) continue;
            var f = new DatedFile ();
            f.path = Path.build_filename (folder, n);
            try { f.time = File.new_for_path (f.path).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE).get_modification_date_time ().to_unix (); }
            catch (Error e) { }
            found.add (f);
        }
    } catch (Error e) { }
    found.sort ((a, b) => a.time != b.time ? (b.time > a.time ? 1 : -1) : strcmp (a.path, b.path));
    string[] list = {};
    for (int i = 0; i < found.length && (limit <= 0 || i < limit); i++) list += found[i].path;
    return list;
}

private class DatedFile {
    public string path;
    public int64 time;
}

/// A take in a list (a memo, a recording): its name, and when and how big under it.
public Gtk.Widget take_list_row (string file) {
    var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
    r.margin_top = 6; r.margin_bottom = 6; r.margin_start = 6; r.margin_end = 6;
    var name = Path.get_basename (file);
    var dot = name.last_index_of (".");
    var t = new Gtk.Label (dot > 0 ? name.substring (0, dot) : name);
    t.add_css_class ("heading");
    t.xalign = 0;
    t.hexpand = true;
    t.ellipsize = Pango.EllipsizeMode.END;
    t.width_chars = 12;
    int64 size = 0;
    DateTime? when = null;
    try {
        var info = File.new_for_path (file).query_info ("standard::size,time::modified", FileQueryInfoFlags.NONE);
        size = info.get_size ();
        when = info.get_modification_date_time ();
    } catch (Error e) { }
    var meta = Crimson.muted ("%s, %s".printf (when != null ? when.to_local ().format ("%-d %b, %H:%M") : "", format_size (size)));
    meta.add_css_class ("caption");
    meta.wrap = false;
    r.append (t);
    r.append (meta);
    return r;
}

}
