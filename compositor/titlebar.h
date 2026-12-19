// SPDX-License-Identifier: GPL-3.0-or-later
/* A window's title bar as redstar-comp draws it (DESIGN.md, "Window title bars"): only cairo and fontconfig, so it
 * can be drawn and looked at without wlroots (test/titlebar-shot.c). */
#ifndef REDSTAR_TITLEBAR_H
#define REDSTAR_TITLEBAR_H

#include <stdbool.h>
#include <cairo.h>

/* the buttons, as redstar-comp's frame parts number them */
enum title_part { TITLE_NONE = 0, TITLE_MIN = 3, TITLE_MAX = 4, TITLE_CLOSE = 5 };

struct title_look {
	int width, height;          /* the bar, in pixels */
	double scale;               /* the screen's scale: 1 at 96 dpi */
	bool active;                /* the window you're working in */
	bool maximized;             /* square corners (it fills the screen) and the restore glyph */
	bool light;                 /* the light theme */
	int hover;                  /* the button under the pointer (enum title_part) */
	int slot;                   /* each button's slot, in pixels */
	int x_min, x_max, x_close;  /* where their slots start; -1: none */
	const char *title;
	double accent[3];
	double brand[3];            /* the red star: always the brand's red */
	bool glass;                 /* glass chrome (Settings' Window title bars): see-through, in `tint`, in either theme */
	double tint[3];             /* the glass's colour: the shell's glass tint, already deep enough for white text */
	double opacity;             /* the glass's opacity on the window in use (the taskbar's, 0.3–1; 0: the default) */
	int side;                   /* glass: how thick the frame's sides and foot are, in pixels (0 when maximised) */
};

/* The buttons' slots, from the right: Close; Maximise when it can be; Minimise for main windows. -1: none. Each
 * reaches to the next one (Close to the bar's right edge). On glass they're one strip hanging from the top edge,
 * Close wider than the others; `slot` is then Minimise's and Maximise's width. */
void titlebar_slots(int width, double scale, bool can_maximize, bool main_window, bool glass, int *slot, int *x_min,
	int *x_max, int *x_close);

/* Paints the whole bar into cr, which is l->width × l->height and starts clear. */
void titlebar_paint(cairo_t *cr, const struct title_look *l);

/* The side and bottom border's colour, matching the bar's foot. */
void titlebar_border(bool light, float rgba[4]);

/* Glass chrome's sides and foot, painted as the bar is so the frame is one pane: into cr, a part of the frame whose
 * top left corner is at (x, y) in a frame l->width × fh whose bar is l->height high and whose sides are l->side
 * thick. The left side is side × (fh - height - side) at (0, height), the right one the same at (width - side,
 * height), the foot width × side at (0, fh - side). */
void titlebar_glass_side(cairo_t *cr, const struct title_look *l, int fh, int x, int y);

/* How opaque glass chrome is on the window in use, given the taskbar's opacity (0.3–1; 0 or less: the default, 0.6),
 * and on the others (three quarters of that, at least 0.2). */
double titlebar_glass_alpha(double opacity, bool active);

/* How thick glass chrome's sides and foot are (points; metal's are 3). */
#define TITLE_GLASS_SIDE 7

#endif
