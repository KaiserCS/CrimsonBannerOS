// SPDX-License-Identifier: GPL-3.0-or-later
// What sites ask for (the camera, a location…): asked once per site, the answer remembered. A private window's answers
// stay in memory, for that window only, until it closes.
namespace Online {

public class Permissions : Object {
    private unowned Store store;
    /// "host|kind" to the answer; null in an ordinary window, whose answers go in the store.
    private HashTable<string, bool>? answers;

    public Permissions (Store store, bool private_window) {
        this.store = store;
        if (private_window) answers = new HashTable<string, bool> (str_hash, str_equal);
    }

    /// 1 allowed, 0 blocked, -1 not asked yet.
    public int known (string site, string kind) {
        if (answers == null) return store.permission (site, kind);
        var key = site + "|" + kind;
        return !answers.contains (key) ? -1 : answers[key] ? 1 : 0;
    }

    public void remember (string site, string kind, bool allow) {
        if (answers != null) answers[site + "|" + kind] = allow;
        else store.set_permission (site, kind, allow);
    }

    /// The kind as it's stored, and what the site wants in words; null for what's never allowed.
    private static string? kind_of (WebKit.PermissionRequest req, out string what) {
        what = "";
        if (req is WebKit.GeolocationPermissionRequest) { what = "know your location"; return "geolocation"; }
        if (req is WebKit.NotificationPermissionRequest) { what = "show notifications"; return "notifications"; }
        if (req is ClipboardPermissionRequest) { what = "read your clipboard"; return "clipboard"; }
        if (req is WebKit.MediaKeySystemPermissionRequest) { what = "play protected (DRM) media"; return "drm"; }
        if (req is WebKit.UserMediaPermissionRequest) {
            var media = (WebKit.UserMediaPermissionRequest) req;
            bool cam = media.is_for_video_device, mic = media.is_for_audio_device;
            what = cam && mic ? "use your camera and microphone" : cam ? "use your camera" : "use your microphone";
            return cam && mic ? "camera+microphone" : cam ? "camera" : "microphone";
        }
        return null;
    }

    public async void ask (WebKit.PermissionRequest req, string site, Gtk.Window parent, bool quiet) {
        if (req is WebKit.PointerLockPermissionRequest) { req.allow (); return; }      // games: Esc releases it
        string what;
        var kind = kind_of (req, out what);
        if (kind == null) { req.deny (); return; }
        int answer = known (site, kind);
        if (answer < 0 && !quiet) {
            answer = yield Crimson.ask (parent, "Let %s %s?".printf (site != "" ? site : "this page", what),
                answers != null ? "Your answer is forgotten when this private window closes." : "Crimson Online remembers your answer for this site.",
                { "Block", "Allow" }, 0, 1, true);
            if (site != "") remember (site, kind, answer == 1);
        }
        if (answer == 1) req.allow (); else req.deny ();
    }
}

}
