// SPDX-License-Identifier: GPL-3.0-or-later
// One explicit press, or the wake word (wake.vala), owns a single local turn. No audio device or model is opened when
// the taskbar itself starts, unless the person turned the wake word on. Closing the popover discards the turn.
namespace Shell {

public class VoicePanel : Gtk.Box {
    public signal void dismiss ();
    /// A request is being heard or answered, so the wake word waits.
    public signal void in_turn (bool on);
    private Gtk.DrawingArea mic = new Gtk.DrawingArea ();
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.Label hint = new Gtk.Label ("");
    private Gtk.Label answer = new Gtk.Label ("");
    private Gtk.ScrolledWindow transcript = new Gtk.ScrolledWindow ();
    private Gtk.Button action = new Gtk.Button ();
    private Gtk.Button close_key = new Gtk.Button.with_label ("Cancel");
    private Gtk.Button setup = new Gtk.Button.with_label ("Voice setup");
    private Models.Speech? audio;
    private Models.Request? request;
    private Cancellable? command;
    private uint tick;
    private int elapsed;
    private bool live;
    // opened by voice, it closes by itself some time after the answer, unless it's being used
    private bool by_voice;
    /// How to ask again, said when an answer is over.
    public string again = "Press Talk to ask another question.";
    private uint leaving;
    private const int STAY = 30;

