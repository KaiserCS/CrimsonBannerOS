// SPDX-License-Identifier: GPL-3.0-or-later
// The pages from Install on: the copying, with its figures under glass, each step and something to read; the end, with
// what to do next; and the page for when it stopped.
namespace Installer {

public class InstallPage : Gtk.Box {
    // what the tips say while it copies, each beside the picture of an app it is about
    const string[,] TIPS = {
        { "backup", "Every update can be undone", "Before each update a snapshot of the system is taken. If something goes wrong, choose an earlier snapshot from the menu when the computer starts, and carry on from there." },
        { "software", "Software, from people you can trust", "Software installs programs from Crimson Banner OS's own collection, signed so you know where they came from. Nothing in it asks you to make an account." },
        { "settings", "Nothing is sent home", "Crimson Banner OS has no telemetry and no analytics. What you do on this computer stays on it." },
        { "terminal", "Free software, under the GPL", "You can read how every part of Crimson Banner OS works, change it, and share it, on the same terms it came to you." }
    };

    private Gtk.Label done_digits;
    private Gtk.Label left_digits;
    private Gtk.Label words;
    private Gtk.ProgressBar bar;
    private Gtk.Label[] lines = {};
    private StepMark[] marks = {};
    private Gtk.Image tip_picture;
    private Gtk.Label tip_title;
    private Gtk.Label tip_text;
    private Gtk.Widget[] dots = {};
    private int tip = 0;

    public InstallPage () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        var p = Parts.page ();
        p.append (Parts.heading ("Installing"));
        var deck = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 28);
        deck.add_css_class ("lcd");
        deck.add_css_class ("readout");
        deck.append (Parts.figure ("Done", out done_digits));
        deck.append (Parts.figure ("Time left", out left_digits));
        done_digits.width_chars = 4;
        words = Parts.text ("", "readout-words", 40);
        words.hexpand = true;
        words.valign = Gtk.Align.END;
        words.xalign = 1;
        words.justify = Gtk.Justification.RIGHT;
        deck.append (words);
        p.append (deck);
        bar = new Gtk.ProgressBar ();
        bar.add_css_class ("install");
        bar.update_property (Gtk.AccessibleProperty.LABEL, "Installing", -1);
        p.append (bar);

        var below = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
        var steps = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        steps.add_css_class ("deck-sunk");
        steps.add_css_class ("steps");
        for (int i = 0; i < Progress.count (); i++) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            var mark = new StepMark ();
            var l = Parts.text (Progress.STEPS[i, 1], "step-line", 34);
            l.wrap = false;
            row.append (mark);
            row.append (l);
            steps.append (row);
            marks += mark;
            lines += l;
        }
        below.append (steps);

        var card = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        card.add_css_class ("panel");
        card.add_css_class ("tip");
        card.hexpand = true;
        tip_picture = new Gtk.Image ();
        tip_picture.pixel_size = 64;
        tip_picture.halign = Gtk.Align.START;
        tip_picture.accessible_role = Gtk.AccessibleRole.PRESENTATION;
        tip_title = Parts.text ("", "h2", 30);
        tip_text = Parts.text ("", "body", 40);
        tip_text.vexpand = true;
        tip_text.valign = Gtk.Align.START;
        card.append (tip_picture);
        card.append (tip_title);
        card.append (tip_text);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        for (int i = 0; i < TIPS.length[0]; i++) {
            var dot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            dot.add_css_class ("tip-dot");
            dot.valign = Gtk.Align.CENTER;
            row.append (dot);
            dots += dot;
        }
        card.append (row);
        below.append (card);
        p.append (below);
        append (Parts.scrolled (p));
        get_first_child ().vexpand = true;
        show_tip (0);
        show_progress (0, 0);
    }

    private void show_tip (int n) {
        dots[tip].remove_css_class ("on");
        tip = n;
        dots[tip].add_css_class ("on");
        tip_picture.set_from_resource ("/org/redstaros/installer/%s.png".printf (TIPS[tip, 0]));
        tip_title.label = TIPS[tip, 1];
        tip_text.label = TIPS[tip, 2];
    }

    public void next_tip () { show_tip ((tip + 1) % TIPS.length[0]); }

    public void show_step (string name) {
        int n = Progress.index (name);
        for (int i = 0; i < lines.length; i++) {
            lines[i].remove_css_class ("done");
            lines[i].remove_css_class ("now");
            if (i < n) lines[i].add_css_class ("done"); else if (i == n) lines[i].add_css_class ("now");
            marks[i].show_state (i < n ? StepMark.State.DONE : i == n ? StepMark.State.NOW : StepMark.State.TO_COME);
            unowned string said = i < n ? ", done" : i == n ? ", now" : "";
            lines[i].update_property (Gtk.AccessibleProperty.LABEL, Progress.STEPS[i, 1] + said, -1);
        }
    }

    public void show_progress (int percent, int64 seconds) {
        bar.fraction = percent / 100.0;
        done_digits.label = "%d%%".printf (percent);
        int minutes = Progress.minutes_left (seconds, percent);
        left_digits.label = minutes == 0 ? "--" : "%d min".printf (minutes);
        words.label = (minutes == 0 ? "Working out how long it will take.\n" : "") + "Keep the computer plugged in.";
    }
}

