// SPDX-License-Identifier: GPL-3.0-or-later
/* A window's title bar on the deck (DESIGN.md, "Window title bars"), as in the skeuomorphic mockup: brushed metal lit
 * from above, a glossy accent rule along the top of the window you're working in, the red star and an engraved
 * title, and the three buttons as raised keycaps. Rounded at the top unless the window fills the screen. Dark or
 * light with the theme. Or, as glass chrome, smoked glass in the shell's glass tint (the taskbar's), see-through,
 * with a reflection across it, clear keycaps and a white title on a soft dark glow, in either theme. */
#include "titlebar.h"

#include <math.h>
#include <stdio.h>
#include <string.h>
#include <cairo-ft.h>
#include <fontconfig/fontconfig.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

static int px(double v, double scale) { return (int)(v * scale + 0.5); }

void titlebar_slots(int width, double scale, bool can_maximize, bool main_window, int *slot, int *x_min, int *x_max,
	int *x_close)
{
	/* 32-point slots, each holding a 28 × 22 keycap, 8 points in from the right */
	*slot = px(32, scale);
	*x_close = width - px(8, scale) - *slot;
	*x_max = can_maximize ? *x_close - *slot : -1;
	*x_min = main_window ? (*x_max >= 0 ? *x_max : *x_close) - *slot : -1;
}

void titlebar_border(bool light, float rgba[4])
{
	/* the bar's foot, so the frame is one piece */
	rgba[0] = light ? 0xD6 / 255.f : 0x1E / 255.f;
	rgba[1] = light ? 0xD6 / 255.f : 0x1E / 255.f;
	rgba[2] = light ? 0xDC / 255.f : 0x22 / 255.f;
	rgba[3] = 1;
}

void titlebar_glass_border(const double tint[3], float rgba[4])
{
	/* the bar's foot: the tint a little darker, as see-through as the bar in use */
	float a = (float)TITLE_GLASS_ACTIVE;
	for (int i = 0; i < 3; i++) rgba[i] = (float)(tint[i] * 0.82) * a;
	rgba[3] = a;
}

/* The title's face: Noto Sans semibold at 13 (through fontconfig; cairo's toy API knows only regular and bold). */
static cairo_font_face_t *title_face(void)
{
	static cairo_font_face_t *face;
	if (face) return face;
	FcPattern *p = FcNameParse((const FcChar8 *)"Noto Sans,DejaVu Sans,sans-serif:weight=semibold");
	FcConfigSubstitute(NULL, p, FcMatchPattern);
	FcDefaultSubstitute(p);
	FcResult r;
	FcPattern *m = FcFontMatch(NULL, p, &r);
	FcPatternDestroy(p);
	face = m ? cairo_ft_font_face_create_for_pattern(m) : NULL;
	if (m) FcPatternDestroy(m);
	if (!face) face = cairo_toy_font_face_create("sans-serif", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD);
	return face;
}

/* A five-pointed star (the brand's mark), its top point up. */
static void star_path(cairo_t *cr, double cx, double cy, double r)
{
	for (int i = 0; i < 10; i++) {
		double a = -M_PI / 2 + i * M_PI / 5, rad = (i % 2 == 0) ? r : r * 0.382;
		if (i == 0) cairo_move_to(cr, cx + rad * cos(a), cy + rad * sin(a));
		else cairo_line_to(cr, cx + rad * cos(a), cy + rad * sin(a));
	}
	cairo_close_path(cr);
}

static void round_rect(cairo_t *cr, double x, double y, double w, double h, double r)
{
	cairo_new_sub_path(cr);
	cairo_arc(cr, x + w - r, y + r, r, -M_PI / 2, 0);
	cairo_arc(cr, x + w - r, y + h - r, r, 0, M_PI / 2);
	cairo_arc(cr, x + r, y + h - r, r, M_PI / 2, M_PI);
	cairo_arc(cr, x + r, y + r, r, M_PI, 3 * M_PI / 2);
	cairo_close_path(cr);
}

