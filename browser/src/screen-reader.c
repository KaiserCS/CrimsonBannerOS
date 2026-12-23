/* SPDX-License-Identifier: GPL-3.0-or-later
 * A way round a fault in WebKitGTK that ends a page's process when a screen reader reads it (seen in 2.52.6).
 *
 * WebKit answers "which line is at this place?", "how does the text look here?" and "what's selected?" with places it looks up in a
 * table as long as the text (UTF16OffsetToUTF8 in AccessibilityObjectTextAtspi.cpp). For some content, such as a label with a password box in it, the place
 * is past the table's end, and WebKit stops the process rather than read there. It only uses the table for text with a character past
 * U+00FF, which includes U+FFFC, the mark for a box, picture or link inside the text.
 *
 * So those questions are looked at before WebKit gets them. The text is asked for first, which is safe. If the answer can't go wrong
 * the question goes on to WebKit. If it could, it's answered here, more plainly: lines end at the marks and line breaks, and nothing
 * is said of the text's looks, or of a selection outside a box one types in. Everything else is untouched.
 *
 * To take this out: when WebKitGTK is fixed, remove this file, its test and the call in request-watch.c. */
#include <string.h>
#include <gio/gio.h>
#include "screen-reader.h"

#define TEXT "org.a11y.atspi.Text"
#define EDITABLE 7	/* ATSPI_STATE_EDITABLE */
#define THING 0xFFFC

gboolean online_text_plain(const char *text)
{
	for (; *text; text = g_utf8_next_char(text))
		if (g_utf8_get_char(text) > 0xFF) return FALSE;
	return TRUE;
}

static gboolean apart(gunichar c, gboolean word) { return c == THING || c == '\n' || (word && g_unichar_isspace(c)); }

char *online_text_piece(const char *text, int offset, gboolean word, int *start, int *end)
{
	*start = *end = 0;
	glong n;
	g_autofree gunichar *c = g_utf8_to_ucs4_fast(text, -1, &n);
	if (offset < 0 || offset > n || !n) return g_strdup("");
	int a = MIN(offset, (int)n - 1), b;
	if (word && c[a] != THING)
		while (a > 0 && g_unichar_isspace(c[a]) && c[a - 1] != THING) a--;	/* a space belongs to the word before it */
	if (c[a] == THING) b = a + 1;
	else {
		while (a > 0 && !apart(c[a - 1], word)) a--;
		for (b = a; b < n && !apart(c[b], word); b++);
		while (b < n && c[b] != THING && (word ? g_unichar_isspace(c[b]) : c[b] == '\n')) {
			b++;
			if (!word) break;
		}
	}
	*start = a;
	*end = b;
	return g_utf8_substring(text, a, b);
}

/* ── the questions ── */

typedef struct {
	GDBusConnection *bus;
	GDBusMessage *question;
} Asked;

static void asked_free(Asked *a)
{
	g_object_unref(a->bus);
	g_object_unref(a->question);
	g_free(a);
}
G_DEFINE_AUTOPTR_CLEANUP_FUNC(Asked, asked_free)

static void answer(Asked *a, GVariant *body)
{
	g_autoptr(GDBusMessage) m = g_dbus_message_new_method_reply(a->question);
	g_dbus_message_set_body(m, body);
	g_dbus_connection_send_message(a->bus, m, G_DBUS_SEND_MESSAGE_FLAGS_NONE, NULL, NULL);
}

static void pass_on(GObject *bus, GAsyncResult *r, gpointer data)
{
	g_autoptr(Asked) a = data;
	g_autoptr(GError) e = NULL;
	g_autoptr(GVariant) got = g_dbus_connection_call_finish(G_DBUS_CONNECTION(bus), r, &e);
	if (got) { answer(a, got); return; }
	g_autoptr(GDBusMessage) m = g_dbus_message_new_method_error_literal(a->question, "org.freedesktop.DBus.Error.Failed", e->message);
	g_dbus_connection_send_message(a->bus, m, G_DBUS_SEND_MESSAGE_FLAGS_NONE, NULL, NULL);
}

/* Asked by us, over the bus, of the same object: look() lets our own questions through. */
static void ask(Asked *a, const char *in, const char *method, GVariant *with, GAsyncReadyCallback then)
{
	g_dbus_connection_call(a->bus, g_dbus_connection_get_unique_name(a->bus), g_dbus_message_get_path(a->question), in, method,
		with, NULL, G_DBUS_CALL_FLAGS_NONE, 5000, NULL, then, a);
}

static void let_through(Asked *a)
{
	ask(a, g_dbus_message_get_interface(a->question), g_dbus_message_get_member(a->question), g_dbus_message_get_body(a->question), pass_on);
}

static gboolean about_selection(const char *method) { return !strcmp(method, "GetNSelections") || !strcmp(method, "GetSelection") || !strcmp(method, "Get"); }

/* Where one types, the places are right, and a screen reader can't do without them. */
static void have_state(GObject *bus, GAsyncResult *r, gpointer data)
{
	g_autoptr(Asked) a = data;
	const char *method = g_dbus_message_get_member(a->question);
	g_autoptr(GVariant) got = g_dbus_connection_call_finish(G_DBUS_CONNECTION(bus), r, NULL);
	guint32 state = 0;
	if (got && g_variant_is_of_type(got, G_VARIANT_TYPE("(au)"))) {
		g_autoptr(GVariant) list = g_variant_get_child_value(got, 0);
		if (g_variant_n_children(list)) g_variant_get_child(list, 0, "u", &state);
	}
	if (state & (1u << EDITABLE)) let_through(g_steal_pointer(&a));
	else if (!strcmp(method, "GetNSelections")) answer(a, g_variant_new("(i)", 0));
	else if (!strcmp(method, "GetSelection")) answer(a, g_variant_new("(ii)", 0, 0));
	else answer(a, g_variant_new("(v)", g_variant_new_int32(-1)));
}

