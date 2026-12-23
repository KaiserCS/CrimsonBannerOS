// SPDX-License-Identifier: GPL-3.0-or-later
// Saved passwords, apart from showing them (passwords.vala). They're kept in the desktop's keyring, through the freedesktop.org
// Secret Service (libsecret), and nowhere in a file of ours. No GTK here, so it's tested by itself (test/password-test.vala).
namespace Online.Passwords {

public class Login : Object {
    /// The origin it's for ("https://example.org"): that very one, and no other.
    public string site { get; construct; }
    public string user { get; construct; }
    /// Null while the keyring is locked.
    public string? password { get; construct; }
    public Login (string site, string user, string? password) { Object (site: site, user: user, password: password); }

    /// The site as it's shown: only what isn't usual about its address is said.
    public string host { owned get { return site.has_prefix ("https://") ? site.substring (8) : site; } }
}

public enum Offer { NONE, SAVE, CHANGE }

/// What to offer when `password` was just used for `user`, given what's saved for the site. `user` becomes the name to save it under.
public Offer offer_for (GenericArray<Login> known, ref string user, string password) {
    if (password == "") return Offer.NONE;
    foreach (var l in known) {
        if (l.user != user) continue;
        // (locked: whether it's the same can't be told, and unlocking it isn't worth a question)
        return l.password == null || l.password == password ? Offer.NONE : Offer.CHANGE;
    }
    if (user != "") return Offer.SAVE;
    // the page didn't show a name, as when a password is being changed
    foreach (var l in known) if (l.password == null || l.password == password) return Offer.NONE;
    if (known.length != 1) return Offer.SAVE;
    user = known[0].user;
    return Offer.CHANGE;
}

public interface Vault : Object {
    /// Those for a site, or all of them; by site, then name. `open`: ask the person to unlock the keyring, if it's locked.
    public abstract async GenericArray<Login> find (string? site, bool open) throws Error;
    /// In place of one with the same site and name.
    public abstract async void save (string site, string user, string password) throws Error;
    public abstract async void remove (string site, string user) throws Error;
}

private int by_site (Login a, Login b) {
    int n = strcmp (a.host, b.host);
    return n != 0 ? n : a.user.collate (b.user);
}

/// GNOME Keyring, KeePassXC, KWallet: whichever the desktop runs.
public class Keyring : Object, Vault {
    private static Secret.Schema schema () {
        return new Secret.Schema ("org.redstaros.Online.Login", Secret.SchemaFlags.NONE,
            "site", Secret.SchemaAttributeType.STRING, "user", Secret.SchemaAttributeType.STRING);
    }

    private static HashTable<string, string> about (string? site, string? user) {
        var t = new HashTable<string, string> (str_hash, str_equal);
        if (site != null) t["site"] = site;
        if (user != null) t["user"] = user;
        return t;
    }

    public async GenericArray<Login> find (string? site, bool open) throws Error {
        var how = Secret.SearchFlags.ALL | Secret.SearchFlags.LOAD_SECRETS;
        if (open) how |= Secret.SearchFlags.UNLOCK;
        var found = yield Secret.password_searchv (schema (), about (site, null), how, null);
        var all = new GenericArray<Login> ();
        foreach (var r in found) {
            var what = r.attributes;
            if (what["site"] == null || what["user"] == null) continue;
            string? password = null;
            var item = r as Secret.Item;
            if (item == null || !item.locked) {
                var secret = yield r.retrieve_secret (null);
                if (secret != null) password = secret.get_text ();
            }
            all.add (new Login (what["site"], what["user"], password));
        }
        all.sort_with_data (by_site);
        return all;
    }

    public async void save (string site, string user, string password) throws Error {
        var l = new Login (site, user, null);
        yield Secret.password_storev (schema (), about (site, user), Secret.COLLECTION_DEFAULT,
            user != "" ? "%s on %s (Crimson Online)".printf (user, l.host) : "%s (Crimson Online)".printf (l.host), password, null);
    }

    public async void remove (string site, string user) throws Error { yield Secret.password_clearv (schema (), about (site, user), null); }
}

/// Only for as long as the program runs: for tests, which mustn't touch the person's keyring.
public class Pretend : Object, Vault {
    private GenericArray<Login> all = new GenericArray<Login> ();
    public bool locked = false;
    /// What the person does when asked to unlock it.
    public bool unlocks = true;

    public async GenericArray<Login> find (string? site, bool open) throws Error {
        if (open && unlocks) locked = false;
        var some = new GenericArray<Login> ();
        foreach (var l in all) if (site == null || l.site == site) some.add (new Login (l.site, l.user, locked ? null : l.password));
        some.sort_with_data (by_site);
        return some;
    }

    public async void save (string site, string user, string password) throws Error {
        yield remove (site, user);
        all.add (new Login (site, user, password));
    }

    public async void remove (string site, string user) throws Error {
        for (int i = all.length - 1; i >= 0; i--) if (all[i].site == site && all[i].user == user) all.remove_index (i);
    }
}

}
