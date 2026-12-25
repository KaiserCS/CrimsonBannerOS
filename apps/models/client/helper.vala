// SPDX-License-Identifier: GPL-3.0-or-later
// The client side of crimson-models-helper (../helper.py, LOCAL-AI-PLAN.md "Proposed application interface"): one
// request per helper process, its events read back a JSON line at a time. Written to be compiled into other apps,
// Planner first, as apps/exchange is: it needs GLib, GIO and JSON-GLib, not GTK. The helper is optional: without
// Models installed, find () gives null and the app carries on as before.
namespace Models {

public class ModelInfo : Object {
    public string id = "";
    public string name = "";
    public int64 size;
    /// "qwen" (a download from the catalogue, whoever made it, checked against the publisher's digest) or "your-file".
    public string source = "";
    public bool verified;
    /// From the library's provenance index, where it has them: the file's SHA-256, the day it was added (YYYY-MM-DD),
    /// and for your own file its original base name.
    public string sha256 = "";
    public string added = "";
    public string original = "";
}

/// What discover says: what the helper can do, and with which models.
public class Discovery : Object {
    public int protocol;
    public string[] tasks = {};
    /// Whether llama-server is installed.
    public bool runtime;
    /// How the model is kept from the network and unrelated files: "none" until Models has a sandbox.
    public string isolation = "none";
    public GenericArray<ModelInfo> models = new GenericArray<ModelInfo> ();

    public bool can (string task) {
        foreach (var t in tasks) if (t == task) return true;
        return false;
    }

    /// From discover's done event; null when it isn't one this client understands.
    public static Discovery? from_event (Json.Object ev) {
        if (!ev.has_member ("protocol") || ev.get_int_member ("protocol") != Helper.PROTOCOL) return null;
        var d = new Discovery ();
        d.protocol = Helper.PROTOCOL;
        d.runtime = ev.has_member ("runtime") && ev.get_boolean_member ("runtime");
        if (ev.has_member ("isolation")) d.isolation = ev.get_string_member ("isolation") ?? "none";
        if (ev.has_member ("tasks")) {
            string[] tasks = {};
            ev.get_array_member ("tasks").foreach_element ((a, i, n) => {
                if (n.get_value_type () == typeof (string)) tasks += n.get_string ();
            });
            d.tasks = tasks;
        }
        if (ev.has_member ("models")) {
            ev.get_array_member ("models").foreach_element ((a, i, n) => {
                if (n.get_node_type () != Json.NodeType.OBJECT) return;
                var o = n.get_object ();
                var m = new ModelInfo ();
                m.id = o.has_member ("id") ? (o.get_string_member ("id") ?? "") : "";
                m.name = o.has_member ("name") ? (o.get_string_member ("name") ?? m.id) : m.id;
                m.size = o.has_member ("size") ? o.get_int_member ("size") : 0;
                m.source = o.has_member ("source") ? (o.get_string_member ("source") ?? "") : "";
                m.verified = o.has_member ("verified") && o.get_boolean_member ("verified");
                m.sha256 = text_of (o, "sha256");
                m.added = text_of (o, "added");
                m.original = text_of (o, "original");
                if (m.id != "") d.models.add (m);
            });
        }
        return d;
    }

    /// A string member, or "" when it's missing or not a string.
    public static string text_of (Json.Object o, string key) {
        if (!o.has_member (key) || o.get_member (key).get_value_type () != typeof (string)) return "";
        return o.get_string_member (key) ?? "";
    }
}

namespace Helper {
    public const int PROTOCOL = 1;

    /// The helper's program: $CRIMSON_MODELS_HELPER where set (tests), else crimson-models-helper on PATH; null
    /// when Models isn't installed.
    public string? find () {
        var named = Environment.get_variable ("CRIMSON_MODELS_HELPER");
        if (named != null && named != "") return FileUtils.test (named, FileTest.IS_EXECUTABLE) ? named : null;
        return Environment.find_program_in_path ("crimson-models-helper");
    }

    private int64 count = 0;

