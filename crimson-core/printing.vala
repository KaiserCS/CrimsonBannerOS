// SPDX-License-Identifier: GPL-3.0-or-later
// Printers and printing: sheets of paper, which pages, what each printer can do, and what's waiting. CUPS does the work,
// through its own tools.
namespace Crimson.Core {

public errordomain PrintError {
    /// CUPS's tools aren't there.
    NOT_INSTALLED,
    NOT_RUNNING,
    TIMED_OUT,
    /// The message is the printer system's own reason: for the person at the screen, never a log.
    FAILED
}

/// A size of paper, in millimetres, upright.
public class Paper : Object {
    public string name { get; construct; }         // the standard's name (PWG 5101.1), as GTK and the portal use it
    public string label { get; construct; }
    public string choice { get; construct; }       // the printer driver's word for it
    public double width { get; construct; }
    public double height { get; construct; }

    public Paper (string name, string label, string choice, double width, double height) {
        Object (name: name, label: label, choice: choice, width: width, height: height);
    }

    public double points_wide { get { return width * 72 / 25.4; } }
    public double points_high { get { return height * 72 / 25.4; } }

    private static Paper[] known () {
        return {
            new Paper ("iso_a4", "A4", "A4", 210, 297),
            new Paper ("na_letter", "Letter", "Letter", 215.9, 279.4),
            new Paper ("iso_a3", "A3", "A3", 297, 420),
            new Paper ("iso_a5", "A5", "A5", 148, 210),
            new Paper ("iso_a6", "A6", "A6", 105, 148),
            new Paper ("jis_b5", "B5 (JIS)", "B5", 182, 257),
            new Paper ("iso_b5", "B5 (ISO)", "ISOB5", 176, 250),
            new Paper ("na_legal", "Legal", "Legal", 215.9, 355.6),
            new Paper ("na_ledger", "Tabloid", "Tabloid", 279.4, 431.8),
            new Paper ("na_executive", "Executive", "Executive", 184.15, 266.7),
            new Paper ("na_invoice", "Statement", "Statement", 139.7, 215.9),
            new Paper ("iso_dl", "Envelope DL", "EnvDL", 110, 220),
            new Paper ("iso_c5", "Envelope C5", "EnvC5", 162, 229),
            new Paper ("iso_c6", "Envelope C6", "EnvC6", 114, 162),
            new Paper ("na_number-10", "Envelope no. 10", "Env10", 104.775, 241.3),
            new Paper ("na_monarch", "Envelope Monarch", "EnvMonarch", 98.425, 190.5)
        };
    }

    /// The sizes offered where there's no printer to ask.
    public static Paper[] usual () {
        Paper[] some = {};
        foreach (var p in known ()) if (p.name in new string[] { "iso_a4", "na_letter", "iso_a3", "iso_a5", "na_legal", "na_ledger" }) some += p;
        return some;
    }

    /// By the standard's name, with or without its measures ("iso_a4_210x297mm").
    public static Paper? named (string name) {
        foreach (var p in known ()) if (name == p.name || name.has_prefix (p.name + "_")) return p;
        return null;
    }

    /// By a driver's word: "A4", or a size in points ("w288h432"). Null for one we can't measure, or without margins.
    public static Paper? from_choice (string choice) {
        foreach (var p in known ()) if (choice == p.choice) return p;
        int w = 0, h = 0, end = 0;
        if (choice.scanf ("w%dh%d%n", out w, out h, out end) >= 2 && end == choice.length && w >= 36 && h >= 36 && w <= 14400 && h <= 14400) {
            double mw = w * 25.4 / 72, mh = h * 25.4 / 72;
            return new Paper ("custom_" + choice, "%.0f × %.0f mm".printf (mw, mh), choice, mw, mh);
        }
        return null;
    }
}

/// One of a printer's own settings, from "PageSize/Media Size: Letter *A4".
public class PrinterOption : Object {
    public string key = "";
    public string label = "";
    public string[] choices = {};
    public string preset = "";

    public bool has (string choice) { return choice in choices; }

