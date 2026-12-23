// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-models: local GGUF models, downloaded or added, asked on this computer (README.md, PLAN.md).
//   crimson-models                       open the window (again: the same one, with any download on its row)
//   crimson-models --page NAME           start on a page: library, ask, assistant or how
//   crimson-models --download ID         start downloading a catalogue model (CI's picture of a download)
//   crimson-models --ask QUESTION        ask the first model QUESTION, as if typed and Ctrl+Enter pressed (CI)
//   crimson-models --sample NAME         put sample answers on the Ask page: answers, stopped, conversation (CI's pictures)
//   crimson-models --screenshot FILE     draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-models --light               light, whatever the desktop says (with --screenshot)
// $CRIMSON_MODELS_HELPER names the helper to run (tests, or running from the source tree: apps/models/helper.py);
// otherwise it's crimson-models-helper on PATH.
using Models;

/// The application: it keeps the downloads, so they outlive the window, and sends their notifications.
public class ModelsApp : Gtk.Application {
    public Downloads downloads;
    public ModelsWindow? window = null;
    public bool light;

    public ModelsApp (bool unique) {
        // a second start reaches the first, so closing and opening again finds a download where it was; the
        // pictures CI draws each run on their own
        Object (application_id: "org.crimsonbanner.Models",
                flags: unique ? ApplicationFlags.HANDLES_COMMAND_LINE : ApplicationFlags.NON_UNIQUE);
    }

    /// The notification: sent once when the window closes on a download, and once when the download ends
    /// (PLAN.md, "Downloads carry on in the background"); the same one each time, replaced, never repeated.
    private void tell (string title, string body, string? button, string? action, Variant? target) {
        var n = new Notification (title);
        n.set_body (body);
        n.set_default_action ("app.open");
        if (button != null) n.add_button_with_target_value (button, action, target);
        n.add_button ("Open Models", "app.open");
        send_notification ("downloads", n);
    }

    public ModelsWindow open_window (string? page) {
        if (window == null) {
            if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
            window = new ModelsWindow (this, downloads);
            window.close_request.connect (() => {
                if (downloads.any) {
                    var all = downloads.all ();
                    var d = all.first ().data;
                    tell (all.length () > 1 ? "Models is still downloading" : "%s is still downloading".printf (d.name),
                          "%s of %s. Models keeps going after you close it.".printf (Words.size (d.done), Words.size (d.total)),
                          "Pause", "app.pause-all", null);
                }
                window = null;
                return false;
            });
        }
        if (page != null) window.show_page (page);
        window.present ();
        return window;
    }

    // The Start menu shortcut also reaches an already open Models window.
    protected override int command_line (ApplicationCommandLine cmd) {
        var args = cmd.get_arguments ();
        if (cmd.get_is_remote () && args.length == 2 && args[1] == "assistant")
            open_window ("assistant");
        else activate ();
        return 0;
    }

    protected override void shutdown () {
        if (window != null) window.assistant.stop ();
        base.shutdown ();
    }

    protected override void startup () {
        base.startup ();
        downloads = new Downloads (this, Helper.find ());
        downloads.ended.connect ((id, name, code, msg) => {
            if (window != null) return;      // the window says so itself
            if (code == null) tell ("%s is ready to ask.".printf (name), "It's in your library, checked against its published SHA-256.",
                                    "Ask", "app.ask", new Variant.string (id));
            else if (code == "cancelled") withdraw_notification ("downloads");
            else tell ("%s didn't finish downloading".printf (name), msg, "Try again", "app.resume", new Variant.string (id));
        });

        var open = new SimpleAction ("open", null);
        open.activate.connect (() => { withdraw_notification ("downloads"); open_window (null); });
        add_action (open);
        var pause_all = new SimpleAction ("pause-all", null);
        pause_all.activate.connect (() => downloads.pause_all ());
        add_action (pause_all);
        var ask = new SimpleAction ("ask", VariantType.STRING);
        ask.activate.connect ((v) => { withdraw_notification ("downloads"); open_window (null).ask_with (v.get_string ()); });
        add_action (ask);
        var resume = new SimpleAction ("resume", VariantType.STRING);
        resume.activate.connect ((v) => {
            withdraw_notification ("downloads");
            open_window ("library");
            downloads.start (v.get_string (), v.get_string (), 0, 0);
        });
        add_action (resume);

        // logging out or shutting down ends a download like a pause: the partial file stays for Resume
        foreach (int sig in new int[] { ProcessSignal.TERM, ProcessSignal.HUP, ProcessSignal.INT }) {
            Unix.signal_add (sig, () => {
                downloads.pause_all ();
                quit ();
                return Source.REMOVE;
            });
        }
    }
}

