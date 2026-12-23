// SPDX-License-Identifier: GPL-3.0-or-later
// Conversations in tabs, for Assistant and Ask model. Each tab keeps its questions, its answers, what's half typed and
// the model it uses, in memory until it's closed; what was said in one tab never reaches a model from another.
namespace Models {

/// One tab's conversation, the newest answer at the foot.
public class Conversation : Gtk.Box {
    public const string UNTITLED = "New conversation";
    public Answers answers = new Answers ();
    /// What's typed and not yet sent.
    public string draft = "";
    public string model = "";
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private Gtk.Box column = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private bool following = true;
    private Gtk.Label dropped = new Gtk.Label ("");
    private HashTable<Answer, Gtk.Widget> shown = new HashTable<Answer, Gtk.Widget> (direct_hash, direct_equal);

    public signal void renamed ();
    public string title { get; private set; default = UNTITLED; }

    public Conversation () {
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.hexpand = scroll.vexpand = true;
        append (scroll);
        dropped.add_css_class ("caption");
        dropped.xalign = 0;
        dropped.visible = false;
        column.valign = Gtk.Align.END;
        column.append (dropped);
        scroll.child = column;
        scroll.vadjustment.changed.connect (() => {
            // after the layout this comes from, which wouldn't see the change
            if (following) Idle.add (() => { if (following) to_end (); return Source.REMOVE; });
        });
        scroll.vadjustment.value_changed.connect (() => {
            var at = scroll.vadjustment;
            following = at.value >= at.upper - at.page_size - 2;
        });
        answers.removed.connect ((a) => {
            var widget = shown.get (a);
            if (widget != null) { column.remove (widget); shown.remove (a); }
        });
    }

    public bool empty { get { return answers.list.length == 0; } }

    /// A question asked, and what shows its answer.
    public void add (Answer a, Gtk.Widget widget) {
        if (empty) { title = a.question.replace ("\n", " "); renamed (); }
        answers.add (a);
        shown.insert (a, widget);
        column.append (widget);
        dropped.visible = answers.dropped > 0;
        dropped.label = answers.dropped == 1
            ? "The oldest answer has gone: a tab keeps the last %d.".printf (Answers.LIMIT)
            : "The %d oldest answers have gone: a tab keeps the last %d.".printf (answers.dropped, Answers.LIMIT);
    }

    public Gtk.Widget? widget_of (Answer a) { return shown.get (a); }

    public void forget () {
        answers.forget ();
        dropped.visible = false;
        title = UNTITLED;
        renamed ();
    }

    /// Show the newest answer, and keep with it as it grows until someone scrolls back.
    public void follow () {
        following = true;
        to_end ();
    }

    private void to_end () {
        var at = scroll.vadjustment;
        at.value = at.upper - at.page_size;
    }
}

/// The row of tabs with its New key; pages holds the conversations, for the page to place.
public class ConversationTabs : Gtk.Box {
    private const string CSS = """
.conversation-tabs .deck-tab { margin: 4px 3px; }
.conversation-tabs .deck-tab button { border: none; background: none; box-shadow: none; min-height: 0; }
.conversation-tabs .deck-tab button.tab-select { padding: 5px 4px 5px 14px; border-radius: 999px; font-weight: 600; }
.conversation-tabs .deck-tab button.tab-close { padding: 2px; min-width: 0; margin-right: 7px; border-radius: 999px; }
""";
    private static bool styled = false;

    public Gtk.Stack pages = new Gtk.Stack ();
    public Conversation current { get; private set; }
    private GenericArray<Conversation> all = new GenericArray<Conversation> ();
    private HashTable<Conversation, Gtk.Widget> tabs = new HashTable<Conversation, Gtk.Widget> (direct_hash, direct_equal);
    private Gtk.Box strip = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.ScrolledWindow frame = new Gtk.ScrolledWindow ();

    /// Another tab is about to come to the front: what's typed belongs to the one leaving.
    public signal void leaving (Conversation old);
    public signal void switched ();
    public signal void closed (Conversation gone);

