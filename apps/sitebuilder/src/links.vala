// SPDX-License-Identifier: GPL-3.0-or-later
// Choosing what a link opens: a page of the site, a document from this computer, or an address. Nobody has to know how one is written.
namespace SiteBuilder {

/// What the forms need of the window they're in.
public interface Desk : Gtk.Window {
    public abstract Site site { get; }
    public abstract string folder { get; }
    /// Before a change; `where` as History.before has it.
    public abstract void before (string where = "");
    /// After it. `form`: the form has to be made again too.
    public abstract void changed (bool form = false);
}

/// What an address opens, in words.
public string opens (Site s, string to) {
    if (to == "") return "Nothing yet";
    var p = s.page (to);
    if (p != null) return "The page “%s”".printf (p.front ? "Homepage" : p.title);
    if (Site.page_name (to)) return "A page that was removed";
    if (to.has_prefix ("files/")) return "The document %s".printf (to.substring (6));
    return to;
}

public class LinkChooser : Gtk.Popover {
    public signal void chosen (string to);
    private unowned Desk desk;
    private Gtk.Entry address = new Gtk.Entry ();
    private Gtk.Label wrong = new Gtk.Label ("That isn't an address. One begins with https:// or crimson-site://.");

    public LinkChooser (Desk desk) {
        this.desk = desk;
        wrong.wrap = true;
        wrong.max_width_chars = 34;
        wrong.xalign = 0;
        show.connect (fill);
    }

    private void fill () {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        box.margin_start = box.margin_end = 6;
        box.margin_top = box.margin_bottom = 6;
        box.append (Crimson.kicker ("A page of this site"));
        for (int i = 0; i < desk.site.pages.length; i++) {
            var p = desk.site.pages[i];
            var k = Crimson.nav (p.front ? "Homepage" : p.title);
            k.clicked.connect (() => done (p.file));
            box.append (k);
        }
        box.append (Crimson.kicker ("A document"));
        var paper = Crimson.nav ("Choose from this computer…");
        paper.clicked.connect (() => { popdown (); document.begin (); });
        box.append (paper);
        box.append (Crimson.kicker ("Another site or the web"));
        address = new Gtk.Entry ();
        address.placeholder_text = "https://… or crimson-site://…";
        address.update_property (Gtk.AccessibleProperty.LABEL, "Address of another site or a web page", -1);
        address.activate.connect (typed);
        var use = Crimson.pill ("Use this address");
        use.halign = Gtk.Align.START;
        use.clicked.connect (typed);
        box.append (address);
        wrong.visible = false;
        if (wrong.parent != null) wrong.unparent ();
        box.append (wrong);
        box.append (use);
        var s = new Gtk.ScrolledWindow ();
        s.hscrollbar_policy = Gtk.PolicyType.NEVER;
        s.propagate_natural_height = true;
        s.max_content_height = 460;
        s.width_request = 300;
        s.child = box;
        child = s;
    }

    private void typed () {
        var to = address.text.strip ();
        // the usual way to write one leaves its beginning out
        if (Regex.match_simple ("^[a-z0-9-]+(\\.[a-z0-9-]+)+(/\\S*)?$", to, RegexCompileFlags.CASELESS)) to = "https://" + to;
        else if (Regex.match_simple ("^[^\\s@/:]+@[^\\s@/]+\\.[a-z]+$", to, RegexCompileFlags.CASELESS)) to = "mailto:" + to;
        if (Site.page_name (to) || Site.media_name (to) || new Writer (desk.site, desk.site.pages[0], false).address (to) == "") {
            wrong.visible = true;
            address.update_property (Gtk.AccessibleProperty.DESCRIPTION, wrong.label, -1);
            address.grab_focus ();
            return;
        }
        done (to);
    }
    private void done (string to) { popdown (); chosen (to); }

    private async void document () {
        var d = new Gtk.FileDialog ();
        d.title = "Choose a Document";
        string? path;
        try { path = (yield d.open (desk, null)).get_path (); } catch (Error e) { return; }     // cancelled
        if (path == null) { yield Crimson.tell (desk, "That file isn't on this computer", "Copy it here first, then choose the copy."); return; }
        try { chosen (desk.site.add_document (desk.folder, path)); }
        catch (Error e) { yield Crimson.tell (desk, "The document wasn't added", e.message + "."); }
    }
}

}
