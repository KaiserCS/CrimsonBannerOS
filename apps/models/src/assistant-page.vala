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
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.Label hint = Crimson.muted ("");
    private Gtk.Label setup_info = Crimson.muted ("");
    private Gtk.Button talk = Crimson.pill ("Talk", true);
    private Gtk.Button setup_input = Crimson.pill ("Set up input", true);
    private Gtk.Button wait_key = Crimson.pill ("Listen for wake word");
    private Gtk.Button send = Crimson.pill ("Ask");
    private Gtk.Button stop_key = Crimson.pill ("Stop");
    private Gtk.Button read = new Gtk.Button.with_label ("Read aloud");
    private Gtk.Button clear = new Gtk.Button.with_label ("Clear");
    private Gtk.CheckButton aloud = new Gtk.CheckButton.with_label ("Speak voice replies");
    private Gtk.Entry entry = new Gtk.Entry ();
    private Gtk.CheckButton project_guide = new Gtk.CheckButton.with_label ("Project Guide");
    private Gtk.DropDown voices = new Gtk.DropDown (null, null);
    private Gtk.MenuButton setup = new Gtk.MenuButton ();
    private Gtk.Box examples = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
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
        models.valign = Gtk.Align.CENTER;
        models.update_property (Gtk.AccessibleProperty.LABEL, "Assistant model", -1);
        header.append (models);
        setup.label = "Voice setup";
        setup.valign = Gtk.Align.CENTER;
        setup.popover = voice_setup ();
        header.append (setup);
        append (header);

        var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 10);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 18);
        mic.set_size_request (86, 86);
        mic.set_draw_func ((a, cr, w, h) => Assistant.draw_mic (cr, w, h, state == State.RECORDING || state == State.WAITING));
        row.append (mic);
        var info = new Gtk.Box (Gtk.Orientation.VERTICAL, 5);
        info.hexpand = true;
        info.valign = Gtk.Align.CENTER;
        status.add_css_class ("heading");
        status.xalign = 0;
        status.wrap = true;
        info.append (status);
        info.append (hint);
        row.append (info);
        talk.valign = setup_input.valign = stop_key.valign = Gtk.Align.CENTER;
        talk.clicked.connect (toggle_talk);
        setup_input.clicked.connect (() => setup.popup ());
        stop_key.clicked.connect (() => stop ());
        row.append (talk);
        row.append (setup_input);
        row.append (stop_key);
        panel.append (row);
        panel.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        var options = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        aloud.active = Speech.can_speak () && Speech.speak_replies ();
        aloud.toggled.connect (() => {
            try { Speech.remember_replies (aloud.active); }
            catch (FileError e) { set_state (State.IDLE, "Couldn’t save the reply setting for the taskbar."); }
        });
        options.append (aloud);
        wait_key.clicked.connect (() => {
            var phrase = Speech.wake_word ();
            if (phrase != "" && state == State.IDLE) listen.begin (phrase);
        });
        options.append (wait_key);
        var privacy = Crimson.muted ("On this computer");
        privacy.hexpand = true;
        privacy.xalign = 1;
        options.append (privacy);
        panel.append (options);
        append (panel);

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
        append (input);
        project_guide.toggled.connect (() => {
            entry.placeholder_text = project_guide.active ? "Ask about Crimson Banner’s principles" : "Ask a question or type a command";
        });
        project_guide.tooltip_text = "Use public project principles offline. Desktop commands are off in this mode.";
        append (project_guide);
        availability.add_css_class ("caption");
        append (availability);
        examples.append (Crimson.kicker ("Try"));
        foreach (string phrase in new string[] { "What’s the weather?", "Open Paint", "What can you control?" }) {
            var key = new Gtk.Button.with_label (phrase);
            key.clicked.connect (() => { entry.text = phrase; submit.begin (false); });
            examples.append (key);
        }
        var guide_example = new Gtk.Button.with_label ("Try Project Guide");
        guide_example.clicked.connect (() => {
            project_guide.active = true;
            entry.text = "How do we handle a team falling behind?";
            submit.begin (false);
        });
        examples.append (guide_example);
        append (examples);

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
        actions.append (read);
        actions.append (clear);
        sheet.add_action (actions);
        sheet.visible = false;
        append (sheet);
        unmap.connect (() => stop ());
        window.notify["is-active"].connect (() => {
            if ((state == State.RECORDING || state == State.WAITING || state == State.TRANSCRIBING) && !win.is_active) stop ();
        });
        models_changed ();
        set_state (State.IDLE);
    }

    private Gtk.Popover voice_setup () {
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.margin_start = box.margin_end = box.margin_top = box.margin_bottom = 12;
        box.append (Crimson.kicker ("Wake word", true));
        var phrase = new Gtk.Entry ();
        phrase.placeholder_text = "For example, Hey Crimson";
        phrase.update_property (Gtk.AccessibleProperty.LABEL, "Wake word or phrase", -1);
        var save = Crimson.pill ("Save");
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        phrase.hexpand = true;
        row.append (phrase);
        row.append (save);
        box.append (row);
        var help = Crimson.muted ("");
        help.max_width_chars = 38;
        box.append (help);
        phrase.activate.connect (() => save.clicked ());
        save.clicked.connect (() => {
            var value = phrase.text.strip ();
            if (value != "" && !Speech.valid_wake_word (value)) {
                help.label = "Use letters or numbers with single spaces, up to 40 characters.";
                return;
            }
            try {
                Speech.remember_wake_word (value);
                set_state (State.IDLE, value == "" ? "Wake word removed." : "Wake word saved. Choose Listen for wake word to start.");
                pop.popdown ();
            } catch (FileError e) { help.label = "Couldn’t save the wake word. Check your configuration folder."; }
        });
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        box.append (Crimson.kicker ("Local speech", true));
        var details = Crimson.muted ("Download a Whisper model from Hugging Face in your browser, then choose the saved .bin file. You can also use a trusted model you already have.");
        details.max_width_chars = setup_info.max_width_chars = 38;
        box.append (details);
        var download = new Gtk.LinkButton.with_label (
            "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-base.en.bin",
            "Download Whisper Base English (148 MB)");
        box.append (download);
        box.append (setup_info);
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
                    var file = Speech.config_file ();
                    DirUtils.create_with_parents (Path.get_dirname (file), 0700);
                    FileUtils.set_contents (file, path);
                    set_state (State.IDLE);
                } catch (Gtk.DialogError e) {
                    if (!(e is Gtk.DialogError.DISMISSED)) set_state (State.IDLE, "Couldn’t choose a speech model.");
                } catch (Error e) { set_state (State.IDLE, "Couldn’t save the speech model setting."); }
            });
        });
        box.append (pick);
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        box.append (Crimson.kicker ("Reply voice", true));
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
        box.append (voices);
        box.append (voice_name);
        var install = new Gtk.Label ("crimson-models-voice --install");
        install.selectable = true;
        install.wrap = true;
        install.wrap_mode = Pango.WrapMode.CHAR;
        install.max_width_chars = 38;
        install.add_css_class ("monospace");
        box.append (install);
        var preview = Crimson.pill ("Preview voice");
        preview.clicked.connect (() => {
            pop.popdown ();
            speak.begin (Assistant.GREETING);
        });
        box.append (preview);
        var library = Crimson.pill ("Open model library");
        library.clicked.connect (() => { pop.popdown (); win.show_page ("library"); });
        box.append (library);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.width_request = 350;
        scroll.max_content_height = 440;
        scroll.propagate_natural_height = true;
        scroll.child = box;
        pop.child = scroll;
        pop.show.connect (() => {
            phrase.text = Speech.wake_word ();
            help.label = "Choose Listen for wake word on the Assistant page, then say your phrase and command. Save a blank field to remove it.";
            var missing = Speech.missing ();
            details.visible = download.visible = !FileUtils.test (Speech.model_path (), FileTest.IS_REGULAR);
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

    public void models_changed () {
        var lib = win.lib;
        var keep = models.selected < ids.length ? ids[models.selected] : win.last_used;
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
        if (lib == null) availability.label = win.problem != "" ? win.problem : "Checking the model library…";
        else if (!lib.runtime) availability.label = "Install llama.cpp’s llama-server for model answers. Desktop commands still work.";
        else if (next.length == 0) availability.label = "Add a GGUF in Library for model answers. Desktop commands still work.";
        else if (lib.discovery.isolation != "bubblewrap") availability.label = "The model will run without a sandbox. Only use trusted files.";
        else availability.label = "Questions go only to the selected local model. Each question starts fresh.";
    }

    private void set_state (State next, string? message = null) {
        state = next;
        bool idle = next == State.IDLE;
        bool live = next == State.RECORDING;
        if (!live && tick != 0) { Source.remove (tick); tick = 0; }
        models.sensitive = setup.sensitive = examples.sensitive = project_guide.sensitive = idle;
        // Keep keyboard focus during short desktop requests submitted with Enter.
        entry.sensitive = idle || next == State.DESKTOP;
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
        mic.queue_draw ();
        switch (next) {
        case State.WAITING:
            status.label = "Listening for “%s”…".printf (Speech.wake_word ());
            hint.label = "Say the phrase and your request together. Stop or switch away to turn off the microphone.";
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
                setup.popup ();
            }
        }
    }

    private async void listen (string phrase = "") {
        var session = new Speech ();
        audio = session;
        sheet.visible = false;
        try {
            string? text = null;
            if (phrase != "") {
                set_state (State.WAITING);
                while (text == null) {
                    var sample = yield session.record (5);
                    if (session != audio) return;
                    hint.label = "Checking locally… Microphone off.";
                    var heard = yield session.recognise (sample, true);
                    if (session != audio) return;
                    text = Speech.wake_command (heard, phrase);
                    hint.label = "Say the phrase and your request together.";
                }
            }
            if (text == null || text == "") {
                set_state (State.RECORDING);
                int limit = phrase == "" ? Speech.SECONDS : 8;
                if (phrase != "") hint.label = "I heard you. Say your request now. Up to 8 seconds.";
                elapsed = 0;
                tick = Timeout.add_seconds (1, () => {
                    status.label = "Listening… %d s".printf (++elapsed);
                    if (elapsed >= limit) { tick = 0; toggle_talk (); return Source.REMOVE; }
                    return Source.CONTINUE;
                });
                var recording = yield session.record (limit);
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
        sheet.question = words;
        sheet.visible = true;
        sheet.who_line = "Desktop";
        sheet.mark (null);
        sheet.note = "";
        readable = false;
        var guide_words = Assistant.guide_question (words);
        bool guide = project_guide.active || guide_words != null;
        if (guide && guide_words == "") {
            sheet.who_line = "Project Guide";
            sheet.text = "Ask about offline use, privacy, who decides, worker feedback or worker records.";
            readable = true;
            set_state (State.IDLE);
            if (voice && aloud.active) speak.begin ();
            return;
        }
        string? reply = null;
        if (!guide) {
            sheet.text = "";
            var current = new Cancellable ();
            command = current;
            set_state (State.DESKTOP);
            reply = yield Assistant.system_reply (words, current);
            if (command != current) return;
            command = null;
            if (reply == null) reply = Assistant.desktop_reply (words, new DateTime.now_local ());
        }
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
        sheet.who_line = (guide ? "Project Guide · " : "Answer from ") + lib.model (id).name;
        sheet.text = "";
        win.remember_last (id);
        set_state (State.ASKING);
        var turn = new Request (win.program, Assistant.question (id, guide_words ?? words, guide), 900);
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
            var sources = guide ? Discovery.text_of (event, "source_note") : "";
            if (!readable) sheet.note = "The model returned no answer.";
            else if (sources != "") sheet.note = sources + "\nModel summary. Check the cited sections.";
            else if (guide) sheet.note = "";
            else sheet.note = "Model answers can be wrong. Check important details.";
            set_state (State.IDLE);
            sheet.announce ("Answer from " + lib.model (id).name, Gtk.AccessibleAnnouncementPriority.MEDIUM);
            if (voice && aloud.active) speak.begin ();
        });
    }

}

}
