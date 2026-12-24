// SPDX-License-Identifier: GPL-3.0-or-later
// A model on this computer beside the page (LOCAL-AI-PLAN.md, "Crimson Online"): it explains or translates the article, or the words that are
// selected, when it's asked to. It's given those words and nothing else, and can't do anything on the page. Nothing is kept: going to
// another page, or closing the panel, stops it and forgets what it wrote.
namespace Online {

public class ExplainPanel : Gtk.Box {
    private unowned Tab tab;
    private const string WORLD = "crimson-explain";
    /// Smaller models than this make up more than they should.
    private const int64 SMALL = 2500000000;
    private static int language = -1;                       // the last one chosen, while the browser is open

    private Gtk.Label about = Crimson.muted ("");
    private Gtk.Box picker_place = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Models.ModelPicker? picker;
    private Gtk.Box controls = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private bool is_small;
    private Gtk.DropDown tongue = new Gtk.DropDown (new Gtk.StringList (Languages.NAMES), null);
    private Gtk.Button explain = Crimson.pill ("Explain", true);
    private Gtk.Button translate = Crimson.pill ("Translate");
    private Gtk.Button close;
    private bool landing;                                   // the keyboard goes to the panel once the models are known
    private Gtk.Button stop = Crimson.pill ("Stop");
    private Gtk.Label small = Crimson.muted ("This is a small model, and small models make more mistakes. Choose a larger one if you have it.");
    private Models.AnswerSheet sheet = new Models.AnswerSheet ();

    private Models.Request? asking;
    private int turn;                                       // a new question, or none: what the last one still says is left alone
    private bool reading;
    private string writer = "";
    private bool by_small;
    private StringBuilder raw = new StringBuilder ();
    private int64 drawn;
    // what's being translated
    private PageText? text;
    private GenericArray<Piece>? pieces;
    private int piece;
    private string[] done_texts = {};
    private int[] done_of = {};
    private string model = "";
    private string into = "";

    public ExplainPanel (Tab tab) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.tab = tab;
        width_request = 340;
        hexpand = false;                                   // the page has the room
        visible = false;
        add_css_class ("explain");
        update_property (Gtk.AccessibleProperty.LABEL, "Explain or translate", -1);
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var title = Crimson.kicker ("Explain or translate", true);
        title.hexpand = true;
        head.append (title);
        close = new Gtk.Button.from_icon_name ("window-close-symbolic");
        close.add_css_class ("flat");
        close.tooltip_text = "Close (Esc)";
        close.update_property (Gtk.AccessibleProperty.LABEL, "Close", -1);
        close.clicked.connect (leave);
        head.append (close);
        append (head);
        foreach (var l in new Gtk.Label[] { about, small }) {
            l.xalign = 0;
            l.wrap = true;
            l.max_width_chars = 40;
        }
        append (about);
        controls.append (picker_place);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        row.append (new Gtk.Label ("In"));
        if (language < 0) language = Languages.preferred (Intl.get_language_names ());
        tongue.selected = language;
        tongue.hexpand = true;
        tongue.enable_search = true;
        tongue.expression = new Gtk.PropertyExpression (typeof (Gtk.StringObject), null, "string");
        tongue.search_match_mode = Gtk.StringFilterMatchMode.SUBSTRING;
        tongue.update_property (Gtk.AccessibleProperty.LABEL, "Language to write in", -1);
        tongue.notify["selected"].connect (spoken);
        row.append (tongue);
        controls.append (row);
        var keys = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        explain.clicked.connect (() => ask.begin (false));
        translate.clicked.connect (() => ask.begin (true));
        stop.clicked.connect (halt);
        keys.append (explain);
        keys.append (translate);
        keys.append (stop);
        controls.append (keys);
        append (controls);
        append (small);
        sheet.visible = false;
        sheet.valign = Gtk.Align.START;
        sheet.link.connect (follow);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = sheet;
        append (scroll);
        var pressed = new Gtk.EventControllerKey ();
        pressed.key_pressed.connect ((k, c, m) => { if (k != Gdk.Key.Escape) return false; leave (); return true; });
        add_controller (pressed);
    }

    /// Under the page there's width to spare, and not height.
    public void stack (bool on) {
        controls.orientation = on ? Gtk.Orientation.HORIZONTAL : Gtk.Orientation.VERTICAL;
        explain.get_parent ().valign = Gtk.Align.CENTER;
    }

    private void spoken () { language = (int) tongue.selected; }

