// SPDX-License-Identifier: GPL-3.0-or-later
// What CUPS's tools say (as CUPS 2.4 says it), which pages, what lp is told, and what goes wrong. Run through printing.sh,
// whose stand-in tools this speaks to.
using Crimson.Core;

const string TOLD = "printer Colour is idle.  enabled since Fri Dec 25 21:41:15 2026\n\tForm mounted:\n\tDescription: Library colour printer\n\tAlerts: none\n\tLocation: \n\tConnection: direct\n" +
    "printer Office_printer now printing Office_printer-3.  enabled since Fri Dec 25 21:41:15 2026\n\tDescription: Büro\n\tLocation: The hall\n" +
    "printer Stopped disabled since Fri Dec 25 21:41:16 2026 -\n\treason unknown\n\tDescription: \n";
const string LASER = "PageSize/Media Size: *Letter Legal A3 A4 w288h432 A4.Borderless Custom.WIDTHxHEIGHT\nResolution/Resolution: 150dpi *300dpi 600dpi\n" +
    "InputSlot/Media Source: *Default Tray1 Manual\nDuplex/2-Sided Printing: *None DuplexNoTumble DuplexTumble\nOption1/Duplexer: *False True\n";
const string INKJET = "PageSize/Media Size: Letter *A4\nColorModel/Color Mode: Gray *RGB CMYK\nMediaType/Media Type: *Plain Glossy\ncupsPrintQuality/Quality: Draft *Normal High\nResolution/Resolution: *300dpi 600dpi\n";

string pages (string text, int total) {
    try { return PageRanges.write (PageRanges.read (text, total)); } catch (ConvertError e) { return "! " + e.message; }
}

Printer printer (string options) {
    var p = new Printer ();
    p.name = "P";
    p.options = PrinterOption.read (options);
    return p;
}

string told (PrintChoices c, bool whole = false) { return string.joinv (" ", c.command ("lp", "Minutes", "/tmp/a.pdf", whole)); }

void eq (string? got, string? want) { if (got != want) error ("%s, not %s", got ?? "(null)", want ?? "(null)"); }

/// Everything the stand-in tools were asked since the last time.
string asked () throws Error {
    string text = "";
    var path = Environment.get_variable ("CUPS_TEST") + "/asked";
    if (FileUtils.test (path, FileTest.EXISTS)) FileUtils.get_contents (path, out text);
    FileUtils.remove (path);
    return text;
}

void answer (string how) throws Error { FileUtils.set_contents (Environment.get_variable ("CUPS_TEST") + "/how", how); }

async void with_tools () throws Error {
    var cups = new Printing ();
    answer ("two");
    var all = yield cups.printers ();
    assert (all.length == 3);
    eq (all[0].label, "Büro");
    assert (all[0].preferred && all[0].place == "Saal é" && all[1].paused && all[2].name == "HP_Next_Door");
    yield cups.ask (all[0]);
    assert (all[0].duplex () != null);
    var jobs = yield cups.jobs ();
    assert (jobs.length == 2 && jobs[0].size == 12288);
    eq (jobs[0].id + " " + jobs[0].printer + " " + jobs[0].person, "Front-desk-1 Front-desk comrade");
    asked ();
    yield cups.cancel (jobs[0]);
    yield cups.prefer (all[1]);
    var c = new PrintChoices ();
    c.printer = all[0];
    c.paper = Paper.named ("iso_a4");
    yield cups.send (c, "Büro; $(id) -x", "/tmp/a b.pdf", false);
    eq (asked (), "cancel|Front-desk-1|\nlpoptions|-d|Second|\nlp|-d|Office|-n|1|-t|Büro; $(id) -x|-o|PageSize=A4|-o|Duplex=None|/tmp/a b.pdf|\n");

    // having no printers isn't a failure, and one on the network still shows
    answer ("empty");
    assert ((yield cups.printers ()).length == 1);
    assert ((yield cups.jobs ()).length == 0);
    answer ("stopped");
    try { yield cups.printers (); assert_not_reached (); } catch (PrintError e) { assert (e is PrintError.NOT_RUNNING); }
    try { yield cups.jobs (); assert_not_reached (); } catch (PrintError e) { assert (e is PrintError.NOT_RUNNING); }
    answer ("strike");
    try { yield cups.send (c, "", "/tmp/a.pdf", false); assert_not_reached (); }
    catch (PrintError e) { assert (e is PrintError.FAILED); eq (e.message, "The printer is on strike"); }
    yield cups.ask (all[1]);
    assert (all[1].options.length == 0);
    Environment.set_variable ("PATH", "/nowhere", true);
    try { yield cups.printers (); assert_not_reached (); } catch (PrintError e) { assert (e is PrintError.NOT_INSTALLED); }
}

