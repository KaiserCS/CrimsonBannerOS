// SPDX-License-Identifier: GPL-3.0-or-later
// The desktop's file chooser: Open, Save and uploads for every program, through the desktop portal. xdg-desktop-portal
// asks it over D-Bus (org.freedesktop.impl.portal.FileChooser, the interface freedesktop.org documents), which starts
// it when it's needed; it goes again a minute after its last window. The portal, not this, lets a sandboxed program
// at the files that were chosen.
//   crimson-file-chooser                           the service (D-Bus starts it)
//   crimson-file-chooser --sample [WHICH]          a window to look at: open, pictures, save or folder
//                        [--screenshot FILE] [--light]
using Utility;

namespace Utility {

public const string CHOOSER_NAME = "org.freedesktop.impl.portal.desktop.crimson";

/// How a question ended, in the portal's numbers.
private const uint ANSWERED = 0;
private const uint CANCELLED = 1;
private const uint ENDED = 2;

/// A question while its window is open, at the path the portal gave it, so the portal can take it back.
[DBus (name = "org.freedesktop.impl.portal.Request")]
public class ChooserCall : Object {
    public signal void taken_back ();

    [DBus (name = "Close")]
    public void close () throws DBusError, IOError { taken_back (); }
}

[DBus (name = "org.freedesktop.impl.portal.FileChooser")]
public class FileChooserPortal : Object {
    private GLib.Application app;
    private DBusConnection bus;
    private ChooserMemory? memory;

    public FileChooserPortal (GLib.Application app, DBusConnection bus) {
        this.app = app;
        this.bus = bus;
    }

    public async void open_file (ObjectPath handle, string app_id, string parent_window, string title, HashTable<string, Variant> options,
                                 out uint response, out HashTable<string, Variant> results) throws DBusError, IOError {
        yield ask (ChooserMode.OPEN, handle, app_id, parent_window, title, options, out response, out results);
    }

    public async void save_file (ObjectPath handle, string app_id, string parent_window, string title, HashTable<string, Variant> options,
                                 out uint response, out HashTable<string, Variant> results) throws DBusError, IOError {
        yield ask (ChooserMode.SAVE, handle, app_id, parent_window, title, options, out response, out results);
    }

    public async void save_files (ObjectPath handle, string app_id, string parent_window, string title, HashTable<string, Variant> options,
                                  out uint response, out HashTable<string, Variant> results) throws DBusError, IOError {
        yield ask (ChooserMode.SAVE_FILES, handle, app_id, parent_window, title, options, out response, out results);
    }

    private async void ask (ChooserMode mode, ObjectPath handle, string app_id, string parent_window, string title, HashTable<string, Variant> options,
                            out uint response, out HashTable<string, Variant> results) throws DBusError, IOError {
        response = ENDED;
        results = new HashTable<string, Variant> (str_hash, str_equal);
        var request = new ChooserRequest (mode, title, options);
        request.app = app_id;
        request.parent = parent_window;
        if (memory == null) {
            memory = new ChooserMemory (Path.build_filename (Environment.get_user_config_dir (), "redstaros", "file-chooser.ini"));
            prepare_look (false);
        }
        var w = new FileChooserWindow (request, memory, Environment.get_home_dir ());
        app.hold ();
        string[] chosen = {};
        bool ended = false;
        w.answered.connect ((paths) => { chosen = paths; Idle.add (ask.callback); });
        var call = new ChooserCall ();
        call.taken_back.connect (() => { ended = true; w.finish ({}); });
        uint id = 0;
        try { id = bus.register_object (handle, call); }
        catch (IOError e) { warning ("file chooser: %s", e.message); }     // it can still be answered, only not taken back
        show_over (w, parent_window);
        yield;
        app.release ();
        if (id != 0) bus.unregister_object (id);
        if (ended) return;
        if (chosen.length == 0) { response = CANCELLED; return; }
        try {
            results = request.results (chosen);
            response = ANSWERED;
        } catch (ConvertError e) { warning ("file chooser: %s", e.message); }
    }

    /// Shows the window over the one that asked, where the compositor lets one program's window belong to another's.
    private static void show_over (Gtk.Window w, string parent) {
        if (parent.has_prefix ("wayland:")) {
            ((Gtk.Widget) w).realize ();       // (Gtk.Native has another realize, which wants the surface this makes)
            var surface = w.get_surface () as Gdk.Wayland.Toplevel;
            if (surface != null) surface.set_transient_for_exported (parent.substring ("wayland:".length));
        }
        w.present ();
    }
}

/// GLib's application and not GTK's, which asks the portal about sessions as it starts: the portal is waiting for this
/// one by then, and neither would go on.
public class FileChooserApp : GLib.Application {
    private uint object;