/* The bar's outline: its top corners rounded unless the window fills the screen. */
static void bar_path(cairo_t *cr, double w, double h, double r)
{
	cairo_new_path(cr);
	if (r <= 0) { cairo_rectangle(cr, 0, 0, w, h); return; }
	cairo_move_to(cr, 0, h);
	cairo_line_to(cr, 0, r);
	cairo_arc(cr, r, r, r, M_PI, 3 * M_PI / 2);
	cairo_line_to(cr, w - r, 0);
	cairo_arc(cr, w - r, r, r, -M_PI / 2, 0);
	cairo_line_to(cr, w, h);
	cairo_close_path(cr);
}

static void stop(cairo_pattern_t *p, double at, const double c[3], double a)
{
	cairo_pattern_add_color_stop_rgba(p, at, c[0], c[1], c[2], a);
}

/* One button: a raised keycap, lit from above, that lights when the pointer is on it (Close in the danger red), with
 * its line glyph in the middle. */
static void keycap(cairo_t *cr, const struct title_look *l, int part, int x)
{
	double s = l->scale;
	double kw = 28 * s, kh = 22 * s, kx = x + (l->slot - kw) / 2.0, ky = (2 * s + l->height - kh) / 2.0;
	double r = 6 * s;
	bool hot = l->hover == part, danger = hot && part == TITLE_CLOSE;
	static const double dark_hi[3] = { 0x44 / 255.0, 0x44 / 255.0, 0x4B / 255.0 }, dark_lo[3] = { 0x27 / 255.0, 0x27 / 255.0, 0x2C / 255.0 };
	static const double dark_hot_hi[3] = { 0x55 / 255.0, 0x55 / 255.0, 0x5D / 255.0 }, dark_hot_lo[3] = { 0x30 / 255.0, 0x30 / 255.0, 0x36 / 255.0 };
	static const double light_hi[3] = { 1, 1, 1 }, light_lo[3] = { 0xE0 / 255.0, 0xE0 / 255.0, 0xE6 / 255.0 };
	static const double light_hot_hi[3] = { 1, 1, 1 }, light_hot_lo[3] = { 0xEC / 255.0, 0xEC / 255.0, 0xF1 / 255.0 };
	static const double red_hi[3] = { 0xF0 / 255.0, 0x3C / 255.0, 0x4E / 255.0 }, red_lo[3] = { 0xB0 / 255.0, 0x0E / 255.0, 0x20 / 255.0 };
	static const double white[3] = { 1, 1, 1 };
	const double *hi = danger ? red_hi : l->light ? (hot ? light_hot_hi : light_hi) : (hot ? dark_hot_hi : dark_hi);
	const double *lo = danger ? red_lo : l->light ? (hot ? light_hot_lo : light_lo) : (hot ? dark_hot_lo : dark_lo);
	/* on glass: clear caps, a white wash over the glass, brighter under the pointer */
	bool clear = l->glass && !danger;
	if (clear) hi = lo = white;
	double hi_a = clear ? (hot ? 0.34 : 0.22) : 1, lo_a = clear ? (hot ? 0.12 : 0.05) : 1;
	bool light = l->light && !l->glass;

	/* the shadow it casts, and its dark edge; on glass only a ring, so the clear cap stays see-through */
	if (clear) {
		round_rect(cr, kx - 0.5 * s, ky - 0.5 * s, kw + 1 * s, kh + 1 * s, r + 0.5 * s);
		cairo_set_source_rgba(cr, 0, 0, 0, 0.42);
		cairo_set_line_width(cr, 1 * s);
		cairo_stroke(cr);
	} else {
		round_rect(cr, kx, ky + 1 * s, kw, kh, r);
		cairo_set_source_rgba(cr, 0, 0, 0, light ? 0.18 : 0.40);
		cairo_fill(cr);
		round_rect(cr, kx - 1 * s, ky - 1 * s, kw + 2 * s, kh + 2 * s, r + 1 * s);
		cairo_set_source_rgba(cr, 0, 0, 0, danger ? 0.55 : light ? 0.22 : 0.60);
		cairo_fill(cr);
	}
	/* the cap */
	cairo_pattern_t *g = cairo_pattern_create_linear(0, ky, 0, ky + kh);
	stop(g, 0, hi, hi_a);
	stop(g, 1, lo, lo_a);
	round_rect(cr, kx, ky, kw, kh, r);
	cairo_set_source(cr, g);
	cairo_fill(cr);
	cairo_pattern_destroy(g);
	/* its rim, catching the light along the top */
	cairo_save(cr);
	round_rect(cr, kx, ky, kw, kh, r);
	cairo_clip(cr);
	cairo_set_source_rgba(cr, 1, 1, 1, light ? 0.95 : danger ? 0.35 : clear ? 0.45 : 0.16);
	cairo_rectangle(cr, kx, ky, kw, 1 * s);
	cairo_fill(cr);
	cairo_restore(cr);

	/* the glyph, round caps and joins, as DESIGN.md's icons are */
	double cx = kx + kw / 2, cy = ky + kh / 2, h = 4.5 * s;
	double fg = danger || clear ? (l->active || danger ? 1 : 0.78) : light ? (l->active ? 0.18 : 0.45) : (l->active ? 0.90 : 0.60);
	cairo_set_source_rgb(cr, fg, fg, fg + (danger ? 0 : 0.02));
	cairo_set_line_width(cr, 1.6 * s < 1 ? 1 : 1.6 * s);
	cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
	cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);
	if (part == TITLE_MIN) {
		cairo_move_to(cr, cx - h, cy);
		cairo_line_to(cr, cx + h, cy);
	} else if (part == TITLE_MAX) {
		if (l->maximized) {
			/* two squares: the back one's corner behind the front */
			double o = 2.5 * s, sz = 2 * h - o;
			cairo_move_to(cr, cx - h + o, cy - h);
			cairo_line_to(cr, cx + h, cy - h);
			cairo_line_to(cr, cx + h, cy + h - o);
			cairo_stroke(cr);
			cairo_new_sub_path(cr);
			cairo_rectangle(cr, cx - h, cy - h + o, sz, sz);
		} else round_rect(cr, cx - h, cy - h, 2 * h, 2 * h, 1.5 * s);
	} else {
		cairo_move_to(cr, cx - h, cy - h);
		cairo_line_to(cr, cx + h, cy + h);
		cairo_move_to(cr, cx + h, cy - h);
		cairo_line_to(cr, cx - h, cy + h);
	}
	cairo_stroke(cr);
}

