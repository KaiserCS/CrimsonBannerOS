// SPDX-License-Identifier: GPL-3.0-or-later
/* Draws redstar-comp's title bars, as titlebar.c paints them, to a picture: dark and light, in use and not, with a
 * button under the pointer, and maximised; then as glass chrome in a few tints and opacities, over stripes so the
 * glass shows. It needs only cairo and fontconfig, so the look can be checked where wlroots isn't installed; it fails
 * if a bar isn't drawn as wide and tall as asked, or leaves its middle clear (or, on glass, isn't see-through).
 * It also times a wide glass bar: redstar-comp draws bars on its one thread, the one that moves the pointer (on
 * hover, focus and each step of a resize), and a glass bar that once took 40–60 ms made the pointer stutter.
 *   titlebar-shot OUT.png [scale] */
#define _POSIX_C_SOURCE 200809L   /* clock_gettime under c11 */
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include "../titlebar.h"

static double ms_now(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec * 1e3 + t.tv_nsec / 1e6;
}

int main(int argc, char **argv)
{
	if (argc < 2) { fprintf(stderr, "titlebar-shot OUT.png [scale]\n"); return 2; }
	double scale = argc > 2 ? atof(argv[2]) : 1;
	if (scale <= 0) scale = 1;
	int w = (int)(640 * scale), h = (int)(38 * scale + 0.5), gap = (int)(16 * scale);
	/* glass tints as the shell sends them (already deepened for white text): smoke, navy, an olive from yellow */
	struct { bool light, active, maximized; int hover; const char *title; bool glass; double tint[3]; double opacity; } rows[] = {
		{ false, true, false, TITLE_NONE, "Settings", false, { 0 }, 0 },
		{ false, true, false, TITLE_CLOSE, "Files \xE2\x80\x94 Documents", false, { 0 }, 0 },
		{ false, false, false, TITLE_MAX, "Terminal", false, { 0 }, 0 },
		{ false, true, true, TITLE_NONE, "Writer (maximised)", false, { 0 }, 0 },
		{ true, true, false, TITLE_NONE, "Settings", false, { 0 }, 0 },
		{ true, true, false, TITLE_CLOSE, "Files \xE2\x80\x94 Documents", false, { 0 }, 0 },
		{ true, false, false, TITLE_MIN, "Terminal", false, { 0 }, 0 },
		{ false, true, false, TITLE_NONE, "Settings (glass, 60%)", true, { 0x10 / 255.0, 0x10 / 255.0, 0x14 / 255.0 }, 0.6 },
		{ true, true, false, TITLE_CLOSE, "Files (glass, navy, 60%)", true, { 0x14 / 255.0, 0x29 / 255.0, 0x4B / 255.0 }, 0.6 },
		{ false, true, false, TITLE_MIN, "Files (glass, navy, 30%)", true, { 0x14 / 255.0, 0x29 / 255.0, 0x4B / 255.0 }, 0.3 },
		{ false, true, false, TITLE_NONE, "Files (glass, navy, 90%)", true, { 0x14 / 255.0, 0x29 / 255.0, 0x4B / 255.0 }, 0.9 },
		{ false, true, false, TITLE_MAX, "Writer (glass, yellow drawn deeper)", true, { 0x81 / 255.0, 0x77 / 255.0, 0x1E / 255.0 }, 0.6 },
		{ false, true, false, TITLE_CLOSE, "Files (glass, in the accent)", true, { 0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0 }, 0.6 },
		{ false, false, false, TITLE_NONE, "Terminal (glass, not in use)", true, { 0x14 / 255.0, 0x29 / 255.0, 0x4B / 255.0 }, 0.6 },
	};
	int n = (int)(sizeof rows / sizeof rows[0]);
	/* and under them a whole glass window, its bar, sides and foot drawn as redstar-comp places them */
	int side = (int)(TITLE_GLASS_SIDE * scale + 0.5), fh = (int)(200 * scale), wy = n * (h + gap) + gap;
	cairo_surface_t *out = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w + 2 * gap, wy + fh + gap);
	cairo_t *cr = cairo_create(out);
	cairo_set_source_rgb(cr, 0.45, 0.05, 0.10);   /* a wallpaper-ish backdrop, so the rounded corners show */
	cairo_paint(cr);
	/* and light stripes behind the glass rows, so what shows through can be seen */
	for (int x = 0; x < w + 2 * gap; x += (int)(24 * scale)) {
		cairo_set_source_rgb(cr, 0.92, 0.88, 0.80);
		cairo_rectangle(cr, x, 7 * (h + gap), 12 * scale, (n - 7) * (h + gap) + gap + fh + gap);
		cairo_fill(cr);
	}
	int bad = 0;
	for (int i = 0; i < n; i++) {
		cairo_surface_t *bar = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
		cairo_t *bc = cairo_create(bar);
		struct title_look l = { .width = w, .height = h, .scale = scale, .active = rows[i].active,
			.maximized = rows[i].maximized, .light = rows[i].light, .hover = rows[i].hover, .title = rows[i].title,
			.accent = { 0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0 }, .brand = { 0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0 },
			.glass = rows[i].glass, .tint = { rows[i].tint[0], rows[i].tint[1], rows[i].tint[2] },
			.opacity = rows[i].opacity, .side = rows[i].glass ? side : 0 };
		titlebar_slots(w, scale, true, true, rows[i].glass, &l.slot, &l.x_min, &l.x_max, &l.x_close);
		titlebar_paint(bc, &l);
		cairo_destroy(bc);
		cairo_surface_flush(bar);
		unsigned char *d = cairo_image_surface_get_data(bar);
		int stride = cairo_image_surface_get_stride(bar);
		int middle = d[(h / 2) * stride + (w / 2) * 4 + 3];
		if (!rows[i].glass && middle != 255) { fprintf(stderr, "row %d: its middle is clear\n", i); bad++; }
		/* glass: there, but see-through */
		if (rows[i].glass && (middle < 64 || middle == 255)) { fprintf(stderr, "row %d: its glass isn't see-through (alpha %d)\n", i, middle); bad++; }
		if (!rows[i].maximized && d[3] == 255) { fprintf(stderr, "row %d: its corner isn't rounded\n", i); bad++; }
		cairo_set_source_surface(cr, bar, gap, gap + i * (h + gap));
		cairo_paint(cr);
		cairo_surface_destroy(bar);
	}

	/* the whole glass window: one pane, so where the bar meets a side, and a side the foot, the glass doesn't change;
	 * and the buttons' strip hangs inside the frame's dark outer edge, not over it */
	{
		struct title_look l = { .width = w, .height = h, .scale = scale, .active = true, .title = "Files (a whole glass window)",
			.accent = { 0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0 }, .brand = { 0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0 },
			.glass = true, .tint = { 0x14 / 255.0, 0x29 / 255.0, 0x4B / 255.0 }, .opacity = 0.6, .side = side };
		titlebar_slots(w, scale, true, true, true, &l.slot, &l.x_min, &l.x_max, &l.x_close);
		struct { int x, y, pw, ph; } parts[4] = {
			{ 0, 0, w, h },                                  /* the bar */
			{ 0, h, side, fh - h - side },                   /* left */
			{ w - side, h, side, fh - h - side },            /* right */
			{ 0, fh - side, w, side },                       /* foot */
		};
		cairo_surface_t *frame = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, fh);
		cairo_t *fc = cairo_create(frame);
		for (int i = 0; i < 4; i++) {
			cairo_surface_t *part = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, parts[i].pw, parts[i].ph);
			cairo_t *pc = cairo_create(part);
			if (i == 0) titlebar_paint(pc, &l);
			else titlebar_glass_side(pc, &l, fh, parts[i].x, parts[i].y);
			cairo_destroy(pc);
			cairo_set_source_surface(fc, part, parts[i].x, parts[i].y);
			cairo_paint(fc);
			cairo_surface_destroy(part);
		}
		cairo_destroy(fc);
		cairo_surface_flush(frame);
		unsigned char *d = cairo_image_surface_get_data(frame);
		int stride = cairo_image_surface_get_stride(frame);
		#define A(x, y) d[(y) * stride + (x) * 4 + 3]
		int mid = side / 2;
		if (abs(A(mid, h - 3) - A(mid, h + 3)) > 24) {
			fprintf(stderr, "the bar and the left side don't match (alpha %d above, %d below)\n", A(mid, h - 3), A(mid, h + 3)); bad++; }
		if (abs(A(mid, fh - side - 3) - A(mid + side * 3, fh - mid)) > 24) {
			fprintf(stderr, "the side and the foot don't match (alpha %d, %d)\n", A(mid, fh - side - 3), A(mid + side * 3, fh - mid)); bad++; }
		if (A(mid, fh - mid) > A(mid, fh / 2) + 24) {
			fprintf(stderr, "the foot's corner is darker than the side: drawn twice? (alpha %d, %d)\n", A(mid, fh - mid), A(mid, fh / 2)); bad++; }
		if (abs(A(l.x_close + l.slot, 0) - A(w / 2, 0)) > 24) {
			fprintf(stderr, "the buttons' strip covers the frame's top edge (alpha %d there, %d elsewhere)\n", A(l.x_close + l.slot, 0), A(w / 2, 0)); bad++; }
		#undef A
		/* the window inside, then the frame round it */
		cairo_set_source_rgb(cr, 0.95, 0.95, 0.96);
		cairo_rectangle(cr, gap + side, wy + h, w - 2 * side, fh - h - side);
		cairo_fill(cr);
		cairo_set_source_surface(cr, frame, gap, wy);
		cairo_paint(cr);
		cairo_surface_destroy(frame);
	}
	cairo_destroy(cr);

	/* a 2560-pixel glass bar at twice the scale, drawn 20 times: well under a frame's worth each (the slow glow took
	 * over 60 ms here; now about 2–3 ms on a laptop), with room for a slow CI machine */
	{
		const int N = 20, bw = 2560, bh = 76;
		double t0 = ms_now();
		for (int i = 0; i < N; i++) {
			cairo_surface_t *bar = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, bw, bh);
			cairo_t *bc = cairo_create(bar);
			struct title_look l = { .width = bw, .height = bh, .scale = 2, .active = true, .hover = i % 2 ? TITLE_CLOSE : TITLE_NONE,
				.title = "Files \xE2\x80\x94 Documents, a long title to give the glow some letters to light",
				.accent = { 0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0 }, .brand = { 0xC8 / 255.0, 0x10 / 255.0, 0x2E / 255.0 },
				.glass = true, .tint = { 0x14 / 255.0, 0x29 / 255.0, 0x4B / 255.0 }, .opacity = 0.6 };
			titlebar_slots(bw, 2, true, true, true, &l.slot, &l.x_min, &l.x_max, &l.x_close);
			titlebar_paint(bc, &l);
			cairo_destroy(bc);
			cairo_surface_destroy(bar);
		}
		double each = (ms_now() - t0) / N;
		printf("a wide glass bar: %.1f ms\n", each);
		if (each > 20) { fprintf(stderr, "a glass bar took %.1f ms to draw (at most 20): the pointer would stutter\n", each); bad++; }
	}
	if (cairo_surface_write_to_png(out, argv[1]) != CAIRO_STATUS_SUCCESS) { fprintf(stderr, "couldn't write %s\n", argv[1]); bad++; }
	cairo_surface_destroy(out);
	printf("%s: %d bars, %d problems\n", argv[1], n, bad);
	return bad ? 1 : 0;
}
