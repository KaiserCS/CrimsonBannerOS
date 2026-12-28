// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-resources: what a council has to plan with, kept as a ledger (README.md).
//   crimson-resources [FILE]              open a council's file (otherwise the last one opened)
//   crimson-resources --example           Ashford, from Planner's example economy; nothing is saved
//   crimson-resources --page NAME         start on a page: overview, stock, item (the first short item), record, history, setup,
//                                         councils, count (a stocktake), count-sheet, count-check (counted, with two differences),
//                                         equipment, equipment-upkeep (an upkeep being recorded), equipment-capacity,
//                                         periods, periods-close (period 5's closing confirmed), periods-closed, requests,
//                                         record-request (a receipt against the agreed request)
//   crimson-resources --screenshot FILE   draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-resources --scroll SHARE      scrolled down that share of the page, 0 to 1 (with --screenshot)
//   crimson-resources --light             light, whatever the desktop says (with --screenshot)
using Resources;

int main (string[] args) {
    var preferences = new Crimson.Core.RecentDocuments ("crimson-resources", 8, true);
    bool use_example = false, light = false;
    string? shot = null, file = null, start = null;
    double scroll = 0;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--example") use_example = true;
        else if (args[i] == "--light") light = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--page" && i + 1 < args.length) start = args[++i];
        else if (args[i] == "--scroll" && i + 1 < args.length) scroll = double.parse (args[++i]);
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-resources [FILE] [--example] [--page NAME] [--screenshot FILE] [--scroll SHARE] [--light]\n");
            return 0;
        }
        else if (!args[i].has_prefix ("--")) file = args[i];
    }

    Store store;
    bool persist = true;
    preferences.enabled = !use_example;
    if (use_example) {
        store = Example.ashford ();
        persist = false;
    } else {
        string? path = file ?? preferences.last_document ();
        if (path != null) {
            try {
                store = Store.load (path);
                preferences.remember_document (path);
            } catch (Error e) {
                Crimson.Core.DocumentAction.OPEN.report (e);
                if (args.length != 1 || new Crimson.Core.Recovery ("crimson-resources").pending ().length == 0) return 1;
                store = new Store ("No council open");
                persist = false;
                start = "councils";
            }
        } else {
            // nothing yet: an empty council until one is started or opened (it isn't written until then)
            store = new Store ("No council open");
            persist = false;
            if (start == null) start = "councils";
        }
    }

    var app = new Gtk.Application ("org.redstaros.Resources", ApplicationFlags.NON_UNIQUE);
    app.activate.connect (() => {
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        var win = new ResourcesWindow (app, store, persist, preferences);
        if (start != null) {
            string sel = "";
            if (start == "item") {
                for (int i = 0; i < store.items.length && sel == ""; i++)
                    if (store.standing (store.items[i]) == Standing.SHORT) sel = store.items[i].id;
                if (sel == "" && store.items.length > 0) sel = store.items[0].id;
            }
            if (start == "count") win.start_count ();
            else if (start == "count-sheet") win.sample_count (1);
            else if (start == "count-check") win.sample_count (2);
            else if (start == "equipment-upkeep") win.sample_upkeep ();
            else if (start == "equipment-capacity") win.show_page ("equipment", "capacity");
            else if (start == "periods-close") win.sample_close (false);
            else if (start == "periods-closed") win.sample_close (true);
            else if (start == "record-request") win.sample_receipt ();
            else win.show_page (start, sel);
        }
        win.present ();
        if (args.length == 1) Exchange.offer_recovery.begin (win, "crimson-resources", ResourcesWindow.folder (),
            ".resources.json", (text) => Store.from_json (text).council, (path) => {
                var recovered = Store.load (path);
                preferences.remember_document (path);
                new ResourcesWindow (app, recovered, true, preferences).present ();
            });
        if (scroll > 0) win.scroll_to (scroll);
        if (shot != null) Timeout.add (2500, () => { Crimson.save_screenshot (win, shot); app.quit (); return Source.REMOVE; });
    });
    return app.run (new string[] { args[0] });
}
