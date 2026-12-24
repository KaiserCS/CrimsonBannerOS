// SPDX-License-Identifier: GPL-3.0-or-later
// Daily Quotes' window: the day's leaf on a tear-off block, with the days before it a key away.
namespace Quotes {

private const string CSS = """
/* paper keeps its colours in both themes, as Notes' and Calendar's does; high contrast turns it black below */
.day-block { margin: 18px 22px 24px 22px; border-radius: 4px; color: #26211B; text-shadow: none; background-color: #F6F0E2;
    background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.55), rgba(255, 255, 255, 0.0) 60%, rgba(90, 60, 20, 0.07));
    /* the leaves under it */
    box-shadow: 0 1px #CFC6B2, 0 3px #EFE8D8, 0 4px #C4BBA6, 0 6px #E7DFCD, 0 7px #B5AC97, 0 10px 16px rgba(0, 0, 0, 0.40); }
.day-binding { min-height: 20px; border-radius: 4px 4px 0 0; background-color: shade(@accent, 0.82);
    background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.24), rgba(255, 255, 255, 0.0) 55%, rgba(0, 0, 0, 0.20));
    box-shadow: inset 0 1px rgba(255, 255, 255, 0.30), 0 1px rgba(0, 0, 0, 0.35), 0 2px 4px rgba(0, 0, 0, 0.22); }
.day-number { font-family: "Noto Serif", serif; font-size: 58pt; font-weight: 700; line-height: 0.9; color: shade(@accent, 0.82); }
.day-week { font-family: "Noto Serif", serif; font-size: 21pt; font-weight: 700; color: #26211B; }
.day-month { font-size: 13pt; color: #3F382D; }
.day-rule { min-height: 2px; border-top: 2px solid #26211B; border-bottom: 1px solid #26211B; background: none; }
.day-rule.thin { min-height: 0; border-top: none; }
.day-words { font-family: "Noto Serif", serif; color: #26211B; }
.day-words selection { color: #FFFFFF; background-color: @accent; }
.day-name { font-size: 14pt; font-weight: 700; color: #26211B; }
.day-small { font-size: 11pt; color: #5E5545; }
.day-source { font-family: "Noto Serif", serif; font-size: 11.5pt; font-style: italic; color: #3F382D; }
window.high-contrast .day-block { color: white; background: black; box-shadow: none; border: 1px solid white; }
window.high-contrast .day-binding { color: white; background: black; box-shadow: none; border-bottom: 1px solid white; }
window.high-contrast .day-rule { border-color: white; }
window.high-contrast .day-number, window.high-contrast .day-week, window.high-contrast .day-month,
window.high-contrast .day-words, window.high-contrast .day-name, window.high-contrast .day-small,
window.high-contrast .day-source { color: white; }
""";

public class QuotesWindow : Gtk.ApplicationWindow {
    private const int COMPACT = 520;        // narrower than this, the foot takes two rows

    private Collection collection;
    private SignIn sign_in = new SignIn ();
    private DateTime? fixed_day;            // the day it's taken to be (--date); null: the clock's
    private DateTime last;                  // today, when it was last looked at
    private int back = 0;                   // how many days before today is on the block
    private bool compact = false;
    private bool setting = false;           // the switch is being set by us
    private uint copied = 0;
    private int points = 0;                 // the quotation's size

    private Gtk.Label number = new Gtk.Label ("");
    private Gtk.Label week = new Gtk.Label ("");
    private Gtk.Label month = new Gtk.Label ("");
    private Gtk.Label of_year = new Gtk.Label ("");
    private Gtk.Box leaves = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Label words = new Gtk.Label ("");
    private Gtk.Label who = new Gtk.Label ("");
    private Gtk.Label about = new Gtk.Label ("");
    private Gtk.Label source = new Gtk.Label ("");
    private Gtk.Button earlier = key ("go-previous-symbolic", "The day before");
    private Gtk.Button later = key ("go-next-symbolic", "The day after");
    private Gtk.Button today = Crimson.pill ("Today");
    private Gtk.Button copy = Crimson.pill ("Copy");
    private Gtk.Button read = Crimson.pill ("Read the source");
    private Gtk.Switch at_sign_in = new Gtk.Switch ();
    private Gtk.Label sign_in_label = new Gtk.Label ("Open when I sign in");
    private Gtk.Box foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();

