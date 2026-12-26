// SPDX-License-Identifier: GPL-3.0-or-later
// The print prompt: the pages as they'll come out, and the printer, copies, pages, paper, sides and colour. Our apps open
// it in their own window; crimson-print (utilities/src/print.vala) opens it for every other program that asks the desktop
// portal. What's printed is always a PDF, handed to CUPS's own `lp`, or kept where the person says.
//
//   Crimson.print_pages.begin (this, new Crimson.PrintDrawing ("Minutes", (context, w, h) => 3, (cr, page) => { … }));
//
// Compile it with printmodel.vala.
namespace Crimson {

/// What's to be printed.
public abstract class PrintSource : Object {
    public string title { get; construct set; default = ""; }
    /// The paper it was made for, chosen to begin with. Null: whichever was used last.
    public Paper? paper;
    /// Lying on its side to begin with, and whether it can be turned.
    public bool landscape;
    public bool turns = true;
    /// Whether the file has every page, and the printer picks out the chosen ones.
    public virtual bool whole { get { return false; } }

    /// A page's picture has come, or changed.
    public signal void changed ();

    /// Puts it on this paper (sizes in points, turned already). How many pages that makes, or -1 where it can't be told.
    public abstract async int lay (double width, double height, Cancellable? stop) throws Error;
    /// A page drawn for the preview, from 0. False: there's nothing to show yet.
    public abstract bool draw (Cairo.Context cr, int page, double width, double height);
    /// These pages (from 0; every one where the number isn't known) as a PDF.
    public abstract async void write (string path, int[] pages, double width, double height) throws Error;
}

/// Pages an app draws itself, in points.
public class PrintDrawing : PrintSource {
    /// Lays the pages out for this size, and says how many there are.
    public delegate int Lay (Pango.Context context, double width, double height);
    public delegate void Draw (Cairo.Context cr, int page, double width, double height);

    private Lay how;
    private Draw drawing;
    // pages that keep their own size are made to fit the paper
    private double own_width;
    private double own_height;

    public PrintDrawing (string title, owned Lay how, owned Draw drawing) {
        Object (title: title);
        this.how = (owned) how;
        this.drawing = (owned) drawing;
    }

    /// The pages stay as they were laid out for this paper, upright or on its side: on another, they're made smaller or
    /// larger to fit.
    public void keep_size (Paper paper, bool landscape = false) {
        this.paper = paper;
        this.landscape = landscape;
        turns = false;
        own_width = landscape ? paper.points_high : paper.points_wide;
        own_height = landscape ? paper.points_wide : paper.points_high;
    }

    public override async int lay (double width, double height, Cancellable? stop) throws Error {
        var context = Pango.CairoFontMap.get_default ().create_context ();
        // letters where the paper has them, not where the screen's dots are
        var o = new Cairo.FontOptions ();
        o.set_hint_style (Cairo.HintStyle.NONE);
        o.set_hint_metrics (Cairo.HintMetrics.OFF);
        Pango.cairo_context_set_font_options (context, o);
        context.set_round_glyph_positions (false);
        Pango.cairo_context_set_resolution (context, 72);
        return own_width > 0 ? how (context, own_width, own_height) : how (context, width, height);
    }

    public override bool draw (Cairo.Context cr, int page, double width, double height) {
        cr.save ();
        if (own_width > 0) {
            double s = double.min (width / own_width, height / own_height);
            cr.translate ((width - own_width * s) / 2, (height - own_height * s) / 2);
            cr.scale (s, s);
            drawing (cr, page, own_width, own_height);
        } else drawing (cr, page, width, height);
        cr.restore ();
        return true;
    }

    public override async void write (string path, int[] pages, double width, double height) throws Error {
        var part = path + ".part";
        var surface = new Cairo.PdfSurface (part, width, height);
        surface.set_metadata (Cairo.PdfMetadata.TITLE, title);
        var cr = new Cairo.Context (surface);
        foreach (int p in pages) { draw (cr, p, width, height); cr.show_page (); }
        surface.finish ();
        if (surface.status () != Cairo.Status.SUCCESS || cr.status () != Cairo.Status.SUCCESS || FileUtils.rename (part, path) != 0) {
            FileUtils.remove (part);
            throw new FileError.FAILED ("The pages couldn't be written there");
        }
    }
}

/// A PDF that's there already. Poppler's tools read it for the preview, shut in with bubblewrap: it can come from a web
/// page or a sandboxed program. Without either there's no preview, and it prints all the same.
public class PrintFile : PrintSource {
    protected string path;
    private int count = -1;
    private HashTable<int, Cairo.ImageSurface> pictures = new HashTable<int, Cairo.ImageSurface> (direct_hash, direct_equal);
    private GenericSet<int> asked = new GenericSet<int> (direct_hash, direct_equal);
    private int round;

    public override bool whole { get { return true; } }

    public PrintFile (string title, string path) {
        Object (title: title);
        this.path = path;
        turns = false;
    }

    public override async int lay (double width, double height, Cancellable? stop) throws Error {
        if (count < 0) yield look ();
        return count;
    }

