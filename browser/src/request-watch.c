/* SPDX-License-Identifier: GPL-3.0-or-later
 * The part of Crimson Online that runs beside each page, in WebKit's web process, and asks the browser about every request
 * the page is about to make, so that an extension can stop, turn aside or change it (ext-requests.vala decides). WebKit
 * offers this only here, and the request waits for the answer. Once a new page has come it asks nothing while no
 * extension is watching, and when the browser doesn't answer the request goes ahead. It decides nothing itself, and nothing
 * here is secret from the page.
 *
 * Over a socket in the person's runtime folder, each way: a 32-bit length, then a serialised GVariant.
 *   to the browser    (stssba(ss))  its password, the page's id, method, address, was it turned here, headers
 *   back              (bsa(ss)as)   stop it, another address or "", headers to set, headers to take out */
#include <string.h>
#include <gio/gunixsocketaddress.h>
#include <webkit/webkit-web-process-extension.h>
#include "screen-reader.h"
#include "selection.h"
#include "ext-windows.h"

#define ANSWER_LIMIT (1 << 20)
#define WAIT_SECONDS 6

static char *address, *password;
static gboolean watching;
static GSocketConnection *line;

static void hang_up (void) { g_clear_object (&line); }

static gboolean call (void) {
  if (line) return TRUE;
  g_autoptr (GSocketClient) client = g_socket_client_new ();
  g_autoptr (GSocketAddress) at = g_unix_socket_address_new (address);
  g_socket_client_set_timeout (client, WAIT_SECONDS);
  line = g_socket_client_connect (client, G_SOCKET_CONNECTABLE (at), NULL, NULL);
  return line != NULL;
}

/* The browser's answer to `question` (taken), or NULL. */
static GVariant *ask (GVariant *question) {
  g_autoptr (GVariant) q = g_variant_ref_sink (question);
  if (!call ()) return NULL;
  GOutputStream *out = g_io_stream_get_output_stream (G_IO_STREAM (line));
  GInputStream *in = g_io_stream_get_input_stream (G_IO_STREAM (line));
  guint32 size = (guint32) g_variant_get_size (q);
  gsize got = 0;
  if (!g_output_stream_write_all (out, &size, sizeof size, NULL, NULL, NULL)
      || !g_output_stream_write_all (out, g_variant_get_data (q), g_variant_get_size (q), NULL, NULL, NULL)
      || !g_input_stream_read_all (in, &size, sizeof size, &got, NULL, NULL) || got != sizeof size || size > ANSWER_LIMIT) {
    hang_up ();
    return NULL;
  }
  g_autofree guint8 *bytes = g_malloc (size + 1);
  if (!g_input_stream_read_all (in, bytes, size, &got, NULL, NULL) || got != size) { hang_up (); return NULL; }
  g_autoptr (GBytes) whole = g_bytes_new_take (g_steal_pointer (&bytes), size);
  g_autoptr (GVariant) raw = g_variant_ref_sink (g_variant_new_from_bytes (G_VARIANT_TYPE ("(bsa(ss)as)"), whole, FALSE));
  return g_variant_get_normal_form (raw);
}

static void add_header (const char *name, const char *value, gpointer list) {
  if (g_utf8_validate (name, -1, NULL) && g_utf8_validate (value, -1, NULL)) g_variant_builder_add (list, "(ss)", name, value);
}

static gboolean send_request (WebKitWebPage *page, WebKitURIRequest *request, WebKitURIResponse *turned, gpointer data) {
  const char *uri = webkit_uri_request_get_uri (request), *in = webkit_web_page_get_uri (page);
  if (!watching || !uri || !(g_str_has_prefix (uri, "http://") || g_str_has_prefix (uri, "https://"))) return FALSE;
  if (in && g_str_has_prefix (in, "crimson-extension:")) return FALSE;
  SoupMessageHeaders *headers = webkit_uri_request_get_http_headers (request);
  GVariantBuilder list;
  g_variant_builder_init (&list, G_VARIANT_TYPE ("a(ss)"));
  if (headers) soup_message_headers_foreach (headers, add_header, &list);
  const char *method = webkit_uri_request_get_http_method (request);
  g_autoptr (GVariant) answer = ask (g_variant_new ("(stssba(ss))", password, webkit_web_page_get_id (page), method ? method : "GET", uri, turned != NULL, &list));
  if (!answer) return FALSE;
  gboolean stop;
  const char *to, *name, *value;
  g_autoptr (GVariantIter) set = NULL, out = NULL;
  g_variant_get (answer, "(b&sa(ss)as)", &stop, &to, &set, &out);
  if (stop) return TRUE;
  if (*to) webkit_uri_request_set_uri (request, to);
  if (headers) {
    while (g_variant_iter_next (out, "&s", &name)) soup_message_headers_remove (headers, name);
    while (g_variant_iter_next (set, "(&s&s)", &name, &value)) soup_message_headers_replace (headers, name, value);
  }
  return FALSE;
}

static gboolean told (WebKitWebPage *page, WebKitUserMessage *message, gpointer data) {
  if (strcmp (webkit_user_message_get_name (message), "crimson-watch") != 0) return FALSE;
  GVariant *on = webkit_user_message_get_parameters (message);
  if (on && g_variant_is_of_type (on, G_VARIANT_TYPE_BOOLEAN)) watching = g_variant_get_boolean (on);
  if (!watching) hang_up ();
  return TRUE;
}

static void page_created (WebKitWebProcessExtension *process, WebKitWebPage *page, gpointer data) {
  watching = TRUE;    /* WebKit keeps processes to use again, and one without a page isn't told. It's told once this page has come */
  g_signal_connect (page, "send-request", G_CALLBACK (send_request), NULL);
  g_signal_connect (page, "user-message-received", G_CALLBACK (told), NULL);
  online_selection_follow (page);
}

G_MODULE_EXPORT void webkit_web_process_extension_initialize_with_user_data (WebKitWebProcessExtension *process, const GVariant *data);
void webkit_web_process_extension_initialize_with_user_data (WebKitWebProcessExtension *process, const GVariant *data) {
  online_screen_reader_guard ();
  online_ext_windows_follow ();
  if (!data || !g_variant_is_of_type ((GVariant *) data, G_VARIANT_TYPE ("(ss)"))) return;
  g_variant_get ((GVariant *) data, "(ss)", &address, &password);
  g_signal_connect (process, "page-created", G_CALLBACK (page_created), NULL);
}
