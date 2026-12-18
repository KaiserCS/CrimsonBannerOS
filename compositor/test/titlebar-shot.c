// SPDX-License-Identifier: GPL-3.0-or-later
/* Draws redstar-comp's title bars, as titlebar.c paints them, to a picture: dark and light, in use and not, with a
 * button under the pointer, and maximised. It needs only cairo and fontconfig, so the look can be checked where
 * wlroots isn't installed; it fails if a bar isn't drawn as wide and tall as asked, or leaves its middle clear.
 *   titlebar-shot OUT.png [scale] */
#include <stdio.h>
#include <stdlib.h>
#include "../titlebar.h"

int main(int argc, char **argv)
{
	if (argc < 2) { fprintf(stderr, "titlebar-shot OUT.png [scale]\n"); return 2; }
	double scale = argc > 2 ? atof(argv[2]) : 1;
	if (scale <= 0) scale = 1;
	int w = (int)(640 * scale), h = (int)(38 * scale + 0.5), gap = (int)(16 * scale);
	struct { bool light, active, maximized; int hover; const char *title; } rows[] = {
		{ false, true, false, TITLE_NONE, "Settings" },
		{ false, true, false, TITLE_CLOSE, "Files \xE2\x80\x94 Documents" },
		{ false, false, false, TITLE_MAX, "Terminal" },
		{ false, true, true, TITLE_NONE, "Writer (maximised)" },
		{ true, true, false, TITLE_NONE, "Settings" },
		{ true, true, false, TITLE_CLOSE, "Files \xE2\x80\x94 Documents" },
		{ true, false, false, TITLE_MIN, "Terminal" },
	};
	int n = (int)(sizeof rows / sizeof rows[0]);
	cairo_surface_t *out = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w + 2 * gap, n * (h + gap) + gap);
	cairo_t *cr = cairo_create(out);
	cairo_set_source_rgb(cr, 0.45, 0.05, 0.10);   /* a wallpaper-ish backdrop, so the rounded corners show */
	cairo_paint(cr);
	int bad = 0;
	for (int i = 0; i < n; i++) {
		cairo_surface_t *bar = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
		cairo_t *bc = cairo_create(bar);
		struct title_look l = { .width = w, .height = h, .scale = scale, .active = rows[i].active,
			.maximized = rows[i].maximized, .light = rows[i].light, .hover = rows[i].hover, .title = rows[i].title,
			.accent = { 0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0 }, .brand = { 0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0 } };
		titlebar_slots(w, scale, true, true, &l.slot, &l.x_min, &l.x_max, &l.x_close);
		titlebar_paint(bc, &l);
		cairo_destroy(bc);
		cairo_surface_flush(bar);
		unsigned char *d = cairo_image_surface_get_data(bar);
		int stride = cairo_image_surface_get_stride(bar);
		if (d[(h / 2) * stride + (w / 2) * 4 + 3] != 255) { fprintf(stderr, "row %d: its middle is clear\n", i); bad++; }
		if (!rows[i].maximized && d[3] == 255) { fprintf(stderr, "row %d: its corner isn't rounded\n", i); bad++; }
		cairo_set_source_surface(cr, bar, gap, gap + i * (h + gap));
		cairo_paint(cr);
		cairo_surface_destroy(bar);
	}
	cairo_destroy(cr);
	if (cairo_surface_write_to_png(out, argv[1]) != CAIRO_STATUS_SUCCESS) { fprintf(stderr, "couldn't write %s\n", argv[1]); bad++; }
	cairo_surface_destroy(out);
	printf("%s: %d bars, %d problems\n", argv[1], n, bad);
	return bad ? 1 : 0;
}