    /// Reads the file afresh.
    protected async void look () {
        round++;
        pictures.remove_all ();
        asked.remove_all ();
        count = -1;
        try {
            var said = yield read ({ "pdfinfo", "-" });
            foreach (var line in ((string) said.get_data ()).split ("\n"))
                if (line.has_prefix ("Pages:")) count = int.parse (line.substring (6).strip ());
            if (count < 1) count = -1;
        } catch (Error e) { debug ("print: no preview: %s", e.message); }
    }

    private async Bytes read (string[] tool) throws Error {
        var bwrap = Environment.find_program_in_path ("bwrap");
        var program = Environment.find_program_in_path (tool[0]);
        if (bwrap == null || program == null) throw new IOError.NOT_FOUND ("%s isn't installed", bwrap == null ? "bubblewrap" : tool[0]);
        string[] a = { bwrap, "--unshare-all", "--die-with-parent", "--new-session", "--clearenv", "--ro-bind", "/usr", "/usr" };
        foreach (var d in new string[] { "/lib", "/lib64", "/etc/fonts", "/etc/ld.so.cache" }) { a += "--ro-bind-try"; a += d; a += d; }
        foreach (var d in new string[] { "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp", program }) a += d;
        for (int i = 1; i < tool.length; i++) a += tool[i];
        var l = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
        l.set_stdin_file_path (path);
        var p = l.spawnv (a);
        var stop = new Cancellable ();
        uint limit = 0;
        limit = Timeout.add_seconds (30, () => { limit = 0; p.force_exit (); stop.cancel (); return Source.REMOVE; });
        Bytes? got = null;
        try { yield p.communicate_async (null, stop, out got, null); }
        finally { if (limit != 0) Source.remove (limit); }
        if (!p.get_successful () || got == null || got.get_size () == 0) throw new IOError.FAILED ("%s couldn't read it", tool[0]);
        // (with an end, for what's words)
        var data = new ByteArray ();
        data.append (got.get_data ());
        data.append ({ 0 });
        return ByteArray.free_to_bytes ((owned) data);
    }

    private async void picture (int page) {
        int now = round;
        try {
            var n = (page + 1).to_string ();
            var made = picture_from (yield read ({ "pdftoppm", "-r", "110", "-f", n, "-l", n, "-" }));
            if (now != round || made == null) return;
            pictures[page] = made;
            changed ();
        } catch (Error e) { debug ("print: page %d: %s", page + 1, e.message); }
    }

    /// A PPM (P6): three numbers, then the dots.
    private static Cairo.ImageSurface? picture_from (Bytes bytes) {
        unowned uint8[] d = bytes.get_data ();
        if (d.length < 11 || d[0] != 'P' || d[1] != '6') return null;
        int at = 2;
        int[] n = { 0, 0, 0 };
        for (int i = 0; i < 3; i++) {
            while (at < d.length && d[at] <= ' ') at++;
            while (at < d.length && d[at] >= '0' && d[at] <= '9' && n[i] < 100000) n[i] = n[i] * 10 + d[at++] - '0';
        }
        at++;
        if (n[0] < 1 || n[1] < 1 || n[0] > 8000 || n[1] > 8000 || n[2] != 255 || (int64) at + (int64) n[0] * n[1] * 3 > d.length) return null;
        var s = new Cairo.ImageSurface (Cairo.Format.RGB24, n[0], n[1]);
        if (s.status () != Cairo.Status.SUCCESS) return null;
        s.flush ();
        uint8* rows = s.get_data ();
        int stride = s.get_stride ();
        for (int y = 0; y < n[1]; y++) {
            uint32* to = (uint32*) (rows + y * stride);
            for (int x = 0; x < n[0]; x++, at += 3) to[x] = ((uint32) d[at] << 16) | ((uint32) d[at + 1] << 8) | d[at + 2];
        }
        s.mark_dirty ();
        return s;
    }

    public override bool draw (Cairo.Context cr, int page, double width, double height) {
        var s = pictures[page];
        if (s == null) {
            if (!asked.contains (page)) { asked.add (page); picture.begin (page); }
            return false;
        }
        double f = double.min (width / s.get_width (), height / s.get_height ());
        cr.save ();
        cr.translate ((width - s.get_width () * f) / 2, (height - s.get_height () * f) / 2);
        cr.scale (f, f);
        cr.set_source_surface (s, 0, 0);
        cr.get_source ().set_filter (Cairo.Filter.GOOD);
        cr.paint ();
        cr.restore ();
        return true;
    }

