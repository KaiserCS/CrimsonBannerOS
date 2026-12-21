// SPDX-License-Identifier: GPL-3.0-or-later
// The assistant shares the library and the same one-at-a-time helper as Ask.
namespace Models {

public class AssistantPage : Gtk.Box {
    private weak ModelsWindow win;
    private enum State { IDLE, WAITING, RECORDING, TRANSCRIBING, DESKTOP, ASKING, SPEAKING }
    private State state = State.IDLE;
    private Gtk.DropDown models = new Gtk.DropDown (null, null);
    private string[] ids = {};
    private Gtk.Label availability = Crimson.muted ("");
    private Gtk.Label heading = new Gtk.Label ("How can I help?");
    private Gtk.Expander sources = new Gtk.Expander ("Sources");
    private Gtk.Label citations = Crimson.muted ("");
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.Label hint = Crimson.muted ("");
    private Gtk.Label setup_info = Crimson.muted ("");
    private Gtk.Button talk = Crimson.pill ("Talk", true);
    private Gtk.Button setup_input = Crimson.pill ("Set up input");
    private Gtk.Button library_key = Crimson.pill ("Open library");
    private Gtk.Button copy = new Gtk.Button.with_label ("Copy");
    private Gtk.ScrolledWindow content = new Gtk.ScrolledWindow ();
    private Gtk.Box welcome = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
    private Gtk.Stack setup_pages = new Gtk.Stack ();
    private Gtk.Button wait_key = Crimson.pill ("Listen for wake word");
    private Gtk.Button send = Crimson.pill ("Ask", true);
    private Gtk.Button stop_key = Crimson.pill ("Stop");
    private Gtk.Button read = new Gtk.Button.with_label ("Read aloud");
    private Gtk.Button clear = new Gtk.Button.with_label ("Clear");
    private Gtk.CheckButton aloud = new Gtk.CheckButton.with_label ("Speak voice replies");
    private Gtk.Entry entry = new Gtk.Entry ();
    private Gtk.DropDown voices = new Gtk.DropDown (null, null);
    private Gtk.MenuButton setup = new Gtk.MenuButton ();
    private Gtk.Grid examples = new Gtk.Grid ();
    private Gtk.DrawingArea mic = new Gtk.DrawingArea ();
    private AnswerSheet sheet = new AnswerSheet ();
    private Request? request;
    private Cancellable? command;
    private Speech? audio;
    private uint tick;
    private int elapsed;
    private bool readable;

    public AssistantPage (ModelsWindow window) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 14);
        win = window;
        margin_start = 22;
        margin_top = 18;
        margin_end = 28;
        margin_bottom = 24;
        var header = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var title = Crimson.display ("Assistant");
        title.hexpand = true;
        header.append (title);
        ModelsWindow.limit_model_name (models);
        models.valign = Gtk.Align.CENTER;
        models.update_property (Gtk.AccessibleProperty.LABEL, "Assistant model", -1);
        header.append (models);
        setup.label = "Voice setup";
        setup.add_css_class ("deck-dropdown");
        setup.valign = Gtk.Align.CENTER;
        setup.popover = voice_setup ();
        header.append (setup);
        append (header);

        // Keep the question and Stop controls in reach even with a long answer.
        var reading = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        reading.append (welcome);
        reading.append (sheet);
        citations.wrap_mode = Pango.WrapMode.WORD_CHAR;
        citations.selectable = true;
        citations.margin_top = 8;
        citations.margin_start = 18;
        sources.child = citations;
        sources.margin_top = 12;
        sources.visible = false;
        reading.append (sources);
        content.hscrollbar_policy = Gtk.PolicyType.NEVER;
        content.vexpand = true;
        content.child = reading;
        append (content);