    public ConversationTabs () {
        Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 4);
        if (!styled) {
            var css = new Gtk.CssProvider ();
            css.load_from_string (CSS);
            Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
            styled = true;
        }
        add_css_class ("conversation-tabs");
        frame.vscrollbar_policy = Gtk.PolicyType.NEVER;
        frame.hscrollbar_policy = Gtk.PolicyType.EXTERNAL;
        frame.propagate_natural_width = true;
        frame.child = strip;
        frame.hadjustment.changed.connect (reveal);
        append (frame);
        var more = new Gtk.Button.from_icon_name ("list-add-symbolic");
        more.add_css_class ("flat");
        more.valign = Gtk.Align.CENTER;
        more.tooltip_text = "New conversation (Ctrl+T)";
        more.update_property (Gtk.AccessibleProperty.LABEL, "New conversation", -1);
        more.clicked.connect (() => open ());
        append (more);
        pages.vexpand = true;
        // the window's wheel turns the row when it has more tabs than fit
        var wheel = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL);
        wheel.scroll.connect ((dx, dy) => { frame.hadjustment.value += dy * 60; return true; });
        frame.add_controller (wheel);
        open ();
    }

    public Conversation[] list () {
        Conversation[] these = {};
        foreach (var c in all) these += c;
        return these;
    }

    public void open () {
        var c = new Conversation ();
        var tab = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        tab.add_css_class ("deck-tab");
        var label = new Gtk.Label (c.title);
        label.ellipsize = Pango.EllipsizeMode.END;
        label.max_width_chars = 20;
        var select = new Gtk.Button ();
        select.child = label;
        select.add_css_class ("tab-select");
        select.clicked.connect (() => show_tab (c));
        var close = new Gtk.Button.from_icon_name ("window-close-symbolic");
        close.add_css_class ("tab-close");
        close.valign = Gtk.Align.CENTER;
        close.tooltip_text = "Close the conversation (Ctrl+W)";
        close.clicked.connect (() => close_tab (c));
        tab.append (select);
        tab.append (close);
        var middle = new Gtk.GestureClick ();
        middle.button = Gdk.BUTTON_MIDDLE;
        middle.pressed.connect (() => close_tab (c));
        tab.add_controller (middle);
        c.renamed.connect (() => {
            label.label = c.title;
            // enough to tell them apart: past that the row scrolls
            label.width_chars = int.min (c.title.char_count () * 3 / 4, 12);
            select.tooltip_text = c.title;
            close.update_property (Gtk.AccessibleProperty.LABEL, "Close " + c.title, -1);
        });
        c.renamed ();
        all.add (c);
        tabs.insert (c, tab);
        strip.append (tab);
        pages.add_child (c);
        show_tab (c);
    }

    private void show_tab (Conversation c) {
        if (c == current) return;
        if (current != null) leaving (current);
        current = c;
        pages.visible_child = c;
        foreach (var other in all) {
            var tab = tabs.get (other);
            var select = (Gtk.Accessible) tab.get_first_child ();
            if (other == c) tab.add_css_class ("on"); else tab.remove_css_class ("on");
            // said as the one in front
            select.update_property (Gtk.AccessibleProperty.DESCRIPTION, other == c ? "Open tab" : "", -1);
        }
        switched ();
        reveal ();
    }

    /// Scroll the row to the tab in front, once it's laid out.
    private void reveal () {
        Idle.add (() => {
            var at = Graphene.Rect ();
            var tab = tabs.get (current);
            if (tab != null && tab.compute_bounds (strip, out at))
                frame.hadjustment.clamp_page (at.get_x (), at.get_x () + at.get_width ());
            return Source.REMOVE;
        });
    }

    /// The last one closed leaves an empty one in its place.
    public void close_tab (Conversation c) {
        uint at;
        if (!all.find (c, out at)) return;
        closed (c);
        if (all.length == 1) open ();
        else if (c == current) show_tab (all[(int) at == all.length - 1 ? (int) at - 1 : (int) at + 1]);
        all.remove (c);
        strip.remove (tabs.get (c));
        tabs.remove (c);
        pages.remove (c);
    }

    /// Ctrl+T, Ctrl+W, and Ctrl+Tab or Ctrl+Page Up and Page Down between them, as in Files and Terminal.
    public bool key (uint k, Gdk.ModifierType mods) {
        if ((mods & Gdk.ModifierType.CONTROL_MASK) == 0) return false;
        bool back = k == Gdk.Key.ISO_Left_Tab || k == Gdk.Key.Page_Up || (mods & Gdk.ModifierType.SHIFT_MASK) != 0;
        switch (k) {
        case Gdk.Key.t: open (); return true;
        case Gdk.Key.w: close_tab (current); return true;
        case Gdk.Key.Tab: case Gdk.Key.ISO_Left_Tab: case Gdk.Key.Page_Up: case Gdk.Key.Page_Down:
            uint at = 0;
            all.find (current, out at);
            show_tab (all[((int) at + (back ? all.length - 1 : 1)) % all.length]);
            return true;
        default: return false;
        }
    }
}

}