    public VoicePanel () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        add_css_class ("start-panel");
        add_css_class ("voice-panel");
        var body = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        body.margin_start = body.margin_end = body.margin_top = 18;
        body.width_request = 330;
        var title = new Gtk.Label ("Voice Assistant");
        title.add_css_class ("heading");
        title.xalign = 0;
        body.append (title);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 15);
        mic.set_size_request (68, 68);
        mic.valign = Gtk.Align.CENTER;
        mic.set_draw_func ((a, cr, w, h) => Models.Assistant.draw_mic (cr, w, h, live));
        row.append (mic);
        var info = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        info.valign = Gtk.Align.CENTER;
        info.hexpand = true;
        status.add_css_class ("voice-status");
        hint.add_css_class ("dim");
        foreach (var label in new Gtk.Label[] { status, hint, answer }) {
            label.xalign = 0;
            label.wrap = true;
            label.wrap_mode = Pango.WrapMode.WORD_CHAR;
            label.max_width_chars = 28;
        }
        info.append (status);
        info.append (hint);
        row.append (info);
        body.append (row);
        transcript.hscrollbar_policy = Gtk.PolicyType.NEVER;
        transcript.max_content_height = 180;
        transcript.propagate_natural_height = true;
        transcript.child = answer;
        transcript.visible = false;
        body.append (transcript);
        append (body);

        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        foot.add_css_class ("start-foot");
        setup.add_css_class ("flat");
        setup.halign = Gtk.Align.START;
        setup.hexpand = true;
        setup.clicked.connect (() => open_program ({ "crimson-models", "--page", "assistant" }));
        foot.append (setup);
        close_key.clicked.connect (() => dismiss ());
        close_key.add_css_class ("footer");
        foot.append (close_key);
        action.add_css_class ("footer");
        action.add_css_class ("voice-action");
        action.clicked.connect (toggle);
        foot.append (action);
        append (foot);

        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((key, code, mods) => {
            stay ();
            if (key == Gdk.Key.Escape) { dismiss (); return true; }
            if (key == Gdk.Key.space && (mods & Gdk.ModifierType.CONTROL_MASK) != 0) {
                if (action.visible && action.sensitive) toggle ();
                return true;
            }
            return false;
        });
        add_controller (keys);
        var pointer = new Gtk.EventControllerMotion ();
        pointer.motion.connect (() => stay ());
        add_controller (pointer);
        unmap.connect (() => {
            cancel ();
            mic.set_draw_func (null);
            answer.label = "";
        });
    }

    private void open_program (string[] argv) {
        try {
            new Subprocess.newv (argv, SubprocessFlags.NONE);
            dismiss ();
        } catch (Error e) {
            cancel ();
            ready ("Couldn’t open the app. Check that it’s installed.");
        }
    }

    private void toggle () {
        if (live) {
            action.sensitive = false;
            audio.finish ();
        } else listen ();
    }

    private void show_status (string title, string detail) {
        status.label = title;
        hint.label = detail;
        status.announce (title + " " + detail, Gtk.AccessibleAnnouncementPriority.MEDIUM);
        mic.queue_draw ();
    }

    private void stay () {
        by_voice = false;
        if (leaving != 0) { Source.remove (leaving); leaving = 0; }
    }

    private void stop_timer () {
        live = false;
        if (tick != 0) { Source.remove (tick); tick = 0; }
    }

    public void cancel () {
        discard ();
        in_turn (false);
    }

    private void discard () {
        stop_timer ();
        if (leaving != 0) { Source.remove (leaving); leaving = 0; }
        if (command != null) { command.cancel (); command = null; }
        if (audio != null) { audio.cancel (); audio = null; }
        if (request != null) {
            var old = request;
            request = null;
            old.cancel ();
        }
    }

    private void ready (string? problem = null) {
        string detail = problem ?? again;
        stop_timer ();
        audio = null;
        close_key.label = "Close";
        action.label = "Talk";
        action.visible = action.sensitive = Models.Speech.missing () == null;
        show_status (action.visible ? "Ready to talk" : "Speech input needs setup", detail);
        in_turn (false);
        if (by_voice) leaving = Timeout.add_seconds (STAY, () => { leaving = 0; dismiss (); return Source.REMOVE; });
    }

    public void listen () {
        if (!get_mapped () || audio != null || command != null || request != null) return;
        answer.label = "";
        transcript.visible = false;
        setup.visible = Environment.find_program_in_path ("crimson-models") != null;
        var missing = Models.Speech.missing ();
        if (missing != null) {
            ready (!setup.visible ? "Install Models to set up voice input." : missing);
            if (setup.visible) setup.grab_focus ();
            else close_key.grab_focus ();
            return;
        }
        stay ();
        in_turn (true);
        close_key.label = "Cancel";
        action.visible = action.sensitive = true;
        action.label = "Finish";
        action.grab_focus ();
        live = true;
        elapsed = 0;
        show_status ("Listening…", "Ask a question or give a command. Press Finish when done.");
        tick = Timeout.add_seconds (1, () => {
            status.label = "Listening…  0:%02d".printf (++elapsed);
            if (elapsed >= Models.Speech.SECONDS) {
                tick = 0;
                toggle ();
                return Source.REMOVE;
            }
            return Source.CONTINUE;
        });
        capture.begin ();
    }

    /// The wake word was heard. An empty request means the speaker paused after it: session is still recording.
    public async void hear (Models.Speech session, string heard) {
        discard ();
        in_turn (true);
        by_voice = true;
        answer.label = "";
        transcript.visible = false;
        setup.visible = Environment.find_program_in_path ("crimson-models") != null;
        close_key.label = "Cancel";
        action.visible = false;
        close_key.grab_focus ();
        if (heard != "") { reply_to.begin (heard); return; }
        audio = session;
        live = true;
        show_status ("I heard you. What’s your request?", "Microphone on. Start speaking within eight seconds.");
        try {
            string text = "";
            while (text == "") {
                var sample = yield session.next_utterance (8);
                if (session != audio) return;
                if (sample == null) throw new IOError.FAILED ("I didn’t hear a request.");
                var words = yield session.recognise (sample, true);
                if (session != audio) return;
                text = Models.Speech.wake_command (words, Models.Speech.wake_word ()) ?? words;
            }
            session.cancel ();
            stop_timer ();
            audio = null;
            reply_to.begin (text);
        } catch (Error e) {
            if (session != audio) return;
            session.cancel ();
            ready (e.message);
        }
    }

    private async void capture () {
        var session = new Models.Speech ();
        audio = session;
        try {
            var recording = yield session.record ();
            if (session != audio) return;
            stop_timer ();
            action.visible = false;
            show_status ("Transcribing…", "Microphone off");
            var text = yield session.recognise (recording);
            if (session != audio) return;
            audio = null;
            reply_to.begin (Models.Speech.manual_command (text));
        } catch (Error e) {
            if (session == audio) ready (e.message);
        }
    }

    private async void reply_to (string text) {
        answer.label = text;
        transcript.visible = true;
        var current = new Cancellable ();
        command = current;
        show_status ("Checking the desktop…", "Microphone off");
        var reply = yield Models.Assistant.system_reply (text, current);
        if (command != current) return;
        command = null;
        if (reply == null) reply = Models.Assistant.desktop_reply (text, new DateTime.now_local ());
        if (reply != null) respond.begin (reply);
        else discover (text);
    }

    private void discover (string text) {
        show_status ("Checking Models…", "Microphone off");
        var program = Models.Helper.find ();
        request = new Models.Request (program, Models.Helper.request ("discover"), 30);
        request.failed.connect (failed);
        request.done.connect ((event) => {
            if (request == null) return;
            request = null;
            var library = Models.Discovery.from_event (event);
            if (library == null || !library.runtime || library.models.length == 0) {
                ready ("Install llama.cpp and add a model in Models to answer questions.");
                return;
            }
            var model = library.models[0];
            var last = Models.Assistant.last_model ();
            foreach (var item in library.models) if (item.id == last) model = item;
            show_status ("Asking " + model.name + "…", library.isolation == "bubblewrap" ? "Microphone off" : "Running without a sandbox");
            request = new Models.Request (program, Models.Assistant.question (model.id, text), 900);
            request.failed.connect (failed);
            var reply = new StringBuilder ();
            request.delta.connect ((part) => reply.append (part));
            request.done.connect ((answer_event) => {
                if (request == null) return;
                request = null;
                if (reply.len == 0) ready ("The model returned no answer.");
                else {
                    var sources = Models.Discovery.text_of (answer_event, "source_note");
                    respond.begin (reply.str, sources, Models.Discovery.text_of (answer_event, "notice"));
                }
            });
        });
    }

    private void failed (string code, string message) {
        if (request == null) return;
        request = null;
        ready (message);
    }

    private async void respond (string reply, string sources = "", string notice = "") {
        answer.label += "\n\n" + reply;
        if (sources != "") answer.label += "\n\n" + sources + "\nModel summary. Check the cited sections.";
        if (notice != "") answer.label += "\n\n" + notice;
        answer.announce (reply, Gtk.AccessibleAnnouncementPriority.MEDIUM);
        if (!Models.Speech.speak_replies () || !Models.Speech.can_speak ()) { ready (); return; }
        var session = new Models.Speech ();
        audio = session;
        show_status ("Reading aloud…", "Microphone off");
        try {
            yield session.speak (reply, Models.Speech.VOICES[Models.Speech.preferred_voice ()]);
            if (session == audio) ready ();
        } catch (Error e) {
            if (session == audio) ready (e.message);
        }
    }
}

}