    /// What `lpoptions -l` says.
    public static GenericArray<PrinterOption> read (string text) {
        var all = new GenericArray<PrinterOption> ();
        foreach (var line in text.split ("\n")) {
            int slash = line.index_of ("/"), colon = line.last_index_of (": ");
            if (slash < 1 || colon < slash) continue;
            var o = new PrinterOption ();
            o.key = line.substring (0, slash);
            o.label = line.substring (slash + 1, colon - slash - 1);
            string[] choices = {};
            foreach (var c in line.substring (colon + 2).split (" ")) {
                if (c == "") continue;
                if (c.has_prefix ("*")) { c = c.substring (1); o.preset = c; }
                choices += c;
            }
            o.choices = choices;
            if (o.choices.length > 0) all.add (o);
        }
        return all;
    }

    /// A driver's word as people would write it: "DuplexNoTumble" is "Duplex No Tumble", "Tray1" is "Tray 1".
    public static string in_words (string choice) {
        var s = new StringBuilder ();
        unichar c, before = 0;
        int i = 0;
        var text = choice.replace ("_", " ").replace ("-", " ");
        while (text.get_next_char (ref i, out c)) {
            if (before != 0 && ((c.isupper () && before.islower ()) || (c.isdigit () && before.islower ()))) s.append_c (' ');
            s.append_unichar (c);
            before = c;
        }
        return s.str;
    }
}

public class Printer : Object {
    public string name = "";
    public string label = "";          // the words it was set up with
    public string place = "";
    public bool preferred;             // the computer's default
    public bool paused;
    public bool busy;
    public GenericArray<PrinterOption>? options;       // null until it's been asked

    /// The printers in what `lpstat -l -p` and `lpstat -e` say.
    public static GenericArray<Printer> read (string told, string names, string preferred) {
        var all = new GenericArray<Printer> ();
        Printer? p = null;
        foreach (var line in told.split ("\n")) {
            if (line.has_prefix ("printer ")) {
                var words = line.split (" ", 3);
                if (words.length < 3) { p = null; continue; }
                p = new Printer ();
                p.name = p.label = words[1];
                p.paused = words[2].has_prefix ("disabled");
                p.busy = words[2].has_prefix ("now printing");
                all.add (p);
            } else if (p != null && line.has_prefix ("\tDescription: ")) {
                var d = line.substring (14).strip ();
                if (d != "") p.label = d;
            } else if (p != null && line.has_prefix ("\tLocation: ")) p.place = line.substring (11).strip ();
        }
        // printers found on the network, which CUPS sets up as they're used
        foreach (var line in names.split ("\n")) {
            var name = line.strip ();
            if (name == "" || name.contains (" ")) continue;
            bool there = false;
            for (int i = 0; i < all.length; i++) if (all[i].name == name) there = true;
            if (there) continue;
            p = new Printer ();
            p.name = name;
            p.label = name.replace ("_", " ");
            all.add (p);
        }
        for (int i = 0; i < all.length; i++) all[i].preferred = all[i].name == preferred;
        return all;
    }

    /// The name in `lpstat -d`'s answer, or "".
    public static string read_preferred (string told) {
        const string START = "system default destination: ";
        foreach (var line in told.split ("\n")) if (line.has_prefix (START)) return line.substring (START.length).strip ();
        return "";
    }

    public PrinterOption? option (string[] keys) {
        if (options != null)
            foreach (var k in keys) for (int i = 0; i < options.length; i++) if (options[i].key == k) return options[i];
        return null;
    }

    public PrinterOption? duplex () {
        var o = option ({ "Duplex", "JCLDuplex", "EFDuplex", "KD03Duplex" });
        return o != null && o.has ("DuplexNoTumble") ? o : null;
    }

    private const string[] GREYS = { "gray", "grayscale", "kgray", "black", "blackandwhite", "mono", "monochrome", "fastgray", "devicegray" };

    /// The driver's words for black and white, and for colour. False where there's nothing to choose between.
    public bool colours (out string key, out string grey, out string colour) {
        key = grey = colour = "";
        var o = option ({ "ColorModel", "ColorMode", "HPColorMode", "print-color-mode" });
        if (o == null) return false;
        key = o.key;
        foreach (var c in o.choices) {
            if (c.down () in GREYS) { if (grey == "") grey = c; }
            else if (colour == "" || c == o.preset) colour = c;
        }
        return grey != "" && colour != "";
    }