void titlebar_paint(cairo_t *cr, const struct title_look *l)
{
	double s = l->scale, w = l->width, h = l->height;
	double r = l->maximized ? 0 : 10 * s;
	cairo_save(cr);
	bar_path(cr, w, h, r);
	cairo_clip(cr);

	cairo_pattern_t *g;
	if (l->glass) {
		/* smoked glass in the tint, more see-through while the window isn't in use, the glass lit from above and
		 * shading to its foot, and a reflection: two soft bands across it, leaning like light on a pane */
		double a = l->active ? TITLE_GLASS_ACTIVE : TITLE_GLASS_INACTIVE;
		cairo_set_source_rgba(cr, l->tint[0], l->tint[1], l->tint[2], a);
		cairo_paint(cr);
		g = cairo_pattern_create_linear(0, 0, 0, h);
		cairo_pattern_add_color_stop_rgba(g, 0, 1, 1, 1, 0.20);
		cairo_pattern_add_color_stop_rgba(g, 0.48, 1, 1, 1, 0.04);
		cairo_pattern_add_color_stop_rgba(g, 0.52, 0, 0, 0, 0.0);
		cairo_pattern_add_color_stop_rgba(g, 1, 0, 0, 0, 0.16);
		cairo_set_source(cr, g);
		cairo_paint(cr);
		cairo_pattern_destroy(g);
		double lean = h * 0.9;
		for (int band = 0; band < 2; band++) {
			double x0 = w * (band == 0 ? 0.18 : 0.62), bw = (band == 0 ? 46 : 22) * s;
			g = cairo_pattern_create_linear(x0, 0, x0 + bw, 0);
			cairo_pattern_add_color_stop_rgba(g, 0, 1, 1, 1, 0);
			cairo_pattern_add_color_stop_rgba(g, 0.5, 1, 1, 1, band == 0 ? 0.07 : 0.05);
			cairo_pattern_add_color_stop_rgba(g, 1, 1, 1, 1, 0);
			cairo_move_to(cr, x0 + lean, 0);
			cairo_line_to(cr, x0 + lean + bw, 0);
			cairo_line_to(cr, x0 + bw, h);
			cairo_line_to(cr, x0, h);
			cairo_close_path(cr);
			cairo_set_source(cr, g);
			cairo_fill(cr);
			cairo_pattern_destroy(g);
		}
	} else {
		/* brushed metal, lit from above: a little flatter while the window isn't in use */
		static const double dark_top[3] = { 0x38 / 255.0, 0x38 / 255.0, 0x3E / 255.0 }, dark_foot[3] = { 0x1E / 255.0, 0x1E / 255.0, 0x22 / 255.0 };
		static const double dark_top_off[3] = { 0x2C / 255.0, 0x2C / 255.0, 0x31 / 255.0 };
		static const double light_top[3] = { 0xFA / 255.0, 0xFA / 255.0, 0xFC / 255.0 }, light_foot[3] = { 0xD6 / 255.0, 0xD6 / 255.0, 0xDC / 255.0 };
		static const double light_top_off[3] = { 0xEE / 255.0, 0xEE / 255.0, 0xF1 / 255.0 };
		g = cairo_pattern_create_linear(0, 0, 0, h);
		stop(g, 0, l->light ? (l->active ? light_top : light_top_off) : (l->active ? dark_top : dark_top_off), 1);
		stop(g, 1, l->light ? light_foot : dark_foot, 1);
		cairo_set_source(cr, g);
		cairo_paint(cr);
		cairo_pattern_destroy(g);
		/* the brushing: faint lines across, light and dark in turn */
		for (int y = 0; y < (int)h; y += 2) {
			cairo_set_source_rgba(cr, 1, 1, 1, 0.022);
			cairo_rectangle(cr, 0, y, w, 1);
			cairo_fill(cr);
			cairo_set_source_rgba(cr, 0, 0, 0, l->light ? 0.022 : 0.05);
			cairo_rectangle(cr, 0, y + 1, w, 1);
			cairo_fill(cr);
		}
		/* a sheen over the upper half */
		g = cairo_pattern_create_linear(0, 0, 0, h);
		cairo_pattern_add_color_stop_rgba(g, 0, 1, 1, 1, l->light ? 0.45 : 0.08);
		cairo_pattern_add_color_stop_rgba(g, 0.5, 1, 1, 1, 0);
		cairo_set_source(cr, g);
		cairo_paint(cr);
		cairo_pattern_destroy(g);
	}

	/* the metal's lit edge along the top, and the glossy accent rule over it on the window in use */
	int rule = px(2, s);
	bool light = l->light && !l->glass;
	cairo_set_source_rgba(cr, 1, 1, 1, light ? 0.95 : l->glass ? 0.38 : 0.22);
	cairo_rectangle(cr, 0, 0, w, px(1, s));
	cairo_fill(cr);
	if (l->active) {
		double lo[3] = { l->accent[0] * 0.62, l->accent[1] * 0.62, l->accent[2] * 0.62 };
		double hi[3] = { l->accent[0] + (1 - l->accent[0]) * 0.30, l->accent[1] + (1 - l->accent[1]) * 0.30,
			l->accent[2] + (1 - l->accent[2]) * 0.30 };
		g = cairo_pattern_create_linear(0, 0, w, 0);
		stop(g, 0, lo, 1);
		stop(g, 0.5, hi, 1);
		stop(g, 1, lo, 1);
		cairo_set_source(cr, g);
		cairo_rectangle(cr, 0, 0, w, rule);
		cairo_fill(cr);
		cairo_pattern_destroy(g);
	}
	/* the seam between the bar and the window */
	cairo_set_source_rgba(cr, 0, 0, 0, light ? 0.22 : 0.50);
	cairo_rectangle(cr, 0, h - px(1, s), w, px(1, s));
	cairo_fill(cr);

	double cy = (rule + h - 1) / 2.0;
	if (l->x_min >= 0) keycap(cr, l, TITLE_MIN, l->x_min);
	if (l->x_max >= 0) keycap(cr, l, TITLE_MAX, l->x_max);
	keycap(cr, l, TITLE_CLOSE, l->x_close);

	/* the red star, the brand's mark, with a shadow under it, dimmed with the window */
	double sx = 18 * s;
	double a = l->active ? 1 : 0.55;
	star_path(cr, sx, cy + 1 * s, 7 * s);
	cairo_set_source_rgba(cr, 0, 0, 0, (light ? 0.25 : 0.60) * a);
	cairo_fill(cr);
	star_path(cr, sx, cy, 7 * s);
	cairo_set_source_rgba(cr, l->brand[0], l->brand[1], l->brand[2], a);
	cairo_fill(cr);

	/* the title, engraved: a shadow under it in the dark, a highlight under it in the light */
	int leftmost = l->x_min >= 0 ? l->x_min : (l->x_max >= 0 ? l->x_max : l->x_close);
	int tx = (int)sx + px(14, s), maxw = leftmost - tx - px(8, s);
	if (maxw > 10 && l->title && l->title[0]) {
		cairo_set_font_face(cr, title_face());
		cairo_set_font_size(cr, 13 * s);
		char buf[300];
		snprintf(buf, sizeof buf, "%s", l->title);
		cairo_text_extents_t te;
		cairo_text_extents(cr, buf, &te);
		int len = (int)strlen(buf);
		while (te.x_advance > maxw && len > 0) {            /* shorten at a UTF-8 boundary, add "…" */
			len--;
			while (len > 0 && ((unsigned char)buf[len] & 0xC0) == 0x80) len--;
			if (len + 4 > (int)sizeof buf) break;
			memcpy(buf + len, "\xE2\x80\xA6", 4);
			cairo_text_extents(cr, buf, &te);
		}
		cairo_font_extents_t fe;
		cairo_font_extents(cr, &fe);
		double by = cy + (fe.ascent - fe.descent) / 2;
		if (l->glass) {
			/* on glass, a soft dark glow round the letters, so they read over whatever shows through */
			cairo_move_to(cr, tx, by);
			cairo_text_path(cr, buf);
			cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);
			for (int i = 0; i < 2; i++) {
				cairo_set_source_rgba(cr, 0, 0, 0, i == 0 ? 0.14 : 0.26);
				cairo_set_line_width(cr, (i == 0 ? 6 : 3) * s);
				cairo_stroke_preserve(cr);
			}
			cairo_new_path(cr);
		} else {
			if (light) cairo_set_source_rgba(cr, 1, 1, 1, 0.75);
			else cairo_set_source_rgba(cr, 0, 0, 0, 0.85);
			cairo_move_to(cr, tx, by + (light ? 1 : -1) * s);
			cairo_show_text(cr, buf);
		}
		double fg = l->glass ? (l->active ? 1 : 0.80) : light ? (l->active ? 0.10 : 0.42) : (l->active ? 0.95 : 0.60);
		cairo_set_source_rgb(cr, fg, fg, fg + 0.02);
		cairo_move_to(cr, tx, by);
		cairo_show_text(cr, buf);
	}
	cairo_restore(cr);
}
