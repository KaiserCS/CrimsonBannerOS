// SPDX-License-Identifier: GPL-3.0-or-later
// Downloads, kept by the application rather than the window (PLAN.md, "Closing the window"): a download carries on
// after the window closes, the application held open until the last one finishes, fails or is paused. Each is one
// helper request; pausing it is cancelling it, which keeps its partial file for Resume.
namespace Models {

public class Download : Object {
    public string id;
    public string name;
    public string stage = "downloading";
    public int64 done;
    public int64 total;
    public int64 rate;
    public Request request;

    public Download (string id, string name, int64 done, int64 total) {
        this.id = id;
        this.name = name;
        this.done = done;
        this.total = total;
    }

    /// For the progress bar: 0 to 1.
    public double fraction { get { return total > 0 ? double.min (1, (double) done / total) : 0; } }
}

public class Downloads : Object {
    /// Progress, or a stage changed.
    public signal void changed (Download d);
    /// It ended: code is null when the model is ready, "cancelled" when it was paused, otherwise what went wrong.
    public signal void ended (string id, string name, string? code, string message);

    private Gtk.Application app;
    private HashTable<string, Download> running = new HashTable<string, Download> (str_hash, str_equal);
    public string? program;

    public Downloads (Gtk.Application app, string? program) {
        this.app = app;
        this.program = program;
    }

    public bool any { get { return running.size () > 0; } }
    public new Download? get (string id) { return running.get (id); }

    public List<weak Download> all () { return running.get_values (); }

    public void start (string id, string name, int64 partial, int64 total) {
        if (running.contains (id)) return;
        var d = new Download (id, name, partial, total);
        var req = Helper.request ("download");
        req.set_string_member ("model", id);
        // a large model on a slow line takes hours; the bound is only there so nothing waits forever
        d.request = new Request (program, req, 48 * 3600);
        running.insert (id, d);
        app.hold ();
        d.request.progress.connect ((stage, done, all, rate) => {
            d.stage = stage;
            d.done = done;
            d.total = all;
            d.rate = rate;
            changed (d);
        });
        d.request.done.connect (() => finish (d, null, ""));
        d.request.failed.connect ((code, message) => finish (d, code, message));
        changed (d);
    }

    public void pause (string id) {
        var d = running.get (id);
        if (d != null) d.request.cancel ();
    }

    public void pause_all () {
        foreach (var d in running.get_values ()) d.request.cancel ();
    }

    private void finish (Download d, string? code, string message) {
        if (!running.remove (d.id)) return;
        ended (d.id, d.name, code, message);
        app.release ();
    }
}

}
