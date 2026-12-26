// SPDX-License-Identifier: GPL-3.0-or-later
/* A window's title bar on the deck (DESIGN.md, "Window title bars"), as in the skeuomorphic mockup: brushed metal lit
 * from above, a glossy accent rule along the top of the window you're working in, the red star and an engraved
 * title, and the three buttons as keys of dark glass in chrome rims. Rounded at the top unless the window fills the screen. Dark or
 * light with the theme.
 * Or glass chrome (glass_paint below): a sheet of frosted, see-through glass in the shell's glass tint, as thick round
 * the window as it is along the top, with long leaning reflections across it, a dark title on a white glow, and the
 * buttons as one strip of the same tint in a chrome rim hanging from the top edge, Close the wider. */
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

void titlebar_slots(int width, double scale, bool can_maximize, bool main_window, bool glass, int *slot, int *x_min,
	int *x_max, int *x_close)
{
	if (glass) {
		/* one strip 6 points in from the right: Close 46 points wide, the others 27 */
		*slot = px(27, scale);
		*x_close = width - px(6, scale) - px(46, scale);
		*x_max = can_maximize ? *x_close - *slot : -1;
		*x_min = main_window ? (*x_max >= 0 ? *x_max : *x_close) - *slot : -1;
		return;
	}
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

double titlebar_glass_alpha(double opacity, bool active)
{
	double a = opacity <= 0 ? 0.6 : opacity < 0.3 ? 0.3 : opacity > 1 ? 1 : opacity;
	if (!active) a = a * 0.75 < 0.2 ? 0.2 : a * 0.75;
	return a;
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

/* A soft elliptical glow centred at (cx, cy), rx across and ry down, in `c` at `a` at its heart: the light at the foot
 * of a button the pointer is on. */
static void under_glow(cairo_t *cr, double cx, double cy, double rx, double ry, const double c[3], double a)
{
	cairo_save(cr);
	cairo_translate(cr, cx, cy);
	cairo_scale(cr, 1, ry / rx);
	cairo_pattern_t *g = cairo_pattern_create_radial(0, 0, 0, 0, 0, rx);
	cairo_pattern_add_color_stop_rgba(g, 0, c[0], c[1], c[2], a);
	cairo_pattern_add_color_stop_rgba(g, 0.45, c[0], c[1], c[2], a * 0.45);
	cairo_pattern_add_color_stop_rgba(g, 1, c[0], c[1], c[2], 0);
	cairo_arc(cr, 0, 0, rx, 0, 2 * M_PI);
	cairo_set_source(cr, g);
	cairo_fill(cr);
	cairo_pattern_destroy(g);
	cairo_restore(cr);
}

/* The light under the pointer: the accent, or the danger red for Close, with a paler heart. */
static void key_light(const struct title_look *l, int part, double c[3], double core[3])
{
	static const double danger[3] = { 0xE8 / 255.0, 0x26 / 255.0, 0x38 / 255.0 };
	for (int i = 0; i < 3; i++) {
		c[i] = part == TITLE_CLOSE ? danger[i] : l->accent[i];
		core[i] = c[i] + (1 - c[i]) * 0.5;
	}
}

/* The chrome of a key's rim (crimson-gtk/data/keys.css has the same stops), duller on a window that isn't in use. */
static cairo_pattern_t *chrome(double y, double h, bool active)
{
	static const double at[5] = { 0, 0.36, 0.52, 0.74, 1 };
	static const double lit[5] = { 0xF5, 0x9E, 0x45, 0x70, 0xCC }, dull[5] = { 0x7A, 0x4F, 0x23, 0x38, 0x66 };
	cairo_pattern_t *g = cairo_pattern_create_linear(0, y, 0, y + h);
	for (int i = 0; i < 5; i++) {
		double v = (active ? lit : dull)[i] / 255.0;
		cairo_pattern_add_color_stop_rgba(g, at[i], v, v, v, 1);
	}
	return g;
}

/* The face of dark glass: graphite, or see-through in `tint`, and the reflection over its top, which is a wide arc's. The
 * caller clips it. */
static void key_glass(cairo_t *cr, const double *tint, double x, double y, double w, double h)
{
	double hi[3] = { 0.25, 0.25, 0.25 }, lo[3] = { 0.06, 0.06, 0.06 };
	for (int i = 0; tint && i < 3; i++) {
		hi[i] = tint[i] + (1 - tint[i]) * 0.18;
		lo[i] = tint[i] * 0.55;
	}
	cairo_pattern_t *g = cairo_pattern_create_linear(0, y, 0, y + h);
	stop(g, 0, hi, tint ? 0.85 : 1);
	stop(g, 1, lo, tint ? 0.85 : 1);
	cairo_save(cr);
	/* in place of what's there, so tinted glass shows what's behind the window and not the chrome under it */
	cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE);
	cairo_rectangle(cr, x, y, w, h);
	cairo_set_source(cr, g);
	cairo_fill(cr);
	cairo_restore(cr);
	cairo_pattern_destroy(g);
	g = cairo_pattern_create_linear(0, y, 0, y + h * 0.5);
	cairo_pattern_add_color_stop_rgba(g, 0, 1, 1, 1, 0.36);
	cairo_pattern_add_color_stop_rgba(g, 1, 1, 1, 1, 0.08);
	cairo_save(cr);
	cairo_translate(cr, x + w / 2, y);
	cairo_scale(cr, w * 0.65, h * 0.5);
	cairo_arc(cr, 0, 0, 1, 0, M_PI);
	cairo_close_path(cr);
	cairo_restore(cr);
	cairo_set_source(cr, g);
	cairo_fill(cr);
	cairo_pattern_destroy(g);
}

/* One button: dark glass in a chrome rim, as every key of ours is (DESIGN.md, "Glass and chrome keys"), lit from its
 * foot when the pointer is on it, with its line glyph in the middle. The same on a dark bar and a light one. */
static void keycap(cairo_t *cr, const struct title_look *l, int part, int x)
{
	double s = l->scale;
	double kw = 28 * s, kh = 22 * s, kx = x + (l->slot - kw) / 2.0, ky = (2 * s + l->height - kh) / 2.0;
	double r = 6 * s, rim = 1.5 * s;
	bool hot = l->hover == part;

	/* the recess it stands in: shaded above, lit below */
	round_rect(cr, kx - 1 * s, ky, kw + 2 * s, kh + 2 * s, r + 1 * s);
	cairo_set_source_rgba(cr, 1, 1, 1, l->light ? 0.85 : 0.14);
	cairo_fill(cr);
	round_rect(cr, kx - 1 * s, ky - 1 * s, kw + 2 * s, kh + 2 * s, r + 1 * s);
	cairo_set_source_rgb(cr, 0.02, 0.02, 0.02);
	cairo_fill(cr);
	cairo_pattern_t *g = chrome(ky, kh, l->active || hot);
	round_rect(cr, kx, ky, kw, kh, r);
	cairo_set_source(cr, g);
	cairo_fill(cr);
	cairo_pattern_destroy(g);
	cairo_save(cr);
	round_rect(cr, kx + rim, ky + rim, kw - 2 * rim, kh - 2 * rim, r - rim);
	cairo_clip(cr);
	key_glass(cr, NULL, kx + rim, ky + rim, kw - 2 * rim, kh - 2 * rim);
	if (hot) {
		double c[3], core[3];
		key_light(l, part, c, core);
		under_glow(cr, kx + kw / 2, ky + kh - rim, kw * 0.62, kh * 0.80, c, 1);
		under_glow(cr, kx + kw / 2, ky + kh - rim, kw * 0.34, kh * 0.26, core, 0.85);
	}
	cairo_restore(cr);

	/* the glyph, round caps and joins, as DESIGN.md's icons are */
	double cx = kx + kw / 2, cy = ky + kh / 2, h = 4.5 * s;
	double fg = l->active || hot ? 1 : 0.60;
	cairo_set_source_rgb(cr, fg, fg, fg);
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

static void glass_paint(cairo_t *cr, const struct title_look *l);

void titlebar_paint(cairo_t *cr, const struct title_look *l)
{
	if (l->glass) { glass_paint(cr, l); return; }
	double s = l->scale, w = l->width, h = l->height;
	double r = l->maximized ? 0 : 10 * s;
	cairo_save(cr);
	bar_path(cr, w, h, r);
	cairo_clip(cr);

	/* brushed metal, lit from above: a little flatter while the window isn't in use */
	static const double dark_top[3] = { 0x38 / 255.0, 0x38 / 255.0, 0x3E / 255.0 }, dark_foot[3] = { 0x1E / 255.0, 0x1E / 255.0, 0x22 / 255.0 };
	static const double dark_top_off[3] = { 0x2C / 255.0, 0x2C / 255.0, 0x31 / 255.0 };
	static const double light_top[3] = { 0xFA / 255.0, 0xFA / 255.0, 0xFC / 255.0 }, light_foot[3] = { 0xD6 / 255.0, 0xD6 / 255.0, 0xDC / 255.0 };
	static const double light_top_off[3] = { 0xEE / 255.0, 0xEE / 255.0, 0xF1 / 255.0 };
	cairo_pattern_t *g = cairo_pattern_create_linear(0, 0, 0, h);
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

	/* the metal's lit edge along the top, and the glossy accent rule over it on the window in use */
	int rule = px(2, s);
	cairo_set_source_rgba(cr, 1, 1, 1, l->light ? 0.95 : 0.22);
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
	cairo_set_source_rgba(cr, 0, 0, 0, l->light ? 0.22 : 0.50);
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
	cairo_set_source_rgba(cr, 0, 0, 0, (l->light ? 0.25 : 0.60) * a);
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
		if (l->light) cairo_set_source_rgba(cr, 1, 1, 1, 0.75);
		else cairo_set_source_rgba(cr, 0, 0, 0, 0.85);
		cairo_move_to(cr, tx, by + (l->light ? 1 : -1) * s);
		cairo_show_text(cr, buf);
		double fg = l->light ? (l->active ? 0.10 : 0.42) : (l->active ? 0.95 : 0.60);
		cairo_set_source_rgb(cr, fg, fg, fg + 0.02);
		cairo_move_to(cr, tx, by);
		cairo_show_text(cr, buf);
	}
	cairo_restore(cr);
}

/* ───────────── glass chrome ───────────── */

/* A soft cloud of light behind the title, then a fine halo hugging the letters. Both are cheap on purpose: this runs
 * on the compositor's thread whenever a bar is drawn again (hover, focus, every step of a resize), and stroking the
 * text's outline wide, as this first did, took 40–60 ms a bar and made the pointer stutter. The cloud is a stack of
 * rounded rectangles, each a little smaller and denser; the halo is the text drawn in white a point off in eight
 * directions (glyphs cairo has already rendered and cached). */
static void glow(cairo_t *cr, double x, double y, const char *text, double s, double strength,
	const cairo_text_extents_t *te, const cairo_font_extents_t *fe)
{
	double cx0 = x - 10 * s, cx1 = x + te->x_advance + 10 * s;
	double cy0 = y - fe->ascent - 3 * s, cy1 = y + fe->descent + 3 * s;
	for (int i = 0; i < 6; i++) {
		double in = i * 2.2 * s;
		double w = cx1 - cx0 - 2 * in, h = cy1 - cy0 - 2 * in;
		if (w <= 0 || h <= 0) break;
		double r = h / 2;
		cairo_new_sub_path(cr);
		cairo_arc(cr, cx0 + in + w - r, cy0 + in + r, r, -M_PI / 2, M_PI / 2);
		cairo_arc(cr, cx0 + in + r, cy0 + in + r, r, M_PI / 2, 3 * M_PI / 2);
		cairo_close_path(cr);
		cairo_set_source_rgba(cr, 1, 1, 1, 0.065 * strength);
		cairo_fill(cr);
	}
	static const double dx[] = { -1, 0, 1, -1, 1, -1, 0, 1 }, dy[] = { -1, -1, -1, 0, 0, 1, 1, 1 };
	cairo_set_source_rgba(cr, 1, 1, 1, 0.42 * strength);
	for (int i = 0; i < 8; i++) {
		cairo_move_to(cr, x + dx[i] * s, y + dy[i] * s);
		cairo_show_text(cr, text);
	}
}

/* One caption button's glyph: white, with a dark edge so it reads on any glass. */
static void glass_glyph(cairo_t *cr, const struct title_look *l, int part, double cx, double cy, double alpha)
{
	double s = l->scale, h = 4 * s;
	for (int pass = 0; pass < 2; pass++) {
		if (pass == 0) cairo_set_source_rgba(cr, 0, 0, 0, 0.55 * alpha);
		else cairo_set_source_rgba(cr, 1, 1, 1, alpha);
		cairo_set_line_width(cr, (pass == 0 ? 3.6 : 1.7) * s);
		cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
		cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);
		if (part == TITLE_MIN) {
			cairo_move_to(cr, cx - h, cy + h * 0.6);
			cairo_line_to(cr, cx + h, cy + h * 0.6);
		} else if (part == TITLE_MAX) {
			if (l->maximized) {
				double o = 2.5 * s, sz = 2 * h - o;
				cairo_move_to(cr, cx - h + o, cy - h);
				cairo_line_to(cr, cx + h, cy - h);
				cairo_line_to(cr, cx + h, cy + h - o);
				cairo_stroke(cr);
				cairo_rectangle(cr, cx - h, cy - h + o, sz, sz);
			} else cairo_rectangle(cr, cx - h, cy - h * 0.8, 2 * h, 1.8 * h);
		} else {
			cairo_move_to(cr, cx - h, cy - h * 0.85);
			cairo_line_to(cr, cx + h, cy + h * 0.85);
			cairo_move_to(cr, cx + h, cy - h * 0.85);
			cairo_line_to(cr, cx - h, cy + h * 0.85);
		}
		cairo_stroke(cr);
	}
}

