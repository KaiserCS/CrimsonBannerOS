#ifndef REDSTAR_PENTOUCH_H
#define REDSTAR_PENTOUCH_H
#include <stdbool.h>
#include <stdint.h>
/* Pen tablets and touchscreens (pentouch.c). Licence: GPL-3.0-or-later. */
struct pentouch;
struct server;
struct wl_client;
struct wl_display;
struct wlr_cursor;
struct wlr_cursor_shape_manager_v1_request_set_shape_event;
struct wlr_input_device;
struct wlr_output_layout;
struct wlr_seat;
struct wlr_surface;

/* What pentouch.c asks of the compositor. Points are layout coordinates. */
struct pentouch_host {
	/* The program's surface at a point, and where in it; NULL over a title bar, a window's edge or nothing. */
	struct wlr_surface *(*surface_at)(struct server *s, double lx, double ly, double *sx, double *sy);
	/* Where a surface's corner is now; false when it isn't shown. */
	bool (*surface_origin)(struct server *s, struct wlr_surface *surface, double *lx, double *ly);
	/* The compositor wants this press for itself, whatever is under it (Alt+drag). */
	bool (*takes_press)(struct server *s, double lx, double ly);
	/* A pen or finger went down there: menus elsewhere close, and its window comes to the front. */
	void (*press)(struct server *s, double lx, double ly);
	/* The mouse pointer, driven by a pen or finger where a program wants none: moved to the cursor's place… */
	void (*pointer_move)(struct server *s, uint32_t time);
	/* …a button (BTN_LEFT…) pressed or let go there… */
	void (*pointer_button)(struct server *s, uint32_t time, uint32_t button, bool pressed);
	/* …turned as a wheel… */
	void (*pointer_wheel)(struct server *s, uint32_t time, double degrees);
	/* …taken off whatever it's over… */
	void (*pointer_leave)(struct server *s);
	/* …or let go without that counting as a click or a drop. */
	void (*pointer_cancel)(struct server *s, uint32_t button);
	/* The cursor shows the ordinary arrow, or is about to show a program's own. */
	void (*cursor_arrow)(struct server *s);
	void (*cursor_client)(struct server *s);
	/* Somebody is using the computer. */
	void (*activity)(struct server *s);
	/* A touchscreen came or went. */
	void (*capabilities)(struct server *s);
	/* The screen edges a finger may be swept in from now (WLR_EDGE_*, 0: none), and a point's size… */
	uint32_t (*edges)(struct server *s, double *unit);
	/* …and one was, from that edge. */
	void (*edge_swept)(struct server *s, uint32_t edge);
};

struct pentouch *pentouch_create(struct wl_display *display, struct wlr_seat *seat, struct wlr_cursor *cursor,
	struct wlr_output_layout *layout, const struct pentouch_host *host, struct server *server);
void pentouch_destroy(struct pentouch *pt);

/* A touchscreen, a pen tablet or a tablet's buttons (WLR_INPUT_DEVICE_TOUCH, _TABLET, _TABLET_PAD). */
void pentouch_add(struct pentouch *pt, struct wlr_input_device *dev);
bool pentouch_has_touch(struct pentouch *pt);
/* The screens changed: each device finds its own again. */
void pentouch_screens_changed(struct pentouch *pt);

/* Ends everything a pen or finger is doing, without clicks or drops; what is still down stays ignored until it's
 * lifted. For the lock screen: nothing pressed before it may reach a window behind it, nor the other way round. */
void pentouch_cancel(struct pentouch *pt);

/* The pen or finger pressing one of this client's surfaces becomes the mouse pointer with its left button held (the
 * client asked to move or resize its window, or to drag something). `serial`: the press it must be, or 0 for any.
 * False when there is none; else where it went down. */
bool pentouch_take_over(struct pentouch *pt, struct wl_client *client, uint32_t serial, double *x, double *y);

/* cursor-shape-v1 for a pen: whether that program has the pen now, so may choose its cursor. */
bool pentouch_shape_allowed(struct pentouch *pt, const struct wlr_cursor_shape_manager_v1_request_set_shape_event *e);
#endif