    public QuotesWindow (Gtk.Application app, Collection collection, DateTime? fixed_day) {
        Object (application: app, title: "Daily Quotes");
        this.collection = collection;
        this.fixed_day = fixed_day;
        last = now ();
        set_default_size (640, 620);
        load_css ();

        Gtk.Box actions;
        var head = Crimson.app_header (Gdk.Texture.from_resource ("/org/redstaros/Quotes/icon.png"), "Daily Quotes", null, out actions);
        earlier.clicked.connect (() => turn (1));
        later.clicked.connect (() => turn (-1));
        today.clicked.connect (() => turn (-back));
        actions.append (earlier);
        actions.append (today);
        actions.append (later);

        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        page.append (head);
        page.append (block ());
        page.append (build_foot ());
        child = Crimson.glass_page (this, page, head, foot);

        // ahead of GTK, which would move the focus with the arrows; in the words they move the cursor as ever
        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((k, c, m) => {
            if (words.has_focus || (m & Gtk.accelerator_get_default_mod_mask ()) != 0) return false;
            switch (k) {
                case Gdk.Key.Left: turn (1); return true;
                case Gdk.Key.Right: turn (-1); return true;
                case Gdk.Key.Home: turn (-back); return true;
                default: return false;
            }
        });
        ((Gtk.Widget) this).add_controller (keys);
        shortcut ("<Control>c", copy_out);
        shortcut ("Escape", () => close ());

        ((Gtk.Widget) this).realize.connect (() => {
            get_surface ().layout.connect ((w, h) => {
                if (compact != (w < COMPACT)) Idle.add (() => { compact = w < COMPACT; lay_out (); return Source.REMOVE; });
                // once this size has reached the leaf
                Idle.add (() => { fit (); return Source.REMOVE; });
            });
        });
        // Settings may have turned it on or off since
        notify["is-active"].connect (() => { if (is_active) { show_sign_in (); look_at_the_clock (); } });
        // left open overnight: a new day, a new leaf
        var clock = Timeout.add_seconds (60, () => { look_at_the_clock (); return Source.CONTINUE; });
        close_request.connect (() => {
            if (clock != 0) { Source.remove (clock); clock = 0; }
            if (copied != 0) { Source.remove (copied); copied = 0; }
            return false;
        });

        lay_out ();
        show_sign_in ();
        show_day ();
        read.grab_focus ();                 // not the words, which would all be selected
    }

    private static Gtk.Button key (string icon, string name) {
        var b = new Gtk.Button.from_icon_name (icon);
        b.add_css_class ("pill");
        b.tooltip_text = name;
        b.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        return b;
    }

    private Gtk.Widget block () {
        var binding = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        binding.add_css_class ("day-binding");

        // the date as a tear-off calendar prints it: the number large, the rest beside it
        number.add_css_class ("day-number");
        week.add_css_class ("day-week");
        month.add_css_class ("day-month");
        of_year.add_css_class ("day-small");
        var beside = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        beside.valign = Gtk.Align.CENTER;
        beside.hexpand = true;
        foreach (var l in new Gtk.Label[] { week, month }) { l.xalign = 0; l.wrap = true; beside.append (l); }
        var date = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 18);
        date.append (number);
        date.append (beside);
        of_year.xalign = 1;
        of_year.ellipsize = Pango.EllipsizeMode.END;    // so it never keeps the window wide; a narrow one hides it
        of_year.justify = Gtk.Justification.RIGHT;
        of_year.valign = Gtk.Align.CENTER;
        date.append (of_year);

        words.add_css_class ("day-words");
        words.selectable = true;
        words.opacity = 0;                  // until it has its size
        words.vexpand = true;
        words.valign = Gtk.Align.CENTER;
        who.add_css_class ("day-name");
        about.add_css_class ("day-small");
        source.add_css_class ("day-source");
        source.margin_top = 8;
        var signed = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        foreach (var l in new Gtk.Label[] { words, who, about, source }) {
            l.xalign = 0;
            l.wrap = true;
            l.wrap_mode = Pango.WrapMode.WORD_CHAR;
            if (l != words) signed.append (l);
        }

        var leaf = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        leaf.margin_start = leaf.margin_end = 28;
        leaf.margin_top = 12;
        leaf.margin_bottom = 18;
        leaf.vexpand = true;
        leaf.append (date);
        leaf.append (rule (false));
        leaf.append (words);
        leaf.append (rule (true));
        leaf.append (signed);
        leaves.add_css_class ("day-block");
        leaves.append (binding);
        leaves.append (leaf);

        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = leaves;
        return scroll;
    }

    private static Gtk.Widget rule (bool thin) {
        var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        r.add_css_class ("day-rule");
        if (thin) r.add_css_class ("thin");
        return r;
    }

    /// Sets the quotation as large as the leaf has room for, from 15 to 40 points; past that the leaf scrolls.
    private void fit () {
        int width = words.get_width ();
        if (width <= 0) return;
        int all, own;
        leaves.measure (Gtk.Orientation.VERTICAL, scroll.get_width (), out all, null, null, null);
        words.measure (Gtk.Orientation.VERTICAL, width, out own, null, null, null);
        int room = scroll.get_height () - (all - own);
        var layout = words.create_pango_layout (words.label);
        layout.set_width (width * Pango.SCALE);
        layout.set_wrap (Pango.WrapMode.WORD);
        var sizes = new Pango.AttrList ();
        int pt = 40;
        for (;; pt--) {
            sizes = new Pango.AttrList ();
            sizes.insert (new Pango.AttrSize (pt * Pango.SCALE));
            layout.set_attributes (sizes);
            int w, h;
            layout.get_pixel_size (out w, out h);
            if ((w <= width && h <= room) || pt == 15) break;
        }
        // only a change: setting it lays the window out again, which comes back here
        if (pt != points) { points = pt; words.attributes = sizes; }
        words.opacity = 1;
    }