int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/print/printers", () => {
        var all = Printer.read (TOLD, "Colour\nOffice_printer\nStopped\nHP_Next_Door\n", Printer.read_preferred ("system default destination: Office_printer\n"));
        assert (all.length == 4);
        eq (all[0].label, "Library colour printer");
        assert (!all[0].paused && !all[0].busy && !all[0].preferred && all[0].place == "");
        eq (all[1].label, "Büro");
        assert (all[1].busy && all[1].preferred && all[1].place == "The hall");
        eq (all[2].label, "Stopped");
        assert (all[2].paused);
        eq (all[3].label, "HP Next Door");
        eq (Printer.read_preferred ("no system default destination\n"), "");
        assert (Printer.read ("", "", "").length == 0);
        assert (PrintJob.read ("\nnonsense\nno-size me\n").length == 0);
    });
    Test.add_func ("/print/options", () => {
        var laser = printer (LASER);
        var papers = laser.papers ();
        assert (papers.length == 5);           // not the ones without measures, or without margins
        eq (papers[4].label, "102 × 152 mm");
        eq (laser.preset_paper ().name, "na_letter");
        assert (laser.duplex () != null && laser.more ().length == 2);
        string key, grey, colour;
        assert (!laser.colours (out key, out grey, out colour));
        var inkjet = printer (INKJET);
        assert (inkjet.duplex () == null && inkjet.colours (out key, out grey, out colour));
        eq (key + grey + colour, "ColorModelGrayRGB");
        assert (printer ("ColorModel/Color: color *grayscale\n").colours (out key, out grey, out colour) && grey == "grayscale" && colour == "color");
        assert (inkjet.more ().length == 2);   // the paper and the quality, which says the resolution too
        assert (printer ("lpoptions: Unable to get PPD file\n").papers ().length == Paper.usual ().length);
        eq (PrinterOption.in_words ("Tray1"), "Tray 1");
        eq (PrinterOption.in_words ("LargeCapacity"), "Large Capacity");
        eq (PrinterOption.in_words ("300dpi"), "300dpi");
        eq (Paper.named ("iso_a4_210x297mm").label, "A4");
        assert (Paper.named ("nothing") == null && Paper.from_choice ("w1h1") == null && Paper.from_choice ("w288h432x") == null);
    });
    Test.add_func ("/print/pages", () => {
        eq (pages ("", 9), "");
        eq (pages ("1-3, 5", 9), "1-3,5");
        eq (pages ("5,1–3 , 2-4", 9), "1-5");
        eq (pages ("7-", 9), "7-9");
        eq (pages ("-2", 9), "1-2");
        eq (pages ("8-20", 9), "8-9");
        eq (pages ("2-4", -1), "2-4");
        eq (pages ("2-", -1), "! Write the last page too, like 3-8");
        eq (pages ("12", 9), "! There are only 9 pages");
        eq (pages ("2", 1), "! There is only one page");
        eq (pages ("3-1", 9), "! Write the lower page first, like 1-3");
        foreach (var bad in new string[] { "a", "0", "-", "1-2-3", "1.5", "99999999999", "+1", "--2" }) assert (pages (bad, 9).has_prefix ("! Write pages"));
        assert (PageRanges.count ({}, 9) == 9 && PageRanges.count ({ 1, 3, 5, 5 }, 9) == 4);
        var which = PageRanges.pages ({ 1, 2, 5, 5 }, 9);
        assert (which.length == 3 && which[0] == 0 && which[2] == 4);
        eq (PageRanges.write ({ 1, 3, 5, 5 }, 0), "0-2,4");
    });
    Test.add_func ("/print/lp", () => {
        var c = new PrintChoices ();
        c.printer = printer (LASER);
        c.paper = Paper.named ("iso_a4");
        eq (told (c), "lp -d P -n 1 -t Minutes -o PageSize=A4 -o Duplex=None /tmp/a.pdf");
        c.copies = 3;
        c.sides = Sides.LONG_EDGE;
        c.per_sheet = 2;
        c.reverse = true;
        c.ranges = { 1, 3, 5, 5 };
        c.more["InputSlot"] = "Tray1";
        c.more["MediaType"] = "Glossy";        // the last printer's, which this one hasn't
        eq (told (c, true), "lp -d P -n 3 -t Minutes -o collate=true -o PageSize=A4 -o Duplex=DuplexNoTumble -o number-up=2 -o outputorder=reverse -o page-ranges=1-3,5 -o InputSlot=Tray1 /tmp/a.pdf");
        assert (!told (c).contains ("page-ranges"));
        assert (c.sheets (4) == 3 && c.sheets (5) == 6 && c.sheets (1) == 3);
        var i = new PrintChoices ();
        i.printer = printer (INKJET);
        i.paper = Paper.named ("iso_a3");
        i.grey = true;
        i.sides = Sides.SHORT_EDGE;            // it can't, so it isn't asked to
        eq (told (i), "lp -d P -n 1 -t Minutes -o media=A3 -o ColorModel=Gray /tmp/a.pdf");
        i.grey = false;
        assert (told (i).contains ("ColorModel=RGB"));
    });
    Test.add_func ("/print/memory", () => {
        try {
            var dir = DirUtils.make_tmp ("print-XXXXXX");
            var file = Path.build_filename (dir, "new", "print.ini");
            var m = new PrintMemory (file);
            assert (m.last () == null);
            var c = new PrintChoices ();
            c.printer = printer (LASER);
            c.paper = Paper.named ("iso_a5");
            c.sides = Sides.SHORT_EDGE;
            m.keep (c);
            m = new PrintMemory (file);
            eq (m.last (), "P");
            eq (m.kept ("P", "Paper"), "iso_a5");
            eq (m.kept ("P", "Sides"), "2");
            assert (m.kept ("Q", "Paper") == null);
            c.printer = null;
            m.keep (c);
            eq (new PrintMemory (file).last (), PrintMemory.PDF);
        } catch (Error e) { error ("%s", e.message); }
    });
    Test.add_func ("/print/system", () => {
        var loop = new MainLoop ();
        with_tools.begin ((o, r) => {
            try { with_tools.end (r); } catch (Error e) { error ("%s", e.message); }
            loop.quit ();
        });
        loop.run ();
    });
    return Test.run ();
}
