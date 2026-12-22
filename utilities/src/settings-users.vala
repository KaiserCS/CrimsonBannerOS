// SPDX-License-Identifier: GPL-3.0-or-later
// Users and passwords, through AccountsService on the system bus (polkit asks for the administrator's password when a
// change needs it). Passwords are hashed here by libxcrypt with the system's own method before they're sent, so
// AccountsService only ever sees the hash.

[CCode (cname = "crypt_gensalt", cheader_filename = "crypt.h")]
private extern unowned string? xcrypt_gensalt (string? prefix, ulong count, void* rbytes, int nrbytes);
[CCode (cname = "crypt", cheader_filename = "crypt.h")]
private extern unowned string? xcrypt (string phrase, string setting);

private string? hash_password (string password) {
    unowned string? salt = xcrypt_gensalt (null, 0, null, 0);
    if (salt == null || salt.has_prefix ("*")) return null;
    string setting = salt;
    unowned string? hash = xcrypt (password, setting);
    if (hash == null || hash.has_prefix ("*")) return null;
    return hash.dup ();
}

private class UserAccount : Object {
    public string path = "";
    public string login = "";
    public string real_name = "";
    public bool admin;
    public uint64 uid;
    public bool me { get { return uid == (uint64) Posix.getuid (); } }
    public string shown () { return real_name != "" ? real_name : login; }
}

private class Accounts : Object {
    private const string NAME = "org.freedesktop.Accounts";
    private const string ROOT = "/org/freedesktop/Accounts";
    private const string USER = "org.freedesktop.Accounts.User";
    private DBusConnection? system;

    private async DBusConnection connection () throws Error {
        if (system == null) system = yield Bus.get (BusType.SYSTEM);
        return system;
    }

    public async UserAccount[] list () throws Error {
        var bus = yield connection ();
        var reply = yield bus.call (NAME, ROOT, NAME, "ListCachedUsers", null, new VariantType ("(ao)"),
                                    DBusCallFlags.NONE, 10000);
        UserAccount[] users = {};
        var paths = reply.get_child_value (0);
        for (size_t i = 0; i < paths.n_children (); i++) {
            string path = paths.get_child_value (i).get_string ();
            var user = yield read (path);
            users += user;
        }
        return users;
    }

    public async UserAccount read (string path) throws Error {
        var bus = yield connection ();
        var reply = yield bus.call (NAME, path, "org.freedesktop.DBus.Properties", "GetAll", new Variant ("(s)", USER),
                                    new VariantType ("(a{sv})"), DBusCallFlags.NONE, 10000);
        var user = new UserAccount ();
        user.path = path;
        var props = reply.get_child_value (0);
        Variant? v = props.lookup_value ("UserName", VariantType.STRING);
        if (v != null) user.login = v.get_string ();
        v = props.lookup_value ("RealName", VariantType.STRING);
        if (v != null) user.real_name = v.get_string ();
        v = props.lookup_value ("AccountType", VariantType.INT32);
        if (v != null) user.admin = v.get_int32 () == 1;
        v = props.lookup_value ("Uid", VariantType.UINT64);
        if (v != null) user.uid = v.get_uint64 ();
        return user;
    }

    public async string own_path () throws Error {
        var bus = yield connection ();
        var reply = yield bus.call (NAME, ROOT, NAME, "FindUserById", new Variant ("(x)", (int64) Posix.getuid ()),
                                    new VariantType ("(o)"), DBusCallFlags.NONE, 10000);
        return reply.get_child_value (0).get_string ();
    }

    public async void call_user (string path, string method, Variant args) throws Error {
        var bus = yield connection ();
        yield bus.call (NAME, path, USER, method, args, null, DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, 120000);
    }

    public async void set_password (string path, string password) throws Error {
        string? hash = hash_password (password);
        if (hash == null) throw new IOError.FAILED ("libxcrypt couldn't hash the password");
        yield call_user (path, "SetPassword", new Variant ("(ss)", hash, ""));
    }

    public async void create (string login, string real_name, bool admin, string password) throws Error {
        var bus = yield connection ();
        var reply = yield bus.call (NAME, ROOT, NAME, "CreateUser", new Variant ("(ssi)", login, real_name, admin ? 1 : 0),
                                    new VariantType ("(o)"), DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, 120000);
        if (password != "") yield set_password (reply.get_child_value (0).get_string (), password);
    }

    public async void remove (UserAccount user, bool files) throws Error {
        var bus = yield connection ();
        yield bus.call (NAME, ROOT, NAME, "DeleteUser", new Variant ("(xb)", (int64) user.uid, files), null,
                        DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, 120000);
    }