    public override async void write (string to, int[] pages, double width, double height) throws Error {
        yield File.new_for_path (path).copy_async (File.new_for_path (to), FileCopyFlags.OVERWRITE | FileCopyFlags.TARGET_DEFAULT_PERMS);
    }
}

/// The printers, through CUPS's own tools. (A sample has its own.)
public class PrintSystem : Object {
    /// Runs one of them in plain English, whatever the person's language: its words are read here.
    private static async string run (string[] argv, uint seconds) throws Error {
        var l = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
        l.setenv ("LC_ALL", "C.UTF-8", true);
        l.unsetenv ("LANGUAGE");
        var p = l.spawnv (argv);
        bool late = false;
        uint limit = 0;
        limit = Timeout.add_seconds (seconds, () => { limit = 0; late = true; p.force_exit (); return Source.REMOVE; });
        string? said = null, wrong = null;
        try { yield p.communicate_utf8_async (null, null, out said, out wrong); }
        finally { if (limit != 0) Source.remove (limit); }
        if (late) throw new IOError.TIMED_OUT ("The printer system didn't answer");
        if (!p.get_successful ()) {
            var w = (wrong ?? "").strip ();
            int colon = w.index_of (": ");
            if (colon > 0 && colon < 12) w = w.substring (colon + 2);         // "lp: "
            throw new IOError.FAILED (w != "" ? w : "The printer system didn't say why");
        }
        return said ?? "";
    }

    private static string? tool (string name) { return Environment.find_program_in_path (name); }

    public virtual async GenericArray<Printer> printers () {
        var lpstat = tool ("lpstat");
        if (lpstat == null || tool ("lp") == null) return new GenericArray<Printer> ();
        string told = "", names = "", preferred = "";
        try { told = yield run ({ lpstat, "-l", "-p" }, 10); } catch (Error e) { debug ("print: %s", e.message); }
        try { names = yield run ({ lpstat, "-e" }, 10); } catch (Error e) { debug ("print: %s", e.message); }
        try { preferred = Printer.read_preferred (yield run ({ lpstat, "-d" }, 10)); } catch (Error e) { debug ("print: %s", e.message); }
        return Printer.read (told, names, preferred);
    }

    /// Asks a printer for its settings (one found on the network can take a while).
    public virtual async void ask (Printer p) {
        var lpoptions = tool ("lpoptions");
        var got = new GenericArray<PrinterOption> ();
        try { if (lpoptions != null) got = PrinterOption.read (yield run ({ lpoptions, "-p", p.name, "-l" }, 20)); }
        catch (Error e) { debug ("print: %s: %s", p.name, e.message); }
        p.options = got;
    }

    public virtual async void send (PrintChoices c, string title, string path, bool whole) throws Error {
        var lp = tool ("lp");
        if (lp == null) throw new IOError.NOT_FOUND ("CUPS isn't installed");
        yield run (c.command (lp, title, path, whole), 60);
    }
}

/// Makes the PDF and prints it, or keeps it where it was to go.
public async void print_now (PrintSystem system, PrintSource source, PrintChoices c, int total) throws Error {
    double w = c.landscape ? c.paper.points_high : c.paper.points_wide, h = c.landscape ? c.paper.points_wide : c.paper.points_high;
    var pages = PageRanges.pages (c.ranges, total);
    if (c.printer == null) { yield source.write (c.file, pages, w, h); return; }
    var dir = DirUtils.make_tmp ("crimson-print-XXXXXX");        // the person's alone
    var path = Path.build_filename (dir, "pages.pdf");
    try {
        yield source.write (path, pages, w, h);
        yield system.send (c, source.title, path, source.whole);      // (lp has its own copy once it's done)
    } finally {
        FileUtils.remove (path);
        DirUtils.remove (dir);
    }
}

private bool print_css_added;

private void print_css () {
    if (print_css_added) return;
    print_css_added = true;
    var css = new Gtk.CssProvider ();
    css.load_from_string ("""
        .print-options { padding: 16px 18px; }
        .print-options dropdown > button { min-height: 22px; }
        .print-well { border-radius: 12px; }
        .print-more { padding: 6px 10px 6px 4px; }
        .print-more:checked { background: none; box-shadow: none; }
        .print-note { font-size: 12px; }
        .print-wrong { color: @accent_text; }
        .print-turn { font-feature-settings: "tnum"; }
        window.high-contrast .print-wrong { color: #FFD700; }
    """);
    Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
}

public class PrintWindow : Gtk.Window {
    private const int NARROW = 660;

    /// Once: what was chosen, or null when it's cancelled.
    public signal void answered (PrintChoices? choices);

    /// How a place for the PDF is asked for, where GTK's own way won't do.
    public delegate void Placed (string? path);
    public delegate void AskPlace (string name, owned Placed done);
    private AskPlace? ask_place;

    /// How many pages there are, or -1.
    public int total { get { return pages; } }

    private PrintSource? source;           // null: the program makes its pages once this is answered
    private PrintSystem system;
    private PrintMemory memory;
    private string doc;
    private string accept;
    private PrintChoices choices = new PrintChoices ();
    private GenericArray<Printer> printers = new GenericArray<Printer> ();
    private Paper[] papers = {};
    private Paper? wanted;                 // the document's own paper, or the one asked for
    private int pages = -1;
    private int page;
    private bool done;
    private bool working;
    private bool filling;
    private bool asking;                   // the printers, or one's settings
    private string? wrong;                 // what's wrong with the pages written
    private Cancellable? laying;

