/* SPDX-License-Identifier: GPL-3.0-or-later
 * The theme folder's GTK 3 style sheets, read by GTK 3 itself as a GTK 3 program would: any line it can't read, or
 * GTK 3's own Adwaita not found to start from, fails. Needs a display (it skips without one, unless
 * CRIMSON_GTK_REQUIRE_DISPLAY is set: CI runs it inside redstar-comp).
 * The on-screen keyboard's sheets, if given, are read the same way, over the theme they take their colours from; their
 * imports from Squeekboard's resources are left out, as those are only in Squeekboard.
 *   gtk3-check THEME-FOLDER [KEYBOARD.css...] */
#include <gtk/gtk.h>
#include <stdlib.h>

static int problems;

static void on_error(GtkCssProvider *p, GtkCssSection *s, const GError *e, gpointer file) {
	(void)p;
	fprintf(stderr, "%s:%u: %s\n", (const char *)file, s ? gtk_css_section_get_start_line(s) + 1 : 0, e->message);
	problems++;
}

/* Test the computed colour, including the rules imported from GTK's own theme. */
static void check_selected_place(GtkCssProvider *provider, const char *file) {
	GtkWidgetPath *path = gtk_widget_path_new();
	const char *nodes[] = { "filechooser", "placessidebar", "viewport", "list", "row" };
	for (guint i = 0; i < G_N_ELEMENTS(nodes); i++) {
		int pos = gtk_widget_path_append_type(path, GTK_TYPE_WIDGET);
		gtk_widget_path_iter_set_object_name(path, pos, nodes[i]);
	}
	gtk_widget_path_iter_add_class(path, -1, "sidebar-row");
	gtk_widget_path_iter_add_class(path, -1, "activatable");
	GtkStyleContext *row = gtk_style_context_new();
	gtk_style_context_set_path(row, path);
	gtk_style_context_add_provider(row, GTK_STYLE_PROVIDER(provider), GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
	GdkRGBA accent;
	GtkStateFlags states[] = { 0, GTK_STATE_FLAG_PRELIGHT, GTK_STATE_FLAG_PRELIGHT | GTK_STATE_FLAG_ACTIVE,
	                           GTK_STATE_FLAG_BACKDROP };
	for (guint i = 0; i < G_N_ELEMENTS(states); i++) {
		GdkRGBA *bg = NULL;
		gtk_style_context_get(row, GTK_STATE_FLAG_SELECTED | states[i], "background-color", &bg, NULL);
		if (!bg || !gtk_style_context_lookup_color(row, "accent_soft", &accent) || !gdk_rgba_equal(bg, &accent)) {
			fprintf(stderr, "%s: selected place lost the accent (state %u)\n", file, states[i]);
			problems++;
		}
		if (bg) gdk_rgba_free(bg);
	}
	g_object_unref(row);
	gtk_widget_path_unref(path);
}

/* A keyboard sheet over the theme: every line read, and a letter's key, Enter and a locked Shift in their colours. */
static void check_keyboard(const char *file, const char *theme) {
	char *text = NULL;
	GError *err = NULL;
	if (!g_file_get_contents(file, &text, NULL, &err)) {
		fprintf(stderr, "%s\n", err->message);
		g_error_free(err);
		problems++;
		return;
	}
	for (char *import = text, *end; (import = strstr(import, "@import")) && (end = strchr(import, ';')); import = end)
		memset(import, ' ', end - import + 1);
	char *whole = g_strconcat("@define-color glass_pane rgba(16, 16, 20, 0.80);", text, NULL);
	g_free(text);
	text = whole;
	GtkCssProvider *colours = gtk_css_provider_new(), *sheet = gtk_css_provider_new();
	gtk_css_provider_load_from_path(colours, theme, NULL);
	g_signal_connect(sheet, "parsing-error", G_CALLBACK(on_error), (gpointer)file);
	gtk_css_provider_load_from_data(sheet, text, -1, NULL);
	const char *names[] = { "a", "Return", "locked" };
	for (guint i = 0; i < G_N_ELEMENTS(names); i++) {
		GtkWidgetPath *path = gtk_widget_path_new();
		gtk_widget_path_append_type(path, GTK_TYPE_WIDGET);
		gtk_widget_path_iter_set_object_name(path, -1, "sq_view");
		gtk_widget_path_append_type(path, GTK_TYPE_WIDGET);
		gtk_widget_path_iter_set_object_name(path, -1, "sq_button");
		if (i == 2) gtk_widget_path_iter_add_class(path, -1, names[i]);
		else gtk_widget_path_iter_set_name(path, -1, names[i]);
		GtkStyleContext *key = gtk_style_context_new();
		gtk_style_context_set_path(key, path);
		gtk_style_context_add_provider(key, GTK_STYLE_PROVIDER(colours), GTK_STYLE_PROVIDER_PRIORITY_THEME);
		gtk_style_context_add_provider(key, GTK_STYLE_PROVIDER(sheet), GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
		gboolean own = strstr(file, "high-contrast") != NULL;
		GdkRGBA want, *bg = NULL;
		gdk_rgba_parse(&want, own ? (i == 2 ? "#FFD700" : "black") : "#1C1C1C");
		gboolean known = own || i < 2 || gtk_style_context_lookup_color(key, "accent", &want);
		gtk_style_context_get(key, GTK_STATE_FLAG_NORMAL, "background-color", &bg, NULL);
		if (!known || !bg || !gdk_rgba_equal(bg, &want)) {
			fprintf(stderr, "%s: the key %s isn't in its colour (%s)\n", file, names[i], theme);
			problems++;
		}
		if (bg) gdk_rgba_free(bg);
		g_object_unref(key);
		gtk_widget_path_unref(path);
	}
	g_object_unref(colours);
	g_object_unref(sheet);
	g_free(text);
	printf("read %s\n", file);
}

int main(int argc, char **argv) {
	if (argc < 2) { fprintf(stderr, "usage: gtk3-check THEME-FOLDER\n"); return 2; }
	if (!gtk_init_check(&argc, &argv)) {
		if (getenv("CRIMSON_GTK_REQUIRE_DISPLAY")) { fprintf(stderr, "no display\n"); return 1; }
		printf("no display: skipped\n");
		return 77;
	}
	const char *names[] = { "gtk.css", "gtk-dark.css" };
	for (int i = 0; i < 2; i++) {
		char *path = g_build_filename(argv[1], "gtk-3.0", names[i], NULL);
		GtkCssProvider *p = gtk_css_provider_new();
		g_signal_connect(p, "parsing-error", G_CALLBACK(on_error), path);
		GError *err = NULL;
		if (!gtk_css_provider_load_from_path(p, path, &err)) {
			fprintf(stderr, "%s: %s\n", path, err ? err->message : "not read");
			problems++;
		} else check_selected_place(p, path);
		g_clear_error(&err);
		g_object_unref(p);
		printf("read %s\n", path);
		for (int k = 2; k < argc; k++) check_keyboard(argv[k], path);
	}
	printf("%d problems\n", problems);
	return problems == 0 ? 0 : 1;
}