/* The light under the pointer on glass, as Windows 7 had it: ice blue for Minimise and Maximise and a hot orange-red for
 * Close, each with a nearly white heart, and the colour the whole button takes on with it. */
static const double GLOW_COOL[3] = { 0.40, 0.78, 1.0 }, GLOW_COOL_CORE[3] = { 0.90, 0.98, 1.0 }, WASH_COOL[3] = { 0.30, 0.62, 0.88 };
static const double GLOW_HOT[3] = { 1.0, 0.42, 0.18 }, GLOW_HOT_CORE[3] = { 1.0, 0.90, 0.68 }, WASH_HOT[3] = { 0.86, 0.13, 0.10 };

/* The caption buttons: one strip of glass, in the window's own tint, in a chrome rim hanging from the bar's top edge, its
 * lower corners rounded, the buttons parted by fine grooves, Close the wider one. Under the pointer a whole button takes
 * on the light's colour, brightest along its foot, and the light spills out under the strip onto the glass round it. */
static void glass_buttons(cairo_t *cr, const struct title_look *l)
{
	/* it hangs from just inside the frame's dark outer edge, which runs on over its top (glass_edges) */
	double s = l->scale, top = 1 * s, bh = 19 * s, r = 4.5 * s;
	int first = l->x_min >= 0 ? l->x_min : l->x_max >= 0 ? l->x_max : l->x_close;
	double x0 = first, x1 = l->width - px(6, s);
	double dim = l->active ? 1 : 0.6;

	/* the strip's outline: square at the top, where it meets the edge, rounded below */
	#define STRIP_PATH(x, w) do { \
		cairo_new_path(cr); \
		cairo_move_to(cr, (x), top); \
		cairo_line_to(cr, (x) + (w), top); \
		cairo_line_to(cr, (x) + (w), top + bh - r); \
		cairo_arc(cr, (x) + (w) - r, top + bh - r, r, 0, M_PI / 2); \
		cairo_line_to(cr, (x) + r, top + bh); \
		cairo_arc(cr, (x) + r, top + bh - r, r, M_PI / 2, M_PI); \
		cairo_close_path(cr); } while (0)

	/* each button's place in the strip: from its start to the next one's (Close to the strip's end) */
	int parts[3] = { TITLE_MIN, TITLE_MAX, TITLE_CLOSE };
	int starts[3] = { l->x_min, l->x_max, l->x_close };
	double ends[3] = { l->x_max >= 0 ? l->x_max : l->x_close, l->x_close, x1 };

	/* the glow the pointed-at button spills onto the glass under and round the strip, behind the strip itself */
	for (int i = 0; i < 3; i++) {
		if (starts[i] < 0 || l->hover != parts[i]) continue;
		double bx = starts[i], bw = ends[i] - bx;
		under_glow(cr, bx + bw / 2, top + bh, bw * 0.5 + 16 * s, 16 * s, parts[i] == TITLE_CLOSE ? GLOW_HOT : GLOW_COOL, 0.85);
	}

	/* the dark rim round it, and the shadow it casts on the glass below */
	STRIP_PATH(x0 - 1 * s, x1 - x0 + 2 * s);
	cairo_translate(cr, 0, 1 * s);
	cairo_set_source_rgba(cr, 0, 0, 0, 0.22 * dim);
	cairo_fill(cr);
	cairo_translate(cr, 0, -1 * s);
	STRIP_PATH(x0 - 1 * s, x1 - x0 + 2 * s);
	cairo_set_source_rgba(cr, 0, 0, 0, 0.55 * dim);
	cairo_fill(cr);

	/* the rim, then the glass inside it */
	double rim = 1.5 * s;
	cairo_pattern_t *g = chrome(top, bh, l->active);
	STRIP_PATH(x0, x1 - x0);
	cairo_set_source(cr, g);
	cairo_fill(cr);
	cairo_pattern_destroy(g);
	cairo_save(cr);
	round_rect(cr, x0 + rim, top - r, x1 - x0 - 2 * rim, bh + r - rim, r - rim);
	cairo_clip(cr);
	key_glass(cr, l->tint, x0, top, x1 - x0, bh);
	for (int i = 0; i < 3; i++) {
		if (starts[i] < 0) continue;
		double bx = starts[i], bw = ends[i] - bx;
		bool hot = l->hover == parts[i];
		if (hot) {
			bool close = parts[i] == TITLE_CLOSE;
			const double *wash = close ? WASH_HOT : WASH_COOL;
			cairo_save(cr);
			cairo_rectangle(cr, bx, top, bw, bh);
			cairo_clip(cr);
			cairo_set_source_rgba(cr, wash[0], wash[1], wash[2], close ? 0.80 : 0.55);
			cairo_paint(cr);
			under_glow(cr, bx + bw / 2, top + bh - rim, bw * 0.80, bh * 0.95, close ? GLOW_HOT : GLOW_COOL, 1);
			under_glow(cr, bx + bw / 2, top + bh - rim, bw * 0.55, bh * 0.50, close ? GLOW_HOT_CORE : GLOW_COOL_CORE, 1);
			/* the gloss again, over the colour, with the hard edge glass has */
			cairo_pattern_t *gloss = cairo_pattern_create_linear(0, top, 0, top + bh * 0.46);
			cairo_pattern_add_color_stop_rgba(gloss, 0, 1, 1, 1, 0.45);
			cairo_pattern_add_color_stop_rgba(gloss, 1, 1, 1, 1, 0.16);
			cairo_rectangle(cr, bx, top, bw, bh * 0.46);
			cairo_set_source(cr, gloss);
			cairo_fill(cr);
			cairo_pattern_destroy(gloss);
			cairo_restore(cr);
		}
		/* the groove between it and the next */
		if (i < 2) {
			cairo_set_source_rgba(cr, 0, 0, 0, 0.45);
			cairo_rectangle(cr, bx + bw - 1 * s, top, 1 * s, bh);
			cairo_fill(cr);
		}
		if (i > 0 || l->x_min < 0) {
			cairo_set_source_rgba(cr, 1, 1, 1, 0.22);
			cairo_rectangle(cr, bx, top, 1 * s, bh);
			cairo_fill(cr);
		}
		glass_glyph(cr, l, parts[i], bx + bw / 2, top + bh / 2, l->active || hot ? 1 : 0.7);
	}
	cairo_restore(cr);
	#undef STRIP_PATH
}

