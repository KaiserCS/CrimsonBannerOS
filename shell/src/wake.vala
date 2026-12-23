// SPDX-License-Identifier: GPL-3.0-or-later
// The wake word from the desktop, with Models closed. Off until the person turns it on (VoiceWakeWord), and the
// microphone is open only while the taskbar's button is lit: it closes for the lock screen, while a request is being
// answered, and while Models is using the microphone itself. Speech is checked by Whisper on this computer, from
// memory (apps/models/src/speech.vala); what doesn't start with the phrase is dropped.
namespace Shell {

public class WakeWord : Object {
    /// Models holds this name on the session bus while it records or speaks (apps/models/src/assistant-page.vala).
    private const string MODELS_VOICE = "org.crimsonbanner.Models.Voice";
    private const int RETRY = 30;
    private unowned Desk desk;
    private Models.Speech? session;
    private bool started;
    private bool models_busy;
    private bool turn;
    private uint retry;
    private FileMonitor? choices;

    /// The phrase was heard. With words after it, they're the request and the microphone is off; without any, it's
    /// still on and session is the panel's, to hear the request with.
    public signal void heard (Models.Speech session, string command);
    /// Listening began or ended.
    public signal void changed ();
    public bool listening { get { return session != null; } }

    public WakeWord (Desk desk) {
        this.desk = desk;
    }

    /// Once the desktop is up.
    public void start () {
        if (started) return;
        started = true;
        Bus.watch_name (BusType.SESSION, MODELS_VOICE, BusNameWatcherFlags.NONE,
                        () => { models_busy = true; refresh (); }, () => { models_busy = false; refresh (); });
        // the phrase and the speech model are chosen in Models
        try {
            var dir = Path.build_filename (Environment.get_user_config_dir (), "crimson-models");
            DirUtils.create_with_parents (dir, 0700);
            choices = File.new_for_path (dir).monitor_directory (FileMonitorFlags.NONE);
            choices.changed.connect ((file) => {
                if (file.get_basename () == "wake-word" || file.get_basename () == "whisper-model") refresh ();
            });
        } catch (Error e) { warning ("the wake word's settings: %s", e.message); }
        refresh ();
    }

    /// Whether there's a phrase, and a microphone's programs and a speech model to hear it with.
    public static bool can_listen () {
        return Models.Speech.wake_word () != "" && Models.Speech.missing () == null;
    }

    /// The assistant's panel is hearing or answering a request.
    public void in_turn (bool on) {
        if (turn == on) return;
        turn = on;
        refresh ();
    }

    /// Listens, or stops, as things are now.
    public void refresh () {
        bool wanted = started && !turn && !models_busy && !desk.screen_locked
                      && desk.settings.get_bool ("VoiceWakeWord", false) && can_listen ();
        if (!wanted) stop ();
        else if (session == null && retry == 0) listen.begin ();
        changed ();
    }

    public void stop () {
        if (retry != 0) { Source.remove (retry); retry = 0; }
        if (session == null) return;
        var old = session;
        session = null;
        old.cancel ();
    }

    private async void listen () {
        var mine = new Models.Speech ();
        session = mine;
        try {
            mine.start_listening ();
            while (session == mine) {
                var sample = yield mine.next_utterance ();
                if (session != mine) return;
                if (sample == null) break;
                var words = yield mine.recognise (sample, true);
                if (session != mine) return;
                var command = Models.Speech.wake_command (words, Models.Speech.wake_word ());
                if (command == null) continue;
                session = null;
                turn = true;
                if (command != "") mine.cancel ();
                changed ();
                heard (mine, command);
                return;
            }
        } catch (Error e) {
            if (session != mine) return;
            message ("the wake word: %s", e.message);
        }
        // no microphone, or Whisper failed: again in a while, with the button unlit until then
        stop ();
        retry = Timeout.add_seconds (RETRY, () => { retry = 0; refresh (); return Source.REMOVE; });
        changed ();
    }
}

}
