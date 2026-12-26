// SPDX-License-Identifier: GPL-3.0-or-later
// The window, used: words typed on the page and in the forms, parts moved and taken out, undo, trying the site, and the files it leaves.
// It needs a display (test/run.sh). What's done on the page is done from inside it, by the keys and buttons a person would press.
using SiteBuilder;

BuilderWindow win;
string folder;
int fails = 0;

void check (bool ok, string what) { print ("%s %s\n", ok ? "ok  " : "FAIL", what); if (!ok) fails++; }
async void wait_ms (int ms) { Timeout.add (ms, () => { wait_ms.callback (); return Source.REMOVE; }); yield; }
async string page (string script) { return yield win.canvas.run (script); }
/// Waits until the page says so.
async bool until (string script) { for (int i = 0; i < 50; i++) { if ((yield page (script)) == "true") return true; yield wait_ms (100); } return false; }
string file (string name) { string s; try { FileUtils.get_contents (Path.build_filename (folder, name), out s); return s; } catch (Error e) { return ""; } }
const string AT = "document.querySelector('[data-part=\"%d\"] [data-entry=\"%d\"][data-key=\"%s\"]')";
string at (int part, int entry, string key) { return AT.printf (part, entry, key); }
Gtk.Widget? find (Gtk.Widget w, string name) {
    if (w is Gtk.Entry || w is Gtk.TextView || w is Gtk.Button) {
        var l = w.get_prev_sibling () as Gtk.Label;
        if ((l != null && l.label == name) || (w is Gtk.Button && (w.tooltip_text == name || ((Gtk.Button) w).label == name))) return w;
    }
    for (var c = w.get_first_child (); c != null; c = c.get_next_sibling ()) { var f = find (c, name); if (f != null) return f; }
    return null;
}