    /// A request object with the protocol's version, a fresh ID and the task; the caller adds the rest.
    public Json.Object request (string task) {
        var o = new Json.Object ();
        o.set_int_member ("version", PROTOCOL);
        o.set_string_member ("id", "%s-%08x-%lld".printf (Environment.get_prgname () ?? "client", Random.next_int (), ++count));
        o.set_string_member ("task", task);
        return o;
    }
}

/// One request to the helper, from start to its one ending: done, or failed (a code from the protocol, or this
/// client's own: helper_missing, bad_event, helper_exit, timeout). Events arrive on the main loop. Cancelling closes
/// the helper's standard input, which stops it; SIGTERM follows after two seconds, and a kill after five.
public class Request : Object {
    public signal void status (string text);
    public signal void delta (string text);
    /// download, import and check: stage ("downloading", "checking", "importing"), bytes done, bytes in all, and
    /// bytes a second (0 until it's known).
    public signal void progress (string stage, int64 done, int64 total, int64 rate);
    public signal void done (Json.Object ev);
    public signal void failed (string code, string message);

    public string id { get; private set; }
    public bool finished { get; private set; default = false; }
    public bool cancelled { get; private set; default = false; }

    private Subprocess? proc = null;
    private OutputStream? input = null;
    private DataInputStream? output = null;
    private Cancellable reading = new Cancellable ();
    private uint timer = 0;
    private uint term = 0;
    private uint kill = 0;
    private const size_t MAX_LINE = 256 * 1024;

    /// Starts at once; seconds bounds the whole request, after which it's cancelled as timeout.
    public Request (string? program, Json.Object request, uint seconds) {
        id = request.get_string_member ("id");
        // emitted from the main loop, so a caller can connect its handlers first
        Idle.add (() => { begin (program, request, seconds); return Source.REMOVE; });
    }

    private void begin (string? program, Json.Object request, uint seconds) {
        if (finished) return;
        if (program == null) { end_failed ("helper_missing", "Models isn't installed."); return; }
        var gen = new Json.Generator ();
        var root = new Json.Node (Json.NodeType.OBJECT);
        root.set_object (request);
        gen.root = root;
        try {
            proc = new Subprocess.newv ({ program }, SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_PIPE
                                                     | SubprocessFlags.STDERR_SILENCE);
            input = proc.get_stdin_pipe ();
            output = new DataInputStream (proc.get_stdout_pipe ());
            // the request is one line, well under a pipe's buffer, so this doesn't wait on the helper
            input.write_all ((gen.to_data (null) + "\n").data, null);
            input.flush ();
        } catch (Error e) {
            end_failed ("helper_exit", "Couldn't start Models' helper.");
            return;
        }
        if (cancelled) { stop_helper (); return; }
        timer = Timeout.add_seconds (seconds, () => {
            timer = 0;
            end_failed ("timeout", "The model took too long, so it was stopped.");
            if (proc != null) proc.send_signal (15);   // SIGTERM: a helper that has stopped reading won't see EOF
            stop_helper ();
            return Source.REMOVE;
        });
        read_next ();
    }

    private void read_next () {
        output.read_line_utf8_async.begin (Priority.DEFAULT, reading, (o, res) => {
            string? line = null;
            try { line = output.read_line_utf8_async.end (res); }
            catch (Error e) {
                if (!finished) end_failed ("helper_exit", "Models' helper stopped without finishing.");
                return;
            }
            if (finished) return;
            if (line == null) {
                if (cancelled) end_failed ("cancelled", "Stopped.");
                else end_failed ("helper_exit", "Models' helper stopped without finishing.");
                reap ();
                return;
            }
            if (line.length > MAX_LINE || !take (line)) {
                if (!finished) end_failed ("bad_event", "Models' helper answered in a way this app doesn't understand.");
                stop_helper ();
                return;
            }
            if (finished) reap ();
            else read_next ();
        });
    }

