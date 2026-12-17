// SPDX-License-Identifier: GPL-3.0-or-later
// The administrator password prompt: Crimson Banner's polkit authentication agent. When a program asks polkit to do
// something that needs an administrator (NetworkManager changing a system connection, a disk tool, pkexec, Software
// Updates…), polkit asks the session's agent; this one shows the prompt and hands the password to polkit's own
// helper through libpolkit-agent-1 (polkit's library), which checks it with PAM and tells polkit. Crimson Banner
// never decides anything itself. When Crimson Banner runs on top of another desktop, that desktop's agent is already
// registered and keeps the job: this one says so and ends.
//   crimson-polkit-agent [--sample] [--light] [--screenshot FILE]
//   --sample   the prompt, with an example request (nothing registered, no password checked)
using Utility;

const string AGENT_PATH = "/org/crimsonbanner/PolicyKit1/AuthenticationAgent";

int main (string[] args) {
    bool sample = false, light = false;
    string? shot = null;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--sample") sample = true;
        else if (args[i] == "--light") light = true;
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
    }
    var app = new Gtk.Application ("org.redstaros.PolkitAgent",
                                   sample || shot != null ? ApplicationFlags.NON_UNIQUE : ApplicationFlags.DEFAULT_FLAGS);
    Listener? listener = null;
    app.activate.connect (() => {
        if (listener != null) return;
        prepare_look (light);
        listener = new Listener (app);
        if (sample || shot != null) {
            var d = new AuthDialog (app, "org.freedesktop.NetworkManager.settings.modify.system",
                                    "System policy prevents modification of network settings for all users.",
                                    { Environment.get_user_name (), "root" }, "program: /usr/bin/nmcli", true);
            d.present ();
            if (shot != null) Timeout.add (1500, () => { Crimson.save_screenshot (d, shot); app.quit (); return Source.REMOVE; });
            return;
        }
        app.hold ();                                  // it waits for polkit's questions, with no window
        listener.start.begin ();
    });
    return app.run ({ args[0] });
}

/// polkit's subject for this session: logind's session, as polkit's own agents register, else this process.
Polkit.Subject session_subject () {
    var id = Environment.get_variable ("XDG_SESSION_ID");
    if (id != null && id != "") return new Polkit.UnixSession (id);
    return new Polkit.UnixProcess.for_owner ((int) Posix.getpid (), 0, (int) Posix.getuid ());
}

/// Who may answer, as user names: the users polkit names, and the members of the groups it names (wheel), the
/// signed-in user first and root last.
string[] user_names (List<Polkit.Identity> identities) {
    var names = new GenericArray<string> ();
    var me = Environment.get_user_name ();
    foreach (var identity in identities) {
        if (identity is Polkit.UnixUser) {
            unowned Posix.Passwd? pw = Posix.getpwuid ((Posix.uid_t) ((Polkit.UnixUser) identity).get_uid ());
            if (pw != null) add_name (names, pw.pw_name);
            else if (((Polkit.UnixUser) identity).get_uid () == (int) Posix.getuid ()) add_name (names, me);
        } else if (identity is Polkit.UnixGroup) {
            unowned Posix.Group? gr = Posix.getgrgid ((Posix.gid_t) ((Polkit.UnixGroup) identity).get_gid ());
            if (gr != null) foreach (unowned string member in gr.gr_mem) add_name (names, member);
        }
    }
    string[] ordered = {};
    if (contains (names, me)) ordered += me;
    foreach (var n in names) if (n != me && n != "root") ordered += n;
    if (contains (names, "root")) ordered += "root";
    return ordered;
}

void add_name (GenericArray<string> names, string name) { if (!contains (names, name)) names.add (name); }

bool contains (GenericArray<string> names, string name) {
    foreach (var n in names) if (n == name) return true;
    return false;
}

class Listener : PolkitAgent.Listener {
    private Gtk.Application app;

    public Listener (Gtk.Application app) { this.app = app; }

    /// Registers with polkit for this session; a few tries, as polkit may still be starting early in a session.
    public async void start () {
        for (int attempt = 1; attempt <= 4; attempt++) {
            try {
                register (PolkitAgent.RegisterFlags.NONE, session_subject (), AGENT_PATH, null);
                printerr ("crimson-polkit-agent: answering administrator password prompts (session %s)\n",
                          Environment.get_variable ("XDG_SESSION_ID") ?? "unknown");
                return;
            } catch (Error e) {
                printerr ("crimson-polkit-agent: not the authentication agent (try %d): %s\n", attempt, e.message);
            }
            yield Utility.pause ((uint) (3000 * attempt));
        }
        app.release ();                               // another agent has the job: nothing to do here
    }