    public FileChooserApp () {
        Object (application_id: CHOOSER_NAME, flags: ApplicationFlags.IS_SERVICE);
        inactivity_timeout = 60000;
    }

    public override void startup () {
        base.startup ();
        Gtk.init ();
    }

    public override bool dbus_register (DBusConnection bus, string path) throws Error {
        if (!base.dbus_register (bus, path)) return false;
        object = bus.register_object ("/org/freedesktop/portal/desktop", new FileChooserPortal (this, bus));
        return true;
    }

    public override void dbus_unregister (DBusConnection bus, string path) {
        if (object != 0) bus.unregister_object (object);
        object = 0;
        base.dbus_unregister (bus, path);
    }

    public override void activate () { }      // nothing to show until a program asks
}

// ── a window to look at ──

private string sample_home () throws Error {
    var root = DirUtils.make_tmp ("file-chooser-sample-XXXXXX");
    var home = Path.build_filename (root, "ana");
    foreach (var d in new string[] { "Desktop", "Documents/Minutes", "Documents/Leaflets", "Downloads", "Pictures", "Music", "Videos" })
        DirUtils.create_with_parents (Path.build_filename (home, d), 0755);
    string[] names = { "Agenda, December.odt", "Budget 2027.xlsx", "Minutes, 12 November.odt", "Constitution.pdf", "Reading list.txt", "Speech for the rally.odt" };
    int[] sizes = { 48213, 91822, 39120, 1204831, 2048, 28110 };
    for (int i = 0; i < names.length; i++) FileUtils.set_data (Path.build_filename (home, "Documents", names[i]), new uint8[sizes[i]]);
    string[] pictures = { "Banner.png", "May Day.png", "Printing press.png", "The hall.png", "Volunteers.png" };
    for (int i = 0; i < pictures.length; i++) sample_picture (320, 220, i * 0.17).save (Path.build_filename (home, "Pictures", pictures[i]), "png");
    return home;
}

private Gtk.Window sample_window (Gtk.Application app, string which) {
    string home = Environment.get_home_dir ();
    try { home = sample_home (); } catch (Error e) { warning ("%s", e.message); }
    var memory = new ChooserMemory (Path.build_filename (Path.get_dirname (home), "file-chooser.ini"));
    var options = new HashTable<string, Variant> (str_hash, str_equal);
    var mode = which == "save" ? ChooserMode.SAVE : ChooserMode.OPEN;
    var title = "";
    options["current_folder"] = new Variant.bytestring (Path.build_filename (home, which == "pictures" ? "Pictures" : "Documents"));
    switch (which) {
    case "save":
        options["current_name"] = "Minutes, 10 December.odt";
        options["choices"] = new Variant.parsed ("[('copy', 'Keep a copy for the branch', @a(ss) [], 'true')]");
        options["filters"] = new Variant.parsed ("[('Documents', [(uint32 0, '*.odt')]), ('All files', [(0, '*')])]");
        break;
    case "folder": options["directory"] = true; break;
    default:
        title = which == "pictures" ? "Choose pictures to send" : "";
        options["multiple"] = true;
        options["filters"] = new Variant.parsed ("[('All files', [(uint32 0, '*')]), ('Documents', [(0, '*.odt')])]");
        memory.grid = which == "pictures";
        break;
    }
    var w = new FileChooserWindow (new ChooserRequest (mode, title, options), memory, home);
    w.application = app;
    w.answered.connect ((paths) => { foreach (var p in paths) print ("%s\n", p); });
    return w;
}

}

int main (string[] args) {
    if (args.length < 2) {
        // the same for the rest of GTK
        Environment.set_variable ("GDK_DEBUG", "no-portals", true);
        Environment.unset_variable ("GTK_USE_PORTAL");
        return new Utility.FileChooserApp ().run (args);
    }
    var which = "open";
    string[] pass = { args[0] };
    for (int i = 1; i < args.length; i++) {
        if (args[i] in new string[] { "open", "pictures", "save", "folder" }) which = args[i];
        else pass += args[i];
    }
    if (!("--sample" in pass)) { printerr ("crimson-file-chooser: started by D-Bus, or with --sample to look at it\n"); return 2; }
    return Utility.run ("org.redstaros.FileChooser", pass, (app, sample) => Utility.sample_window (app, which));
}