        welcome.vexpand = true;
        welcome.valign = Gtk.Align.CENTER;
        welcome.margin_top = welcome.margin_bottom = 12;
        mic.height_request = 110;
        mic.set_draw_func ((a, cr, w, h) => draw_signal (cr, w, h));
        welcome.append (mic);
        heading.add_css_class ("h1");
        welcome.append (heading);
        examples.halign = Gtk.Align.CENTER;
        examples.column_homogeneous = true;
        examples.column_spacing = examples.row_spacing = 8;
        examples.margin_top = 6;
        example ("What’s the weather?", "weather-clear-symbolic", 0, 0);
        example ("Open Paint", "applications-graphics-symbolic", 1, 0);
        example ("What can you control?", "preferences-system-symbolic", 0, 1);
        example ("What is surplus value?", "accessories-dictionary-symbolic", 1, 1);
        example ("Read the headlines", "x-office-document-symbolic", 0, 2);
        example ("Any weather alerts?", "dialog-warning-symbolic", 1, 2);
        welcome.append (examples);
        sheet.notify["visible"].connect (() => {
            welcome.visible = !sheet.visible;
            if (!sheet.visible) sources.visible = false;
            content.vadjustment.value = 0;
        });

        var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 14);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var info = new Gtk.Box (Gtk.Orientation.VERTICAL, 3);
        info.hexpand = true;
        info.valign = Gtk.Align.CENTER;
        status.add_css_class ("heading");
        status.xalign = 0;
        status.wrap = true;
        status.wrap_mode = hint.wrap_mode = Pango.WrapMode.WORD_CHAR;
        hint.add_css_class ("caption");
        info.append (status);
        info.append (hint);
        row.append (info);
        talk.valign = setup_input.valign = stop_key.valign = wait_key.valign = Gtk.Align.CENTER;
        talk.clicked.connect (toggle_talk);
        setup_input.clicked.connect (show_input_setup);
        stop_key.clicked.connect (() => stop ());
        wait_key.clicked.connect (() => {
            var phrase = Speech.wake_word ();
            if (phrase != "" && state == State.IDLE) listen.begin (phrase);
        });
        row.append (wait_key);
        row.append (talk);
        row.append (setup_input);
        row.append (stop_key);
        panel.append (row);
        var input = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        entry.placeholder_text = "Ask a question or type a command";
        entry.update_property (Gtk.AccessibleProperty.LABEL, "Assistant question", -1);
        entry.hexpand = true;
        entry.max_length = Assistant.LIMIT;
        entry.activate.connect (() => submit.begin (false));
        entry.changed.connect (() => {
            send.sensitive = state == State.IDLE && entry.text.strip () != "";
        });
        input.append (entry);
        send.clicked.connect (() => submit.begin (false));
        input.append (send);
        send.add_css_class ("large");
        send.valign = Gtk.Align.CENTER;
        entry.height_request = 44;
        panel.append (input);
        append (panel);
        var local = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        availability.hexpand = true;
        availability.add_css_class ("caption");
        local.append (availability);
        library_key.clicked.connect (() => win.show_page ("library"));
        local.append (library_key);
        append (local);

        copy.clicked.connect (() => {
            get_clipboard ().set_text (sheet.text);
            copy.label = "Copied";
        });
        read.clicked.connect (() => speak.begin ());
        clear.clicked.connect (() => {
            stop ();
            sheet.question = sheet.text = sheet.note = "";
            sheet.visible = false;
            entry.text = "";
            set_state (State.IDLE);
            entry.grab_focus ();
        });
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        copy.add_css_class ("flat");
        read.add_css_class ("flat");
        clear.add_css_class ("flat");
        actions.append (copy);
        actions.append (read);
        actions.append (clear);
        sheet.add_action (actions);
        sheet.visible = false;

        unmap.connect (() => stop ());
        window.notify["is-active"].connect (() => {
            if ((state == State.RECORDING || state == State.WAITING || state == State.TRANSCRIBING) && !win.is_active) stop ();
        });
        models_changed ();
        set_state (State.IDLE);
    }

    private void example (string phrase, string icon, int column, int row) {
        var button = new Gtk.Button ();
        var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        line.append (new Gtk.Image.from_icon_name (icon));
        var label = new Gtk.Label (phrase);
        label.xalign = 0;
        line.append (label);
        button.child = line;
        button.update_property (Gtk.AccessibleProperty.LABEL, phrase, -1);
        button.clicked.connect (() => { entry.text = phrase; submit.begin (false); });
        examples.attach (button, column, row);
    }

    // A static engraved waveform. Only the microphone rim indicates recording.
    private void draw_signal (Cairo.Context cr, int width, int height) {
        bool live = state == State.RECORDING || state == State.WAITING;
        var ink = mic.get_color ();
        cr.save ();
        cr.translate (width / 2.0, height / 2.0);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_line_width (3);
        int[] bars = { 6, 12, 20, 10, 8, 18, 32, 22, 12, 16, 8, 6, 14, 9, 5, 3, 6, 3 };
        for (int i = 0; i < bars.length; i++) {
            cr.set_source_rgba (ink.red, ink.green, ink.blue, 0.38 - i * 0.017);
            int x = 66 + i * 7;
            cr.move_to (x, -bars[i]); cr.line_to (x, bars[i]);
            cr.move_to (-x, -bars[i]); cr.line_to (-x, bars[i]);
            cr.stroke ();
        }
        cr.translate (-52, -52);
        Assistant.draw_mic (cr, 104, 104, live);
        cr.restore ();
    }

    private void show_input_setup () {
        setup_pages.visible_child_name = "input";
        setup.popup ();
    }

    private Gtk.Popover voice_setup () {
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.margin_start = box.margin_end = box.margin_top = box.margin_bottom = 12;
        var tabs = new Gtk.StackSwitcher ();
        tabs.stack = setup_pages;
        tabs.halign = Gtk.Align.CENTER;
        tabs.add_css_class ("deck-seg");
        setup_pages.vhomogeneous = false;
        var wake = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        var input = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        var reply = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        setup_pages.add_titled (input, "input", "Input");
        setup_pages.add_titled (wake, "wake", "Wake word");
        setup_pages.add_titled (reply, "reply", "Reply voice");
        box.append (tabs);
        box.append (setup_pages);
        wake.append (Crimson.muted ("Choose a word or phrase to start a request."));
        var phrase = new Gtk.Entry ();
        phrase.placeholder_text = "For example, Hey Crimson";
        phrase.update_property (Gtk.AccessibleProperty.LABEL, "Wake word or phrase", -1);
        var save = Crimson.pill ("Save");
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        phrase.hexpand = true;
        row.append (phrase);
        row.append (save);
        wake.append (row);
        var help = Crimson.muted ("");
        help.max_width_chars = 38;
        wake.append (help);
        phrase.activate.connect (() => save.clicked ());
        save.clicked.connect (() => {
            var value = phrase.text.strip ();
            if (value != "" && !Speech.valid_wake_word (value)) {
                help.label = "Use up to 40 letters or numbers with single spaces. Don’t start with a command word such as Open or What.";
                return;
            }
            try {
                Speech.remember_wake_word (value);
                set_state (State.IDLE, value == "" ? "Wake word removed." : "Wake word saved. Choose Listen for wake word to start.");
                pop.popdown ();
            } catch (FileError e) { help.label = "Couldn’t save the wake word. Check your configuration folder."; }
        });
        var details = Crimson.muted ("Download a Whisper model from Hugging Face in your browser, then choose the saved .bin file. You can also use a trusted model you already have.");
        details.max_width_chars = setup_info.max_width_chars = 38;
        input.append (details);
        var download = new Gtk.LinkButton.with_label (
            "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-base.en.bin",
            "Download Whisper Base English (148 MB)");
        input.append (download);
        input.append (setup_info);
        var pick = Crimson.pill ("Choose speech model…");
        pick.clicked.connect (() => {
            pop.popdown ();
            var chooser = new Gtk.FileDialog ();
            chooser.title = "Choose a local Whisper model";
            var filter = new Gtk.FileFilter ();
            filter.add_pattern ("*.bin");
            filter.name = "Whisper models";
            chooser.default_filter = filter;
            chooser.open.begin (win, null, (o, res) => {
                try {
                    var path = chooser.open.end (res).get_path ();
                    if (path == null || !FileUtils.test (path, FileTest.IS_REGULAR) || !path.has_suffix (".bin")) {
                        set_state (State.IDLE, "Choose a local Whisper .bin file.");
                        return;
                    }
                    Speech.remember_model (path);
                    set_state (State.IDLE);
                } catch (Gtk.DialogError e) {
                    if (!(e is Gtk.DialogError.DISMISSED)) set_state (State.IDLE, "Couldn’t choose a speech model.");
                } catch (Error e) { set_state (State.IDLE, "Couldn’t save the speech model setting."); }
            });
        });
        input.append (pick);
        aloud.active = Speech.can_speak () && Speech.speak_replies ();
        aloud.toggled.connect (() => {
            try { Speech.remember_replies (aloud.active); }
            catch (FileError e) { set_state (State.IDLE, "Couldn’t save the reply setting for the taskbar."); }
        });
        reply.append (aloud);
        var voice_name = Crimson.muted ("");
        voice_name.max_width_chars = 38;
        var choices = new Gtk.StringList (null);
        foreach (string name in Speech.VOICES) choices.append (name);
        voices.model = choices;
        voices.update_property (Gtk.AccessibleProperty.LABEL, "Reply voice", -1);
        voices.selected = Speech.preferred_voice ();
        voices.notify["selected"].connect (() => {
            if (voices.selected >= Speech.VOICES.length) return;
            try {
                Speech.remember_voice (voices.selected);
                voice_name.label = "American English · Kokoro";
            } catch (FileError e) {
                voice_name.label = "This voice will only be used until the window closes.";
            }
        });
        reply.append (voices);
        reply.append (voice_name);
        var install = new Gtk.Label ("crimson-models-voice --install");
        install.selectable = true;
        install.wrap = true;
        install.wrap_mode = Pango.WrapMode.CHAR;
        install.max_width_chars = 38;
        install.add_css_class ("monospace");
        reply.append (install);
        var preview = Crimson.pill ("Preview voice");
        preview.clicked.connect (() => {
            pop.popdown ();
            speak.begin (Assistant.GREETING);
        });
        reply.append (preview);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.width_request = 380;
        scroll.max_content_height = 340;
        scroll.propagate_natural_height = true;
        scroll.child = box;
        pop.child = scroll;
        pop.show.connect (() => {
            phrase.text = Speech.wake_word ();
            help.label = "Select Listen for wake word in Assistant to start listening. Save an empty field to remove the phrase.";
            var missing = Speech.missing ();
            details.visible = download.visible = !FileUtils.test (Speech.model_path (), FileTest.IS_REGULAR);
            setup_info.wrap_mode = Pango.WrapMode.WORD_CHAR;
            setup_info.label = missing ?? "Speech input ready · " + Path.get_basename (Speech.model_path ());
            voices.visible = Speech.has_kokoro ();
            install.visible = !voices.visible;
            preview.sensitive = Speech.can_speak ();
            if (voices.visible) voice_name.label = "American English · Kokoro";
            else {
                if (Environment.find_program_in_path ("paplay") == null) {
                    voice_name.label = "Install libpulse for Kokoro playback with paplay.";
                    install.visible = false;
                    return;
                }
                voice_name.label = (preview.sensitive ? "Using eSpeak NG. " : "No reply voice installed. ")
                    + "To add Echo, Michael and Heart, run this in Terminal. It downloads Kokoro and its voice files from PyPI and GitHub.";
                var program = Speech.voice_program ();
                if (program != null && program.has_suffix ("voice.py"))
                    install.label = Shell.quote (program) + " --install";
            }
        });
        return pop;
    }

    public string selected_model {
        get { return models.selected < ids.length ? ids[models.selected] : ""; }
    }

    public void choose (string id) {
        for (int i = 0; i < ids.length; i++) if (ids[i] == id) models.selected = i;
        entry.grab_focus ();
    }

    public void models_changed () {
        var lib = win.lib;
        var keep = selected_model == "" ? win.last_used : selected_model;
        string[] next = {};
        var names = new Gtk.StringList (null);
        uint choice = 0;
        if (lib != null) foreach (var model in lib.models) {
            if (model.id == keep) choice = next.length;
            next += model.id;
            names.append (model.name);
        }
        ids = next;
        models.model = names;
        models.selected = choice;
        models.visible = next.length > 0;
        library_key.visible = next.length == 0 || lib == null || !lib.runtime;
        if (lib == null) availability.label = win.problem != "" ? win.problem : "Checking the model library…";
        else if (!lib.runtime) availability.label = "Install llama.cpp’s llama-server for model answers. Desktop commands still work.";
        else if (next.length == 0) availability.label = "Add a GGUF in Library for model answers. Desktop commands still work.";
        else if (lib.discovery.isolation != "bubblewrap") availability.label = "The model will run without a sandbox. Only use trusted files.";
        else availability.label = "Answers run locally. Each question starts fresh.";
    }

    private void set_state (State next, string? message = null) {
        state = next;
        bool idle = next == State.IDLE;
        bool live = next == State.RECORDING;
        if (!live && tick != 0) { Source.remove (tick); tick = 0; }
        models.sensitive = setup.sensitive = examples.sensitive = idle;
        // Keep keyboard focus while a typed question is being answered.
        entry.sensitive = idle || next == State.DESKTOP || next == State.ASKING;
        entry.editable = idle;
        aloud.sensitive = idle && Speech.can_speak ();
        send.sensitive = idle && entry.text.strip () != "";
        var missing = idle ? Speech.missing () : null;
        wait_key.visible = idle && missing == null && Speech.wake_word () != "";
        setup_input.visible = missing != null;
        talk.visible = (idle && missing == null) || live;
        talk.label = live ? "Finish" : "Talk";
        talk.sensitive = true;
        stop_key.visible = !idle;
        stop_key.label = live ? "Cancel" : "Stop";
        read.visible = idle && readable && Speech.can_speak ();
        copy.visible = idle && readable;
        examples.visible = idle;
        heading.label = idle ? "How can I help?" : live ? "Listening…" :
            next == State.WAITING ? "Waiting for your wake word" :
            next == State.SPEAKING ? "Reading aloud…" : "Transcribing…";
        mic.queue_draw ();
        switch (next) {
        case State.WAITING:
            status.label = "Listening for “%s”…".printf (Speech.wake_word ());
            hint.label = "Microphone on. Say the phrase and your request. Stop or switch away to turn it off.";
            break;
        case State.RECORDING:
            status.label = "Listening…";
            hint.label = "Press Finish to ask. Up to 30 seconds.";
            break;
        case State.TRANSCRIBING: status.label = "Transcribing…"; hint.label = "Microphone off"; break;
        case State.DESKTOP: status.label = "Checking the desktop…"; hint.label = "Microphone off"; break;
        case State.ASKING: status.label = "Asking the model…"; hint.label = "Microphone off"; break;
        case State.SPEAKING:
            status.label = "Reading aloud…";
            hint.label = (Speech.has_kokoro () ? Speech.VOICES[voices.selected] : "eSpeak NG") + " · Microphone off";
            break;
        default:
            status.label = missing == null ? "Ready to talk" : "Speech input needs setup";
            hint.label = message ?? missing ?? "Microphone off. Press Talk or Ctrl+Space to record.";
            break;
        }
        status.announce (message ?? status.label, Gtk.AccessibleAnnouncementPriority.MEDIUM);
    }

    public void toggle_talk () {
        if (state == State.RECORDING) {
            audio.finish ();
            talk.sensitive = false;
        } else if (state == State.IDLE) {
            if (Speech.missing () == null) listen.begin ();
            else {
                set_state (State.IDLE);
                show_input_setup ();
            }
        }
    }

    private async void listen (string phrase = "") {
        var session = new Speech ();
        audio = session;
        sheet.visible = false;
        readable = false;
        try {
            string? text = null;
            if (phrase != "") {
                set_state (State.WAITING);
                session.start_listening ();
                bool called = false;
                while (text == null || text == "") {
                    var sample = yield session.next_utterance (called ? 8 : 0);
                    if (session != audio) return;
                    if (sample == null) throw new IOError.FAILED ("I didn’t hear a request. Choose Listen for wake word to try again.");
                    var heard = yield session.recognise (sample, true);
                    if (session != audio) return;
                    var command = Speech.wake_command (heard, phrase);
                    text = called ? command ?? heard : command;
                    if (text == "" && !called) {
                        called = true;
                        status.label = "I heard you. What’s your request?";
                        hint.label = "Microphone on. Start speaking within eight seconds.";
                        status.announce (status.label, Gtk.AccessibleAnnouncementPriority.MEDIUM);
                    }
                }
                session.cancel ();
            } else {
                set_state (State.RECORDING);
                elapsed = 0;
                tick = Timeout.add_seconds (1, () => {
                    status.label = "Listening… %d s".printf (++elapsed);
                    if (elapsed >= Speech.SECONDS) { tick = 0; toggle_talk (); return Source.REMOVE; }
                    return Source.CONTINUE;
                });
                var recording = yield session.record ();
                if (session != audio) return;
                set_state (State.TRANSCRIBING);
                var heard = yield session.recognise (recording);
                if (session != audio) return;
                text = Speech.manual_command (heard);
            }
            audio = null;
            entry.text = text;
            set_state (State.IDLE);
            submit.begin (true);
        } catch (Error e) {
            if (session != audio) return;
            session.cancel ();
            audio = null;
            set_state (State.IDLE, e.message);
        }
    }

    private async void speak (string? preview = null) {
        if (state != State.IDLE || (preview == null && (!readable || sheet.text == ""))) return;
        var session = new Speech ();
        audio = session;
        set_state (State.SPEAKING);
        string? error = null;
        try { yield session.speak (preview ?? sheet.text, Speech.VOICES[voices.selected]); } catch (Error e) { error = e.message; }
        if (session != audio) return;
        audio = null;
        set_state (State.IDLE, error);
    }

    public bool stop () {
        if (state == State.IDLE) return false;
        if (command != null) { command.cancel (); command = null; }
        if (audio != null) { audio.cancel (); audio = null; }
        if (request != null) {
            var old = request;
            request = null;
            old.cancel ();
            sheet.mark ("Incomplete");
            sheet.note = "Stopped before the answer was complete.";
        }
        set_state (State.IDLE, "Stopped.");
        return true;
    }

    private async void submit (bool voice) {
        var words = entry.text.strip ();
        if (state != State.IDLE || words == "") return;
        content.vadjustment.value = 0;
        sources.visible = sources.expanded = false;
        copy.label = "Copy";
        sheet.question = words;
        sheet.visible = true;
        sheet.who_line = "Desktop";
        sheet.mark (null);
        sheet.note = "";
        readable = false;
        sheet.text = "";
        var current = new Cancellable ();
        command = current;
        set_state (State.DESKTOP);
        var reply = yield Assistant.system_reply (words, current);
        if (command != current) return;
        command = null;
        if (reply == null) reply = Assistant.desktop_reply (words, new DateTime.now_local ());
        if (reply != null) {
            sheet.text = reply;
            readable = true;
            set_state (State.IDLE);
            if (voice && aloud.active) speak.begin ();
            return;
        }
        var lib = win.lib;
        if (lib == null || !lib.runtime || models.selected >= ids.length) {
            sheet.text = availability.label;
            set_state (State.IDLE);
            return;
        }
        var id = ids[models.selected];
        sheet.who_line = "Answer from " + lib.model (id).name;
        sheet.text = "";
        win.remember_last (id);
        set_state (State.ASKING);
        var turn = new Request (win.program, Assistant.question (id, words), 900);
        request = turn;
        string turn_id = turn.id;
        turn.status.connect ((msg) => { if (request != null && request.id == turn_id) status.label = msg; });
        turn.delta.connect ((part) => { if (request != null && request.id == turn_id) sheet.text += part; });
        turn.failed.connect ((code, msg) => {
            if (request == null || request.id != turn_id) return;
            request = null;
            sheet.mark (sheet.text == "" ? "Not answered" : "Incomplete");
            sheet.note = msg;
            set_state (State.IDLE);
        });
        turn.done.connect ((event) => {
            if (request == null || request.id != turn_id) return;
            request = null;
            readable = sheet.text.strip () != "";
            var note = Discovery.text_of (event, "source_note");
            if (!readable) sheet.note = "The model returned no answer.";
            else if (note != "") {
                sheet.note = "Model summary. Check the sources below.";
                citations.label = note.has_prefix ("Sources: ") ? note.substring (9) : note;
                sources.visible = true;
            }
            else {
                var notice = Discovery.text_of (event, "notice");
                sheet.note = notice != "" ? notice : "Model answers can be wrong. Check important details.";
            }
            set_state (State.IDLE);
            sheet.announce ("Answer from " + lib.model (id).name, Gtk.AccessibleAnnouncementPriority.MEDIUM);
            if (voice && aloud.active) speak.begin ();
        });
    }

}

}
