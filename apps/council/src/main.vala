// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-council: meetings and decisions for an organisation, as its own adopted rules say.
//   crimson-council [FILE]              open an organisation's file (otherwise the last one opened)
//   crimson-council --example           a made-up tenants' association to try it with; nothing is saved
//   crimson-council --page NAME         start on a page: overview, meetings, meeting, minutes (the first meeting's), proposals, proposal, members, rules, tasks, history
//   crimson-council --screenshot FILE   draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-council --scroll SHARE      scrolled down that share of the page, 0 to 1 (with --screenshot)
//   crimson-council --local             on a proposal's page or an open meeting's, ask the first local model at once
//                                       (for the pictures; CRIMSON_MODELS_HELPER names a stand-in helper)
//   crimson-council --light             light, whatever the desktop says (with --screenshot)
using Council;

int main (string[] args) {
    var preferences = new Crimson.Core.RecentDocuments ("crimson-council", 8, true);
    bool use_example = false, light = false;
    string? shot = null, file = null, start = null;
    double scroll = 0;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--example") use_example = true;
        else if (args[i] == "--light") light = true;
        else if (args[i] == "--local") LocalPanel.ask_at_once = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--page" && i + 1 < args.length) start = args[++i];
        else if (args[i] == "--scroll" && i + 1 < args.length) scroll = double.parse (args[++i]);
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-council [FILE] [--example] [--page NAME] [--screenshot FILE] [--scroll SHARE] [--local] [--light]\n");
            return 0;
        }
        else if (!args[i].has_prefix ("--")) file = args[i];
    }

    Organization org;
    bool persist = true;
    preferences.enabled = !use_example;
    if (use_example) {
        org = example ();
        persist = false;
    } else {
        string? path = file ?? preferences.last_document ();
        if (path != null) {
            try {
                org = Organization.load (path);
                preferences.remember_document (path);
            } catch (Error e) {
                Crimson.Core.DocumentAction.OPEN.report (e);
                if (args.length != 1 || new Crimson.Core.Recovery ("crimson-council").pending ().length == 0) return 1;
                org = new Organization ("No organisation open");
                persist = false;
                start = "organisations";
            }
        } else {
            // nothing yet: an empty organisation until one is started or opened (it isn't written until then)
            org = new Organization ("No organisation open");
            persist = false;
            if (start == null) start = "organisations";
        }
    }

    var app = new Gtk.Application ("org.redstaros.Council", ApplicationFlags.NON_UNIQUE);
    app.activate.connect (() => {
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        var win = new CouncilWindow (app, org, persist, preferences);
        if (start != null) {
            string sel = "";
            if (start == "minutes" && org.meetings.length > 0) { start = "meeting"; sel = org.meetings[0].id; }
            else if (start == "meeting" && org.meetings.length > 0) sel = org.meetings[org.meetings.length - 1].id;
            if (start == "proposal" && org.proposals.length > 0) {
                // the last one with an amendment to decide, or the last
                sel = org.proposals[org.proposals.length - 1].id;
                for (int i = 0; i < org.proposals.length; i++) if (org.proposals[i].pending_amendments () > 0) sel = org.proposals[i].id;
            }
            win.show_page (start, sel);
        }
        win.present ();
        if (args.length == 1) Exchange.offer_recovery.begin (win, "crimson-council", CouncilWindow.folder (),
            ".council.json", (text) => Organization.from_json (text).name, (path) => {
                var recovered = Organization.load (path);
                preferences.remember_document (path);
                new CouncilWindow (app, recovered, true, preferences).present ();
            });
        if (scroll > 0) win.scroll_to (scroll);
        if (shot != null) Timeout.add (2500, () => { Crimson.save_screenshot (win, shot); app.quit (); return Source.REMOVE; });
    });
    return app.run (new string[] { args[0] });
}