/* The pane of glass round a window, in frame coordinates (fw × fh, the bar `bar` high, the sides and foot `side`
 * thick): the tint and its frost, the light from above over the bar, and the reflections, which lean across the whole
 * frame so they run on from the bar down the sides. Whatever is clipped decides the part painted: the bar, a side, the
 * foot. Every part paints the same way, so they meet without a seam. */
static void glass_body(cairo_t *cr, const struct title_look *l, double fw, double fh, double bar)
{
	double s = l->scale;
	double a = titlebar_glass_alpha(l->opacity, l->active);
	/* the glass in its tint, then its frost: a faint white wash, so it reads as a pane and not a hole */
	cairo_set_source_rgba(cr, l->tint[0], l->tint[1], l->tint[2], a);
	cairo_paint(cr);
	cairo_set_source_rgba(cr, 1, 1, 1, 0.06);
	cairo_paint(cr);
	/* lit from above, over the bar, fading out before its foot so the bar's foot is the sides' glass */
	cairo_pattern_t *g = cairo_pattern_create_linear(0, 0, 0, bar);
	cairo_pattern_add_color_stop_rgba(g, 0, 1, 1, 1, 0.16);
	cairo_pattern_add_color_stop_rgba(g, 0.55, 1, 1, 1, 0.03);
	cairo_pattern_add_color_stop_rgba(g, 0.9, 1, 1, 1, 0);
	cairo_rectangle(cr, 0, 0, fw, bar);
	cairo_set_source(cr, g);
	cairo_fill(cr);
	cairo_pattern_destroy(g);

	/* the reflections: long soft streaks leaning across the pane (1.6 bar heights across for each bar height down), a
	 * wide one and narrower ones, every 260 points from the left so they stay put as the window is resized from the
	 * right or the bottom */
	double lean = bar * 1.6, run = lean * fh / bar, period = 260 * s;
	double x_clip0, y_clip0, x_clip1, y_clip1;
	cairo_clip_extents(cr, &x_clip0, &y_clip0, &x_clip1, &y_clip1);
	static const double offs[] = { 30, 118, 150 }, widths[] = { 64, 14, 30 }, alphas[] = { 0.03, 0.0, 0.0 };   /* only the wide one, faint (20 Dec 2026: less shimmer) */
	for (double x = -lean; x < fw + run; x += period) {
		for (int k = 0; k < 3; k++) {
			if (alphas[k] <= 0) continue;
			double x0 = x + offs[k] * s, bw = widths[k] * s;
			/* where this streak crosses the part's top and bottom: skip it if it misses the part altogether */
			double at_top = x0 + lean - lean * y_clip0 / bar, at_foot = x0 + lean - lean * y_clip1 / bar;
			if (at_top + bw < x_clip0 && at_foot + bw < x_clip0) continue;
			if (at_top > x_clip1 && at_foot > x_clip1) continue;
			/* drawn upright in a sheared space (x = u - lean / bar × y), so the gradient across the band leans too */
			double u0 = x0 + lean;
			g = cairo_pattern_create_linear(u0, 0, u0 + bw, 0);
			cairo_pattern_add_color_stop_rgba(g, 0, 1, 1, 1, 0);
			cairo_pattern_add_color_stop_rgba(g, 0.5, 1, 1, 1, alphas[k]);
			cairo_pattern_add_color_stop_rgba(g, 1, 1, 1, 1, 0);
			cairo_save(cr);
			cairo_matrix_t shear;
			cairo_matrix_init(&shear, 1, 0, -lean / bar, 1, 0, 0);
			cairo_transform(cr, &shear);
			cairo_rectangle(cr, u0, y_clip0, bw, y_clip1 - y_clip0);
			cairo_set_source(cr, g);
			cairo_fill(cr);
			cairo_restore(cr);
			cairo_pattern_destroy(g);
		}
	}
}