    private Gtk.DropDown printer_menu = menu ();
    private Gtk.Label printer_note = note ();
    private Gtk.Button settings_key = new Gtk.Button.with_label ("Printer settings");
    private Gtk.SpinButton copies = new Gtk.SpinButton.with_range (1, 999, 1);
    private Gtk.CheckButton collate = new Gtk.CheckButton.with_label ("Whole sets together");
    private Gtk.Entry which = new Gtk.Entry ();
    private Gtk.Label which_note = note ();
    private Gtk.DropDown paper_menu = menu ();
    private Gtk.ToggleButton upright = new Gtk.ToggleButton.with_label ("Upright");
    private Gtk.ToggleButton sideways = new Gtk.ToggleButton.with_label ("Sideways");
    private Gtk.DropDown sides_menu = menu ();
    private Gtk.ToggleButton in_colour = new Gtk.ToggleButton.with_label ("Colour");
    private Gtk.ToggleButton in_grey = new Gtk.ToggleButton.with_label ("Black and white");
    private Gtk.DropDown per_sheet = menu ();
    private Gtk.CheckButton reverse = new Gtk.CheckButton.with_label ("Last page first");
    private Gtk.Box more_rows = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private Gtk.ToggleButton more = new Gtk.ToggleButton ();       // (GTK's expander looks for the focus in what it hides)
    private Gtk.Box inside = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private Gtk.Widget copies_row;
    private Gtk.Widget turn_row;
    private Gtk.Widget sides_row;
    private Gtk.Widget colour_row;
    private Gtk.Widget which_row;
    private Gtk.Box preview = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.DrawingArea sheet = new Gtk.DrawingArea ();
    private Gtk.Button before;
    private Gtk.Button after;
    private Gtk.Label where = new Gtk.Label ("");
    private Gtk.Box turner = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
    private Gtk.Label sum = new Gtk.Label ("");
    private Gtk.Button go;
    private string go_says = "";
    private Gtk.Button cancel = pill ("Cancel");

    /// `source` null: only the choices are asked for, about a document called `title`.
    public PrintWindow (PrintSource? source, string title, PrintSystem? system = null, PrintMemory? memory = null, string accept = "") {
        Object (title: "Print");
        this.source = source;
        this.system = system ?? new PrintSystem ();
        this.memory = memory ?? new PrintMemory (Path.build_filename (Environment.get_user_config_dir (), "redstaros", "print.ini"));
        this.accept = accept;
        doc = title.strip ();
        wanted = source != null ? source.paper : null;
        choices.landscape = source != null && source.landscape;
        choices.paper = wanted ?? usual_paper ();
        modal = true;
        set_default_size (source != null ? 900 : 460, 640);
        print_css ();
        build ();
        close_request.connect (() => { finish (null); return false; });
        notify["default-width"].connect (() => fit ());
        if (source != null) source.changed.connect (() => sheet.queue_draw ());
        fit ();
        load.begin ();
    }

    /// Where a place for the PDF is asked for in another way than GTK's.
    public void place_with (owned AskPlace how) { ask_place = (owned) how; }

    /// What another program would like to begin with.
    public void suggest (Paper? paper, bool landscape, int copies, int[] ranges) {
        if (paper != null) { wanted = paper; choices.paper = paper; }
        if (copies > 1) this.copies.value = copies;
        if (ranges.length > 0) which.text = PageRanges.write (ranges);
        if (landscape) sideways.active = true;
    }

    /// Answers, once, and goes. Also when the program that asked takes its question back.
    public void finish (PrintChoices? c) {
        if (done) return;
        done = true;
        if (laying != null) laying.cancel ();
        answered (c);
        visible = false;
        // (after the key or the click that ended it: GTK still looks for the focus here)
        Idle.add (() => { destroy (); return Source.REMOVE; });
    }

    private static Paper usual_paper () { return Paper.named (Gtk.PaperSize.get_default ()) ?? Paper.named ("iso_a4"); }

    // ── the frame ──

    private static Gtk.DropDown menu () {
        var d = new Gtk.DropDown (null, null);
        d.hexpand = true;
        // a long name ends in dots in the menu's own button, and is whole in its list
        var f = new Gtk.SignalListItemFactory ();
        f.setup.connect ((o) => {
            var l = new Gtk.Label ("");
            l.xalign = 0;
            l.ellipsize = Pango.EllipsizeMode.END;
            ((Gtk.ListItem) o).child = l;
        });
        f.bind.connect ((o) => { var i = (Gtk.ListItem) o; ((Gtk.Label) i.child).label = ((Gtk.StringObject) i.item).string; });
        d.factory = f;
        return d;
    }

    private static Gtk.Label note () {
        var l = muted ("");
        l.add_css_class ("print-note");
        l.visible = false;
        l.max_width_chars = 30;
        return l;
    }

    private static void say (Gtk.Label l, string text) {
        l.label = text;
        l.visible = text != "";
    }

