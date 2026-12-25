// SPDX-License-Identifier: GPL-3.0-or-later
// Models' helper client (apps/models/client/helper.vala) against a stand-in helper (fake-helper.py): discover, an
// answer to the end, Stop, a helper that's busy, gone or talking nonsense, and one that never answers.
string fake;
string mode_file;

void set_mode (string mode) {
    try { FileUtils.set_contents (mode_file, mode); } catch (Error e) { error ("%s", e.message); }
}

/// A panel that asks, as the taskbar's assistant does: one handler is its own method, the other holds on to it.
class Panel : Object {
    public static int open = 0;
    public string words = "";
    private Models.Request? request;
    construct { open++; }
    ~Panel () { open--; }

    public void ask (Json.Object req) {
        var heard = new StringBuilder ();
        request = new Models.Request (fake, req, 20);
        request.failed.connect (failed);
        request.delta.connect ((t) => { heard.append (t); words = heard.str; });
    }

    private void failed (string code, string message) { words = code; }

    public void close () {
        var old = request;
        request = null;
        old.cancel ();
    }
}

/// Runs one request to its ending: "done", or the failure's code. The words written go to text.
string run (string task, string mode, out string text, uint seconds = 20, uint cancel_after_ms = 0) {
    set_mode (mode);
    var req = Models.Helper.request (task);
    if (task != "discover") {
        req.set_string_member ("model", "Qwen3-0.6B-Q8_0");
        req.set_object_member ("facts", new Json.Object ());
    }
    var loop = new MainLoop ();
    var r = new Models.Request (fake, req, seconds);
    string ending = "";
    var words = new StringBuilder ();
    int endings = 0;
    r.delta.connect ((t) => {
        words.append (t);
        if (cancel_after_ms > 0) Timeout.add (cancel_after_ms, () => { r.cancel (); return Source.REMOVE; });
        cancel_after_ms = 0;
    });
    r.done.connect ((ev) => { ending = "done"; endings++; loop.quit (); });
    r.failed.connect ((code, message) => { ending = code; endings++; loop.quit (); });
    var guard = Timeout.add_seconds (30, () => { error ("no ending for %s %s", task, mode); });
    loop.run ();
    Source.remove (guard);
    // anything after the ending would show as a second one
    var settle = new MainLoop ();
    Timeout.add (300, () => { settle.quit (); return Source.REMOVE; });
    settle.run ();
    assert (endings == 1);
    assert (r.finished);
    text = words.str;
    return ending;
}

int main (string[] args) {
    Test.init (ref args);
    fake = Path.build_filename (Environment.get_variable ("PLANNER_TEST_DIR") ?? "test", "fake-helper.py");
    mode_file = Path.build_filename (Environment.get_tmp_dir (), "planner-helper-mode-%u".printf (Random.next_int ()));
    // the environment is set before any thread starts; the stand-in's mode goes through a file
    Environment.set_variable ("FAKE_HELPER_FILE", mode_file, true);
    Environment.set_variable ("CRIMSON_MODELS_HELPER", fake, true);

    Test.add_func ("/helper/find", () => {
        assert (Models.Helper.find () == fake);
        // without Models, a request fails as missing rather than not at all
        var loop = new MainLoop ();
        var r = new Models.Request (null, Models.Helper.request ("discover"), 5);
        string code = "";
        r.failed.connect ((c, m) => { code = c; loop.quit (); });
        loop.run ();
        assert (code == "helper_missing");
    });

    Test.add_func ("/helper/discover", () => {
        set_mode ("ok");
        var loop = new MainLoop ();
        Models.Discovery? d = null;
        var r = new Models.Request (fake, Models.Helper.request ("discover"), 10);
        r.done.connect ((ev) => { d = Models.Discovery.from_event (ev); loop.quit (); });
        r.failed.connect ((c, m) => { error ("%s %s", c, m); });
        loop.run ();
        assert (d != null && d.runtime && d.isolation == "none" && d.can ("explain_proposal") && !d.can ("download"));
        assert (d.models.length == 1 && d.models[0].id == "Qwen3-0.6B-Q8_0" && d.models[0].verified);
        // a protocol this client doesn't speak isn't taken for one it does
        var o = new Json.Object ();
        o.set_int_member ("protocol", 2);
        assert (Models.Discovery.from_event (o) == null);
    });

    Test.add_func ("/helper/answer", () => {
        string text;
        assert (run ("explain_proposal", "ok", out text) == "done");
        assert (text.has_prefix ("It needs {gross_output}, ") && text.has_suffix ("above capacity."));
    });

    Test.add_func ("/helper/stop", () => {
        string text;
        var started = get_monotonic_time ();
        assert (run ("explain_proposal", "slow", out text, 20, 50) == "cancelled");
        assert (text == "It needs {gross_output}, more than the councils can make, {capacity}. ");
        assert (get_monotonic_time () - started < 5 * 1000000);
        // a helper that doesn't notice its input closing is sent SIGTERM, and the request still ends
        assert (run ("explain_proposal", "deaf", out text, 20, 50) == "cancelled");
    });

    Test.add_func ("/helper/closed-panel", () => {
        // closed while the model writes, the panel is kept by the request alone, and goes with it: that aborted the desktop
        set_mode ("slow");
        var req = Models.Helper.request ("explain_proposal");
        req.set_string_member ("model", "Qwen3-0.6B-Q8_0");
        req.set_object_member ("facts", new Json.Object ());
        var panel = new Panel ();
        panel.ask (req);
        var loop = new MainLoop ();
        var guard = Timeout.add_seconds (30, () => { error ("the closed panel wasn't let go"); });
        Timeout.add (20, () => {
            if (panel != null && panel.words != "") { panel.close (); panel = null; }
            if (Panel.open > 0) return Source.CONTINUE;
            loop.quit ();
            return Source.REMOVE;
        });
        loop.run ();
        Source.remove (guard);
    });

    Test.add_func ("/helper/failures", () => {
        string text;
        assert (run ("explain_proposal", "busy", out text) == "busy");
        assert (run ("explain_proposal", "bad", out text) == "bad_event");
        assert (run ("explain_proposal", "exit", out text) == "helper_exit");
        assert (run ("discover", "exit-discover", out text) == "helper_exit");
        assert (run ("explain_proposal", "deaf", out text, 1) == "timeout");
    });

    Test.add_func ("/helper/events", () => {
        var req = Models.Helper.request ("discover");
        var r = new Models.Request (fake, req, 5);
        r.cancel ();
        string id = r.id;
        // another request's events, events without text, and unknown events aren't taken
        assert (!r.take ("{\"id\":\"other\",\"event\":\"delta\",\"text\":\"x\"}"));
        assert (!r.take ("{\"id\":\"%s\",\"event\":\"delta\"}".printf (id)));
        assert (!r.take ("{\"id\":\"%s\",\"event\":\"progress\"}".printf (id)));
        assert (!r.take ("[1]"));
        assert (!r.take ("{\"id\":\"%s\",\"event\":5}".printf (id)));
        var other = new Models.Request (fake, Models.Helper.request ("discover"), 5);
        assert (other.id != id);
        string code = "";
        other.failed.connect ((c, m) => { code = c; });
        // an error to a request the helper couldn't read has no ID
        assert (other.take ("{\"id\":null,\"event\":\"error\",\"code\":\"bad_request\",\"message\":\"m\"}"));
        assert (code == "bad_request" && other.finished);
        var loop = new MainLoop ();
        Timeout.add (200, () => { loop.quit (); return Source.REMOVE; });
        loop.run ();
    });

    int status = Test.run ();
    FileUtils.unlink (mode_file);
    return status;
}
