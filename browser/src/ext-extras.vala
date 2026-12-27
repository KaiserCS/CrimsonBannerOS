// SPDX-License-Identifier: GPL-3.0-or-later
// What an extension may do to the browser itself: its own keys, the history and the cache, a window to sign in with, and
// knowing when the screen is locked. Each needs its word in the manifest, but for the keys.
namespace Online.Ext {

private class Extras : Object {
    private unowned App app;
    private unowned Runner runner;
    private DBusConnection? system;
    private string lock_state = "active";
    public Saves saves;

    public Extras (App app, Runner runner) { this.app = app; this.runner = runner; saves = new Saves (app, runner); }

    /// What each needs in the manifest.
    private const string[,] ACTS = { { "commands.", "" }, { "history.", "history" }, { "cache.", "browsingData" }, { "identity.", "identity" }, { "idle.", "idle" },
        { "downloads.", "downloads" }, { "search.", "search" }, { "dns.", "dns" }, { "data.", "browsingData" } };

    public static bool has (string name) {
        for (int i = 0; i < ACTS.length[0]; i++) if (name.has_prefix (ACTS[i, 0])) return true;
        return false;
    }

    public async string? act (Extension x, string name, Args a) throws Error {
        for (int i = 0; i < ACTS.length[0]; i++)
            if (name.has_prefix (ACTS[i, 0]) && ACTS[i, 1] != "" && !x.manifest.has (ACTS[i, 1])) throw new IOError.PERMISSION_DENIED ("Its manifest doesn't ask for %s", ACTS[i, 1]);
        if (name.has_prefix ("downloads.")) return yield saves.act (x, name, a);
        switch (name) {
        case "commands.all": {
            var list = new Json.Array ();
            for (int i = 0; i < x.manifest.commands.length; i++) {
                var c = x.manifest.commands[i];
                var o = new Json.Object ();
                o.set_string_member ("name", c.name);
                o.set_string_member ("description", c.description);
                o.set_string_member ("shortcut", runner.key_for (x, c));
                list.add_object_element (o);
            }
            var n = new Json.Node (Json.NodeType.ARRAY);
            n.set_array (list);
            return Json.to_string (n, false);
        }
        case "commands.set": {
            Command? c = null;
            for (int i = 0; i < x.manifest.commands.length; i++) if (x.manifest.commands[i].name == a.text (0)) c = x.manifest.commands[i];
            if (c == null) throw new IOError.NOT_FOUND ("No command %s", a.text (0) ?? "");
            var key = a.text (1);
            if (key != null && key != "") {
                key = Shortcuts.read (key);
                if (key == null) throw new IOError.INVALID_ARGUMENT ("%s can't be a shortcut", a.text (1));
            }
            x.choose_key (c.name, key);
            runner.look_again ();
            return null;
        }
        case "commands.open":
            app.show_extensions (app.active_window);
            return null;
        case "history.add":
            app.store.record_visit (web (a.text (0)), a.text (1), false);
            return null;
        case "history.delete":
            app.forget_page (web (a.text (0)));
            return null;
        case "history.clear":
            app.activate_action ("clear-history", null);
            return null;
        case "cache.clear":
            yield app.clear_cache ();
            return null;
        case "data.clear": {
            // the kinds as `browsingData` names them, and since when, in milliseconds
            string[] what = {};
            foreach (var kind in a.texts (0) ?? new string[] {}) switch (kind) {
            case "cache": what += "cache"; break;
            case "cookies": case "localStorage": case "indexedDB": case "serviceWorkers": if (!("cookies" in what)) what += "cookies"; break;
            case "history": app.activate_action ("clear-history", null); break;
            }
            var ago = a.node (1) != null ? (int64) (a.object (1).get_double_member_with_default ("ago", 0) * 1000) : 0;
            yield app.clear_data (what, ago, false);
            return null;
        }
        case "search.now": {
            var q = (a.text (0) ?? "").strip ();
            if (q == "") throw new IOError.INVALID_ARGUMENT ("Nothing to search for");
            app.ordinary_window ().add_tab (search_url (q, app.store.search_template ()), true);
            return null;
        }
        case "search.engine":
            return quoted (app.store.settings ().search_engine);
        case "dns.resolve": {
            var host = a.text (0) ?? "";
            var list = new Json.Array ();
            foreach (var at in yield Resolver.get_default ().lookup_by_name_async (host)) list.add_string_element (at.to_string ());
            var n = new Json.Node (Json.NodeType.ARRAY);
            n.set_array (list);
            return Json.to_string (n, false);
        }
        case "identity.flow":
            return quoted (yield SignIn.flow (app, x, a.text (0) ?? "", a.yes (1)));
        case "idle.state":
            yield look ();
            return quoted (lock_state);
        }
        throw new IOError.NOT_SUPPORTED ("Crimson Online doesn't offer %s", name);
    }

    private static string web (string? url) throws Error {
        if (url == null || !url.has_prefix ("https://") && !url.has_prefix ("http://")) throw new IOError.INVALID_ARGUMENT ("Only web pages are in the history");
        return url;
    }

    // ── the lock ──

    /// Follows the session's lock, which the shell tells logind of. Without logind it's never locked, as far as we know.
    public async void watch () {
        if (system != null) return;
        try { system = yield Bus.get (BusType.SYSTEM); } catch (Error e) { return; }
        system.signal_subscribe ("org.freedesktop.login1", "org.freedesktop.DBus.Properties", "PropertiesChanged", null, "org.freedesktop.login1.Session",
            DBusSignalFlags.NONE, () => look.begin ());
        yield look ();
    }

    private async void look () {
        if (system == null) return;
        var now = "active";
        try {
            var got = yield system.call ("org.freedesktop.login1", "/org/freedesktop/login1/session/auto", "org.freedesktop.DBus.Properties", "Get",
                new Variant ("(ss)", "org.freedesktop.login1.Session", "LockedHint"), new VariantType ("(v)"), DBusCallFlags.NONE, 5000);
            if (got.get_child_value (0).get_variant ().get_boolean ()) now = "locked";
        } catch (Error e) { }
        if (now == lock_state) return;
        lock_state = now;
        runner.tell_those ("idle", "idle", "[\"" + now + "\"]");
    }
}

}
