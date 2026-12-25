// SPDX-License-Identifier: GPL-3.0-or-later
// A web page for the print prompt (crimson-gtk/print.vala): WebKit lays it out for the paper chosen and writes it as a PDF,
// which is what's shown, printed or kept.
namespace Online {

public class WebPages : Crimson.PrintFile {
    private WebKit.WebView view;
    private string dir;
    private bool busy;                 // WebKit makes one at a time of a page
    private signal void free ();

    // the pages chosen are made afresh, so the file has those alone
    public override bool whole { get { return false; } }

    public WebPages (WebKit.WebView view, string title) throws FileError {
        var dir = DirUtils.make_tmp ("crimson-online-print-XXXXXX");        // the person's alone
        base (title, Path.build_filename (dir, "page.pdf"));
        this.dir = dir;
        this.view = view;
        turns = true;
    }

    ~WebPages () {
        FileUtils.remove (path);
        DirUtils.remove (dir);
    }

    public override async int lay (double width, double height, Cancellable? stop) throws Error {
        yield make (path, {}, width, height, stop);
        yield look ();
        return yield base.lay (width, height, stop);
    }

    public override async void write (string to, int[] pages, double width, double height) throws Error {
        yield make (to, pages, width, height, null);
    }

    private async void make (string to, int[] pages, double width, double height, Cancellable? stop) throws Error {
        while (busy) {
            ulong id = free.connect (() => Idle.add (make.callback));
            yield;
            disconnect (id);
        }
        // (another paper may have been chosen meanwhile)
        if (stop != null) stop.set_error_if_cancelled ();
        busy = true;
        var op = new WebKit.PrintOperation (view);
        var setup = new Gtk.PageSetup ();
        bool sideways = width > height;
        setup.set_paper_size (new Gtk.PaperSize.custom ("crimson", "Paper", sideways ? height : width, sideways ? width : height, Gtk.Unit.POINTS));
        setup.set_orientation (sideways ? Gtk.PageOrientation.LANDSCAPE : Gtk.PageOrientation.PORTRAIT);
        op.set_page_setup (setup);
        op.set_print_settings (to_file (to));
        if (pages.length > 0) {
            Gtk.PageRange[] ranges = {};
            foreach (int p in pages) {
                if (ranges.length > 0 && ranges[ranges.length - 1].end == p - 1) ranges[ranges.length - 1].end = p;
                else ranges += Gtk.PageRange () { start = p, end = p };
            }
            var s = op.get_print_settings ();
            s.set_print_pages (Gtk.PrintPages.RANGES);
            s.set_page_ranges (ranges);
        }
        string? wrong = null;
        // it says it has failed, and then that it has finished
        op.failed.connect ((err) => { Error e = err; wrong = e.message; });
        ulong done = op.finished.connect (() => Idle.add (make.callback));
        op.print ();
        yield;
        op.disconnect (done);
        busy = false;
        free ();
        if (wrong != null) throw new IOError.FAILED (wrong);
    }

    /// GTK's settings for its own printer that writes a PDF.
    public static Gtk.PrintSettings to_file (string path) throws ConvertError {
        var to = new Gtk.PrintSettings ();
        to.set_printer ("Print to File");
        to.set (Gtk.PRINT_SETTINGS_OUTPUT_URI, Filename.to_uri (path));
        to.set (Gtk.PRINT_SETTINGS_OUTPUT_FILE_FORMAT, "pdf");
        return to;
    }
}

}
