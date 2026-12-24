// SPDX-License-Identifier: GPL-3.0-or-later
// data/couch.js in a real page (test/page.html, its argument): the arrows go to what's beside, past what's covered or
// disabled; pressing presses; typing and choosing reach the page; and the page itself can't see any of it.
const string WORLD = "couch";

WebKit.WebView view;
int wanted;         // how often the page asked for the keyboard

async string ask (string js, string? world = WORLD) {
    try {
        var v = yield view.evaluate_javascript (js, -1, world, null);
        return v.to_string ();
    } catch (Error e) { error ("%s: %s", js, e.message); }
}

async void want (string js, string words, string what, string? world = WORLD) {
    var got = yield ask (js, world);
    if (!(words in got)) error ("%s: got «%s», expected «%s» in it", what, got, words);
}

/// The cursor on the middle of this.
async void point_at (string what) {
    yield ask ("{ couch.cursor (true); couch.point (-10000000, 0); couch.point (0, -10000000); scrollTo (0, 0); const r = document.querySelector ('%s').getBoundingClientRect (); couch.point ((r.left + r.width / 2) * 100, (r.top + r.height / 2) * 100); }".printf (what));
}

async void all () {
    yield want ("couch.move ('down')", "\"One\"", "the first press goes to the top left");
    yield want ("couch.move ('right')", "\"Two\"", "right");
    yield want ("couch.move ('down')", "\"Search here\"", "down");
    yield want ("couch.press ()", "\"kind\":\"text\"", "a box is typed in");
    yield ask ("couch.fill ('red flag', false)");
    yield want ("document.getElementById ('box').value + document.getElementById ('box').dataset.changed", "red flag1", "typing, and the page told", null);
    yield want ("couch.move ('right')", "\"moved\":false", "nothing disabled or covered to the right");
    yield want ("couch.move ('left')", "\"Three\"", "left");
    yield want ("couch.press ()", "pressed", "pressing");
    yield want ("document.title", "pressed three", "the page saw the press", null);
    yield want ("couch.move ('down')", "\"moved\":true", "down to the list");
    yield want ("couch.press ()", "\"options\":[\"Red\",\"Black\"]", "a list's choices");
    yield ask ("couch.choose (1)");
    yield want ("document.getElementById ('pick').value", "Black", "chosen", null);
    yield ask ("couch.move ('right')");
    yield want ("couch.press ()", "\"kind\":\"frame\"", "a frame is opened by itself");
    yield want ("couch.move ('down')", "\"scrolled\":true", "far things are scrolled to");
    yield want ("String (scrollY > 100)", "true", "the page scrolled", null);
    for (int i = 0; i < 12; i++) yield ask ("couch.move ('down')");
    yield want ("couch.move ('up')", "\"scrolled\":true", "and back up from the last");
    yield ask ("scrollTo (0, 0)");
    yield ask ("couch.point (10000000, 0)");
    yield ask ("couch.point (-10000000, -10000000)");
    yield ask ("couch.point (10000, 12500)");
    yield want ("couch.press (); document.title", "pressed three", "the pointer presses what's under it");
    // the cursor: there when it's asked for, and past the foot it takes the page with it
    yield ask ("couch.cursor (false); scrollTo (0, 0)");
    yield ask ("couch.cursor (true); couch.point (0, 10000000)");
    yield ask ("couch.point (0, 30000)");
    yield want ("String (scrollY > 200)", "true", "the cursor scrolls the page");
    yield ask ("couch.point (0, -10000000)");
    yield want ("String (scrollY)", "0", "and back up");
    yield ask ("couch.cursor (false)");
    yield want ("couch.move ('down')", "\"moved\":true", "from link to link again");
    yield want ("couch.watching ()", "false", "no film on the page");
    // boxes: the keys that suit them, one after another, and when the keyboard is wanted
    yield ask ("couch.cursor (false); scrollTo (0, 0); for (const e of document.querySelectorAll ('[hidden]')) e.hidden = false");
    yield point_at ("[name=who]");
    yield want ("couch.press ()", "\"keys\":\"email\"", "an email box's keys");
    yield want ("couch.press ()", "\"next\":true", "another box after it");
    yield want ("couch.fill ('rosa@example.org', false)", "\"taken\":true", "typed");
    yield want ("couch.after ()", "\"secret\":true", "on to the password");
    yield want ("couch.box (false)", "\"next\":false", "the last box");
    yield ask ("couch.fill ('spark', true)");
    yield want ("document.title", "sent rosa@example.org spark", "Enter sends the form", null);
    yield point_at ("#day");
    yield want ("couch.press ()", "\"keys\":\"number\",\"hint\":\"2026-12-31\"", "a date's keys, and how it's written");
    yield want ("couch.fill ('next week', true)", "\"taken\":false", "what it won't take");
    yield want ("couch.fill ('2026-05-01', true)", "\"taken\":true", "what it will");
    yield point_at ("#fixed");
    yield want ("couch.press (); document.title", "pressed fixed", "a box that can't be typed in is pressed");
    wanted = 0;
    yield point_at ("#glass");
    yield ask ("couch.press ()");
    yield want ("couch.box (true)", "\"name\":\"Search here\"", "the box the page chose");
    if (wanted != 1) error ("the keyboard was asked for %d times, expected once", wanted);
    yield ask ("document.getElementById ('box').blur (); document.getElementById ('box').focus ()", null);
    yield want ("couch.box (true)", "\"kind\":\"text\"", "a box the page chose by itself");
    if (wanted != 1) error ("the keyboard came up with nothing pressed");
    // a film's screen: nothing to fill it with, then one that isn't playing, then asked for
    yield want ("couch.fillScreen (true)", "\"filled\":false", "no film to fill the screen");
    yield ask ("{ const v = document.createElement ('video'); v.id = 'film'; v.style = 'position:absolute;left:600px;top:260px;width:320px;height:180px'; document.body.append (v); const b = document.createElement ('button'); b.id = 'sub'; b.ariaLabel = 'Subtitles'; b.style = 'left:760px;top:390px'; document.body.append (b); }", null);
    yield want ("couch.watching ()", "\"waiting\":true", "a film that could fill it");
    yield point_at ("#three");
    yield ask ("couch.press ()");
    yield want ("couch.fillScreen (false)", "\"filled\":false", "a press that began no film leaves the page as it is");
    yield want ("couch.fillScreen (true)", "\"filled\":true", "filled when it's asked for");
    yield want ("typeof window.couch", "undefined", "the page can't see it", null);
    print ("couch: ok\n");
}

