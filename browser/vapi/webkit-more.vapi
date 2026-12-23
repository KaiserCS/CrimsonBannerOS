/* What WebKitGTK has and Vala 0.56's bindings for it don't. */
[CCode (cheader_filename = "webkit/webkit.h")]
namespace WebKitMore {
    /* the same object as WebKit.CookieManager */
    [CCode (cname = "WebKitCookieManager", type_id = "webkit_cookie_manager_get_type ()")]
    public class CookieJar : GLib.Object {
        [CCode (cname = "webkit_cookie_manager_get_all_cookies", finish_name = "webkit_cookie_manager_get_all_cookies_finish")]
        public async GLib.List<Soup.Cookie> get_all_cookies (GLib.Cancellable? cancellable = null) throws GLib.Error;
    }
}
