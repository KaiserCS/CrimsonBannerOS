// SPDX-License-Identifier: GPL-3.0-or-later
// The print prompt for every program that asks the desktop portal: xdg-desktop-portal asks it over D-Bus
// (org.freedesktop.impl.portal.Print, the interface freedesktop.org documents), which starts it when it's needed. A program
// first asks how to print (PreparePrint), makes its pages to suit, and hands them over (Print). The prompt itself is
// crimson-gtk/print.vala, which our own apps open without this.
//   crimson-print                             the service (D-Bus starts it)
//   crimson-print --sample [WHICH]            a window to look at: document, choices or none (no printers)
//                 [--screenshot FILE] [--light]
using Utility;

namespace Utility {

public const string PRINT_NAME = "org.freedesktop.impl.portal.desktop.crimson_print";
private const string CHOOSER_NAME = "org.freedesktop.impl.portal.desktop.crimson";
private const string DESKTOP = "/org/freedesktop/portal/desktop";

/// How a question ended, in the portal's numbers.
private const uint ANSWERED = 0;
private const uint CANCELLED = 1;
private const uint ENDED = 2;

/// A question while its window is open, at the path the portal gave it, so the portal can take it back.
[DBus (name = "org.freedesktop.impl.portal.Request")]
public class PrintCall : Object {
    public signal void taken_back ();

    [DBus (name = "Close")]
    public void close () throws DBusError, IOError { taken_back (); }
}

[DBus (name = "org.freedesktop.impl.portal.FileChooser")]
private interface Chooser : Object {
    public abstract async void save_file (ObjectPath handle, string app_id, string parent_window, string title, HashTable<string, Variant> options,
                                          out uint response, out HashTable<string, Variant> results) throws DBusError, IOError;
}

/// What was chosen for a program that's making its pages.
private class Prepared : Object {
    public string app = "";
    public Crimson.Core.PrintChoices choices;
    public uint timer;
}

[DBus (name = "org.freedesktop.impl.portal.Print")]
public class PrintPortal : Object {
    private const uint KEPT = 600;         // seconds a program has to make its pages
    private GLib.Application app;
    private DBusConnection bus;
    private Crimson.Core.Printing system = new Crimson.Core.Printing ();
    private HashTable<uint32, Prepared> prepared = new HashTable<uint32, Prepared> (direct_hash, direct_equal);
    private bool dressed;

    public PrintPortal (GLib.Application app, DBusConnection bus) {
        this.app = app;
        this.bus = bus;
    }

    public async void prepare_print (ObjectPath handle, string app_id, string parent_window, string title, HashTable<string, Variant> settings,
                                     HashTable<string, Variant> page_setup, HashTable<string, Variant> options,
                                     out uint response, out HashTable<string, Variant> results) throws DBusError, IOError {
        results = new HashTable<string, Variant> (str_hash, str_equal);
        var w = window (null, title, options);
        PrintTerms.suggest (w, settings, page_setup);
        Crimson.Core.PrintChoices? c;
        response = yield ask (w, handle, app_id, parent_window, out c);
        if (response != ANSWERED) return;
        uint32 token = 0;
        do token = Random.next_int (); while (token == 0 || prepared.contains (token));
        var p = new Prepared ();
        p.app = app_id;
        p.choices = c;
        prepared[token] = p;
        app.hold ();                       // the answer is only remembered here
        p.timer = Timeout.add_seconds (KEPT, () => { p.timer = 0; forget (token); return Source.REMOVE; });
        results["settings"] = PrintTerms.settings (c, settings);
        results["page-setup"] = PrintTerms.page_setup (c, page_setup);
        results["token"] = new Variant.uint32 (token);
    }