/* The pane's lit line, a point and a half inside its outer edge: along the top (rounded with the corners), down the
 * sides and along the foot. */
static void glass_lit_line(cairo_t *cr, const struct title_look *l, double fw, double fh, double r)
{
	double s = l->scale, in = 1.5 * s;
	cairo_new_path(cr);
	if (r > 0) {
		cairo_move_to(cr, in, fh - in);
		cairo_arc(cr, r, r, r - in, M_PI, 3 * M_PI / 2);
		cairo_arc(cr, fw - r, r, r - in, -M_PI / 2, 0);
		cairo_line_to(cr, fw - in, fh - in);
		cairo_close_path(cr);
	} else {
		cairo_rectangle(cr, in, in, fw - 2 * in, fh - 2 * in);
	}
	cairo_set_source_rgba(cr, 1, 1, 1, l->active ? 0.36 : 0.24);
	cairo_set_line_width(cr, 1 * s);
	cairo_stroke(cr);
}

/* The pane's dark edges: outside, all the way round (over the top of the buttons' strip), and inside, round the hole
 * the window shows through. */
static void glass_edges(cairo_t *cr, const struct title_look *l, double fw, double fh, double bar, double side,
	double r)
{
	double s = l->scale;
	cairo_set_line_width(cr, 1 * s);
	cairo_new_path(cr);
	double o = 0.5 * s;
	if (r > 0) {
		cairo_move_to(cr, o, fh - o);
		cairo_arc(cr, r, r, r - o, M_PI, 3 * M_PI / 2);
		cairo_arc(cr, fw - r, r, r - o, -M_PI / 2, 0);
		cairo_line_to(cr, fw - o, fh - o);
		cairo_close_path(cr);
	} else cairo_rectangle(cr, o, o, fw - 2 * o, fh - 2 * o);
	cairo_set_source_rgba(cr, 0, 0, 0, 0.55);
	cairo_stroke(cr);
	/* where the glass meets the window */
	double t = px(1, s);
	cairo_rectangle(cr, side - t, bar - t, fw - 2 * side + 2 * t, fh - bar - side + 2 * t);
	cairo_rectangle(cr, side, bar, fw - 2 * side, fh - bar - side);
	cairo_set_fill_rule(cr, CAIRO_FILL_RULE_EVEN_ODD);
	cairo_set_source_rgba(cr, 0, 0, 0, 0.40);
	cairo_fill(cr);
	cairo_set_fill_rule(cr, CAIRO_FILL_RULE_WINDING);
}

