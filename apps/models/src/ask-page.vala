// SPDX-License-Identifier: GPL-3.0-or-later
// The Ask page (PLAN.md, "Ask"): each answer on its own sheet, naming the model that wrote it, kept until the window
// closes and never written anywhere; the question at the bottom, as in a conversation; Ask turning into Stop in the
// same place. Each question is asked on its own: earlier answers aren't sent with the next.
namespace Models {

public class AskPage : Gtk.Box {
    private weak ModelsWindow win;
    private Answers answers = new Answers ();
    private HashTable<Answer, AnswerSheet> sheets = new HashTable<Answer, AnswerSheet> (direct_hash, direct_equal);
    private Answer? writing = null;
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
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private Gtk.Box sheet_list = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private Gtk.Label dropped = new Gtk.Label ("");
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

        // the answers, oldest at the top and the newest beside the question
        dropped.add_css_class ("caption");
        dropped.xalign = 0;
        dropped.visible = false;
        var list_col = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        list_col.append (dropped);
        list_col.append (sheet_list);
        list_col.valign = Gtk.Align.END;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = list_col;
        scroll.vexpand = true;
        body.add_named (scroll, "answers");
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
        var hint = new Gtk.Label ("Ctrl+Enter to send. Each prompt starts fresh. Answers disappear when you close the window.");
        hint.add_css_class ("caption");
        hint.xalign = 0;
        hint.wrap = true;
        hint.hexpand = true;
        foot.append (hint);
        forget_button = Crimson.pill ("Forget answers");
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

        answers.removed.connect ((a) => {
            var sheet = sheets.get (a);
            if (sheet != null) { sheet_list.remove (sheet); sheets.remove (a); }
        });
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
        if (!can_ask && answers.list.length == 0) {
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
            body.visible_child_name = answers.list.length == 0 ? "welcome" : "answers";
        }
        // the choices only once there's something to ask with
        bool choosing = (lib != null && lib.runtime && ids.length > 0) || answers.list.length > 0;
        model_choice.visible = length_choice.visible = settings_button.visible = choosing;
        model_choice.sensitive = ids.length > 0 && writing == null;
        bool field = can_ask || writing != null;
        question_frame.visible = field;
        ask_button.get_parent ().visible = field || answers.list.length > 0;
        update_send ();
    }

    private void update_send () {
        ask_button.sensitive = writing != null || (chosen () != "" && question.buffer.text.strip () != "");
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
        var a = answers.add (new Answer (id, chosen_name (), text));
        var sheet = new AnswerSheet ();
        sheet.question = text;
        sheets.insert (a, sheet);
        sheet_list.append (sheet);
        show_answer (a);
        forget_button.sensitive = true;
        update_dropped ();
        writing = a;
        win.remember_last (id);
        set_asking (true);

        var req = Helper.request ("ask");
        req.set_string_member ("model", id);
        req.set_string_member ("prompt", text);
        req.set_int_member ("max_tokens", LENGTHS[length_choice.selected.clamp (0, 2)]);
        req.set_int_member ("threads", (int) threads.value);
        var r = new Request (win.program, req, 900);
        request = r;
        r.delta.connect ((piece) => { a.add (piece); show_answer (a); });
        r.done.connect (() => end (a, AnswerState.DONE, ""));
        r.failed.connect ((code, msg) => {
            if (code == "cancelled") end (a, AnswerState.STOPPED, "");
            else if (code == "busy") end (a, AnswerState.FAILED, "Another answer is being written, here or in Planner. Wait for it, or stop it, then ask again.");
            else end (a, AnswerState.FAILED, msg);
        });
        scroll_to_end ();
    }

    private void end (Answer a, AnswerState how, string failure) {
        a.finish (how, failure);
        if (writing == a) { writing = null; request = null; }
        show_answer (a);
        set_asking (false);
        // heard when it's finished, never token by token: the model's name first
        var sheet = sheets.get (a);
        if (sheet != null) sheet.announce (a.announcement (), Gtk.AccessibleAnnouncementPriority.MEDIUM);
        models_changed ();
    }

    private void show_answer (Answer a) {
        var sheet = sheets.get (a);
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
        if (a.state == AnswerState.WRITING) scroll_to_end ();
    }

    private void set_asking (bool on) {
        ask_button.label = on ? "STOP" : "ASK";
        ask_button.update_property (Gtk.AccessibleProperty.LABEL, on ? "Stop the answer" : "Ask", -1);
        model_choice.sensitive = !on;
        update_send ();
    }

    /// Stop the answer being written; false when there isn't one.
    public bool stop () {
        if (writing == null || request == null) return false;
        request.cancel ();
        return true;
    }

    private void forget () {
        stop ();
        answers.forget ();
        update_dropped ();
        forget_button.sensitive = false;
        models_changed ();
        question.grab_focus ();
    }

    private void update_dropped () {
        dropped.visible = answers.dropped > 0;
        dropped.label = answers.dropped == 1
            ? "The oldest answer has gone: the window keeps the last %d.".printf (Answers.LIMIT)
            : "The %d oldest answers have gone: the window keeps the last %d.".printf (answers.dropped, Answers.LIMIT);
    }

    private void scroll_to_end () {
        Idle.add (() => {
            var adj = scroll.vadjustment;
            adj.value = adj.upper - adj.page_size;
            return Source.REMOVE;
        });
    }

    // ── for the pictures CI draws ──

    public void ask_now (string text) {
        question.buffer.text = text;
        ask ();
    }

    public void sample (string question_text, string[] pieces, AnswerState how, string model_name = "") {
        var id = chosen ();
        var a = answers.add (new Answer (id, model_name != "" ? model_name : chosen_name (), question_text));
        var sheet = new AnswerSheet ();
        sheet.question = question_text;
        sheets.insert (a, sheet);
        sheet_list.append (sheet);
        foreach (var p in pieces) a.add (p);
        a.first_word_at = get_monotonic_time () - 14 * 1000000;
        a.tokens = a.word_count * 4 / 3;     // a model's pieces are tokens, about four for every three words
        a.finish (how);
        show_answer (a);
        forget_button.sensitive = true;
        question.buffer.text = question_text;
        models_changed ();
    }
}

}
