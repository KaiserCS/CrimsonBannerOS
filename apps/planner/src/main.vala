// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-planner: the advisory Economic Planning Algorithm. No telemetry or network of any kind: Planner works on
// this computer alone.
//   crimson-planner [FILE]               open a plan (otherwise the newest in Documents/Plans, or the example)
//   crimson-planner --example            the example economy; nothing is saved
//   crimson-planner --page NAME          start on a page: simple, howto, overview, economy, councils, reports, plan,
//                                        quotas, ledger (with --period N: that period)
//   crimson-planner --take-in FILE       take in councils' reports, capacity or needs (CSV; a FILE.asc beside it is checked), or
//                                        a council's signed decision (.decision), as dropping the file on the window does;
//                                        can be given more than once
//   crimson-planner --explain PRODUCT    open "How was this calculated?" for a product (its ID); with --screenshot, that
//                                        window is drawn
//   crimson-planner --explain-locally    with --explain, ask the first local model at once and scroll to its answer
//                                        (for the pictures; CRIMSON_MODELS_HELPER names a stand-in helper)
//   crimson-planner --copilot            on the Copilot page, ask the first local model, then have it draft the note and changes
//                                        (for the pictures, with a stand-in helper as above)
//   crimson-planner --scroll SHARE       scrolled down that share of the page, 0 to 1 (with --screenshot)
//   crimson-planner --screenshot FILE    draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-planner --light              light, whatever the desktop says (with --screenshot)
using Planner;

int main (string[] args) {
    bool use_example = false, light = false, locally = false;
    string? shot = null, file = null, start = null, explain = null;
    int at_period = 0;
    double scroll = 0;
    string[] take_in = {};
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--example") use_example = true;
        else if (args[i] == "--light") light = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--page" && i + 1 < args.length) start = args[++i];
        else if (args[i] == "--period" && i + 1 < args.length) at_period = int.parse (args[++i]);
        else if (args[i] == "--take-in" && i + 1 < args.length) take_in += args[++i];
        else if (args[i] == "--scroll" && i + 1 < args.length) scroll = double.parse (args[++i]);
        else if (args[i] == "--explain" && i + 1 < args.length) explain = args[++i];
        else if (args[i] == "--explain-locally") locally = true;
        else if (args[i] == "--copilot") CopilotPanel.ask_at_once = true;
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-planner [FILE] [--example] [--page NAME] [--period N] [--take-in FILE] [--explain PRODUCT [--explain-locally]] [--copilot] [--screenshot FILE] [--scroll SHARE] [--light]\n");
            return 0;
        }
        else if (!args[i].has_prefix ("-")) file = args[i];
    }

    // A failed open must never direct queued imports to the fallback example.
    if (!use_example && file == null && take_in.length > 0) file = PlannerWindow.latest_plan ();
    Plan? requested = null;
    if (!use_example && file != null) {
        try { requested = Plan.load (file); }
        catch (Error e) {
            Crimson.Core.DocumentAction.OPEN.report (e);
            return 1;
        }
    }

    var app = new Gtk.Application ("org.redstaros.Planner", ApplicationFlags.NON_UNIQUE);
    app.activate.connect (() => {
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        var win = new PlannerWindow (app, requested, file, !use_example);
        if (start != null || at_period > 0) win.sample (start ?? (win.simple ? "simple" : "overview"), at_period);
        foreach (var f in take_in) win.import_file (f);
        if (take_in.length > 0 && start == null) win.sample ("reports", 0);
        win.present ();
        if (args.length == 1) Exchange.offer_recovery.begin (win, "crimson-planner", PlannerWindow.plans_folder (),
            ".plan.json", (text) => Plan.from_json (text).name, (path) => {
                var recovered = Plan.load (path);
                new PlannerWindow (app, recovered, path, true).present ();
            });
        if (scroll > 0) win.scroll_to (scroll);
        Gtk.Window drawn = win;
        if (explain != null) {
            var p = win.result ().find (explain);
            LocalExplainPanel.ask_at_once = locally;
            if (p != null) drawn = win.explain (p);
            else printerr ("The requested product is missing from this plan.\n");
        }
        if (locally && drawn is ExplainWindow) {
            var w = (ExplainWindow) drawn;
            Timeout.add (2000, () => { w.scroll_to_end (); return Source.REMOVE; });
        }
        if (shot != null) Timeout.add (2500, () => { Crimson.save_screenshot (drawn, shot); app.quit (); return Source.REMOVE; });
    });
    return app.run (new string[] { args[0] });
}