    /// A choice with its name before it, and what's said about it below.
    private static Gtk.Box row (string label, Gtk.Widget control, Gtk.Widget? first = null, Gtk.Widget? second = null) {
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var l = new Gtk.Label (label);
        l.xalign = 0;
        l.valign = Gtk.Align.START;
        l.margin_top = 8;
        l.width_request = 98;
        l.wrap = true;
        l.max_width_chars = 14;
        b.append (l);
        var side = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        side.hexpand = true;
        side.append (control);
        if (first != null) side.append (first);
        if (second != null) side.append (second);
        b.append (side);
        control.update_relation (Gtk.AccessibleRelation.LABELLED_BY, l, null, -1);
        return b;
    }

    private static Gtk.Box pair (string says, Gtk.ToggleButton a, Gtk.ToggleButton b) {
        var seg = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        if (key_dresser == null) seg.add_css_class ("deck-seg"); else seg.spacing = 4;
        seg.halign = Gtk.Align.START;
        b.group = a;
        a.active = true;
        seg.append (a);
        seg.append (b);
        foreach (var t in new Gtk.ToggleButton[] { a, b }) {
            t.update_property (Gtk.AccessibleProperty.LABEL, says + ": " + t.label.down (), -1);
            dress_key (t);
        }
        return seg;
    }

    private static Gtk.StringList list (string[] words) { return new Gtk.StringList (words); }

