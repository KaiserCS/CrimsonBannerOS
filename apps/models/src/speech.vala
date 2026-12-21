// SPDX-License-Identifier: GPL-3.0-or-later
// One local, bounded turn. Audio and speech travel through pipes, never a command line or a recording on disk.
namespace Models {

public class Speech : Object {
    private Subprocess? child;
    private Subprocess? player;
    private bool finishing;
    private uint timeout;
    private const int RATE = 16000;
    public const int SECONDS = 30;

    public static string config_file () {
        return Path.build_filename (Environment.get_user_config_dir (), "crimson-models", "whisper-model");
    }

    public static string model_path () {
        string path;
        try {
            if (FileUtils.get_contents (config_file (), out path) && Path.is_absolute (path)) return path;
        } catch (FileError e) {}
        return Path.build_filename (Environment.get_user_data_dir (), "crimson-models", "ggml-base.en.bin");
    }

    public static string? missing () {
        if (Environment.find_program_in_path ("ffmpeg") == null) return "Install FFmpeg for microphone input.";
        if (Environment.find_program_in_path ("whisper-cli") == null)
            return "Install whisper.cpp with whisper-cli for local speech recognition.";
        if (!FileUtils.test (model_path (), FileTest.IS_REGULAR))
            return "Choose a local Whisper speech model in Voice setup.";
        return null;
    }

    private static string voice_file (string name) {
        return Path.build_filename (Environment.get_user_data_dir (), "crimson-models", "voice", name);
    }

    public static string? voice_program () {
        var helper = Environment.get_variable ("CRIMSON_MODELS_HELPER");
        if (helper != null && helper != "") {
            var local = Path.build_filename (Path.get_dirname (helper), "voice.py");
            if (FileUtils.test (local, FileTest.IS_REGULAR)) return local;
        }
        return Environment.find_program_in_path ("crimson-models-voice");
    }

    public static bool has_kokoro () {
        // The original Heart installer fetched the same multi-voice bundle.
        return (FileUtils.test (voice_file ("kokoro-ready"), FileTest.IS_REGULAR)
                || FileUtils.test (voice_file ("heart-ready"), FileTest.IS_REGULAR))
            && FileUtils.test (voice_file ("env/bin/python"), FileTest.IS_EXECUTABLE)
            && FileUtils.test (voice_file ("kokoro-v1.0.onnx"), FileTest.IS_REGULAR)
            && FileUtils.test (voice_file ("voices-v1.0.bin"), FileTest.IS_REGULAR)
            && voice_program () != null && Environment.find_program_in_path ("paplay") != null;
    }

    public const string[] VOICES = { "Echo", "Michael", "Heart" };

    private static string preference_file (string key = "reply-voice") {
        return Path.build_filename (Environment.get_user_config_dir (), "crimson-models", key);
    }

    public static bool valid_wake_word (string phrase) {
        return phrase.char_count () <= 40 && /^[\p{L}\p{N}]+( [\p{L}\p{N}]+)*$/.match (phrase);
    }

    public static string wake_word () {
        string value;
        try {
            FileUtils.get_contents (preference_file ("wake-word"), out value);
            if (value.validate () && valid_wake_word (value)) return value;
        } catch (FileError e) {}
        return "";
    }

    public static void remember_wake_word (string value) throws FileError {
        var file = preference_file ("wake-word");
        DirUtils.create_with_parents (Path.get_dirname (file), 0700);
        FileUtils.set_contents (file, value);
    }

    // null means unrelated speech. An empty command means the speaker paused after the phrase.
    public static string? wake_command (string text, string phrase) {
        if (phrase == "") return null;
        var rest = text.strip ();
        foreach (var word in phrase.split (" ")) {
            MatchInfo match;
            if (!/^([\p{L}\p{N}]+)([\s,.!?:]+|$)/.match (rest, 0, out match)
                || match.fetch (1).casefold () != word.casefold ()) return null;
            rest = rest.substring (match.fetch (0).length);
        }
        return rest;
    }

    public static string manual_command (string text) {
        var command = wake_command (text, wake_word ());
        return command == null || command == "" ? text : command;
    }

    public static bool speak_replies () {
        string value;
        try {
            FileUtils.get_contents (preference_file ("speak-replies"), out value);
            return value.strip () != "false";
        } catch (FileError e) { return true; }
    }

    public static void remember_replies (bool enabled) throws FileError {
        var file = preference_file ("speak-replies");
        DirUtils.create_with_parents (Path.get_dirname (file), 0700);
        FileUtils.set_contents (file, enabled.to_string ());
    }

    public static uint voice_index (string name) {
        for (uint i = 0; i < VOICES.length; i++) if (name == VOICES[i]) return i;
        return 0;
    }

    public static uint preferred_voice () {
        try {
            string name;
            FileUtils.get_contents (preference_file (), out name);
            return voice_index (name.strip ());
        } catch (FileError e) {}
        return 0;
    }

    public static void remember_voice (uint choice) throws FileError {
        var file = preference_file ();
        DirUtils.create_with_parents (Path.get_dirname (file), 0700);
        FileUtils.set_contents (file, VOICES[choice]);
    }

    public static bool can_speak () {
        return has_kokoro () || Environment.find_program_in_path ("espeak-ng") != null;
    }

