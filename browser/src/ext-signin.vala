// SPDX-License-Identifier: GPL-3.0-or-later
// An extension asks the person to sign in to another service (identity.launchWebAuthFlow): a window with that service's own page,
// whose address is always shown. The extension sees nothing of it but the address the service sends the person back to in the
// end, and only when that's the extension's.
namespace Online.Ext {

public class SignIn : Gtk.Window {
    private string[] ends;
    private string? result;
    private bool over;
    private SourceFunc? resume;
    private Gtk.Label place = new Gtk.Label ("");
    private WebKit.WebView view;
    private Runner runner;
    private ulong following;

    /// Where a service sends people back to, as Firefox has it: makers give each service this address beforehand. It's
    /// worked out from the extension's name there, and nothing is ever fetched from it.
    public static string home (Extension x) { return "https://%s.extensions.allizom.org/".printf (name_of (x)); }
    private static string name_of (Extension x) { return Checksum.compute_for_string (ChecksumType.SHA1, x.manifest.gecko_id); }

    /// The address it ended at.
    public static async string flow (App app, Extension x, string url, bool shown) throws Error {
        if (x.manifest.gecko_id == "") throw new IOError.NOT_SUPPORTED ("It has no id to come back to");
        if (!url.has_prefix ("https://") && !Choice.is_here (url)) throw new IOError.PERMISSION_DENIED ("Only an encrypted page can be signed in to");
        string[] ends = { home (x), "http://127.0.0.1/mozoauth2/" + name_of (x) };
        string? back = null;
        var query = Uri.parse (url, UriFlags.ENCODED).get_query ();
        if (query != null) back = Uri.parse_params (query, -1, "&", UriParamsFlags.WWW_FORM)["redirect_uri"];
        if (back != null && !back.has_prefix (ends[0]) && !back.has_prefix (ends[1])) throw new IOError.PERMISSION_DENIED ("redirect_uri isn't this extension's");
        var w = new SignIn (app, x, ends);
        return yield w.run (url, shown);
    }

    private SignIn (App app, Extension x, string[] ends) {
        Object (application: app, title: "Sign In for " + x.name, default_width: 560, default_height: 680, transient_for: app.active_window);
        this.ends = ends;
        Crimson.glass_window (this);
        add_css_class ("online-window");
        view = (WebKit.WebView) Object.new (typeof (WebKit.WebView), "network-session", app.session, "settings", app.web_settings);
        view.vexpand = true;
        view.update_property (Gtk.AccessibleProperty.LABEL, title, -1);
        view.decide_policy.connect (decide);
        view.permission_request.connect ((req) => { req.deny (); return true; });
        view.load_changed.connect (() => { place.label = host (view.uri); });
        view.close.connect (() => finish (null));
        place.xalign = 0;
        place.hexpand = true;
        place.ellipsize = Pango.EllipsizeMode.START;            // the end says whose it is
        place.add_css_class ("heading");
        var top = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        top.margin_start = top.margin_end = 16;
        top.margin_top = top.margin_bottom = 10;
        top.append (place);
        top.append (Crimson.muted ("%s asked for this. It can't see what you type here.".printf (x.name)));
        Crimson.on_glass (top);
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        box.append (top);
        box.append (Crimson.deck_sheet (view, "under-bar"));
        child = box;
        close_request.connect (() => { finish (null); return false; });
        // closed with the extension, when it's taken off
        runner = app.extensions;
        following = runner.changed.connect (() => { if (!x.running) finish (null); });
    }

    private async string run (string url, bool shown) throws Error {
        view.load_uri (url);
        uint late = 0;
        if (shown) present ();
        else late = Timeout.add_seconds (30, () => { late = 0; finish (null); return Source.REMOVE; });       // it works only when there's nothing to ask
        resume = run.callback;
        yield;
        if (late != 0) Source.remove (late);
        runner.disconnect (following);
        view.stop_loading ();
        destroy ();
        if (result == null) throw new IOError.CANCELLED (shown ? "The person closed the window" : "The person has to be asked");
        return result;
    }

    private void finish (string? at) {
        if (over) return;
        over = true;
        result = at;
        Idle.add ((owned) resume);
    }

    private bool decide (WebKit.PolicyDecision d, WebKit.PolicyDecisionType type) {
        if (type == WebKit.PolicyDecisionType.RESPONSE) {
            if (((WebKit.ResponsePolicyDecision) d).is_mime_type_supported ()) return false;
            d.ignore ();
            return true;
        }
        var to = ((WebKit.NavigationPolicyDecision) d).get_navigation_action ().get_request ().uri;
        foreach (unowned string end in ends) if (to.has_prefix (end)) { d.ignore (); finish (to); return true; }
        return false;
    }
}

}