    private void build () {
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        var name = new Gtk.Label (doc != "" ? "Print “%s”".printf (doc) : "Print");
        name.add_css_class ("app-name");
        name.xalign = 0;
        name.hexpand = true;
        name.ellipsize = Pango.EllipsizeMode.MIDDLE;
        head.append (name);

        var options = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        options.add_css_class ("print-options");
        settings_key.add_css_class ("pill");
        dress_key (settings_key);
        settings_key.halign = Gtk.Align.START;
        settings_key.visible = false;
        settings_key.clicked.connect (open_settings);
        options.append (row ("Printer", printer_menu, printer_note, settings_key));

        copies.width_chars = 3;
        copies.halign = Gtk.Align.START;
        collate.active = true;
        collate.visible = false;
        copies_row = row ("Copies", copies, collate);
        copies.update_property (Gtk.AccessibleProperty.LABEL, "Copies", -1);
        options.append (copies_row);

        which.placeholder_text = "All, or some, like 1-3, 5";
        which_row = row ("Pages", which, which_note);
        options.append (which_row);
        options.append (row ("Paper", paper_menu));
        turn_row = row ("Orientation", pair ("Orientation", upright, sideways));
        turn_row.visible = source == null || source.turns;
        if (choices.landscape) sideways.active = true;
        options.append (turn_row);
        sides_menu.model = list ({ "One side", "Both, long edge", "Both, short edge" });
        sides_row = row ("Sides", sides_menu);
        options.append (sides_row);
        colour_row = row ("Colour", pair ("Colour", in_colour, in_grey));
        options.append (colour_row);

        var words = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        var arrow = new Gtk.Image.from_icon_name ("pan-end-symbolic");
        words.append (arrow);
        words.append (new Gtk.Label ("More options"));
        more.child = words;
        more.add_css_class ("flat");
        more.add_css_class ("print-more");
        more.halign = Gtk.Align.START;
        more.update_property (Gtk.AccessibleProperty.LABEL, "More options", -1);
        more.toggled.connect (() => {
            arrow.icon_name = more.active ? "pan-down-symbolic" : "pan-end-symbolic";
            refresh ();
        });
        per_sheet.model = list ({ "1", "2", "4", "6", "9", "16" });
        inside.append (row ("Pages per side", per_sheet));
        inside.append (reverse);
        inside.append (more_rows);
        options.append (more);
        options.append (inside);

        var scroll = new Gtk.ScrolledWindow ();
        scroll.child = options;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.width_request = 366;
        scroll.hexpand = source == null;

        var work = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        work.append (scroll);
        if (source != null) work.append (build_preview ());

        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        sum.xalign = 0;
        sum.hexpand = true;
        sum.wrap = true;
        foot.append (sum);
        go = pill ("Print", true);
        go.clicked.connect (() => act.begin ());
        foot.append (go);
        cancel.clicked.connect (() => finish (null));
        foot.append (cancel);

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        box.append (head);
        box.append (work);
        box.append (foot);
        work.vexpand = true;
        child = glass_page (this, box, head, foot);

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k != Gdk.Key.Escape) return false;
            finish (null);
            return true;
        });
        box.add_controller (keys);
        default_widget = go;
        which.activates_default = true;
        copies.activates_default = true;

        printer_menu.notify["selected"].connect (() => { if (!filling) take_printer.begin (); });
        paper_menu.notify["selected"].connect (() => {
            if (filling || paper_menu.selected >= papers.length) return;
            choices.paper = papers[paper_menu.selected];
            wanted = choices.paper;
            lay.begin ();
        });
        sideways.toggled.connect (() => { choices.landscape = sideways.active; lay.begin (); });
        copies.value_changed.connect (refresh);
        which.changed.connect (() => { read_pages (); refresh (); });
        sides_menu.notify["selected"].connect (() => refresh ());
        per_sheet.notify["selected"].connect (() => refresh ());
        in_grey.toggled.connect (() => { refresh (); sheet.queue_draw (); });
    }

    private Gtk.Button turn_key (string icon, string says, int by) {
        var b = new Gtk.Button.from_icon_name (icon);
        b.add_css_class ("deck-key");
        b.tooltip_text = says;
        b.update_property (Gtk.AccessibleProperty.LABEL, says, -1);
        b.clicked.connect (() => { page += by; show_page (); });
        dress_key (b);
        return b;
    }

    private Gtk.Widget build_preview () {
        preview.margin_top = 14; preview.margin_bottom = 12; preview.margin_end = 14;
        preview.hexpand = true;
        sheet.hexpand = true;
        sheet.vexpand = true;
        sheet.add_css_class ("deck-sunk");
        sheet.add_css_class ("print-well");
        sheet.accessible_role = Gtk.AccessibleRole.IMG;
        sheet.set_draw_func (draw_sheet);
        preview.append (sheet);
        turner.halign = Gtk.Align.CENTER;
        before = turn_key ("go-previous-symbolic", "Page before", -1);
        after = turn_key ("go-next-symbolic", "Page after", 1);
        where.add_css_class ("print-turn");
        turner.append (before);
        turner.append (where);
        turner.append (after);
        preview.append (turner);
        return preview;
    }

    /// A small window gives its room to the choices.
    private void fit () {
        if (source == null) return;
        preview.visible = !(default_width > 0 && default_width < NARROW);
        preview.get_prev_sibling ().hexpand = !preview.visible;
    }

    // ── the pages ──

    private void draw_sheet (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
        double w = choices.landscape ? choices.paper.points_high : choices.paper.points_wide;
        double h = choices.landscape ? choices.paper.points_wide : choices.paper.points_high;
        double s = double.min ((width - 36) / w, (height - 36) / h);
        if (s <= 0) return;
        cr.translate (Math.round ((width - w * s) / 2), Math.round ((height - h * s) / 2));
        cr.set_source_rgba (0, 0, 0, 0.22);
        cr.rectangle (1, 2, w * s, h * s);
        cr.fill ();
        cr.set_source_rgb (1, 1, 1);
        cr.rectangle (0, 0, w * s, h * s);
        cr.fill_preserve ();
        cr.clip ();
        if (pages == 0 || page < 0 || laying != null) return;
        cr.push_group ();
        cr.scale (s, s);
        bool drawn = source.draw (cr, page, w, h);
        if (drawn && choices.printer != null && choices.grey) {
            // as a printer without colours has it
            cr.set_operator (Cairo.Operator.HSL_COLOR);
            cr.set_source_rgb (0.5, 0.5, 0.5);
            cr.paint ();
            cr.set_operator (Cairo.Operator.DEST_OVER);
            cr.set_source_rgb (1, 1, 1);
            cr.paint ();
        }
        cr.pop_group_to_source ();
        cr.paint ();
        if (!drawn) {
            var l = sheet.create_pango_layout (pages < 0 ? "This can't be shown here, but it can be printed." : "Getting the page ready…");
            l.set_width ((int) (w * s * 0.7 * Pango.SCALE));
            l.set_wrap (Pango.WrapMode.WORD_CHAR);
            l.set_alignment (Pango.Alignment.CENTER);
            int lw, lh;
            l.get_pixel_size (out lw, out lh);
            cr.set_source_rgb (0.35, 0.35, 0.37);
            cr.move_to (w * s * 0.15, (h * s - lh) / 2);
            Pango.cairo_show_layout (cr, l);
        }
    }

    private void show_page () {
        // of the pages that will be printed, only
        var some = PageRanges.pages (choices.ranges, int.max (pages, 0));
        int at = 0;
        for (int i = 0; i < some.length; i++) if (some[i] <= page) at = i;
        if (some.length > 0) {
            // a step off a chosen page goes to the next that's chosen
            if (page != some[at]) at = shown >= 0 && page > shown ? int.min (at + 1, some.length - 1) : at;
            page = some[at];
        }
        shown = page;
        turner.visible = pages > 0;
        where.label = "Page %d of %d".printf (page + 1, int.max (pages, 1));
        sheet.update_property (Gtk.AccessibleProperty.LABEL, pages > 0 ? "Preview of page %d of %d".printf (page + 1, pages) : "Preview", -1);
        // (a key that goes grey as it's pressed would let the focus fall)
        if (at == 0 && before.has_focus && some.length > 1) after.grab_focus ();
        if (at == some.length - 1 && after.has_focus && some.length > 1) before.grab_focus ();
        before.sensitive = at > 0;
        after.sensitive = at < some.length - 1;
        sheet.queue_draw ();
    }
    private int shown = -1;

    /// The pages again, on the paper chosen now.
    private async void lay () {
        if (source == null) { refresh (); return; }
        if (laying != null) laying.cancel ();
        var stop = laying = new Cancellable ();
        refresh ();
        double w = choices.landscape ? choices.paper.points_high : choices.paper.points_wide;
        double h = choices.landscape ? choices.paper.points_wide : choices.paper.points_high;
        int n = -1;
        string? trouble = null;
        try { n = yield source.lay (w, h, stop); } catch (Error e) { trouble = e.message; }
        if (done || laying != stop) return;       // the paper was changed again meanwhile
        laying = null;
        pages = n;
        read_pages ();
        show_page ();
        refresh ();
        if (trouble != null) { go.sensitive = false; sum.label = trouble; }
    }

    private void read_pages () {
        wrong = null;
        // a file's pages are picked out by the printer; as a PDF it's kept whole
        try { choices.ranges = PageRanges.read (which.text, pages); }
        catch (ConvertError e) { wrong = e.message; choices.ranges = {}; }
        say (which_note, wrong ?? "");
        if (wrong != null) which_note.add_css_class ("print-wrong"); else which_note.remove_css_class ("print-wrong");
        which.update_state (Gtk.AccessibleState.INVALID, wrong != null ? Gtk.AccessibleInvalidState.TRUE : Gtk.AccessibleInvalidState.FALSE, -1);
        if (source != null && pages > 0) show_page ();
    }

    // ── the printers ──

    private async void load () {
        asking = true;
        filling = true;
        printer_menu.model = list ({ "Looking for printers…" });
        printer_menu.sensitive = false;
        filling = false;
        fill_papers ();
        lay.begin ();
        var found = yield system.printers ();
        if (done) return;
        printers = found;
        string[] words = {};
        int pick = -1, usual = -1;
        var last = memory.last ();
        for (int i = 0; i < printers.length; i++) {
            words += printers[i].label;
            if (printers[i].name == last) pick = i;
            if (printers[i].preferred) usual = i;
        }
        words += "Save as PDF";
        if (pick < 0) pick = last == PrintMemory.PDF || printers.length == 0 ? printers.length : int.max (usual, 0);
        filling = true;
        printer_menu.model = list (words);
        printer_menu.selected = pick;
        printer_menu.sensitive = true;
        filling = false;
        yield take_printer ();
        if (!done && (get_focus () == null || get_focus ().is_ancestor (which)) && which.text == "") go.grab_focus ();
    }

    private async void take_printer () {
        uint at = printer_menu.selected;
        var p = at < printers.length ? printers[at] : null;
        choices.printer = p;
        if (p != null && p.options == null) {
            asking = true;
            say (printer_note, "Asking what it can do…");
            refresh ();
            yield system.ask (p);
            if (done || choices.printer != p) return;
        }
        asking = false;
        if (p == null) say (printer_note, printers.length == 0 ? "There are no printers yet. Add one in Settings, or keep it as a PDF." : "");
        else say (printer_note, p.state () + (p.place != "" ? " · " + p.place : ""));
        settings_key.visible = p == null && printers.length == 0 && Environment.find_program_in_path ("crimson-settings") != null;
        var name = p == null ? PrintMemory.PDF : p.name;
        // what the last one had chosen isn't carried over: this one's own ways are
        var o = p == null ? null : p.duplex ();
        var kept = memory.kept (name, "Sides");
        int sides = kept != null ? int.parse (kept) : o == null || o.preset == "None" ? 0 : o.preset == "DuplexTumble" ? 2 : 1;
        sides_menu.selected = o != null ? sides.clamp (0, 2) : 0;
        string key = "", grey = "", colour;
        bool both = p != null && p.colours (out key, out grey, out colour);
        kept = memory.kept (name, "Grey");
        (both && (kept != null ? kept == "true" : p.option ({ key }).preset == grey) ? in_grey : in_colour).active = true;
        fill_more ();
        fill_papers ();
        yield lay ();
    }

    private void fill_papers () {
        papers = choices.printer == null ? Paper.usual () : choices.printer.papers ();
        var name = choices.printer == null ? PrintMemory.PDF : choices.printer.name;
        // the document's own, then the one used here last, then the printer's, then the country's
        Paper?[] tries = { wanted, Paper.named (memory.kept (name, "Paper") ?? ""), choices.printer == null ? null : choices.printer.preset_paper (), usual_paper () };
        int pick = -1;
        foreach (var t in tries) {
            if (t == null || pick >= 0) continue;
            for (int i = 0; i < papers.length; i++) if (papers[i].name == t.name) pick = i;
        }
        string[] words = {};
        foreach (var p in papers) words += p.label;
        filling = true;
        paper_menu.model = list (words);
        paper_menu.selected = int.max (pick, 0);
        filling = false;
        choices.paper = papers[int.max (pick, 0)];
    }

    private static string more_label (string key) {
        switch (key) {
        case "InputSlot": return "Paper from";
        case "MediaType": return "Kind of paper";
        case "cupsPrintQuality": return "Quality";
        case "Resolution": return "Resolution";
        case "OutputBin": return "Paper to";
        case "StapleLocation": return "Staple";
        default: return key;
        }
    }

    private void fill_more () {
        Gtk.Widget? w;
        while ((w = more_rows.get_first_child ()) != null) more_rows.remove (w);
        choices.more.remove_all ();
        if (choices.printer == null) return;
        foreach (var o in choices.printer.more ()) {
            var option = o;
            var d = menu ();
            string[] words = {};
            uint pick = 0;
            for (int i = 0; i < o.choices.length; i++) { words += PrinterOption.in_words (o.choices[i]); if (o.choices[i] == o.preset) pick = i; }
            d.model = list (words);
            d.selected = pick;
            d.notify["selected"].connect (() => { choices.more[option.key] = option.choices[d.selected]; });
            more_rows.append (row (more_label (o.key), d));
        }
    }

    private void open_settings () {
        try { new Subprocess (SubprocessFlags.NONE, "crimson-settings", "crimson-settings:Printers"); }
        catch (Error e) { tell.begin (this, "Settings didn't open", e.message); }
        finish (null);
    }

    // ── the answer ──

    private void refresh () {
        bool pdf = choices.printer == null;
        choices.copies = pdf ? 1 : (int) copies.value;
        choices.collate = collate.active;
        choices.reverse = !pdf && reverse.active;
        choices.per_sheet = pdf ? 1 : int.parse (((Gtk.StringObject) per_sheet.selected_item).string);
        choices.sides = !pdf && choices.printer.options != null && choices.printer.duplex () != null ? (Sides) sides_menu.selected : Sides.ONE;
        string a, b, c;
        bool inks = !pdf && choices.printer.colours (out a, out b, out c);
        choices.grey = inks && in_grey.active;
        copies_row.visible = more.visible = !pdf;
        inside.visible = !pdf && more.active;
        more.update_state (Gtk.AccessibleState.EXPANDED, more.active ? 1 : 0, -1);
        collate.visible = choices.copies > 1 && pages != 1;
        sides_row.visible = !pdf && choices.printer.duplex () != null;
        colour_row.visible = inks;
        // a file can only be kept whole
        bool all = pdf && source != null && source.whole;
        which_row.visible = !all;
        if (all) choices.ranges = {};

        var says = working ? (pdf ? "Saving…" : "Printing…") : pdf ? (source == null ? "Choose a place…" : "Save…") : accept != "" ? accept : "Print";
        if (says != go_says) {
            go.label = go_says = says;
            dress_key (go);
        }
        go.sensitive = !working && !asking && laying == null && pages != 0 && (wrong == null || all);
        if (laying != null || pages <= 0) { sum.label = laying != null ? "Laying out the pages…" : pages == 0 ? "There's nothing to print." : ""; return; }
        int n = PageRanges.count (choices.ranges, pages), sheets = choices.sheets (n);
        sum.label = n == 1 ? "1 page" : "%d pages".printf (n);
        if (choices.copies > 1) sum.label += " · %d copies".printf (choices.copies);
        if (!pdf) sum.label += sheets == 1 ? " · 1 sheet of paper" : " · %d sheets of paper".printf (sheets);
    }

    private void place (string name, owned Placed done) {
        if (ask_place != null) { ask_place (name, (owned) done); return; }
        var d = new Gtk.FileDialog ();
        d.title = "Save as PDF";
        d.initial_name = name;
        d.save.begin (this, null, (o, r) => {
            string? path = null;
            try {
                var f = d.save.end (r);
                path = f.get_path ();
                if (path == null) tell.begin (this, "That place isn't on this computer", "Save it here first, then copy it there.");
            } catch (Error e) { if (!(e is Gtk.DialogError.DISMISSED)) tell.begin (this, "A place couldn't be chosen", e.message); }
            done (path);
        });
    }

    private async void act () {
        if (!go.sensitive) return;
        refresh ();
        working = true;
        refresh ();
        if (choices.printer == null) {
            var name = (doc != "" ? doc : "Document").replace ("/", "-");
            choices.file = null;
            place (name.has_suffix (".pdf") ? name : name + ".pdf", (p) => { choices.file = p; Idle.add (act.callback); });
            yield;
            if (done) return;
            if (choices.file == null) { working = false; refresh (); return; }
        }
        if (source != null) {
            // nothing is changed under it while it's made
            child.sensitive = false;
            string? trouble = null;
            try { yield print_now (system, source, choices, pages); } catch (Error e) { trouble = e.message; }
            if (done) return;
            child.sensitive = true;
            working = false;
            if (trouble != null) {
                refresh ();
                yield tell (this, choices.printer == null ? "The PDF wasn't saved" : "It couldn't be printed", trouble);
                return;
            }
        }
        memory.keep (choices);
        finish (choices);
    }
}

/// Asks how, and prints. True once it's on its way to the printer, or kept.
public async bool print_pages (Gtk.Window? parent, PrintSource source) {
    var w = new PrintWindow (source, source.title);
    w.transient_for = parent;
    bool printed = false;
    w.answered.connect ((c) => { printed = c != null; Idle.add (print_pages.callback); });
    last_ask = w;
    w.present ();
    yield;
    if (last_ask == w) last_ask = null;
    return printed;
}

}
