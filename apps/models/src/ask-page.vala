// SPDX-License-Identifier: GPL-3.0-or-later
// The Ask page (PLAN.md, "Ask"): conversations in tabs, each answer on its own sheet, naming the model that wrote it,
// kept until its tab or the window closes and never written anywhere; the question at the bottom; Ask turning into
// Stop in the same place. A question goes with what was said before it in the same tab.
namespace Models {

public class AskPage : Gtk.Box {
    private weak ModelsWindow win;
    private ConversationTabs tabs = new ConversationTabs ();
    private Answer? writing = null;
    /// The conversation the answer being written is in.
    private Conversation? writing_in = null;
    private Request? request = null;

    private Gtk.DropDown model_choice;
    private Gtk.StringList model_names = new Gtk.StringList (null);
    private string[] model_ids = {};
    private Gtk.DropDown length_choice;
    private Gtk.MenuButton settings_button = new Gtk.MenuButton ();
    private Gtk.SpinButton threads;
    private Gtk.Label threads_words;
    private Gtk.Stack body = new Gtk.Stack ();
    private Gtk.Box empty_slot = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.TextView question = new Gtk.TextView ();
    private Gtk.ScrolledWindow question_frame = new Gtk.ScrolledWindow ();
    private Gtk.Button ask_button;
    private Gtk.Button forget_button;
    private string wanted = "";

    private const int[] LENGTHS = { 256, 512, 1024 };

    public AskPage (ModelsWindow win) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.win = win;
        margin_start = 22;
        margin_top = 18;
        margin_end = 28;
        margin_bottom = 20;

        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var title = Crimson.display ("Ask model");
        title.hexpand = true;
        top.append (title);
        model_choice = new Gtk.DropDown (model_names, null);
        ModelsWindow.limit_model_name (model_choice);
        model_choice.valign = Gtk.Align.CENTER;
        model_choice.update_property (Gtk.AccessibleProperty.LABEL, "Model", -1);
        model_choice.notify["selected"].connect (() => { var id = chosen (); if (id != "") wanted = id; });
        top.append (model_choice);
        length_choice = new Gtk.DropDown.from_strings ({ "Short answers", "Medium answers", "Long answers" });
        length_choice.selected = 1;
        length_choice.valign = Gtk.Align.CENTER;
        length_choice.update_property (Gtk.AccessibleProperty.LABEL, "Answer length", -1);
        top.append (length_choice);

        // threads, out of the way of a first question
        int cores = (int) get_num_processors ();
        threads = new Gtk.SpinButton.with_range (1, int.max (1, cores), 1);
        threads.value = int.min (2, cores);
        threads.update_property (Gtk.AccessibleProperty.LABEL, "Cores to use", -1);
        threads_words = new Gtk.Label ("");
        threads_words.wrap = true;
        threads_words.max_width_chars = 30;
        threads_words.xalign = 0;
        threads.value_changed.connect (() => say_threads (cores));
        say_threads (cores);
        var settings = settings_button;
        settings.add_css_class ("deck-dropdown");
        settings.icon_name = "emblem-system-symbolic";
        settings.valign = Gtk.Align.CENTER;
        settings.tooltip_text = "Settings for asking";
        settings.update_property (Gtk.AccessibleProperty.LABEL, "Settings for asking", -1);
        var pop_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        pop_box.margin_start = pop_box.margin_end = pop_box.margin_top = pop_box.margin_bottom = 10;
        pop_box.append (threads_words);
        pop_box.append (threads);
        var pop = new Gtk.Popover ();
        pop.child = pop_box;
        settings.popover = pop;
        top.append (settings);
        append (top);
        append (tabs);
        body.add_named (tabs.pages, "answers");
        var welcome = Crimson.empty_state ("document-edit-symbolic", "Ask the model directly",
            "Write a question or paste text below. It skips desktop commands and sources. Every local model run here starts with the project’s socialist values.");
        body.add_named (welcome, "welcome");
        empty_slot.vexpand = true;
        body.add_named (empty_slot, "empty");
        body.vexpand = true;
        append (body);