static void have_text(GObject *bus, GAsyncResult *r, gpointer data)
{
	g_autoptr(Asked) a = data;
	const char *method = g_dbus_message_get_member(a->question);
	g_autoptr(GVariant) got = g_dbus_connection_call_finish(G_DBUS_CONNECTION(bus), r, NULL);
	const char *text = "";
	if (got && g_variant_is_of_type(got, G_VARIANT_TYPE("(s)"))) g_variant_get(got, "(&s)", &text);
	if (online_text_plain(text)) let_through(g_steal_pointer(&a));
	else if (about_selection(method)) ask(g_steal_pointer(&a), "org.a11y.atspi.Accessible", "GetState", NULL, have_state);
	else if (!strcmp(method, "GetAttributeValue")) answer(a, g_variant_new("(s)", ""));
	else if (strstr(method, "Attribute")) answer(a, g_variant_new("(a{ss}ii)", NULL, -1, -1));	/* what WebKit says when it doesn't know */
	else {
		int offset, start, end;
		guint32 kind;
		g_variant_get(g_dbus_message_get_body(a->question), "(iu)", &offset, &kind);
		g_autofree char *piece = online_text_piece(text, offset, kind == 1 || (kind == 2 && !strcmp(method, "GetTextAtOffset")), &start, &end);
		answer(a, g_variant_new("(sii)", piece, start, end));
	}
}

static gboolean risky(GDBusMessage *m)
{
	const char *in = g_dbus_message_get_interface(m), *method = g_dbus_message_get_member(m);
	GVariant *with = g_dbus_message_get_body(m);
	if (!in || !method) return FALSE;
	if (!strcmp(in, "org.freedesktop.DBus.Properties")) {
		const char *of, *name;
		if (strcmp(method, "Get") || !with || !g_variant_is_of_type(with, G_VARIANT_TYPE("(ss)"))) return FALSE;
		g_variant_get(with, "(&s&s)", &of, &name);
		return !strcmp(of, TEXT) && !strcmp(name, "CaretOffset");
	}
	if (strcmp(in, TEXT)) return FALSE;
	if (!strcmp(method, "GetNSelections")) return TRUE;
	if (!with) return FALSE;
	if (!strcmp(method, "GetSelection")) return g_variant_is_of_type(with, G_VARIANT_TYPE("(i)"));
	if (!strcmp(method, "GetAttributeRun")) return g_variant_is_of_type(with, G_VARIANT_TYPE("(ib)"));
	if (!strcmp(method, "GetAttributes")) return g_variant_is_of_type(with, G_VARIANT_TYPE("(i)"));
	if (!strcmp(method, "GetAttributeValue")) return g_variant_is_of_type(with, G_VARIANT_TYPE("(is)"));
	if (strcmp(method, "GetStringAtOffset") && strcmp(method, "GetTextAtOffset")) return FALSE;
	if (!g_variant_is_of_type(with, G_VARIANT_TYPE("(iu)"))) return FALSE;
	guint32 kind;
	g_variant_get_child(with, 1, "u", &kind);
	return kind != 0;	/* one character is safe */
}

static gboolean begin(gpointer a)
{
	ask(a, TEXT, "GetText", g_variant_new("(ii)", 0, -1), have_text);
	return G_SOURCE_REMOVE;
}

/* In GDBus's own thread, where nothing may be asked or answered: begin() does that in the page's. A message it keeps (NULL) never reaches WebKit. */
static GDBusMessage *look(GDBusConnection *bus, GDBusMessage *m, gboolean incoming, gpointer data)
{
	(void)data;
	if (!incoming || g_dbus_message_get_message_type(m) != G_DBUS_MESSAGE_TYPE_METHOD_CALL || !risky(m)
	    || !g_strcmp0(g_dbus_message_get_sender(m), g_dbus_connection_get_unique_name(bus))) return m;
	Asked *a = g_new(Asked, 1);
	a->bus = g_object_ref(bus);
	a->question = m;
	g_idle_add_full(G_PRIORITY_DEFAULT, begin, a, NULL);
	return NULL;
}

/* ── finding WebKit's line to screen readers, which it doesn't hand out: the first question that comes over it shows it ── */

static void (*constructed)(GObject *);
static gboolean found;

static gboolean find(gpointer data)
{
	GDBusMethodInvocation *q = data;
	GDBusConnection *bus = g_dbus_method_invocation_get_connection(q);
	const char *path = bus ? g_dbus_method_invocation_get_object_path(q) : NULL;
	if (!found && path && g_str_has_prefix(path, "/org/a11y/")) {
		found = TRUE;
		g_dbus_connection_add_filter(bus, look, NULL, NULL);
	}
	g_object_unref(q);
	return G_SOURCE_REMOVE;
}

static void question_made(GObject *o)
{
	constructed(o);
	if (!g_atomic_int_get(&found)) g_idle_add_full(G_PRIORITY_HIGH, find, g_object_ref(o), NULL);
}

void online_screen_reader_guard(void)
{
	GObjectClass *k = g_type_class_ref(G_TYPE_DBUS_METHOD_INVOCATION);	/* kept: the change is for the process's life */
	if (constructed) return;
	constructed = k->constructed;
	k->constructed = question_made;
}