    public Paper[] papers () {
        Paper[] list = {};
        var o = option ({ "PageSize", "media" });
        if (o != null) foreach (var c in o.choices) { var p = Paper.from_choice (c); if (p != null) list += p; }
        return list.length > 0 ? list : Paper.usual ();
    }

    public Paper? preset_paper () {
        var o = option ({ "PageSize", "media" });
        return o == null ? null : Paper.from_choice (o.preset);
    }

    /// The printer's other settings worth showing.
    public PrinterOption[] more () {
        PrinterOption[] list = {};
        foreach (var k in new string[] { "InputSlot", "MediaType", "cupsPrintQuality", "Resolution", "OutputBin", "StapleLocation" }) {
            var o = option ({ k });
            if (o == null || o.choices.length < 2 || (k == "Resolution" && option ({ "cupsPrintQuality" }) != null)) continue;
            list += o;
        }
        return list;
    }
}

/// Which pages: "1-3, 5". Pages count from 1.
namespace PageRanges {
    /// The pages as pairs, first and last, in order and without overlaps. `total` is below 0 where it isn't known. Nothing
    /// written is every page: no pairs. Throws what's wrong with it, to be shown.
    public int[] read (string text, int total) throws ConvertError {
        int[] pairs = {};
        foreach (var piece in text.replace ("–", "-").replace (";", ",").split (",")) {
            var part = piece.replace (" ", "");
            if (part == "") continue;
            int first, last;
            var ends = part.split ("-");
            if (ends.length > 2) throw new ConvertError.FAILED ("Write pages like 1-3, 5");
            first = ends[0] == "" && ends.length == 2 && ends[1] != "" ? 1 : number (ends[0]);
            if (ends.length == 1) last = first;
            else if (ends[1] == "") {
                if (total < 0) throw new ConvertError.FAILED ("Write the last page too, like 3-8");
                last = total;
            } else last = number (ends[1]);
            if (total >= 0 && first > total) throw new ConvertError.FAILED (total == 1 ? "There is only one page" : "There are only %d pages".printf (total));
            if (last < first) throw new ConvertError.FAILED ("Write the lower page first, like 1-3");
            if (total >= 0) last = int.min (last, total);
            pairs += first;
            pairs += last;
        }
        // in order (a printer takes them no other way), and joined where they meet
        for (int i = 2; i < pairs.length; i += 2)
            for (int k = i; k > 0 && pairs[k] < pairs[k - 2]; k -= 2) {
                int a = pairs[k], b = pairs[k + 1];
                pairs[k] = pairs[k - 2]; pairs[k + 1] = pairs[k - 1];
                pairs[k - 2] = a; pairs[k - 1] = b;
            }
        int[] joined = {};
        for (int i = 0; i < pairs.length; i += 2) {
            int n = joined.length;
            if (n > 0 && pairs[i] <= joined[n - 1] + 1) joined[n - 1] = int.max (joined[n - 1], pairs[i + 1]);
            else { joined += pairs[i]; joined += pairs[i + 1]; }
        }
        return joined;
    }

    private int number (string s) throws ConvertError {
        int n = 0;
        if (s.length > 6 || !int.try_parse (s, out n) || n < 1 || s.has_prefix ("+")) throw new ConvertError.FAILED ("Write pages like 1-3, 5");
        return n;
    }

    /// "1-3,5", counting from `base`: 1 for CUPS, 0 for GTK's settings.
    public string write (int[] pairs, int from = 1) {
        string[] parts = {};
        for (int i = 0; i + 1 < pairs.length; i += 2) {
            int a = pairs[i] - 1 + from, b = pairs[i + 1] - 1 + from;
            parts += a == b ? a.to_string () : "%d-%d".printf (a, b);
        }
        return string.joinv (",", parts);
    }

    public int count (int[] pairs, int total) {
        if (pairs.length == 0) return total;
        int n = 0;
        for (int i = 0; i + 1 < pairs.length; i += 2) n += pairs[i + 1] - pairs[i] + 1;
        return n;
    }

