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
};

/* The buttons' slots, from the right: Close; Maximise when it can be; Minimise for main windows. -1: none. */
void titlebar_slots(int width, double scale, bool can_maximize, bool main_window, int *slot, int *x_min, int *x_max,
	int *x_close);

/* Paints the whole bar into cr, which is l->width × l->height and starts clear. */
void titlebar_paint(cairo_t *cr, const struct title_look *l);

/* The side and bottom border's colour, matching the bar's foot. */
void titlebar_border(bool light, float rgba[4]);

/* The same for glass chrome: the tint, as see-through as the bar's foot, premultiplied as wlroots' rects take it. */
void titlebar_glass_border(const double tint[3], float rgba[4]);

/* How opaque glass chrome is, in use and not: enough that the title reads over anything behind it. */
#define TITLE_GLASS_ACTIVE 0.80
#define TITLE_GLASS_INACTIVE 0.66

#endif