    /// Lower case letters, digits, '-' and '_', starting with a letter: what useradd takes everywhere.
    public static bool valid_login (string name) {
        if (name.length == 0 || name.length > 32 || !(name[0] >= 'a' && name[0] <= 'z')) return false;
        for (int i = 0; i < name.length; i++) {
            char c = name[i];
            if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-' || c == '_')) return false;
        }
        return true;
    }

    public static string suggest_login (string real_name) {
        var out_name = new StringBuilder ();
        string first = real_name.strip ().split (" ")[0].down ();
        for (int i = 0; i < first.length && out_name.len < 32; i++) {
            char c = first[i];
            if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) out_name.append_c (c);
        }
        return out_name.str;
    }
}

// Two password fields and a button, in a popover: "the password, and again".
private Gtk.MenuButton password_button (string label, string action, owned PasswordChosen chosen) {
    var button = new Gtk.MenuButton ();
    button.add_css_class ("pill");
    button.label = label;
    button.always_show_arrow = false;
    var pop = new Gtk.Popover ();
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
    box.margin_start = 10;
    box.margin_end = 10;
    box.margin_top = 10;
    box.margin_bottom = 10;
    var first = new Gtk.PasswordEntry ();
    first.show_peek_icon = true;
    first.placeholder_text = "New password";
    first.update_property (Gtk.AccessibleProperty.LABEL, "New password", -1);
    var again = new Gtk.PasswordEntry ();
    again.placeholder_text = "The same again";
    again.update_property (Gtk.AccessibleProperty.LABEL, "New password again", -1);
    var problem = Utility.status_line ();
    var go = Crimson.pill (action);
    go.add_css_class ("accent");
    go.halign = Gtk.Align.END;
    box.append (first);
    box.append (again);
    box.append (problem);
    box.append (go);
    pop.child = box;
    button.popover = pop;
    go.clicked.connect (() => {
        if (first.text.length < 4) { problem.label = "Choose a password of at least 4 characters."; return; }
        if (first.text != again.text) { problem.label = "The two aren't the same."; return; }
        string chosen_text = first.text;
        first.text = "";
        again.text = "";
        problem.label = "";
        pop.popdown ();
        chosen (chosen_text);
    });
    return button;
}

private delegate void PasswordChosen (string password);

private class UsersControls : Gtk.Box {
    private Accounts accounts = new Accounts ();
    private Gtk.Box rows = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Label status = Utility.status_line ();
    private bool sample;

    public UsersControls (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.sample = sample;
        append (rows);
        append (status);
        append (add_button ());
        var note = Crimson.muted ("Administrators can install software and change the system. Changes ask for an administrator's password.");
        note.xalign = 0;
        note.wrap = true;
        append (note);
        if (sample) {
            rows.append (device_row ("avatar-default-symbolic", "Casey (you)", "casey · Administrator",
                                     new Gtk.Widget[] { row_button ("Password…", "Password") }));
            rows.append (device_row ("avatar-default-symbolic", "Robin", "robin · Standard user",
                                     new Gtk.Widget[] { row_icon_button ("user-trash-symbolic", "Remove"), row_button ("Make administrator", "Make administrator"),
                                                        row_button ("Password…", "Password") }));
            return;
        }
        load.begin ();
    }

    private async void load (string message = "") {
        clear_rows (rows);
        try {
            var users = yield accounts.list ();
            foreach (var user in users) rows.append (user_row (user));
            if (rows.get_first_child () == null) device_note (rows, "No accounts were listed.");
            status.label = message;
        } catch (Error error) {
            DBusError.strip_remote_error (error);
            status.label = "Install AccountsService to manage users here (pacman -S accountsservice). " + error.message;
        }
    }

    private Gtk.Widget user_row (UserAccount user) {
        Gtk.Widget[] actions = {};
        if (!user.me) {
            var remove = row_icon_button ("user-trash-symbolic", "Remove " + user.login);
            remove.clicked.connect (() => remove_user.begin (user));
            actions += remove;
            var kind = row_button (user.admin ? "Make standard user" : "Make administrator",
                                   (user.admin ? "Make %s a standard user" : "Make %s an administrator").printf (user.login));
            kind.clicked.connect (() => set_kind.begin (user));
            actions += kind;
        }
        actions += password_button ("Password…", "Set password", (password) => set_password.begin (user, password));
        return device_row ("avatar-default-symbolic", user.shown () + (user.me ? " (you)" : ""),
                           user.login + " · " + (user.admin ? "Administrator" : "Standard user"), actions);
    }

    private async void set_kind (UserAccount user) {
        if (sample) return;
        sensitive = false;
        string message = "%s is %s now.".printf (user.shown (), user.admin ? "a standard user" : "an administrator");
        try { yield accounts.call_user (user.path, "SetAccountType", new Variant ("(i)", user.admin ? 0 : 1)); }
        catch (Error error) { DBusError.strip_remote_error (error); message = "That didn’t change: " + error.message; }
        sensitive = true;
        yield load (message);
    }