    /// page-text.js, with reader.js to find the article.
    private async JSC.Value run (string step, string words) throws Error {
        var reader = (string) resources_lookup_data ("/org/redstaros/Online/reader.js", ResourceLookupFlags.NONE).get_data ();
        var script = (string) resources_lookup_data ("/org/redstaros/Online/page-text.js", ResourceLookupFlags.NONE).get_data ();
        var a = new VariantDict ();
        a.insert_value ("step", new Variant.string (step));
        a.insert_value ("words", new Variant.string (words));
        return yield tab.view.call_async_javascript_function ("const read = () =>\n" + reader + "\n;\n" + script, -1, a.end (), WORLD, null, null);
    }
    private async PageText read () throws Error { return new PageText.from_json ((yield run ("read", "")).to_string ()); }

    public async void open () {
        visible = true;
        // looked for each time: a model may have been added since
        if (picker == null) {
            picker = new Models.ModelPicker ("translate_page");
            picker.looked.connect (looked);
            picker.switched.connect (update);
            picker_place.append (picker);
        }
        update ();
        if (picker.ready) (asking != null ? stop : explain).grab_focus (); else landing = true;
        if (asking != null) return;
        try {
            var t = yield read ();
            if (asking == null && !tab.gone) describe (t);
        } catch (Error e) { about.label = "This page can't be read."; }
        tab_app ().happened ("explain-open");
    }

    private App tab_app () { return ((BrowserWindow) tab.window).app; }

    private void describe (PageText t) {
        if (t.paragraphs.length == 0) about.label = "There are no words on this page to explain.";
        else about.label = "The model is given %s and nothing else. It runs on this computer and sends nothing anywhere. Select part of the page to ask about only that.".printf (
            t.chosen ? "the words you selected" : "the words of this page's article");
    }

    private void looked () {
        update ();
        if (landing && visible) (picker != null && picker.ready ? explain : close).grab_focus ();
        landing = false;
        tab_app ().happened ("explain-looked");
    }

    private void update () {
        bool ready = picker != null && picker.ready, busy = asking != null || reading;
        explain.visible = translate.visible = ready && !busy;
        stop.visible = busy;
        tongue.get_parent ().visible = ready;
        tongue.sensitive = !busy;
        if (picker != null) picker.sensitive = !busy;
        var m = ready ? picker.chosen () : null;
        is_small = m != null && m.size < SMALL;
        about.visible = !sheet.visible;                     // the answer has the room
        small.visible = is_small && !sheet.visible;
    }

    /// Stops the model and forgets what it wrote.
    public void shut () {
        turn++;
        if (asking != null) { asking.cancel (); asking = null; }
        reading = false;
        if (picker != null) { picker.stop (); picker_place.remove (picker); picker = null; }
        text = null;
        pieces = null;
        done_texts = {};
        done_of = {};
        raw.truncate ();
        sheet.text = "";
        sheet.visible = false;
        visible = false;
    }

    private void leave () { shut (); tab.view.grab_focus (); }

    private async void ask (bool translating) {
        var m = picker != null ? picker.chosen () : null;
        if (m == null || asking != null || reading) return;
        int now = ++turn;
        writer = m.name;
        model = m.id;
        into = Languages.CODES[tongue.selected];
        reading = true;
        update ();
        stop.grab_focus ();
        PageText? t = null;
        try { t = yield read (); } catch (Error e) { }
        if (now != turn || tab.gone) return;
        reading = false;
        if (t == null || t.paragraphs.length == 0) {
            sheet.visible = false;
            about.label = t == null ? "This page can't be read." : "There are no words on this page to explain.";
            update ();
            explain.grab_focus ();
            return;
        }
        text = t;
        describe (t);
        done_texts = {};
        done_of = {};
        pieces = translating ? t.pieces () : null;
        piece = 0;
        by_small = is_small;
        sheet.visible = true;
        sheet.mark (null);
        sheet.question = (translating ? "Translation of " : "Explanation of ") + (t.chosen ? "what you selected" : "this page");
        sheet.text = "";
        sheet.note = "";
        sheet.who_line = "Loading %s… The first answer takes longest.".printf (writer);
        send ();
    }

    private void send () {
        var req = Models.Helper.request (pieces != null ? "translate_page" : "explain_page");
        req.set_string_member ("model", model);
        req.set_string_member ("language", into);
        var given = new Json.Array ();
        foreach (var p in pieces != null ? pieces[piece].texts : text.to_explain ()) given.add_string_element (p);
        req.set_array_member ("paragraphs", given);
        raw.truncate ();
        drawn = 0;
        int now = turn;
        var r = new Models.Request (picker.program, req, 900);
        asking = r;
        r.status.connect ((words) => {
            if (now != turn || !words.has_prefix ("Generating")) return;
            if (pieces != null && pieces.length > 1) sheet.who_line = "%s is translating on this computer, part %d of %d…".printf (writer, piece + 1, pieces.length);
            else sheet.who_line = "%s is reading and writing on this computer…".printf (writer);
        });
        r.delta.connect ((words) => {
            if (now != turn) return;
            raw.append (words);
            if (get_monotonic_time () - drawn < 150000) return;     // a long page is slow to lay out again for every word
            show_words ();
            drawn = get_monotonic_time ();
        });
        r.done.connect ((ev) => { if (now == turn) finished (ev.has_member ("cut")); });
        r.failed.connect ((code, message) => { if (now == turn) failed (code, message); });
        update ();
    }