    /// The pages themselves, from 0.
    public int[] pages (int[] pairs, int total) {
        int[] all = {};
        if (pairs.length == 0) for (int i = 0; i < total; i++) all += i;
        for (int i = 0; i + 1 < pairs.length; i += 2) for (int p = pairs[i]; p <= pairs[i + 1]; p++) all += p - 1;
        return all;
    }
}

public enum Sides { ONE, LONG_EDGE, SHORT_EDGE }

/// What was chosen in the prompt.
public class PrintChoices : Object {
    public Printer? printer;               // null: a PDF
    public string? file;                   // the PDF's place
    public Paper paper;
    public bool landscape;
    public int copies = 1;
    public bool collate = true;
    public int[] ranges = {};              // none: every page
    public Sides sides = Sides.ONE;
    public bool grey;
    public int per_sheet = 1;
    public bool reverse;
    public HashTable<string, string> more = new HashTable<string, string> (str_hash, str_equal);

    /// How many sheets of paper `pages` pages take.
    public int sheets (int pages) {
        int faces = (pages + per_sheet - 1) / per_sheet;
        return (sides == Sides.ONE ? faces : (faces + 1) / 2) * copies;
    }

    /// `lp` and all it's told. `whole`: the file has every page, so the printer picks out the chosen ones.
    public string[] command (string lp, string title, string path, bool whole) {
        string[] a = { lp, "-d", printer.name, "-n", copies.to_string (), "-t", title != "" ? title : "Document" };
        string[] o = {};
        if (copies > 1) o += "collate=" + collate.to_string ();
        // the driver's own word where it has one
        var size = printer.option ({ "PageSize", "media" });
        if (size != null && size.has (paper.choice)) o += "%s=%s".printf (size.key, paper.choice);
        else o += "media=" + (paper.name.has_prefix ("custom_") ? "Custom.%.0fx%.0fmm".printf (paper.width, paper.height) : paper.choice);
        var duplex = printer.duplex ();
        if (duplex != null)
            o += "%s=%s".printf (duplex.key, sides == Sides.LONG_EDGE ? "DuplexNoTumble" : sides == Sides.SHORT_EDGE && duplex.has ("DuplexTumble") ? "DuplexTumble" : duplex.has ("None") ? "None" : duplex.preset);
        string key, black, colour;
        if (printer.colours (out key, out black, out colour)) o += "%s=%s".printf (key, grey ? black : colour);
        if (per_sheet > 1) o += "number-up=%d".printf (per_sheet);
        if (reverse) o += "outputorder=reverse";
        if (whole && ranges.length > 0) o += "page-ranges=" + PageRanges.write (ranges);
        foreach (var m in printer.more ()) {
            var c = more.lookup (m.key);
            if (c != null && m.has (c) && c != m.preset) o += "%s=%s".printf (m.key, c);
        }
        foreach (var one in o) { a += "-o"; a += one; }
        a += path;
        return a;
    }
}

/// The last printer used, and each one's paper, sides and colour. Never what was printed.
public class PrintMemory : Object {
    public const string PDF = "(PDF)";
    private string path;
    private KeyFile keys = new KeyFile ();

    public PrintMemory (string path) {
        this.path = path;
        try { keys.load_from_file (path, KeyFileFlags.NONE); } catch (Error e) { }        // none yet
    }

    /// The last printer's name, PDF, or null.
    public string? last () { return kept ("Print", "Printer"); }

    public string? kept (string printer, string key) {
        try { return keys.get_string (group (printer), key); } catch (KeyFileError e) { return null; }
    }

    private static string group (string printer) { return printer.replace ("[", "(").replace ("]", ")"); }

    public void keep (PrintChoices c) {
        var name = c.printer == null ? PDF : c.printer.name;
        keys.set_string ("Print", "Printer", name);
        keys.set_string (group (name), "Paper", c.paper.name);
        if (c.printer != null) {
            keys.set_string (group (name), "Sides", ((int) c.sides).to_string ());
            keys.set_string (group (name), "Grey", c.grey.to_string ());
        }
        DirUtils.create_with_parents (Path.get_dirname (path), 0700);
        try { keys.save_to_file (path); } catch (Error e) { warning ("print: %s", e.message); }
    }
}

/// Something waiting to be printed.
public class PrintJob : Object {
    public string id = "";
    public string printer = "";        // its name
    public string person = "";
    public uint64 size;

