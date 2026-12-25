/* What WebKitGTK has and Vala 0.56's bindings for it don't. */
[CCode (cheader_filename = "webkit/webkit.h")]
namespace WebKitMore {
    [Compact]
    [CCode (cname = "WebKitFeature", ref_function = "webkit_feature_ref", unref_function = "webkit_feature_unref")]
    public class Feature {
        public string identifier { [CCode (cname = "webkit_feature_get_identifier")] get; }
    }
    [Compact]
    [CCode (cname = "WebKitFeatureList", ref_function = "webkit_feature_list_ref", unref_function = "webkit_feature_list_unref")]
    public class FeatureList {
        [CCode (cname = "webkit_settings_get_all_features")]
        public static FeatureList all ();
        public size_t length { [CCode (cname = "webkit_feature_list_get_length")] get; }
        [CCode (cname = "webkit_feature_list_get")]
        public unowned Feature get (size_t i);
    }
    [CCode (cname = "webkit_settings_set_feature_enabled")]
    public void set_feature (WebKit.Settings settings, Feature feature, bool on);

    /* the same object as WebKit.CookieManager */
    [CCode (cname = "WebKitCookieManager", type_id = "webkit_cookie_manager_get_type ()")]
    public class CookieJar : GLib.Object {
        [CCode (cname = "webkit_cookie_manager_get_all_cookies", finish_name = "webkit_cookie_manager_get_all_cookies_finish")]
        public async GLib.List<Soup.Cookie> get_all_cookies (GLib.Cancellable? cancellable = null) throws GLib.Error;
    }
}