async void run () {
    try {
        var s = Starts.example ();
        s.pages[0].parts[1].entries[0]["words"] = "<script>document.title='ran'</script><img src=x onerror=\"document.title='ran'\">Plain";
        win.open_new (s, folder);
        check (yield until ("document.querySelectorAll('[data-part]').length === 7"), "the page is on the screen with its parts");
        check ((yield page ("document.title + document.querySelectorAll('main script, main img').length")) == "The page0", "words that look like HTML are words");

        // a heading, typed on the page
        yield page (at (0, -1, "title") + ".focus(); document.execCommand('selectAll'); document.execCommand('insertText', false, 'Special meeting'); 1");
        yield wait_ms (100);
        check (win.site.pages[0].parts[0].values["title"] == "Special meeting", "what's typed on the page is kept (%s)".printf (win.site.pages[0].parts[0].values["title"]));
        var box = find (win.form, "What it is") as Gtk.Entry;
        check (box != null && box.text == "Special meeting", "and the form beside it opens on that part and shows the same");
        yield page ("document.activeElement.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true })); 1");
        yield wait_ms (200);
        check ((yield page ("document.activeElement === document.body")) == "true", "Enter is done with it");

        // several lines, whose plain words show while they're changed
        win.site.pages[0].parts[0].values["words"] = "Bring **your card**.";
        win.changed ();
        check (yield until ("document.querySelector('[data-part=\"0\"] b')?.textContent === 'your card'"), "bold shows as bold");
        yield page (at (0, -1, "words") + ".focus(); 1");
        check ((yield page (at (0, -1, "words") + ".textContent")) == "Bring **your card**.", "and as it's written while it's typed in");
        yield page ("getSelection().selectAllChildren(document.activeElement); getSelection().collapseToEnd(); document.execCommand('insertText', false, '\\n\\n- a pen\\n- a friend'); 1");
        yield wait_ms (100);
        check (win.site.pages[0].parts[0].values["words"] == "Bring **your card**.\n\n- a pen\n- a friend", "new lines are kept (%s)".printf (win.site.pages[0].parts[0].values["words"].escape ()));
        yield page ("document.activeElement.blur(); 1");
        check (yield until ("document.querySelectorAll('[data-part=\"0\"] li').length === 2"), "a list shows as one afterwards");

        // the same through the form
        box = (Gtk.Entry) find (win.form, "What it is");
        box.text = "Yearly meeting";
        check (yield until (at (0, -1, "title") + ".textContent === 'Yearly meeting'"), "what's typed in the form shows on the page");
        check (Form.a_day ("2027-02-03") == "2027-02-03" && Form.a_day ("3 February 2027") == "2027-02-03" && Form.a_day ("someday") == "" && Form.a_day ("30 February 2027") == "" && Form.a_day ("14") == "" && Form.a_day ("3 feb 2027") == "2027-02-03", "days are read as people write them");

        // the keys over a part
        yield page ("document.querySelector('[data-part=\"1\"] h2').focus(); 1");
        yield wait_ms (150);
        yield page ("[...document.querySelectorAll('.tools button')].find(b => b.textContent === 'Move down').click(); 1");
        yield wait_ms (150);
        check (win.page.parts[2].kind.id == "notices" && (yield until ("document.querySelector('.picked')?.dataset.part === '2'")), "Move down moves the part, which stays picked");
        yield page ("[...document.querySelectorAll('.tools button')].find(b => b.textContent === 'Remove').click(); 1");
        yield wait_ms (150);
        check (win.page.parts.length == 6, "Remove takes it out");
        win.activate_action ("undo", null);
        check (win.page.parts.length == 7 && win.page.parts[2].kind.id == "notices", "Undo brings it back");
        win.activate_action ("undo", null);
        check (win.page.parts[1].kind.id == "notices", "and once more puts it where it was");
        win.activate_action ("redo", null);
        win.choose (-1, false);
        win.insert ("words");
        check (win.page.parts.length == 8 && win.page.parts[7].kind.id == "words" && (yield until ("document.querySelector('[data-part=\"7\"] .empty') !== null")), "a new part goes at the end, and says what goes in it");

        // a picture
        var p = new Gdk.Pixbuf (Gdk.Colorspace.RGB, false, 8, 40, 30);
        p.fill (0x336699ff);
        var photo = Path.build_filename (folder, ".photo.png");
        p.save (photo, "png");
        win.insert ("picture");
        win.form.use_picture (win.page.parts[8].values, photo);
        check (yield until ("document.querySelector('[data-part=\"8\"] img')?.naturalWidth === 40"), "a picture shows as soon as it's chosen");

        // a video, made smaller, with its captions
        unowned string[]? none = null;
        Gst.init (ref none);
        var film = Path.build_filename (folder, ".film.mkv");
        var line = Gst.parse_launch ("videotestsrc num-buffers=40 ! video/x-raw,width=320,height=240,framerate=20/1 ! jpegenc ! matroskamux ! filesink location=\"%s\"".printf (film));
        line.set_state (Gst.State.PLAYING);
        line.get_bus ().timed_pop_filtered (20 * Gst.SECOND, Gst.MessageType.EOS | Gst.MessageType.ERROR);
        line.set_state (Gst.State.NULL);
        FileUtils.set_contents (Path.build_filename (folder, ".film.srt"), "1\n00:00:00,000 --> 00:00:02,000\nWelcome in\n");
        win.insert ("video");
        yield win.form.use_recording (win.page.parts[9].values, film, true);
        var shown = "document.querySelector('[data-part=\"9\"] video')";
        check (yield until (shown + "?.videoWidth === 320 && Math.round(" + shown + ".duration) === 2"), "a video shows as soon as it's been made ready");
        win.form.use_captions (win.page.parts[9].values, Path.build_filename (folder, ".film.srt"));
        check (win.page.parts[9].values["words"] == "Welcome in" && (yield until (shown + "?.textTracks[0]?.mode === 'showing' && " + shown + ".videoWidth === 320")), "its captions show over it, and are its written words too");
        yield page ("window.player = " + shown + "; 1");
        ((Gtk.Entry) find (win.form, "What it shows, for people who can't see it")).text = "The door opens";
        check (yield until (shown + ".getAttribute('aria-label') === 'The door opens' && " + shown + " === window.player && window.player.src.startsWith('http://127.0.0.1:')"), "and it stays while it's written about");

        // trying it
        check (win.flush (), "it saves");
        check ("Yearly meeting" in file ("index.html") && !("data-" in file ("index.html")) && "Write here" in (yield page ("document.body.innerHTML")) && !("Write here" in file ("index.html")), "the page in the folder has the words, and nothing of the editor");
        win.activate_action ("try", null);
        yield wait_ms (700);
        check (win.canvas.trying && (yield page ("location.href")) == "crimson-draft://try/index.html", "Try it shows the page from the folder");
        check ((yield page ("document.querySelectorAll('[contenteditable], .tools').length")) == "0", "which can't be typed on");
        yield page ("document.querySelector('video').scrollIntoView(); 1");
        check (yield until ("document.querySelector('video').videoWidth === 320"), "and plays the video too");
        var said = "";
        win.canvas.elsewhere.connect ((to) => { said = to; });
        yield page ("document.querySelector('.sites a').click(); 1");
        yield wait_ms (300);
        check (said.has_prefix ("crimson-site://") && (yield page ("location.href")) == "crimson-draft://try/index.html", "a link out of the site is named, and not followed (%s)".printf (said));
        yield page ("document.querySelector('a.key').click(); 1");
        yield wait_ms (700);
        check (win.canvas.tried == "agenda.html", "a link inside it is followed (%s)".printf (win.canvas.tried ?? ""));
        win.activate_action ("try", null);
        check ((yield until ("document.querySelector('h1.title')?.isContentEditable")) && win.page.file == "agenda.html", "and writing goes on at the page that was read");
        yield page ("document.querySelector('h1.title').focus(); document.execCommand('selectAll'); document.execCommand('insertText', false, 'What we meet about'); 1");
        yield wait_ms (100);
        check (win.page.title == "What we meet about" && win.page.file == "agenda.html" && win.flush () && "<h1 class=\"title\">What we meet about</h1>" in file ("agenda.html"), "its title is typed on the page too, and links to it stay right");

        // another site in the same window
        win.open_new (Starts.make ("Other", 2), Path.build_filename (folder, "other"));
        check (yield until ("document.querySelector('.nothing') !== null && document.querySelector('.banner h1').textContent === 'Other'"), "another site takes its place, and an empty page says so");
    } catch (Error e) { check (false, e.message); }
    win.flush ();
    win.close ();
}

int main (string[] args) {
    try { folder = DirUtils.make_tmp ("sitebuilder-XXXXXX"); } catch (Error e) { return 1; }
    var app = new Gtk.Application ("org.redstaros.SiteBuilder.Test", ApplicationFlags.NON_UNIQUE);
    app.activate.connect (() => {
        Crimson.Theme.apply ();
        dress ();
        win = new BuilderWindow (app);
        win.present ();
        run.begin ();
    });
    Timeout.add_seconds (90, () => { check (false, "it took too long"); Process.exit (1); });
    app.run (new string[] { args[0] });
    try { Process.spawn_command_line_sync ("rm -r " + Shell.quote (folder)); } catch (Error e) { }
    print (fails == 0 ? "all is well\n" : "%d failed\n".printf (fails));
    return fails == 0 ? 0 : 1;
}
