// SPDX-License-Identifier: GPL-3.0-or-later
// Before a site goes out: what was found on looking it over, what can't be taken back, and the way to Crimson Online, which signs it.
namespace SiteBuilder {

public class PublishWindow : Gtk.Window {
    private BuilderWindow over;

    public PublishWindow (BuilderWindow over) {
        Object (transient_for: over, modal: true, title: "Publish “%s”".printf (over.site.name), default_width: 600, default_height: 620);
        this.over = over;
        var today = Date ();
        var now = new DateTime.now_local ();
        today.set_dmy ((DateDay) now.get_day_of_month (), now.get_month (), (DateYear) now.get_year ());
        var found = Review.of (over.site, over.folder, today);
        int must = 0;
        for (int i = 0; i < found.length; i++) if (found[i].must) must++;

        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        if (found.length == 0) page.append (Crimson.muted ("Nothing needs putting right."));
        foreach (var first in new bool[] { true, false }) {
            bool any = false;
            for (int i = 0; i < found.length; i++) {
                var f = found[i];
                if (f.must != first) continue;
                if (!any) page.append (Crimson.kicker (first ? "To put right first" : "Worth a look"));
                any = true;
                page.append (row (f));
            }
        }
        page.append (Crimson.kicker ("Before you sign"));
        foreach (var t in new string[] { "Anybody who gets the site can read all of it and pass it on, and there's no taking it back. Leave out home addresses, phone numbers and anything said in confidence.",
            "Documents you added go as they are, and may say who wrote them.",
            "People can be known by their faces and voices. Ask those in your pictures and recordings first.",
            "Crimson Online signs the site with your Messenger key, so readers can tell whose it is. After a change, publish again to give out a new edition." }) page.append (Crimson.muted (t));
        page.append (Crimson.muted ("The site's folder is %s. If Crimson Online doesn't ask about it, choose Menu, Signed Sites, Make a Site there and give it this folder.".printf (over.folder)));

        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = page;
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        foot.halign = Gtk.Align.END;
        var show = Crimson.pill ("Show the folder");
        show.clicked.connect (() => new Gtk.FileLauncher (File.new_for_path (over.folder)).launch.begin (this, null));
        var sign = Crimson.pill ("Sign in Crimson Online", true);
        sign.sensitive = must == 0;
        if (must > 0) sign.tooltip_text = "Put right what's listed first";
        sign.clicked.connect (hand_over);
        var cancel = Crimson.pill ("Cancel");
        cancel.clicked.connect (close);
        foreach (var b in new Gtk.Button[] { show, sign, cancel }) foot.append (b);
        var all = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        all.margin_start = all.margin_end = 18;
        all.margin_top = all.margin_bottom = 16;
        all.append (scroll);
        all.append (foot);
        child = Crimson.glass_page (this, all, null, foot);
        var keys = new Gtk.ShortcutController ();
        keys.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string ("Escape"), new Gtk.CallbackAction (() => { close (); return true; })));
        ((Gtk.Widget) this).add_controller (keys);
        if (must == 0) sign.grab_focus ();
    }

    private Gtk.Widget row (Finding f) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var l = new Gtk.Label (f.words);
        l.wrap = true;
        l.wrap_mode = Pango.WrapMode.WORD_CHAR;
        l.xalign = 0;
        l.hexpand = true;
        row.append (l);
        var go = Crimson.pill ("Show");
        go.valign = Gtk.Align.CENTER;
        go.update_property (Gtk.AccessibleProperty.LABEL, "Show: " + f.words, -1);
        go.clicked.connect (() => { var w = over; close (); w.visit (f); });
        row.append (go);
        return row;
    }

    /// Crimson Online's own window asks before anything is signed. No key comes near this program.
    private void hand_over () {
        try {
            if (Environment.find_program_in_path ("redstar-online") == null) throw new Trouble.NOT_ALLOWED ("It isn't installed");
            var line = new StringBuilder ("redstar-online");
            foreach (var word in new string[] { "--make-site=" + over.folder, "--site-name=" + over.site.name, "--site-about=" + over.site.about }) line.append (" " + Shell.quote (word).replace ("%", "%%"));
            AppInfo.create_from_commandline (line.str, "Crimson Online", AppInfoCreateFlags.SUPPORTS_STARTUP_NOTIFICATION).launch (null, get_display ().get_app_launch_context ());
            close ();
        } catch (Error e) {
            Crimson.tell.begin (this, "Crimson Online didn't start", "The site is ready in %s. Open Crimson Online, choose Menu, Signed Sites, Make a Site, and give it that folder.".printf (over.folder));
        }
    }
}

}