int main (string[] args) {
    bool light = false;
    string? shot = null, start = null, sample = null, download = null, question = null;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--light") light = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--page" && i + 1 < args.length) start = args[++i];
        else if (args[i] == "--sample" && i + 1 < args.length) sample = args[++i];
        else if (args[i] == "--download" && i + 1 < args.length) download = args[++i];
        else if (args[i] == "--ask" && i + 1 < args.length) question = args[++i];
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-models [--page library|ask|assistant|how] [--download ID] [--ask QUESTION] [--sample answers|stopped|conversation] [--screenshot FILE] [--light]\n");
            return 0;
        }
    }

    if (start == null && download != null) start = "library";
    if (start == null && (question != null || sample != null)) start = "ask";
    var app = new ModelsApp (shot == null);
    app.light = light;
    app.activate.connect (() => {
        var win = app.open_window (start);
        start = null;
        if (download != null) {
            string id = download;
            download = null;
            Timeout.add (400, () => { app.downloads.start (id, id, 0, 0); return Source.REMOVE; });
        }
        if (question != null) {
            string q = question;
            question = null;
            Timeout.add (800, () => { win.ask_page.ask_now (q); return Source.REMOVE; });
        }
        if (sample != null) {
            string which = sample;
            sample = null;
            Timeout.add (600, () => { samples (win, which); return Source.REMOVE; });
        }
        if (shot != null) {
            string file = shot;
            shot = null;
            Timeout.add (2500, () => { Crimson.save_screenshot (win, file); app.downloads.pause_all (); app.quit (); return Source.REMOVE; });
        }
    });
    if (shot == null && start == "assistant") return app.run (new string[] { args[0], "assistant" });
    return app.run (new string[] { args[0] });
}

/// The answers CI's pictures show: written by the sample helper's models, never by a model.
void samples (ModelsWindow win, string which) {
    const string Q1 = "Why does a plan keep a stock buffer, in two sentences?";
    if (which == "conversation") {
        win.ask_page.sample ("Plan a week of soup for ten people", { "Lentil on Monday, leek and potato on Tuesday…" }, AnswerState.DONE);
        win.ask_page.sample_tab ();
        win.ask_page.sample (Q1, { "A stock buffer absorbs the difference between what was planned and what people actually take. ",
            "A late delivery or a busy week then doesn't leave the shelves empty." }, AnswerState.DONE);
        win.ask_page.sample ("How big should it be?", { "Big enough to cover the longest delay you expect. ",
            "If a delivery can be a week late, hold about a week of what people take." }, AnswerState.DONE);
        return;
    }
    if (which == "stopped") {
        win.ask_page.sample (Q1, { "A stock buffer ", "absorbs the difference ", "between what was planned ",
            "and what people actually take, so a late delivery ", "or a busy week doesn't leave the shelves ",
            "empty. It also gives councils time to notice" }, AnswerState.STOPPED);
        return;
    }
    win.ask_page.sample (Q1, { "Stock on hand lets supply keep up ", "when demand rises faster than production can. ",
        "Without it, every delay upstream reaches ", "the people waiting at the end of the line." },
        AnswerState.DONE, "mistral-7b-instruct Q4_K_M");
    win.ask_page.sample (Q1, { "A stock buffer absorbs the difference ", "between what was planned and what people actually take, ",
        "so a late delivery or a busy week doesn't leave the shelves empty. ",
        "It also gives councils time to notice a change in demand ", "and plan for it next period, ",
        "instead of reacting to every shortage as it happens." }, AnswerState.DONE);
}