    public override async bool initiate_authentication (string action_id, string message, string icon_name, Polkit.Details details,
                                                        string cookie, List<Polkit.Identity> identities,
                                                        Cancellable? cancellable) throws Polkit.Error {
        var users = user_names (identities);
        if (users.length == 0) throw new Polkit.Error.FAILED ("nobody here can answer for this");
        string shown = "";
        foreach (var key in new string[] { "program", "command_line", "polkit.caller-pid" }) {
            var v = details.lookup (key);
            if (v != null) shown += "\n%s: %s".printf (key, v);
        }
        var dialog = new AuthDialog (app, action_id, message, users, shown, false);
        dialog.cookie = cookie;
        bool answered = false, gained = false;
        dialog.finished.connect ((ok) => {
            if (answered) return;
            answered = true;
            gained = ok;
            Idle.add (initiate_authentication.callback);
        });
        ulong cancelled = 0;
        if (cancellable != null) cancelled = cancellable.connect (() => { Idle.add (() => { dialog.give_up (); return Source.REMOVE; }); });
        dialog.present ();
        yield;
        if (cancellable != null && cancelled != 0) cancellable.disconnect (cancelled);
        if (!gained) throw new Polkit.Error.CANCELLED ("the user cancelled");
        return true;
    }
}

/// "Authentication required": who, the password, and what's asking.
class AuthDialog : Gtk.ApplicationWindow {
    public string cookie = "";
    public signal void finished (bool gained);
    private string[] users;
    private bool sample;
    private Gtk.DropDown who;
    private Gtk.PasswordEntry password = new Gtk.PasswordEntry ();
    private Gtk.Label problem = new Gtk.Label ("");
    private Gtk.Button ok = new Gtk.Button.with_label ("Authenticate");
    private PolkitAgent.Session? session;
    private bool over;

    public AuthDialog (Gtk.Application app, string action_id, string message, string[] users, string details, bool sample) {
        Object (application: app, title: "Authentication required");
        add_css_class ("deck-look");
        this.users = users;
        this.sample = sample;
        resizable = false;
        default_width = 460;
        var b = Utility.body ();
        b.spacing = 12;

        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var lock_icon = new Gtk.Image.from_icon_name ("system-lock-screen-symbolic");
        lock_icon.pixel_size = 20;
        lock_icon.add_css_class ("auth-lock");
        lock_icon.add_css_class ("deck-dome");
        head.append (lock_icon);
        var heading = new Gtk.Label ("Authentication required");
        heading.add_css_class ("h2");
        heading.xalign = 0;
        head.append (heading);
        b.append (head);

        var text = new Gtk.Label (message != "" ? message : "A program wants to do something that needs an administrator.");
        text.wrap = true;
        text.xalign = 0;
        text.max_width_chars = 52;
        b.append (text);

        who = new Gtk.DropDown.from_strings (users);
        if (users.length > 1) b.append (who);
        else {
            var as_user = new Gtk.Label ("As " + users[0]);
            as_user.add_css_class ("caption");
            as_user.xalign = 0;
            b.append (as_user);
        }
        password.show_peek_icon = true;
        password.placeholder_text = "Password";
        password.activate.connect (attempt);
        b.append (password);
        problem.add_css_class ("danger-text");
        problem.wrap = true;
        problem.xalign = 0;
        problem.visible = false;
        b.append (problem);

        var more = new Gtk.Expander ("Details");
        var what = new Gtk.Label ("Action: " + action_id + details);
        what.add_css_class ("caption");
        what.wrap = true;
        what.xalign = 0;
        what.selectable = true;
        more.child = what;
        b.append (more);

        var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        buttons.halign = Gtk.Align.END;
        ok.add_css_class ("suggested-action");
        ok.add_css_class ("deck-key");
        ok.add_css_class ("accent");
        ok.clicked.connect (attempt);
        buttons.append (ok);
        var cancel = new Gtk.Button.with_label ("Cancel");
        cancel.add_css_class ("deck-key");
        cancel.clicked.connect (() => end (false));
        buttons.append (cancel);
        b.append (buttons);
        child = b;

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((val, code, mods) => {
            if (val == Gdk.Key.Escape) { end (false); return true; }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);
        close_request.connect (() => { end (false); return false; });
        ((Gtk.Widget) this).map.connect (() => password.grab_focus ());

        var css = new Gtk.CssProvider ();
        css.load_from_string (".auth-lock { background-color: #C8102E; color: #FFFFFF; border-radius: 999px; padding: 10px; }");
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
    }

    /// One try at the password, through polkit's own helper.
    private void attempt () {
        if (sample || over) return;
        var name = users[who.selected < users.length ? who.selected : 0];
        unowned Posix.Passwd? pw = Posix.getpwnam (name);
        if (pw == null) { say ("There's no user called %s here.".printf (name)); return; }
        ok.sensitive = password.sensitive = false;
        problem.visible = false;
        var s = new PolkitAgent.Session (new Polkit.UnixUser ((int) pw.pw_uid), cookie);
        session = s;
        string? told = null;
        s.request.connect ((question, echo) => s.response (password.text));
        s.show_error.connect ((t) => { told = t; });
        s.completed.connect ((gained) => {
            if (session != s) return;
            session = null;
            if (gained) { end (true); return; }
            ok.sensitive = password.sensitive = true;
            password.text = "";
            say (told ?? "That password didn't work.");
            password.grab_focus ();
        });
        s.initiate ();
    }

    private void say (string text) {
        problem.label = text;
        problem.visible = true;
    }

    /// polkit took the question back (the program gave up, or it timed out).
    public void give_up () { end (false); }

    private void end (bool gained) {
        if (over) return;
        over = true;
        if (session != null) { session.cancel (); session = null; }
        finished (gained);
        destroy ();
    }
}