public class DonePage : Gtk.Box {
    private Gtk.Label restart_text;
    private Gtk.Label sign_title;
    private Gtk.Label sign_text;

    public signal void restart ();
    public signal void stay ();

    public DonePage () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        var p = Parts.page ();
        p.valign = Gtk.Align.CENTER;
        p.vexpand = true;
        var logo = new Gtk.Image.from_resource ("/org/redstaros/installer/logo.png");
        logo.pixel_size = 96;
        logo.halign = Gtk.Align.CENTER;
        logo.accessible_role = Gtk.AccessibleRole.PRESENTATION;
        p.append (logo);
        var h = Parts.text ("Crimson Banner OS is installed", "h1");
        h.add_css_class ("big");
        h.halign = Gtk.Align.CENTER;
        p.append (h);
        var cards = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        cards.homogeneous = true;
        cards.margin_top = 12;
        Gtk.Label t, words;
        cards.append (step ("1", "Take out the USB stick", "The system is on the disk now.", out t, out words));
        cards.append (step ("2", "Restart", "", out t, out restart_text));
        cards.append (step ("3", "", "", out sign_title, out sign_text));
        p.append (cards);
        var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        buttons.halign = Gtk.Align.CENTER;
        buttons.margin_top = 14;
        var again = new Gtk.Button.with_label ("Restart now");
        again.add_css_class ("pill");
        again.add_css_class ("accent");
        again.add_css_class ("large");
        again.clicked.connect (() => restart ());
        var keep = new Gtk.Button.with_label ("Keep trying the live system");
        keep.add_css_class ("pill");
        keep.add_css_class ("large");
        keep.clicked.connect (() => stay ());
        buttons.append (again);
        buttons.append (keep);
        p.append (buttons);
        append (Parts.scrolled (p));
        get_first_child ().vexpand = true;
    }

    private static Gtk.Widget step (string number, string title, string body, out Gtk.Label title_label, out Gtk.Label body_label) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        b.add_css_class ("panel");
        var n = new Gtk.Label (number);
        n.add_css_class ("deck-dome");
        n.add_css_class ("number");
        n.halign = Gtk.Align.START;
        title_label = Parts.text (title, "choice-title", 22);
        body_label = Parts.text (body, "choice-text", 24);
        b.append (n);
        b.append (title_label);
        b.append (body_label);
        return b;
    }

    public void fill (Plan plan) {
        restart_text.label = plan.encrypt ? "Type the disk's passphrase when it asks." : "Crimson Banner OS starts from the disk.";
        sign_title.label = plan.autologin ? "Start using it" : "Sign in";
        sign_text.label = plan.autologin ? "%s is signed in by itself.".printf (plan.full_name.strip ())
                                         : "%s's account is on the login screen.".printf (plan.full_name.strip ());
    }
}

public class FailedPage : Gtk.Box {
    private Gtk.Label why;
    private Gtk.Label next;

    public FailedPage () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        var p = Parts.page ();
        p.append (Parts.heading ("The installation stopped", "This is what it said:"));
        why = Parts.text ("", "error-text", 80);
        why.add_css_class ("deck-sunk");
        why.selectable = true;
        why.focusable = false;           // (else it opens with all of it selected; the pointer still selects it)
        p.append (why);
        next = Parts.text ("", "body", 90);
        p.append (next);
        append (Parts.scrolled (p));
        get_first_child ().vexpand = true;
    }

    public void fill (string error, bool whole, string log) {
        why.label = error;
        next.label = (whole ? "If the disk was already erased, it holds no system yet: try again, or choose another disk."
                            : "Check the disk's partitions before you try again.")
            + "\nA record of each step is in %s.".printf (log);
    }
}

}
