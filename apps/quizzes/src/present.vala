// SPDX-License-Identifier: GPL-3.0-or-later
// A quiz on the whole screen, for a group to go through together: a question, then its answer, then the next. Space goes
// on, Backspace back, Escape ends. Nothing about who answered is asked or kept.
namespace Quizzes {

public class Presenter : Gtk.Window {
    private GenericArray<Question> questions;
    private int at = 0;
    private bool shown = false;
    private int size = 0;           // of the question's letters, in points: follows the window's width

    private Gtk.Label place = new Gtk.Label ("");
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private Gtk.Button back = Crimson.pill ("Back");
    private Gtk.Button next = Crimson.pill ("Show the answer", true);

    public Presenter (Gtk.Window parent, Quiz quiz) {
        Object (application: parent.application, title: quiz.title.strip () == "" ? "Quiz" : quiz.title);
        questions = quiz.ready ();
        set_default_size (1280, 800);
        Crimson.glass_window (this);

        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        foot.margin_start = foot.margin_end = 24;
        foot.margin_top = 10;
        foot.margin_bottom = 16;
        place.xalign = 0;
        place.hexpand = true;
        var end = Crimson.pill ("End");
        end.clicked.connect (() => close ());
        back.clicked.connect (() => go_back ());
        next.clicked.connect (() => go_on ());
        foot.append (place);
        foot.append (end);
        foot.append (back);
        foot.append (next);
        Crimson.on_glass (foot);

        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = scroll.hexpand = true;
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        root.append (Crimson.deck_sheet (scroll, "over-foot"));
        root.append (foot);
        child = root;

        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((k, c, m) => {
            switch (k) {
            case Gdk.Key.Escape: close (); return true;
            case Gdk.Key.Right: case Gdk.Key.Page_Down: go_on (); return true;
            case Gdk.Key.Left: case Gdk.Key.Page_Up: case Gdk.Key.BackSpace: go_back (); return true;
            default: return false;      // Space and Enter press the key that has the focus
            }
        });
        ((Gtk.Widget) this).add_controller (keys);
        ((Gtk.Widget) this).realize.connect (() => {
            get_surface ().layout.connect ((w, h) => {
                int s = (w / 38).clamp (18, 48);
                if (s != size) Idle.add (() => { size = s; draw (); return Source.REMOVE; });
            });
        });
        draw ();
    }

    /// The first answer showing, for a picture of it.
    public void show_answer () { if (!shown) go_on (); }

    private void go_on () {
        if (!shown) shown = true;
        else if (at + 1 < questions.length) { at++; shown = false; }
        else { close (); return; }
        draw ();
    }

    private void go_back () {
        if (shown) shown = false;
        else if (at > 0) { at--; shown = true; }
        draw ();
    }

    private void draw () {
        int big = size > 0 ? size : 32;
        var q = questions[at];
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, big / 2);
        col.margin_start = col.margin_end = big * 2;
        col.margin_top = col.margin_bottom = big;
        col.valign = Gtk.Align.CENTER;
        col.append (words (q.prompt.strip (), big, true));
        if (q.kind == Kind.CHOICE) {
            int right;
            var list = q.written_choices (out right);
            for (int i = 0; i < list.length; i++) col.append (words ("%s.  %s".printf (letter (i), list[i]), big * 3 / 4, shown && i == right));
        }
        if (shown) {
            var a = q.answer_text ();
            var p = Crimson.panel ();
            p.margin_top = big / 2;
            p.append (Crimson.kicker (q.kind == Kind.DISCUSSION ? "To raise" : "Answer", true));
            p.append (words (a == "" ? "For the group to discuss" : a, big * 3 / 4, false));
            if (q.source.strip () != "") p.append (Crimson.muted ("Source: " + q.source.strip ()));
            col.append (p);
        }
        scroll.child = col;
        place.label = "%d of %d".printf (at + 1, questions.length);
        back.sensitive = at > 0 || shown;
        bool last = shown && at + 1 == questions.length;
        next.label = !shown ? (q.kind == Kind.DISCUSSION ? "Show points to raise" : "Show the answer") : last ? "Finish" : "Next question";
        // a screen reader speaks the key that has the focus: with it, what has just come up
        next.update_property (Gtk.AccessibleProperty.DESCRIPTION, shown ? q.answer_text () : q.prompt, -1);
        next.grab_focus ();
    }

    private static Gtk.Label words (string text, int points, bool strong) {
        var l = new Gtk.Label (text);
        l.wrap = true;
        l.wrap_mode = Pango.WrapMode.WORD_CHAR;
        l.xalign = 0;
        var a = new Pango.AttrList ();
        a.insert (new Pango.AttrSize (points * Pango.SCALE));
        if (strong) a.insert (Pango.attr_weight_new (Pango.Weight.BOLD));
        l.attributes = a;
        return l;
    }
}

}