    private async void set_password (UserAccount user, string password) {
        if (sample) return;
        sensitive = false;
        string message = "Changed %s's password.".printf (user.shown ());
        try { yield accounts.set_password (user.path, password); }
        catch (Error error) { DBusError.strip_remote_error (error); message = "The password wasn’t changed: " + error.message; }
        sensitive = true;
        yield load (message);
    }

    private async void remove_user (UserAccount user) {
        var window = get_root () as Gtk.Window;
        if (window == null) return;
        int choice = yield Crimson.ask (window, "Remove %s?".printf (user.shown ()),
                                        "Their home folder can be kept on this computer or deleted with the account.",
                                        { "Cancel", "Keep their files", "Delete their files" }, 0, 1, true);
        if (choice < 1) return;
        sensitive = false;
        string message = "Removed %s.".printf (user.shown ());
        try { yield accounts.remove (user, choice == 2); }
        catch (Error error) { DBusError.strip_remote_error (error); message = "Couldn’t remove them: " + error.message; }
        sensitive = true;
        yield load (message);
    }

    private Gtk.MenuButton add_button () {
        var button = new Gtk.MenuButton ();
        button.add_css_class ("pill");
        button.label = "Add a user…";
        button.halign = Gtk.Align.START;
        button.always_show_arrow = false;
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        box.margin_start = 12;
        box.margin_end = 12;
        box.margin_top = 12;
        box.margin_bottom = 12;
        var real = new Gtk.Entry ();
        real.placeholder_text = "Full name";
        real.update_property (Gtk.AccessibleProperty.LABEL, "Full name", -1);
        var login = new Gtk.Entry ();
        login.placeholder_text = "User name, in lower case";
        login.update_property (Gtk.AccessibleProperty.LABEL, "User name", -1);
        bool edited = false;
        real.changed.connect (() => { if (!edited) login.text = Accounts.suggest_login (real.text); });
        login.changed.connect (() => { if (login.text != Accounts.suggest_login (real.text)) edited = true; });
        var password = new Gtk.PasswordEntry ();
        password.show_peek_icon = true;
        password.placeholder_text = "Password";
        password.update_property (Gtk.AccessibleProperty.LABEL, "Password", -1);
        var again = new Gtk.PasswordEntry ();
        again.placeholder_text = "The password again";
        again.update_property (Gtk.AccessibleProperty.LABEL, "Password again", -1);
        var admin = new Gtk.CheckButton.with_label ("Administrator (can install software and change the system)");
        var problem = Utility.status_line ();
        var go = Crimson.pill ("Add user");
        go.add_css_class ("accent");
        go.halign = Gtk.Align.END;
        foreach (var w in new Gtk.Widget[] { real, login, password, again, admin, problem, go }) box.append (w);
        pop.child = box;
        button.popover = pop;
        go.clicked.connect (() => {
            string name = login.text.strip ();
            if (!Accounts.valid_login (name)) { problem.label = "The user name needs lower-case letters and digits, starting with a letter."; return; }
            if (password.text.length < 4) { problem.label = "Choose a password of at least 4 characters."; return; }
            if (password.text != again.text) { problem.label = "The two passwords aren't the same."; return; }
            string secret = password.text, full = real.text.strip ();
            bool administrator = admin.active;
            password.text = "";
            again.text = "";
            problem.label = "";
            pop.popdown ();
            create_user.begin (name, full, administrator, secret);
        });
        return button;
    }

    private async void create_user (string login, string real_name, bool admin, string password) {
        if (sample) return;
        sensitive = false;
        status.label = "Adding %s…".printf (login);
        string message = "Added %s.".printf (real_name != "" ? real_name : login);
        try { yield accounts.create (login, real_name, admin, password); }
        catch (Error error) { DBusError.strip_remote_error (error); message = "Couldn’t add the user: " + error.message; }
        sensitive = true;
        yield load (message);
    }
}

// Your own Linux password: AccountsService, which asks for it (or an administrator's) before changing it.
private class OwnPassword : Gtk.Box {
    private Accounts accounts = new Accounts ();
    private Gtk.Label status = Utility.status_line ();
    private bool sample;

    public OwnPassword (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 8);
        this.sample = sample;
        var button = password_button ("Change my password…", "Change password", (password) => change.begin (password));
        button.halign = Gtk.Align.START;
        append (button);
        append (status);
    }

    private async void change (string password) {
        if (sample) return;
        sensitive = false;
        status.label = "Changing your password…";
        try {
            var path = yield accounts.own_path ();
            yield accounts.set_password (path, password);
            status.label = "Your password is changed. Use it next time you sign in.";
        } catch (Error error) {
            DBusError.strip_remote_error (error);
            status.label = "Your password wasn’t changed: " + error.message;
        }
        sensitive = true;
    }
}