    /// What `lpstat -o` says: "Office-12   comrade   12288   Mon Dec 29 …", one to a line.
    public static PrintJob[] read (string told) {
        PrintJob[] all = {};
        foreach (var line in told.split ("\n")) {
            string[] words = {};
            foreach (var word in line.split (" ")) if (word != "") words += word;
            int dash = words.length < 3 ? -1 : words[0].last_index_of ("-");
            if (dash < 1) continue;
            var job = new PrintJob ();
            job.id = words[0];
            job.printer = words[0].substring (0, dash);
            job.person = words[1];
            job.size = uint64.parse (words[2]);
            all += job;
        }
        return all;
    }
}

/// The computer's printers. (A sample has its own.)
public class Printing : Object {
    private const string[] TEST_PAGES = { "/usr/share/cups/data/testprint", "/usr/share/cups/data/default-testpage.pdf" };

    /// Runs one of CUPS's tools in plain English, whatever the person's language: its words are read here.
    private async string run (string[] argv, uint seconds) throws PrintError {
        CommandResult result;
        try { result = yield run_command (argv, seconds * 1000, CommandFlags.C_LOCALE); }
        catch (SpawnError e) { throw new PrintError.NOT_INSTALLED ("CUPS isn't installed"); }
        catch (IOError.TIMED_OUT e) { throw new PrintError.TIMED_OUT ("The printer system didn't answer"); }
        catch (Error e) { throw new PrintError.FAILED ("The printer system's answer can't be read"); }
        if (result.exit_code == 0) return result.output;
        var why = result.diagnostics.strip ();
        int colon = why.index_of (": ");
        if (colon > 0 && colon < 12) why = why.substring (colon + 2);          // "lp: "
        if (why.has_suffix (".")) why = why.substring (0, why.length - 1);     // the programs end the sentence
        if (why.contains ("Scheduler is not running") || why.contains ("Unable to connect to server") || why.contains ("scheduler not responding"))
            throw new PrintError.NOT_RUNNING ("CUPS isn't running");
        // what it calls having no printers
        if (why.has_prefix ("No destinations added")) return "";
        throw new PrintError.FAILED ("%s", why != "" ? why : "The printer system didn't say why");
    }

    /// The printers set up here, then the ones found on the network, which CUPS sets up as they're used.
    public virtual async GenericArray<Printer> printers () throws PrintError {
        var told = yield run ({ "lpstat", "-l", "-p" }, 10);
        string names = "", preferred = "";
        // without these there are still printers to show
        try { names = yield run ({ "lpstat", "-e" }, 10); } catch (PrintError e) { }
        try { preferred = Printer.read_preferred (yield run ({ "lpstat", "-d" }, 10)); } catch (PrintError e) { }
        return Printer.read (told, names, preferred);
    }

    /// Asks a printer for its settings (one found on the network can take a while). It has none when it doesn't say.
    public virtual async void ask (Printer p) {
        var got = new GenericArray<PrinterOption> ();
        try { got = PrinterOption.read (yield run ({ "lpoptions", "-p", p.name, "-l" }, 20)); } catch (PrintError e) { }
        p.options = got;
    }

    /// Prints a PDF. CUPS has its own copy once this is done.
    public virtual async void send (PrintChoices c, string title, string path, bool whole) throws PrintError {
        yield run (c.command ("lp", title, path, whole), 60);
    }

    public async void send_test_page (Printer p) throws PrintError {
        foreach (var page in TEST_PAGES) if (FileUtils.test (page, FileTest.EXISTS)) {
            yield run ({ "lp", "-d", p.name, page }, 60);
            return;
        }
        throw new PrintError.FAILED ("CUPS's test page isn't installed");
    }

    /// Makes it the one that's chosen to begin with, for this person.
    public async void prefer (Printer p) throws PrintError { yield run ({ "lpoptions", "-d", p.name }, 20); }

    public async PrintJob[] jobs () throws PrintError { return PrintJob.read (yield run ({ "lpstat", "-o" }, 10)); }

    public async void cancel (PrintJob job) throws PrintError { yield run ({ "cancel", job.id }, 20); }
}

}
