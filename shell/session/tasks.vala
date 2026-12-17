// SPDX-License-Identifier: GPL-3.0-or-later
// The taskbar's buttons (the C# shell's TaskItems.cs): the pinned apps in their order, each with its open
// windows, then every other program with windows open, in the order its first window opened. Only the windows on
// the desktop shown count. A window whose program isn't known gets a button of its own kind (by its app id).
namespace Session {

public class TaskItem : Object {
    /// The pin's id, the program's id ("linux:…"), or "window:" and the app id for an unknown program.
    public string key { get; construct; }
    public App? app { get; construct; }
    public bool pinned { get; construct; }
    public GenericArray<Win> windows = new GenericArray<Win> ();

    public TaskItem (string key, App? app, bool pinned) { Object (key: key, app: app, pinned: pinned); }

    /// What the button says (its tooltip): the program's name, else the first window's title.
    public string name { owned get { return app != null ? app.name : (windows.length > 0 ? windows[0].title : key); } }
    public bool running { get { return windows.length > 0; } }
}

namespace Tasks {
    /// The windows one taskbar shows: those on its own screen. The first screen's taskbar also takes the windows on
    /// no screen with a taskbar (not told yet, or on a screen it has none on); all: every window on every taskbar.
    public Win[] on_screen (Win[] windows, string screen, bool first, string[] taskbar_screens, bool all) {
        if (all) return windows;
        Win[] mine = {};
        foreach (var w in windows) {
            if (w.screen == screen || (first && !(w.screen in taskbar_screens))) mine += w;
        }
        return mine;
    }

    public TaskItem[] build (string[] pins, Win[] windows, Apps apps, Desktops? desktops) {
        var list = new GenericArray<TaskItem> ();
        foreach (var p in pins) {
            var app = apps.find (p);
            if (app == null) continue;
            bool dup = false;
            foreach (var t in list.data) if (t.key == app.id) dup = true;
            if (!dup) list.add (new TaskItem (app.id, app, true));
        }
        foreach (var w in windows) {
            if (desktops != null && !desktops.on_current (w.id)) continue;
            var app = w.app_id != "" ? apps.for_window (w.app_id) : null;
            var key = app != null ? app.id : "window:" + (w.app_id != "" ? w.app_id : w.id.to_string ());
            TaskItem? into = null;
            foreach (var t in list.data) if (t.key == key) into = t;
            if (into == null) { into = new TaskItem (key, app, false); list.add (into); }
            into.windows.add (w);
        }
        return list.data;
    }

    /// The pins after the pinned button for program `key` (a TaskItem's key) is dragged to be the to-th pinned
    /// button. Places count only pins with a button, as build () makes them: a pin whose program is gone keeps its
    /// place among the rest, ready for the program's return, and the moved program's repeated pins go. Unchanged
    /// when the key has no pinned button or `to` is out of range.
    public string[] move_pin (string[] pins, Apps apps, string key, int to) {
        string[] ids = {};          // each pin's program, "" where it's gone
        int[] shown = {};           // the pins with a button, in order
        for (int i = 0; i < pins.length; i++) {
            var app = apps.find (pins[i]);
            var id = app != null ? app.id : "";
            if (id != "" && !(id in ids)) shown += i;
            ids += id;
        }
        int from = -1;
        for (int s = 0; s < shown.length; s++) if (ids[shown[s]] == key) from = s;
        if (from < 0 || to < 0 || to >= shown.length || to == from) return pins;
        // beside the pin now in its place: before it when going left, after it when going right
        int beside = shown[to];
        string[] next = {};
        for (int i = 0; i < pins.length; i++) {
            if (i == beside && to < from) next += pins[shown[from]];
            if (ids[i] != key) next += pins[i];
            if (i == beside && to > from) next += pins[shown[from]];
        }
        return next;
    }

    /// What a click on a button does: "launch" (nothing open), "activate" (its window, not the active one),
    /// "minimize" (its window is the active one), or "choose" (several windows: a list to pick from).
    public string click_action (TaskItem t, uint64 active) {
        if (t.windows.length == 0) return "launch";
        if (t.windows.length > 1) return "choose";
        var w = t.windows[0];
        return w.id == active && !w.minimized ? "minimize" : "activate";
    }
}

}