    // ffmpeg writes raw samples. Supply the exact length for whisper-cli even when recording was cut short.
    public static Bytes wav (Bytes pcm) throws Error {
        var memory = new MemoryOutputStream.resizable ();
        var data = new DataOutputStream (memory);
        data.byte_order = DataStreamByteOrder.LITTLE_ENDIAN;
        uint32 size = (uint32) pcm.get_size ();
        data.put_string ("RIFF");
        data.put_uint32 (size + 36);
        data.put_string ("WAVEfmt ");
        data.put_uint32 (16);
        data.put_uint16 (1);
        data.put_uint16 (1);
        data.put_uint32 (RATE);
        data.put_uint32 (RATE * 2);
        data.put_uint16 (2);
        data.put_uint16 (16);
        data.put_string ("data");
        data.put_uint32 (size);
        data.write_all (pcm.get_data (), null);
        data.close ();
        return memory.steal_as_bytes ();
    }

    private void disarm () {
        if (timeout != 0) { Source.remove (timeout); timeout = 0; }
    }

    private void bound (uint seconds) {
        disarm ();
        timeout = Timeout.add_seconds (seconds, () => {
            timeout = 0;
            cancel ();
            return Source.REMOVE;
        });
    }

    public void cancel () {
        disarm ();
        if (child != null) child.force_exit ();
        if (player != null) player.force_exit ();
    }

    public void finish () {
        if (child == null || finishing) return;
        finishing = true;
        child.send_signal (2);   // ffmpeg flushes the last samples on SIGINT
        bound (3);
    }

    private async Bytes run (string[] argv, Bytes? input, uint seconds, string failure) throws Error {
        var flags = SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE;
        if (input != null) flags |= SubprocessFlags.STDIN_PIPE;
        try {
            child = new Subprocess.newv (argv, flags);
            bound (seconds);
            Bytes output;
            yield child.communicate_async (input, null, out output, null);
            if (!child.get_successful () && !(finishing && child.get_if_exited () && child.get_exit_status () == 255))
                throw new IOError.FAILED (failure);
            return output;
        } catch (Error e) {
            if (child != null) child.force_exit ();
            throw new IOError.FAILED (failure);
        } finally {
            disarm ();
            child = null;
            finishing = false;
        }
    }

    public async Bytes record (int seconds = SECONDS) throws Error {
        var pcm = yield run ({ "ffmpeg", "-nostdin", "-loglevel", "error", "-f", "pulse", "-i", "default",
            "-t", seconds.to_string (), "-ac", "1", "-ar", RATE.to_string (), "-f", "s16le", "pipe:1" }, null, seconds + 4,
            "Couldn’t record. Check the microphone and the default audio input.");
        if (pcm.get_size () < RATE / 2 || pcm.get_size () > RATE * 2 * SECONDS)
            throw new IOError.FAILED ("No usable recording. Try speaking a little longer.");
        return wav (pcm);
    }

    public async string recognise (Bytes audio, bool waiting = false) throws Error {
        // With stdin as the input name, recent whisper-cli also defaults the output
        // basename to "-" and disables its stdout callback. No file formats are enabled.
        var bytes = yield run ({ "whisper-cli", "-m", model_path (), "-nt", "-np", "-of", "/dev/null", "-f", "-" }, audio, 120,
            "Couldn’t transcribe the recording. Check the Whisper model and whisper-cli.");
        if (waiting && bytes.get_size () == 0) return "";
        if (bytes.get_size () == 0 || bytes.get_size () > 8192) throw new IOError.FAILED ("No clear speech. Try again.");
        var buffer = new StringBuilder ();
        buffer.append_len ((string) bytes.get_data (), (ssize_t) bytes.get_size ());
        var text = buffer.str;
        if (text.length != bytes.get_size () || !text.validate ()) throw new IOError.FAILED ("Invalid text from whisper-cli.");
        text = text.strip ().replace ("\n", " ").replace ("\r", " ");
        if (waiting && (text == "" || text == "[BLANK_AUDIO]")) return "";
        if (text == "" || text == "[BLANK_AUDIO]" || text.char_count () > Assistant.LIMIT)
            throw new IOError.FAILED ("No clear question. Try a shorter recording.");
        return text;
    }

    // Keep both processes under the same Stop button. Forward each chunk as it
    // arrives so longer answers can play before synthesis finishes.
    private async void kokoro (string text, string voice) throws Error {
        try {
            child = new Subprocess.newv ({ voice_file ("env/bin/python"), "-I", voice_program (), "--synthesise", voice },
                SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
            // paplay drains queued samples at EOF so the final words are audible.
            player = new Subprocess.newv ({ "paplay", "--raw", "--format=s16le", "--rate=24000",
                "--channels=1", "--client-name=Models", "--stream-name=" + voice, "--latency-msec=100" },
                SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDERR_SILENCE);
            bound (180);
            var input = child.get_stdin_pipe ();
            yield input.write_all_async (text.data, Priority.DEFAULT, null, null);
            yield input.close_async ();
            var count = yield player.get_stdin_pipe ().splice_async (child.get_stdout_pipe (),
                OutputStreamSpliceFlags.CLOSE_SOURCE | OutputStreamSpliceFlags.CLOSE_TARGET);
            yield child.wait_check_async ();
            yield player.wait_check_async ();
            if (count == 0) throw new IOError.FAILED ("Empty audio");
        } catch (Error e) {
            cancel ();
            throw new IOError.FAILED ("Couldn’t play this voice. Check Voice setup and the default audio output.");
        } finally {
            disarm ();
            child = null;
            player = null;
        }
    }

    public async void speak (string text, string voice) throws Error {
        if (has_kokoro ()) {
            yield kokoro (text, voice);
            return;
        }
        yield run ({ "espeak-ng", "--stdin" }, new Bytes (text.data), 180,
            "Couldn’t read the answer aloud. Check eSpeak NG and your audio output.");
    }
}

}
