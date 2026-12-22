// SPDX-License-Identifier: GPL-3.0-or-later
// The answer sheet (../PLAN.md, "Design"): a model's words set in a serif on a sunk sheet, so they read at a glance
// as a model's and not the app's. Who wrote it and when comes first, then the question if there is one, then the
// answer, then a caption. Written to be compiled into other apps, as helper.vala is; it needs GTK 4 and crimson-gtk's
// colours (@field, @panel_border).
namespace Models {

public class AnswerSheet : Gtk.Box {
    private const string CSS = """
.answer-sheet { background-color: @field; border: 1px solid @panel_border; border-radius: 12px; padding: 20px 24px; }
.answer { font-family: "Noto Serif", "DejaVu Serif", serif; font-size: 15px; }
.answer-asked { font-weight: 600; }
""";
    private static bool styled = false;

    private Gtk.Label who;
    private Gtk.Box marks;
    private Gtk.Label asked;
    private Gtk.Label words;
    private Gtk.Label caption;
    private Gtk.Box foot;

    public AnswerSheet () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        if (!styled) {
            var css = new Gtk.CssProvider ();
            css.load_from_string (CSS);
            Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css,
                                                       Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
            styled = true;
        }
        add_css_class ("answer-sheet");
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        who = label ("caption");
        who.hexpand = true;
        top.append (who);
        marks = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        marks.valign = Gtk.Align.START;
        top.append (marks);
        append (top);
        asked = label ("answer-asked");
        asked.visible = false;
        append (asked);
        words = label ("answer");
        words.selectable = true;
        words.max_width_chars = 72;
        words.activate_link.connect ((uri) => { link (uri); return true; });
        append (words);
        foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        caption = label ("caption");
        caption.hexpand = true;
        foot.append (caption);
        append (foot);
    }

    private static Gtk.Label label (string css) {
        var l = new Gtk.Label ("");
        l.xalign = 0;
        l.wrap = true;
        l.wrap_mode = Pango.WrapMode.WORD_CHAR;
        l.add_css_class (css);
        return l;
    }

    /// "Written by Qwen3 0.6B on this computer at 4:52 AM…", or what it's doing now.
    public string who_line { set { who.label = value; } }
    /// The question, in the interface's sans; empty hides it.
    public string question { set { asked.label = value; asked.visible = value != ""; } }
    /// The model's words (or, set aside, the app's own explanation in their place).
    public string text { set { words.label = value; words.visible = value != ""; } get { return words.label; } }
    /// The model's words with Pango markup of the app's own around them (what changed, links to a page).
    public string markup { set { words.set_markup (value); words.visible = value != ""; } }
    /// A link in the markup was followed; its address.
    public signal void link (string uri);
    /// Under the answer: how long it is, how it was stopped, what to do.
    public string note { set { caption.label = value; caption.visible = value != ""; } }

    /// A state beside who wrote it ("Incomplete", "Set aside"), or none.
    public void mark (string? badge) {
        for (var c = marks.get_first_child (); c != null; c = marks.get_first_child ()) marks.remove (c);
        if (badge != null) marks.append (Crimson.badge (badge));
    }

    /// A button at the foot, beside the caption (Copy, Clear).
    public void add_action (Gtk.Widget w) {
        w.hexpand = true;
        w.halign = Gtk.Align.END;
        foot.append (w);
    }
}

}