int main (string[] args) {
    if (!Gtk.init_check ()) { print ("SKIP: no screen\n"); return 77; }
    string page, script;
    try {
        FileUtils.get_contents (args[1], out page);
        script = (string) resources_lookup_data ("/org/redstaros/Theater/couch.js", ResourceLookupFlags.NONE).get_data ();
    } catch (Error e) { error ("%s", e.message); }
    var loop = new MainLoop ();
    var ucm = new WebKit.UserContentManager ();
    ucm.add_script (new WebKit.UserScript.for_world (script, WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserScriptInjectionTime.END, WORLD, null, null));
    ucm.register_script_message_handler ("couch", WORLD);
    ucm.script_message_received.connect ((v) => { if (v.to_string () == "type") wanted++; });
    view = (WebKit.WebView) Object.new (typeof (WebKit.WebView), "network-session", new WebKit.NetworkSession.ephemeral (), "user-content-manager", ucm);
    var w = new Gtk.Window ();
    w.set_default_size (1000, 700);
    w.child = view;
    w.present ();
    bool begun = false;
    view.load_changed.connect ((e) => {
        if (e != WebKit.LoadEvent.FINISHED || begun) return;
        begun = true;
        all.begin ((o, r) => { all.end (r); loop.quit (); });
    });
    view.load_html (page, "https://couch.test/");
    Timeout.add_seconds (45, () => { error ("the page didn't answer"); });
    loop.run ();
    return 0;
}