        question.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        question.top_margin = question.bottom_margin = 12;
        question.left_margin = question.right_margin = 14;
        question.accepts_tab = false;
        question.update_property (Gtk.AccessibleProperty.LABEL, "Your question", -1);
        var frame = question_frame;
        frame.hscrollbar_policy = Gtk.PolicyType.NEVER;
        frame.min_content_height = 88;
        frame.max_content_height = 160;
        frame.propagate_natural_height = true;
        frame.child = question;
        frame.add_css_class ("question-field");
        append (frame);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if ((k == Gdk.Key.Return || k == Gdk.Key.KP_Enter) && (m & Gdk.ModifierType.CONTROL_MASK) != 0) {
                if (writing == null) ask ();
                return true;
            }
            return false;
        });
        question.add_controller (keys);

        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var hint = new Gtk.Label ("Ctrl+Enter to send. The model sees what was said earlier in this tab. Closing the tab or the window clears it.");
        hint.add_css_class ("caption");
        hint.xalign = 0;
        hint.wrap = true;
        hint.hexpand = true;
        foot.append (hint);
        forget_button = Crimson.pill ("Clear conversation");
        forget_button.valign = Gtk.Align.CENTER;
        forget_button.sensitive = false;
        forget_button.clicked.connect (forget);
        foot.append (forget_button);
        ask_button = Crimson.pill ("Ask", true);
        question.buffer.changed.connect (() => update_send ());
        ask_button.valign = Gtk.Align.CENTER;
        ask_button.clicked.connect (() => { if (writing != null) stop (); else ask (); });
        foot.append (ask_button);
        append (foot);

        var css = new Gtk.CssProvider ();
        css.load_from_string (".question-field { background-color: @field; border: 1px solid @panel_border; border-radius: 12px; }\n"
                              + ".question-field:focus-within { border-color: @accent; }\n"
                              + ".question-field textview, .question-field textview text { background-color: transparent; }");
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);

        tabs.leaving.connect ((old) => { old.draft = question.buffer.text; old.model = wanted; });
        tabs.switched.connect (() => {
            question.buffer.text = tabs.current.draft;
            if (tabs.current.model != "") wanted = tabs.current.model;
            models_changed ();
            focus_question ();
        });
        tabs.closed.connect ((gone) => { if (gone == writing_in) request.cancel (); });
        models_changed ();
    }

    private void say_threads (int cores) {
        threads_words.label = "Use up to %d of this computer's %d cores. More is quicker, and leaves less for everything else.".printf (
            (int) threads.value, cores);
    }

    private string chosen () {
        uint i = model_choice.selected;
        return i < model_ids.length ? model_ids[i] : "";
    }

    private string chosen_name () {
        uint i = model_choice.selected;
        return i < model_names.get_n_items () ? model_names.get_string (i) : "";
    }

    /// Choose a model, now or as soon as the library lists it.
    public void choose (string id) {
        wanted = id;
        for (int i = 0; i < model_ids.length; i++) if (model_ids[i] == id) model_choice.selected = i;
    }

    /// A tab's keys (conversations.vala).
    public bool tab_key (uint k, Gdk.ModifierType mods) { return tabs.visible && tabs.key (k, mods); }

    public void focus_question () {
        if (question.get_mapped () || body.visible_child_name == "answers") question.grab_focus ();
    }

    /// The library changed: the models to choose from, or why there's nothing to ask with.
    public void models_changed () {
        var lib = win.lib;
        string keep = wanted != "" ? wanted : win.last_used;
        string[] ids = {};
        var names = new Gtk.StringList (null);
        if (lib != null) foreach (var m in lib.models) { ids += m.id; names.append (m.name); }
        model_ids = ids;
        model_names = names;
        model_choice.model = names;
        model_choice.selected = 0;
        for (int i = 0; i < ids.length; i++) if (ids[i] == keep) model_choice.selected = i;

        for (var c = empty_slot.get_first_child (); c != null; c = empty_slot.get_first_child ()) empty_slot.remove (c);
        bool can_ask = lib != null && lib.runtime && ids.length > 0;
        bool blank = tabs.current.empty;
        if (!can_ask && blank) {
            Gtk.Box empty;
            if (lib == null) {
                empty = Crimson.empty_state ("dialog-warning-symbolic", "Models can't see its library",
                    win.problem != "" ? win.problem : "Looking…");
            } else if (!lib.runtime) {
                // no question field until there is something to ask with
                empty = Crimson.empty_state ("system-software-install-symbolic", "llama.cpp isn't installed",
                    "Models asks a model with llama.cpp's llama-server, which comes separately. Install it from Software, then come back here.");
                var open = Crimson.pill ("Open Software", true);
                open.halign = Gtk.Align.CENTER;
                open.margin_top = 10;
                open.clicked.connect (open_software);
                empty.append (open);
            } else {
                empty = Crimson.empty_state ("folder-download-symbolic", "No models yet",
                    "Download a model or add a file of your own in the Library, then ask it here.");
                var go = Crimson.pill ("Open the Library", true);
                go.halign = Gtk.Align.CENTER;
                go.margin_top = 10;
                go.clicked.connect (() => win.show_page ("library"));
                empty.append (go);
            }
            empty.vexpand = true;
            empty_slot.append (empty);
            body.visible_child_name = "empty";
        } else {
            body.visible_child_name = blank ? "welcome" : "answers";
        }
        // the choices only once there's something to ask with
        bool choosing = (lib != null && lib.runtime && ids.length > 0) || !blank;
        tabs.visible = choosing;
        model_choice.visible = length_choice.visible = settings_button.visible = choosing;
        model_choice.sensitive = ids.length > 0 && writing == null;
        bool field = can_ask || writing != null;
        question_frame.visible = field;
        ask_button.get_parent ().visible = field || !blank;
        update_send ();
    }

    private void update_send () {
        // one answer at a time: another tab's is stopped in its own tab
        bool here = writing != null && writing_in == tabs.current;
        ask_button.label = here ? "STOP" : "ASK";
        ask_button.update_property (Gtk.AccessibleProperty.LABEL, here ? "Stop the answer" : "Ask", -1);
        ask_button.sensitive = here || (writing == null && chosen () != "" && question.buffer.text.strip () != "");
        ask_button.tooltip_text = writing != null && !here ? "Another conversation is being answered." : null;
        forget_button.sensitive = !tabs.current.empty;
    }

    private void open_software () {
        try {
            Process.spawn_async (null, { "crimson-software", "--search", "llama-cpp" }, null, SpawnFlags.SEARCH_PATH, null, null);
        } catch (SpawnError e) {
            win.say ("Software isn't installed here. Install llama.cpp with your system's package manager (on Arch, the llama-cpp package).", true);
            win.show_page ("library");
        }
    }

    private void ask () {
        var id = chosen ();
        string text = question.buffer.text.strip ();
        if (id == "" || writing != null) return;
        if (text == "") { question.grab_focus (); return; }
        body.visible_child_name = "answers";
        var talk = tabs.current;
        var history = talk.answers.history ();
        var a = new Answer (id, chosen_name (), text);
        var sheet = new AnswerSheet ();
        sheet.question = text;
        talk.add (a, sheet);
        show_answer (talk, a);
        writing = a;
        writing_in = talk;
        question.buffer.text = "";
        win.remember_last (id);
        model_choice.sensitive = false;
        update_send ();

        var req = Helper.request ("ask");
        req.set_string_member ("model", id);
        req.set_string_member ("prompt", text);
        if (history.get_length () > 0) req.set_array_member ("history", history);
        req.set_int_member ("max_tokens", LENGTHS[length_choice.selected.clamp (0, 2)]);
        req.set_int_member ("threads", (int) threads.value);
        var r = new Request (win.program, req, 900);
        request = r;
        r.delta.connect ((piece) => { a.add (piece); show_answer (talk, a); });
        r.done.connect (() => end (talk, a, AnswerState.DONE, ""));
        r.failed.connect ((code, msg) => {
            if (code == "cancelled") end (talk, a, AnswerState.STOPPED, "");
            else if (code == "busy") end (talk, a, AnswerState.FAILED, "Another answer is being written, here or in Planner. Wait for it, or stop it, then ask again.");
            else end (talk, a, AnswerState.FAILED, msg);
        });
        talk.follow ();
    }

    private void end (Conversation talk, Answer a, AnswerState how, string failure) {
        a.finish (how, failure);
        if (writing == a) { writing = null; writing_in = null; request = null; }
        // nothing came of it: the question goes back where it was typed, to send again
        if (how == AnswerState.FAILED && a.text == "") {
            if (talk != tabs.current) { if (talk.draft == "") talk.draft = a.question; }
            else if (question.buffer.text == "") question.buffer.text = a.question;
        }
        show_answer (talk, a);
        // heard when it's finished, never token by token: the model's name first
        var sheet = (AnswerSheet?) talk.widget_of (a);
        if (sheet != null) sheet.announce (a.announcement (), Gtk.AccessibleAnnouncementPriority.MEDIUM);
        models_changed ();
    }

    private void show_answer (Conversation talk, Answer a) {
        var sheet = (AnswerSheet?) talk.widget_of (a);
        if (sheet == null) return;
        sheet.who_line = a.who ();
        sheet.text = a.shown ();
        sheet.note = a.note ();
        sheet.mark (a.badge ());
        bool finished = a.state != AnswerState.LOADING && a.state != AnswerState.WRITING;
        if (finished && a.text != "" && sheet.get_data<bool> ("copy") != true) {
            sheet.set_data<bool> ("copy", true);
            var copy = new Gtk.Button.with_label ("Copy");
            copy.add_css_class ("flat");
            copy.update_property (Gtk.AccessibleProperty.LABEL, "Copy the answer from %s".printf (a.model_name), -1);
            // the clipboard only when Copy is pressed
            copy.clicked.connect (() => { get_clipboard ().set_text (a.text); copy.label = "Copied"; });
            sheet.add_action (copy);
        }
    }

    /// Stop the answer being written, whichever tab it's in; false when there isn't one.
    public bool stop () {
        if (writing == null || request == null) return false;
        request.cancel ();
        return true;
    }

    private void forget () {
        if (writing_in == tabs.current) stop ();
        tabs.current.forget ();
        models_changed ();
        question.grab_focus ();
    }

    // ── for the pictures CI draws ──

    public void ask_now (string text) {
        question.buffer.text = text;
        ask ();
    }

    public void sample (string question_text, string[] pieces, AnswerState how, string model_name = "") {
        var id = chosen ();
        var a = new Answer (id, model_name != "" ? model_name : chosen_name (), question_text);
        var sheet = new AnswerSheet ();
        sheet.question = question_text;
        tabs.current.add (a, sheet);
        foreach (var p in pieces) a.add (p);
        a.first_word_at = get_monotonic_time () - 14 * 1000000;
        a.tokens = a.word_count * 4 / 3;     // a model's pieces are tokens, about four for every three words
        a.finish (how);
        show_answer (tabs.current, a);
        models_changed ();
    }

    public void sample_tab () {
        tabs.open ();
    }
}

}