void titlebar_glass_side(cairo_t *cr, const struct title_look *l, int fh, int x, int y)
{
	double s = l->scale, r = l->maximized ? 0 : 8 * s;
	cairo_save(cr);
	cairo_translate(cr, -x, -y);
	glass_body(cr, l, l->width, fh, l->height);
	glass_lit_line(cr, l, l->width, fh, r);
	glass_edges(cr, l, l->width, fh, l->height, l->side, r);
	cairo_restore(cr);
}

static void glass_paint(cairo_t *cr, const struct title_look *l)
{
	double s = l->scale, w = l->width, h = l->height;
	double r = l->maximized ? 0 : 8 * s;
	/* the frame below the bar, for the edges that run down it (they're clipped to the bar here) */
	double fh = h + 4096;
	cairo_save(cr);
	bar_path(cr, w, h, r);
	cairo_clip(cr);
	cairo_pattern_t *g;

	glass_body(cr, l, w, fh, h);
	glass_lit_line(cr, l, w, fh, r);
	glass_buttons(cr, l);
	glass_edges(cr, l, w, fh, h, l->side, r);

	/* the red star, with a soft light behind it as the title has */
	double cy = h / 2.0 + 1 * s, sx = 18 * s, dim = l->active ? 1 : 0.6;
	g = cairo_pattern_create_radial(sx, cy, 1, sx, cy, 12 * s);
	cairo_pattern_add_color_stop_rgba(g, 0, 1, 1, 1, 0.35 * dim);
	cairo_pattern_add_color_stop_rgba(g, 1, 1, 1, 1, 0);
	cairo_set_source(cr, g);
	cairo_arc(cr, sx, cy, 12 * s, 0, 2 * M_PI);
	cairo_fill(cr);
	cairo_pattern_destroy(g);
	star_path(cr, sx, cy, 7 * s);
	cairo_set_source_rgba(cr, l->brand[0], l->brand[1], l->brand[2], l->active ? 1 : 0.7);
	cairo_fill(cr);

	/* the title: dark letters on a white glow, so they read on whatever shows through the glass */
	int leftmost = l->x_min >= 0 ? l->x_min : (l->x_max >= 0 ? l->x_max : l->x_close);
	int tx = (int)sx + px(16, s), maxw = leftmost - tx - px(12, s);
	if (maxw > 10 && l->title && l->title[0]) {
		cairo_set_font_face(cr, title_face());
		cairo_set_font_size(cr, 13 * s);
		char buf[300];
		snprintf(buf, sizeof buf, "%s", l->title);
		cairo_text_extents_t te;
		cairo_text_extents(cr, buf, &te);
		int len = (int)strlen(buf);
		while (te.x_advance > maxw && len > 0) {
			len--;
			while (len > 0 && ((unsigned char)buf[len] & 0xC0) == 0x80) len--;
			if (len + 4 > (int)sizeof buf) break;
			memcpy(buf + len, "\xE2\x80\xA6", 4);
			cairo_text_extents(cr, buf, &te);
		}
		cairo_font_extents_t fe;
		cairo_font_extents(cr, &fe);
		double by = cy + (fe.ascent - fe.descent) / 2;
		glow(cr, tx, by, buf, s, l->active ? 1 : 0.75, &te, &fe);
		double fg = l->active ? 0.07 : 0.30;
		cairo_set_source_rgb(cr, fg, fg, fg + 0.01);
		cairo_move_to(cr, tx, by);
		cairo_show_text(cr, buf);
	}
	cairo_restore(cr);
}