    /// What there is so far; the references an explanation has.
    private void show_words (out int known = null, out int unknown = null) {
        known = unknown = 0;
        if (pieces == null) { sheet.markup = PageText.explained (raw.str, text.to_explain ().length, out known, out unknown); return; }
        string[] texts = done_texts;
        int[] of = done_of;
        var some = PageText.translated (raw.str, false);
        for (int i = 0; i < some.length && i < pieces[piece].of.length; i++) { texts += some[i]; of += pieces[piece].of[i]; }
        sheet.markup = text.markup (texts, of);
    }

    private void finished (bool cut) {
        if (pieces != null && !cut) {
            var got = PageText.translated (raw.str, true);
            if (got.length != pieces[piece].texts.length) { failed ("bad_event", "it didn't give back the page's paragraphs."); return; }
            for (int i = 0; i < got.length; i++) { done_texts += got[i]; done_of += pieces[piece].of[i]; }
            raw.truncate ();
            if (++piece < pieces.length) { sheet.markup = text.markup (done_texts, done_of); send (); return; }
            sheet.markup = text.markup (done_texts, done_of);
        }
        string[] notes = {};
        if (by_small) notes += "It's a small model, and those make more mistakes.";
        if (cut) { sheet.mark ("Incomplete"); notes += "It ran out of room before it finished."; }
        if (pieces == null) {
            int known, unknown, given = text.to_explain ().length;
            show_words (out known, out unknown);
            if (given < text.paragraphs.length) notes += "The page is long, so this is about its first %d paragraphs of %d. Select a part to ask about the rest.".printf (given, text.paragraphs.length);
            if (known > 0) notes += "¶ is a paragraph of the page. Choose one to see it.";
            else notes += "It doesn't say which paragraphs it's drawn from, so check it with more care.";
            if (unknown > 0) notes += "It also referred to paragraphs that it wasn't given, and those references were taken out.";
        } else {
            if (cut) show_words ();
            notes += "¶ shows the paragraph on the page.";
        }
        sheet.who_line = "Written by %s on this computer at %s. Check it against the page: it can be wrong.".printf (
            writer, new DateTime.now_local ().format (App.desktop_has ("Clock24h") ? "%H:%M" : "%-l:%M %p"));
        sheet.note = string.joinv (" ", notes);
        ended ();
        ((BrowserWindow) tab.window).say ("%s from %s ready".printf (pieces != null ? "Translation" : "Explanation", writer));
    }

    private void failed (string code, string message) {
        if (raw.len > 0) show_words ();
        sheet.who_line = code == "cancelled" ? "You stopped %s.".printf (writer) : Models.ModelPicker.failure (writer, code, message);
        if (sheet.text != "") {
            sheet.mark ("Incomplete");
            sheet.note = "What's there is unfinished.";
        }
        ended ();
        ((BrowserWindow) tab.window).say (sheet_line (code, message));
    }
    private string sheet_line (string code, string message) {
        return code == "cancelled" ? "Stopped" : Models.ModelPicker.failure (writer, code, message);
    }

    private void ended () {
        var focus = ((Gtk.Window) tab.window).get_focus ();
        bool here = focus == null || focus == stop;
        turn++;
        asking = null;
        update ();
        if (here) (pieces != null ? translate : explain).grab_focus ();
        tab_app ().happened ("explained");
    }

    private void halt () {
        if (reading) { reading = false; turn++; update (); explain.grab_focus (); }
        else if (asking != null) asking.cancel ();
    }

    private void follow (string uri) {
        if (!uri.has_prefix ("paragraph:") || text == null) return;
        int n = int.parse (uri.substring (10));
        if (n >= 0 && n < text.paragraphs.length) run.begin ("show", text.paragraphs[n]);
    }

    /// For the self-test.
    public string words { get { return sheet.text; } }
    public string says { get { return about.label; } }
    public bool busy { get { return asking != null || reading; } }
    public void press (string key) {
        if (key == "Explain") explain.clicked (); else if (key == "Translate") translate.clicked (); else if (key == "Stop") stop.clicked ();
        else follow (key);
    }
    public void write_in (string code) { for (int i = 0; i < Languages.CODES.length; i++) if (Languages.CODES[i] == code) tongue.selected = i; }
}

}
