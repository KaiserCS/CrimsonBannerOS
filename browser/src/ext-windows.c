/* SPDX-License-Identifier: GPL-3.0-or-later
 * An extension's background and its other pages reach into each other's windows elsewhere (getBackgroundPage), and many made
 * for Firefox do. The browser puts such pages in one process (extensions.vala). There the background leaves its window here
 * by the part of the API that runs in it before its own scripts, and the others pick it up. Each finds only the window left
 * at its own address, which no other extension has. */
#include "ext-windows.h"

#define SCHEME "crimson-extension://"

static GHashTable *windows;             /* an extension's address: its background's window */

static char *house_of (WebKitWebPage *page) {
  const char *uri = webkit_web_page_get_uri (page);
  if (!uri || !g_str_has_prefix (uri, SCHEME)) return NULL;
  const char *rest = uri + strlen (SCHEME), *end = strchr (rest, '/');
  return end ? g_strndup (rest, (gsize) (end - rest)) : NULL;
}

/* With the background's own window it's kept, and with nothing it's given. */
static JSCValue *share (JSCValue *window, WebKitWebPage *page) {
  JSCContext *here = jsc_context_get_current ();
  g_autofree char *house = house_of (page);
  if (!house) return jsc_value_new_undefined (here);
  if (!windows) windows = g_hash_table_new_full (g_str_hash, g_str_equal, g_free, g_object_unref);
  if (jsc_value_is_object (window)) {
    g_hash_table_replace (windows, g_steal_pointer (&house), g_object_ref (window));
    return jsc_value_new_undefined (here);
  }
  JSCValue *kept = g_hash_table_lookup (windows, house);
  return kept ? g_object_ref (kept) : jsc_value_new_undefined (here);
}

static void cleared (WebKitScriptWorld *world, WebKitWebPage *page, WebKitFrame *frame, gpointer data) {
  g_autofree char *house = webkit_frame_is_main_frame (frame) ? house_of (page) : NULL;
  if (!house) return;
  g_autoptr (JSCContext) context = webkit_frame_get_js_context_for_script_world (frame, world);
  g_autoptr (JSCValue) f = jsc_value_new_function (context, "", G_CALLBACK (share), g_object_ref (page), g_object_unref, JSC_TYPE_VALUE, 1, JSC_TYPE_VALUE);
  jsc_context_set_value (context, "__crimson_window", f);
}

void online_ext_windows_follow (void) {
  g_signal_connect (webkit_script_world_get_default (), "window-object-cleared", G_CALLBACK (cleared), NULL);
}
