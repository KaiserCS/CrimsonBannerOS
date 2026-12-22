// SPDX-License-Identifier: GPL-3.0-or-later
// Downloads: one list for every window, shown in whichever window's popover is open.
namespace Online {

private class DownloadRow : Gtk.Box {
    public signal void completed (string file);
    private Gtk.Label file_name;
    private Gtk.ProgressBar bar = new Gtk.ProgressBar ();
    private Gtk.Label state = new Gtk.Label ("Downloading…");
    private Gtk.Button open = new Gtk.Button.with_label ("Open");
    private WebKit.Download dl;
    private string? path;
    private bool over;

    public DownloadRow (WebKit.Download dl) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 4);
        this.dl = dl;
        margin_top = 6; margin_bottom = 6; margin_start = 8; margin_end = 8;
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        file_name = new Gtk.Label (dl.get_request ().uri);
        file_name.ellipsize = Pango.EllipsizeMode.MIDDLE;
        file_name.xalign = 0;
        file_name.hexpand = true;
        open.visible = false;
        open.clicked.connect (() => Downloads.launch (path, this));
        top.append (file_name);
        top.append (open);
        state.xalign = 0;
        state.wrap = true;
        state.add_css_class ("muted");
        append (top);
        append (bar);
        append (state);
        dl.decide_destination.connect ((suggested) => {
            path = unique_path (Downloads.folder (), suggested);
            this.dl.set_destination (path);
            file_name.label = Path.get_basename (path);
            return true;
        });
        dl.notify["estimated-progress"].connect (() => { bar.fraction = this.dl.get_estimated_progress (); });
        dl.failed.connect ((err) => {
            over = true;
            bar.sensitive = false;
            Error e = err;
            state.label = e.matches (WebKit.DownloadError.quark (), WebKit.DownloadError.CANCELLED_BY_USER) ? "Cancelled" : e.message;
        });
        dl.finished.connect (() => {        // (comes after "failed" too)
            if (over) return;
            over = true;
            bar.fraction = 1;
            state.label = "Done";
            open.visible = true;
            completed (path != null ? Path.get_basename (path) : "A file");
        });
    }
}

public class Downloads : Object {
    public signal void added ();
    public signal void completed (string file);
    public int count { get; private set; }
    private Gtk.ListBox list = new Gtk.ListBox ();

    public Downloads () {
        list.selection_mode = Gtk.SelectionMode.NONE;
        list.update_property (Gtk.AccessibleProperty.LABEL, "Downloads", -1);
        var empty = Crimson.muted ("No downloads yet");
        list.set_placeholder (empty);
        list.focusable = false;            // its rows have buttons of their own
    }

    public void follow (WebKit.NetworkSession session) { session.download_started.connect (start); }

    private void start (WebKit.Download dl) {
        var row = new DownloadRow (dl);
        row.completed.connect ((file) => completed (file));
        list.prepend (row);
        count++;
        added ();
    }

    public static string folder () {
        var dir = Environment.get_user_special_dir (UserDirectory.DOWNLOAD) ?? Path.build_filename (Environment.get_home_dir (), "Downloads");
        DirUtils.create_with_parents (dir, 0700);
        return dir;
    }

    public static void launch (string? path, Gtk.Widget from) {
        if (path == null) return;
        new Gtk.FileLauncher (File.new_for_path (path)).launch.begin (from.get_root () as Gtk.Window, null);
    }

    public Gtk.Popover popover () {
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.propagate_natural_height = true;
        scroll.max_content_height = 360;
        scroll.width_request = 340;
        box.append (scroll);
        var open = new Gtk.Button.with_label ("Open Downloads folder");
        open.add_css_class ("flat");
        open.clicked.connect ((b) => launch (folder (), b));
        box.append (open);
        pop.child = box;
        pop.set_data<unowned Gtk.ScrolledWindow> ("scroll", scroll);
        pop.show.connect (take_list);
        return pop;
    }

    /// The one list moves to the popover that opens.
    private void take_list (Gtk.Widget pop) {
        unowned Gtk.ScrolledWindow here = pop.get_data<unowned Gtk.ScrolledWindow> ("scroll");
        var there = list.get_ancestor (typeof (Gtk.ScrolledWindow)) as Gtk.ScrolledWindow;
        if (there == here) return;
        if (there != null) there.child = null;
        here.child = list;
    }
}

}