    public async void print (ObjectPath handle, string app_id, string parent_window, string title, GLib.UnixInputStream fd, HashTable<string, Variant> options,
                             out uint response, out HashTable<string, Variant> results) throws DBusError, IOError {
        response = ENDED;
        results = new HashTable<string, Variant> (str_hash, str_equal);
        var token = options["token"];
        Prepared? p = null;
        if (token != null && token.is_of_type (VariantType.UINT32)) p = prepared[token.get_uint32 ()];
        if (p != null && p.app != app_id) p = null;
        app.hold ();
        string? dir = null, path = null;
        try {
            dir = DirUtils.make_tmp ("crimson-print-XXXXXX");          // the person's alone
            path = Path.build_filename (dir, "pages.pdf");
            var to = yield File.new_for_path (path).create_async (FileCreateFlags.PRIVATE);
            yield to.splice_async (fd, OutputStreamSpliceFlags.CLOSE_SOURCE | OutputStreamSpliceFlags.CLOSE_TARGET);
            var source = new Crimson.PrintFile (title, path);
            if (p != null) {
                forget (token.get_uint32 ());
                // the program made only the pages that were chosen
                p.choices.ranges = {};
                try {
                    yield Crimson.print_now (system, source, p.choices, 0);
                    response = ANSWERED;
                } catch (Error e) {
                    // (the prompt has gone, and most programs don't say)
                    prepare_look ();
                    yield Crimson.tell (null, p.choices.printer == null ? "The PDF wasn't saved" : "It couldn't be printed", e.message);
                }
            } else {
                Crimson.Core.PrintChoices? c;
                response = yield ask (window (source, title, options), handle, app_id, parent_window, out c);
            }
        } catch (Error e) { warning ("print: %s", e.message); }
        if (path != null) FileUtils.remove (path);
        if (dir != null) DirUtils.remove (dir);
        app.release ();
    }

    private void forget (uint32 token) {
        var p = prepared[token];
        if (p == null) return;
        if (p.timer != 0) Source.remove (p.timer);
        prepared.remove (token);
        app.release ();
    }

    private void prepare_look () {
        if (dressed) return;
        dressed = true;
        Utility.prepare_look (false);
    }

    private Crimson.PrintWindow window (Crimson.PrintSource? source, string title, HashTable<string, Variant> options) {
        prepare_look ();
        var accept = options["accept_label"];
        var w = new Crimson.PrintWindow (source, title, system, null,
            accept != null && accept.is_of_type (VariantType.STRING) ? accept.get_string ().replace ("_", "") : "");
        var modal = options["modal"];
        if (modal != null && modal.is_of_type (VariantType.BOOLEAN)) w.modal = modal.get_boolean ();
        w.place_with ((name, done) => place.begin (w, name, (owned) done));
        return w;
    }

    private async uint ask (Crimson.PrintWindow w, ObjectPath handle, string app_id, string parent_window, out Crimson.Core.PrintChoices? c) {
        Crimson.Core.PrintChoices? chosen = null;
        bool ended = false;
        app.hold ();
        w.answered.connect ((got) => { chosen = got; Idle.add (ask.callback); });
        var call = new PrintCall ();
        call.taken_back.connect (() => { ended = true; w.finish (null); });
        uint id = 0;
        try { id = bus.register_object (handle, call); }
        catch (IOError e) { warning ("print: %s", e.message); }     // it can still be answered, only not taken back
        show_over (w, parent_window);
        yield;
        app.release ();
        if (id != 0) bus.unregister_object (id);
        c = ended ? null : chosen;
        return ended ? ENDED : chosen == null ? CANCELLED : ANSWERED;
    }

    /// The desktop's own file chooser for a PDF's place. This process has GTK's use of the portal off, so it's asked
    /// straight; where it isn't there, GTK's window does it.
    private async void place (Gtk.Window over, string name, owned Crimson.PrintWindow.Placed done) {
        var options = new HashTable<string, Variant> (str_hash, str_equal);
        options["current_name"] = name;
        options["filters"] = new Variant.parsed ("[('PDF', [(uint32 0, '*.pdf')])]");
        try {
            Chooser chooser = yield bus.get_proxy (CHOOSER_NAME, DESKTOP);
            ((DBusProxy) chooser).set_default_timeout (int.MAX);
            uint response;
            HashTable<string, Variant> results;
            yield chooser.save_file (new ObjectPath (DESKTOP + "/crimson_print/%u".printf (Random.next_int ())), "", yield handle_of (over),
                "Save as PDF", options, out response, out results);
            string? path = null;
            var uris = results["uris"];
            if (response == ANSWERED && uris != null && uris.is_of_type (VariantType.STRING_ARRAY) && uris.n_children () > 0)
                path = File.new_for_uri (uris.get_child_value (0).get_string ()).get_path ();
            done (path);
            return;
        } catch (Error e) { message ("print: no file chooser of ours: %s", e.message); }
        var d = new Gtk.FileDialog ();
        d.title = "Save as PDF";
        d.initial_name = name;
        try { done ((yield d.save (over, null)).get_path ()); } catch (Error e) { done (null); }
    }

