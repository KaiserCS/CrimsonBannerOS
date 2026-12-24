// SPDX-License-Identifier: GPL-3.0-or-later
// What comes up over the screen: a list to choose from, and the keyboard (keyboard.vala). Each takes the
// arrows until it's gone. They're the desktop's fixed smoked glass, as they lie over films and pages.
namespace Theater {

public delegate void Done ();

public interface Sheet : Gtk.Widget {
    public abstract bool act (Action a);
    /// It's finished with.
    public signal void gone ();
}

public class Option : Object {
    public string label;
    public string note;
    public bool on;
    public Done then;
    /// The list stays up after it's chosen, to be made again (a volume, a size).
    public bool stay;
    public Option (string label, owned Done then, string note = "", bool on = false) { this.label = label; this.then = (owned) then; this.note = note; this.on = on; }
}

public class ListSheet : Gtk.Box, Sheet {
    private GenericArray<Gtk.Button> keys = new GenericArray<Gtk.Button> ();
    private GenericArray<Option> options;
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private Gtk.Box list = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private int at;

    public ListSheet (string title, string? body, GenericArray<Option> options, int at = 0) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        this.options = options;
        add_css_class ("sheet");
        add_css_class ("pane");
        add_css_class ("solid");
        add_css_class ("list-sheet");
        halign = Gtk.Align.END;
        width_request = u (620);
        var t = new Gtk.Label (title);
        t.add_css_class ("sheet-title");
        t.wrap = true;
        t.wrap_mode = Pango.WrapMode.WORD_CHAR;
        t.lines = 3;
        t.ellipsize = Pango.EllipsizeMode.END;
        t.xalign = 0;
        t.max_width_chars = 1;
        t.hexpand = true;
        append (t);
        if (body != null && body != "") {
            var b = new Gtk.Label (body);
            b.add_css_class ("sheet-body");
            b.wrap = true;
            b.wrap_mode = Pango.WrapMode.WORD_CHAR;
            b.lines = 12;
            b.ellipsize = Pango.EllipsizeMode.END;
            b.xalign = 0;
            b.max_width_chars = 1;
            append (b);
        }
        foreach (var o in options) {
            var k = new Gtk.Button ();
            k.add_css_class ("option");
            if (o.on) k.add_css_class ("on");
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, u (16));
            var l = new Gtk.Label (o.label);
            l.xalign = 0;
            l.hexpand = true;
            l.ellipsize = Pango.EllipsizeMode.END;
            row.append (l);
            if (o.note != "") { var n = new Gtk.Label (o.note); n.add_css_class ("option-note"); row.append (n); }
            if (o.on) { var i = new Gtk.Image.from_icon_name ("object-select-symbolic"); i.pixel_size = u (28); row.append (i); }
            k.child = row;
            k.update_property (Gtk.AccessibleProperty.LABEL, o.label + (o.note != "" ? ", " + o.note : "") + (o.on ? ", chosen" : ""), -1);
            var it = o;
            k.clicked.connect (() => { if (!it.stay) gone (); it.then (); });
            keys.add (k);
            list.append (k);
        }
        var port = new Gtk.Viewport (null, null);
        port.scroll_to_focus = true;
        port.child = list;
        scroll.child = port;
        scroll.vexpand = true;
        scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.EXTERNAL);
        append (scroll);
        this.at = at;
        map.connect (() => Idle.add (() => { choose (this.at); return Source.REMOVE; }));
    }

    private void choose (int i) { if (keys.length == 0) return; at = i.clamp (0, keys.length - 1); keys[at].grab_focus (); }
    public int place { get { return at; } }

    public bool act (Action a) {
        switch (a) {
        case Action.UP: choose (at - 1); break;
        case Action.DOWN: choose (at + 1); break;
        case Action.OK: if (keys.length > 0) keys[at].clicked (); else gone (); break;
        case Action.BACK: case Action.OPTIONS: gone (); break;
        default: break;
        }
        return true;
    }
}

}
