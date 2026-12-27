// SPDX-License-Identifier: GPL-3.0-or-later
// Cordon (blocker/) as the browser's own blocker: asking it things, and the sites where the person has blocking off. The
// browser's list of those (store.h) and Cordon's own say the same, so that what blocks in Cordon's absence knows them too.
// Theater Mode is built with this as well (apps/theater/src/cordon.vala), so there are no windows here.
namespace Online.Ext {

/// One question to Cordon, as from a page of its own.
internal async Json.Object? ask_cordon (Extension x, string js, VariantDict v) throws Error {
    if (x.background == null) throw new IOError.CLOSED ("Cordon isn't running");
    var got = yield x.background.call_async_javascript_function ("""
        if (typeof vAPI !== 'object' || !vAPI.messaging) return null;       // still starting
        const ask = msg => vAPI.messaging.onDispatch({ channel: 'popupPanel', msg }, { origin: location.origin, url: location.href });
        """ + js, -1, v.end (), null, null, null);
    if (!got.is_string ()) return null;
    var p = new Json.Parser ();
    p.load_from_data (got.to_string ());
    return Manifest.as_object (p.get_root ());
}

/// Blocking on or off for whole sites, as the switch at the top of its panel does. False while it's still starting.
internal async bool cordon_told (Extension x, string[] sites, bool off) {
    if (x.background == null) return false;
    var list = new Json.Array ();
    foreach (unowned string s in sites) if (Pattern.is_host (s)) list.add_string_element (s);
    var o = new Json.Object ();
    o.set_array_member ("sites", list);
    o.set_boolean_member ("off", off);
    var v = new VariantDict ();
    v.insert ("wish", "s", object_text (o));
    try {
        return (yield ask_cordon (x, """
            const { default: engine } = await import(location.origin + '/js/background.js');
            await engine.isReadyPromise;
            const { sites, off } = JSON.parse(wish);
            for (const site of sites) engine.toggleTrustedStatus(`https://${site}/`, '', off);
            return '{}';
            """, v)) != null;
    } catch (Error e) { return false; }
}

/// Whether it has blocking off on `url`, by any of its rules for that; null when it can't say.
internal async bool? cordon_off_on (Extension x, string url) {
    var v = new VariantDict ();
    v.insert ("page", "s", url);
    try {
        var o = yield ask_cordon (x, """
            const { default: engine } = await import(location.origin + '/js/background.js');
            await engine.isReadyPromise;
            return JSON.stringify({ off: engine.isTrustedSite(page) });
            """, v);
        return o != null ? (bool?) Manifest.flag (o, "off") : null;
    } catch (Error e) { return null; }
}

}