    /// One line of the helper's output; false when it isn't a valid event of this request.
    public bool take (string line) {
        var parser = new Json.Parser ();
        try { parser.load_from_data (line); } catch (Error e) { return false; }
        var node = parser.get_root ();
        if (node == null || node.get_node_type () != Json.NodeType.OBJECT) return false;
        var ev = node.get_object ();
        if (!ev.has_member ("event") || ev.get_member ("event").get_value_type () != typeof (string)) return false;
        string kind = ev.get_string_member ("event");
        // an error to a request the helper couldn't read has no ID
        bool ours = ev.has_member ("id") && ev.get_member ("id").get_value_type () == typeof (string)
                    && ev.get_string_member ("id") == id;
        bool unread = kind == "error" && (!ev.has_member ("id") || ev.get_member ("id").is_null ());
        if (!ours && !unread) return false;
        if (kind == "status" || kind == "delta") {
            if (!ev.has_member ("text") || ev.get_member ("text").get_value_type () != typeof (string)) return false;
            if (kind == "status") status (ev.get_string_member ("text"));
            else delta (ev.get_string_member ("text"));
            return true;
        }
        if (kind == "progress") {
            foreach (var key in new string[] { "done", "total", "rate" })
                if (!ev.has_member (key) || ev.get_member (key).get_value_type () != typeof (int64)) return false;
            progress (Discovery.text_of (ev, "stage"), ev.get_int_member ("done"), ev.get_int_member ("total"),
                      ev.get_int_member ("rate"));
            return true;
        }
        if (kind == "done") { end (); done (ev); let_go (); return true; }
        if (kind == "error") {
            string code = "internal";
            string message = "Models' helper failed.";
            if (ev.has_member ("code") && ev.get_member ("code").get_value_type () == typeof (string))
                code = ev.get_string_member ("code");
            if (ev.has_member ("message") && ev.get_member ("message").get_value_type () == typeof (string))
                message = ev.get_string_member ("message");
            end_failed (code, message);
            return true;
        }
        return false;
    }

    /// Stop: the helper stops its model and exits; failed ("cancelled") follows, unless it had already finished.
    public void cancel () {
        if (finished || cancelled) return;
        cancelled = true;
        if (proc == null) {
            // not started yet: nothing to stop
            end_failed ("cancelled", "Stopped.");
            return;
        }
        stop_helper ();
        // the ending comes when the helper's output closes; if it never does, end here
        term = Timeout.add_seconds (2, () => {
            term = 0;
            if (proc != null) proc.send_signal (15);   // SIGTERM
            kill = Timeout.add_seconds (3, () => {
                kill = 0;
                if (proc != null) proc.force_exit ();
                if (!finished) end_failed ("cancelled", "Stopped.");
                return Source.REMOVE;
            });
            return Source.REMOVE;
        });
    }

    private void stop_helper () {
        if (input != null) {
            try { input.close (); } catch (Error e) {}
            input = null;
        }
        if (finished) reap ();
    }

    /// After the ending: wait for the helper to exit, so no process is left behind.
    private void reap () {
        if (input != null) {
            try { input.close (); } catch (Error e) {}
            input = null;
        }
        if (proc == null) return;
        var p = proc;
        proc = null;
        reading.cancel ();
        bool exited = false;
        Timeout.add_seconds (5, () => {
            if (!exited) p.force_exit ();
            return Source.REMOVE;
        });
        p.wait_async.begin (null, (o, res) => {
            try { p.wait_async.end (res); } catch (Error e) {}
            exited = true;
        });
        if (term != 0) { Source.remove (term); term = 0; }
        if (kill != 0) { Source.remove (kill); kill = 0; }
    }

    private void end () {
        finished = true;
        if (timer != 0) { Source.remove (timer); timer = 0; }
    }

    private void end_failed (string code, string message) {
        if (finished) return;
        end ();
        failed (code, message);
        let_go ();
    }

    /// Nothing more will be said: drop the handlers now, one at a time. One can hold the last reference to a panel that
    /// was closed meanwhile, whose other handlers here go with it. GObject aborts the whole program (the desktop, for
    /// the taskbar's assistant) when that happens while the request itself is being freed.
    private void let_go () {
        foreach (var signal_id in Signal.list_ids (typeof (Request))) {
            ulong handler;
            while ((handler = SignalHandler.find (this, SignalMatchType.ID, signal_id, 0, null, null, null)) != 0)
                SignalHandler.disconnect (this, handler);
        }
    }
}

}