    /// The window as other programs' windows can belong to it, or "".
    private static async string handle_of (Gtk.Window w) {
        var surface = w.get_surface () as Gdk.Wayland.Toplevel;
        if (surface == null) return "";
        string got = "";
        bool answered = false, waiting = false;
        if (!surface.export_handle ((s, handle) => { got = "wayland:" + handle; answered = true; if (waiting) { waiting = false; Idle.add (handle_of.callback); } })) return "";
        if (!answered) {
            // a compositor without this never answers
            uint limit = Timeout.add (1000, () => { if (waiting) { waiting = false; Idle.add (handle_of.callback); } return Source.REMOVE; });
            waiting = true;
            yield;
            if (answered) Source.remove (limit);
        }
        return got;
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
public class PrintApp : GLib.Application {
    private uint object;

    public PrintApp () {
        Object (application_id: PRINT_NAME, flags: ApplicationFlags.IS_SERVICE);
        inactivity_timeout = 60000;
    }

    public override void startup () {
        base.startup ();
        Gtk.init ();
    }

    public override bool dbus_register (DBusConnection bus, string path) throws Error {
        if (!base.dbus_register (bus, path)) return false;
        object = bus.register_object (DESKTOP, new PrintPortal (this, bus));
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

private class SamplePrinters : Crimson.Core.Printing {
    public bool none;

    public override async GenericArray<Crimson.Core.Printer> printers () {
        return none ? new GenericArray<Crimson.Core.Printer> () : Crimson.Core.Printer.read (
            "printer Office is idle.\n\tDescription: Office printer\n\tLocation: The hall\nprinter Library is idle.\n\tDescription: Library colour printer\n", "", "Library");
    }

    public override async void ask (Crimson.Core.Printer p) {
        p.options = Crimson.Core.PrinterOption.read ("PageSize/Media Size: *A4 A3 A5 Letter\nDuplex/2-Sided Printing: None *DuplexNoTumble DuplexTumble\n" +
            "ColorModel/Color Mode: Gray *RGB\nInputSlot/Media Source: *Auto Tray1 Tray2\n");
    }

    public override async void send (Crimson.Core.PrintChoices c, string title, string path, bool whole) throws Crimson.Core.PrintError {
        stdout.printf ("%s\n", string.joinv (" ", c.command ("lp", title, path, whole)));
    }
}

private Crimson.PrintSource sample_document () {
    return new Crimson.PrintDrawing ("Reading list for the winter", (context, w, h) => 5, (cr, page, w, h) => {
        cr.set_source_rgb (0.78, 0.06, 0.18);
        cr.rectangle (54, 56, 46, 6);
        cr.fill ();
        cr.set_source_rgb (0.1, 0.1, 0.1);
        cr.select_font_face ("Noto Serif", Cairo.FontSlant.NORMAL, Cairo.FontWeight.BOLD);
        cr.set_font_size (25);
        cr.move_to (54, 98);
        cr.show_text (page == 0 ? "Reading list for the winter" : "Week %d".printf (page * 2));
        cr.set_source_rgb (0.62, 0.62, 0.64);
        for (int i = 0; i < (int) ((h - 210) / 17); i++) {
            if (i % 7 == 6) continue;
            cr.rectangle (54, 128 + i * 17, (w - 108) * (i % 7 == 5 ? 0.55 : 0.93 + 0.07 * ((i * 5 + page) % 3) / 2), 5);
            cr.fill ();
        }
    });
}

private Gtk.Window sample_window (Gtk.Application app, string which) {
    var system = new SamplePrinters ();
    system.none = which == "none";
    var memory = new Crimson.Core.PrintMemory (Path.build_filename (Environment.get_tmp_dir (), "crimson-print-sample", "print.ini"));
    var w = new Crimson.PrintWindow (which == "choices" ? null : sample_document (), "Reading list for the winter", system, memory);
    w.application = app;
    w.suggest (Crimson.Core.Paper.named ("iso_a4"), false, which == "document" ? 2 : 1, {});
    return w;
}

}

int main (string[] args) {
    if (args.length < 2) {
        // the same for the rest of GTK
        Environment.set_variable ("GDK_DEBUG", "no-portals", true);
        Environment.unset_variable ("GTK_USE_PORTAL");
        return new Utility.PrintApp ().run (args);
    }
    var which = "document";
    string[] pass = { args[0] };
    for (int i = 1; i < args.length; i++) {
        if (args[i] in new string[] { "document", "choices", "none" }) which = args[i];
        else pass += args[i];
    }
    if (!("--sample" in pass)) { printerr ("crimson-print: started by D-Bus, or with --sample to look at it\n"); return 2; }
    return Utility.run ("org.redstaros.Print", pass, (app, sample) => Utility.sample_window (app, which));
}
