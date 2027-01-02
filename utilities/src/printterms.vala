// SPDX-License-Identifier: GPL-3.0-or-later
// The print portal's words for what's chosen in the prompt: GTK's print settings (all of them strings) and page setup.
namespace Utility.PrintTerms {

private string? text (HashTable<string, Variant> from, string key) {
    var v = from[key];
    return v != null && v.is_of_type (VariantType.STRING) ? v.get_string () : null;
}

/// Tells the prompt what a program would like to begin with.
public void suggest (Crimson.PrintWindow w, HashTable<string, Variant> settings, HashTable<string, Variant> page_setup) {
    Crimson.Core.Paper? paper;
    bool sideways;
    int copies;
    int[] ranges;
    read (settings, page_setup, out paper, out sideways, out copies, out ranges);
    w.suggest (paper, sideways, copies, ranges);
}

public void read (HashTable<string, Variant> settings, HashTable<string, Variant> page_setup,
                  out Crimson.Core.Paper? paper, out bool sideways, out int copies, out int[] ranges) {
    var name = text (page_setup, "Name");
    var ppd = text (page_setup, "PPDName");
    var format = text (settings, "paper-format");
    paper = name != null ? Crimson.Core.Paper.named (name) : null;
    if (paper == null && ppd != null) paper = Crimson.Core.Paper.from_choice (ppd);
    if (paper == null && format != null) paper = Crimson.Core.Paper.named (format);
    var turned = text (settings, "orientation") ?? text (page_setup, "Orientation") ?? "";
    sideways = turned.has_suffix ("landscape");
    copies = int.parse (text (settings, "n-copies") ?? "1").clamp (1, 999);
    ranges = {};
    if (text (settings, "print-pages") == "ranges") {
        // "0-2,4", from 0
        int[] pairs = {};
        foreach (var part in (text (settings, "page-ranges") ?? "").split (",")) {
            int a = 0, b = 0;
            int n = part.scanf ("%d-%d", out a, out b);
            if (n < 1 || a < 0 || a > 99999 || (n == 2 && (b < a || b > 99999))) return;
            pairs += a + 1;
            pairs += (n == 2 ? b : a) + 1;
        }
        ranges = pairs;
    }
}

/// The settings to hand back. A program that prints through the portal does the copies, the pages on a sheet and their order
/// itself when they're in here, and the printer would do them again, so they stay with us. The pages it's to make are its own.
public Variant settings (Crimson.Core.PrintChoices c, HashTable<string, Variant> asked) {
    var d = new VariantDict ();
    asked.foreach ((k, v) => { if (v.is_of_type (VariantType.STRING)) d.insert_value (k, v); });
    foreach (var gone in new string[] { "output-uri", "output-basename", "scale", "page-set", "number-up-layout" }) d.remove (gone);
    string[] set = {
        "printer", c.printer == null ? "Save as PDF" : c.printer.name,
        "n-copies", "1", "collate", "true", "reverse", "false", "number-up", "1",
        "print-pages", c.ranges.length > 0 ? "ranges" : "all",
        "page-ranges", Crimson.Core.PageRanges.write (c.ranges, 0),
        "orientation", c.landscape ? "landscape" : "portrait",
        "paper-format", c.paper.name, "paper-width", measure (c.paper.width), "paper-height", measure (c.paper.height),
        "use-color", (!c.grey).to_string (),
        "duplex", c.sides == Crimson.Core.Sides.ONE ? "simplex" : c.sides == Crimson.Core.Sides.LONG_EDGE ? "horizontal" : "vertical",
        "output-file-format", "pdf"
    };
    for (int i = 0; i < set.length; i += 2) d.insert_value (set[i], set[i + 1]);
    if (c.ranges.length == 0) d.remove ("page-ranges");
    return d.end ();
}

private string measure (double mm) {
    var buffer = new char[double.DTOSTR_BUF_SIZE];
    return mm.to_str (buffer);
}

/// The paper, with the margins the program asked for.
public Variant page_setup (Crimson.Core.PrintChoices c, HashTable<string, Variant> asked) {
    var d = new VariantDict ();
    d.insert_value ("Name", c.paper.name);
    d.insert_value ("DisplayName", c.paper.label);
    d.insert_value ("Width", c.paper.width);
    d.insert_value ("Height", c.paper.height);
    foreach (var m in new string[] { "MarginTop", "MarginBottom", "MarginLeft", "MarginRight" }) {
        var v = asked[m];
        d.insert_value (m, v != null && v.is_of_type (VariantType.DOUBLE) ? v : new Variant.double (6.35));
    }
    d.insert_value ("Orientation", c.landscape ? "landscape" : "portrait");
    return d.end ();
}

}