    private Gtk.Widget build_foot () {
        at_sign_in.valign = Gtk.Align.CENTER;
        at_sign_in.update_relation (Gtk.AccessibleRelation.LABELLED_BY, sign_in_label, null, -1);
        at_sign_in.notify["active"].connect (() => { if (!setting) change_sign_in.begin (); });
        sign_in_label.xalign = 0;
        sign_in_label.wrap = true;
        sign_in_label.hexpand = true;
        var opens = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        opens.hexpand = true;
        opens.append (at_sign_in);
        opens.append (sign_in_label);
        copy.clicked.connect (copy_out);
        read.clicked.connect (() => read_source.begin ());
        read.tooltip_text = "Opens the page it's from in your browser";
        var keys = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        keys.append (copy);
        keys.append (read);
        foot.append (opens);
        foot.append (keys);
        return foot;
    }

    private delegate void Act ();

    private void shortcut (string trigger, owned Act act) {
        var c = new Gtk.ShortcutController ();
        c.scope = Gtk.ShortcutScope.GLOBAL;
        c.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string (trigger), new Gtk.CallbackAction (() => { act (); return true; })));
        ((Gtk.Widget) this).add_controller (c);
    }

    private void lay_out () {
        of_year.visible = !compact;
        foot.orientation = compact ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL;
    }

    // ── the day ──

    private DateTime now () {
        return fixed_day ?? new DateTime.now_local ();
    }

    private DateTime shown () {
        return last.add_days (-back);
    }

    /// Turns the block <days> further back (or forward, below nought), never past today or once round.
    private void turn (int days) {
        look_at_the_clock ();
        int to = (back + days).clamp (0, collection.items.length - 1);
        if (to == back) return;
        back = to;
        show_day ();
        scroll.vadjustment.value = 0;
    }

    private void look_at_the_clock () {
        var n = now ();
        if (n.get_year () == last.get_year () && n.get_day_of_year () == last.get_day_of_year ()) return;
        last = n;
        show_day ();
    }

    private void show_day () {
        var day = shown ();
        var q = collection.for_day (day);
        number.label = day.format ("%-d");
        week.label = day.format ("%A");
        month.label = day.format ("%B %Y");
        of_year.label = "Day %d of the year\nWeek %d".printf (day.get_day_of_year (), day.get_week_of_year ());
        words.label = q.text;
        who.label = q.by.name;
        about.label = "%s. %s".printf (q.by.years, q.by.about);
        source.label = q.source ();
        fit ();
        // off keys can't hold the focus
        if (back == 0 && (later.has_focus || today.has_focus)) earlier.grab_focus ();
        later.sensitive = today.sensitive = back > 0;
        earlier.sensitive = back < collection.items.length - 1;
    }

    // ── what can be done with it ──

    private void copy_out () {
        int a, b;
        if (words.get_selection_bounds (out a, out b)) {
            get_clipboard ().set_text (words.label.substring (words.label.index_of_nth_char (a),
                words.label.index_of_nth_char (b) - words.label.index_of_nth_char (a)));
            return;
        }
        get_clipboard ().set_text (collection.for_day (shown ()).to_text ());
        copy.label = "Copied";
        if (copied != 0) Source.remove (copied);
        copied = Timeout.add_seconds (2, () => { copied = 0; copy.label = "Copy"; return Source.REMOVE; });
    }

    private async void read_source () {
        var url = collection.for_day (shown ()).url;
        try {
            yield new Gtk.UriLauncher (url).launch (this, null);
        } catch (Error e) {
            if (e is Gtk.DialogError.DISMISSED) return;
            yield Crimson.tell (this, "The page couldn't be opened", "It's at " + url);
        }
    }

    // ── opening at sign-in ──

    private void show_sign_in () {
        setting = true;
        at_sign_in.active = sign_in.on;
        setting = false;
        sign_in_label.label = at_sign_in.active && !sign_in.desktop_starts_programs ()
            ? "Open when I sign in (Settings has all startup programs off)" : "Open when I sign in";
    }

    private async void change_sign_in () {
        string? wrong = null;
        try { sign_in.set_on (at_sign_in.active); } catch (Error e) { wrong = e.message; }
        show_sign_in ();
        if (wrong != null) yield Crimson.tell (this, "That couldn't be changed", wrong);
    }

    private static void load_css () {
        var p = new Gtk.CssProvider ();
        p.load_from_string (CSS);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), p, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
    }
}

}
