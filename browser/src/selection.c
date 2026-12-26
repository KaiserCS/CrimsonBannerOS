/* SPDX-License-Identifier: GPL-3.0-or-later
 * The words selected in a page, handed to the browser with the right-click menu that opens over them, so that the menu can
 * offer to search for them (search-menu.vala). The menu is made at once, and only here can the page be asked as quickly.
 * They go no further than the browser. What's in a password box is never read. */
#include "selection.h"

/* More than anyone searches for. Without an end to it, Select All on a long page would send all of it. */
#define LONGEST "2000"

static const char script[] =
  "(node => {"
  "  const page = node.ownerDocument || node;"
  "  let box = page.activeElement;"
  "  while (box && box.shadowRoot && box.shadowRoot.activeElement) box = box.shadowRoot.activeElement;"
  "  if (box && box.localName === 'input' && box.type === 'password') return '';"
  "  if (box && (box.localName === 'input' || box.localName === 'textarea') && box.selectionStart < box.selectionEnd)"
  "    return box.value.slice(box.selectionStart, box.selectionEnd).trim().slice(0, " LONGEST ");"
  "  return String(page.getSelection()).trim().slice(0, " LONGEST ");"
  "})";

static gboolean menu_opens (WebKitWebPage *page, WebKitContextMenu *menu, WebKitWebHitTestResult *hit, gpointer data) {
  static WebKitScriptWorld *world;                     /* the page's own scripts can't reach into it */
  if (!webkit_web_hit_test_result_context_is_selection (hit)) return FALSE;
  if (!world) world = webkit_script_world_new ();
  g_autoptr (JSCValue) node = webkit_web_hit_test_result_get_js_node (hit, world);
  if (!node || !jsc_value_is_object (node)) return FALSE;
  JSCContext *context = jsc_value_get_context (node);
  g_autoptr (JSCValue) read = jsc_context_evaluate (context, script, -1);
  g_autoptr (JSCValue) words = jsc_value_function_call (read, JSC_TYPE_VALUE, node, G_TYPE_NONE);
  if (jsc_context_get_exception (context)) { jsc_context_clear_exception (context); return FALSE; }
  if (!words || !jsc_value_is_string (words)) return FALSE;
  g_autofree char *text = jsc_value_to_string (words);
  if (text && *text && g_utf8_validate (text, -1, NULL)) webkit_context_menu_set_user_data (menu, g_variant_new_string (text));
  return FALSE;
}

void online_selection_follow (WebKitWebPage *page) { g_signal_connect (page, "context-menu", G_CALLBACK (menu_opens), NULL); }
