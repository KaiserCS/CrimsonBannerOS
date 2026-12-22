/*
 * pentouch — pen tablets and touchscreens for redstar-comp.
 *
 * A program that understands pens (tablet-v2: GTK, Qt, Krita, Xwayland) or fingers (wl_touch) gets them as they are:
 * pressure, tilt, the eraser and the pen's buttons, or each finger on its own. Everywhere else — title bars, window
 * edges, and programs that only know a mouse — the pen or the first finger moves the mouse pointer and its press is
 * the left button, so windows are moved, closed and resized the usual way.
 *
 * A press belongs to whatever it started on until it's lifted: a stroke dragged over another window stays with its
 * own. `mode` says which of the two ways it goes, and is settled when it starts. One pen or finger at a time drives
 * the pointer (`owner`).
 *
 * In tablet mode a finger swept in from the screen's edge is the shell's. One that goes down there is held back
 * until it has moved in far enough; if it's lifted, moves along the edge or rests instead, it's a press like any
 * other, from where it went down, so buttons and scroll bars at the edge still work.
 *
 * Licence: GPL-3.0-or-later.
 */
#define _GNU_SOURCE
#include <linux/input-event-codes.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <wayland-server-core.h>
#include <wlr/types/wlr_compositor.h>
#include <wlr/types/wlr_cursor.h>
#include <wlr/types/wlr_cursor_shape_v1.h>
#include <wlr/types/wlr_output.h>
#include <wlr/types/wlr_output_layout.h>
#include <wlr/types/wlr_seat.h>
#include <wlr/types/wlr_tablet_pad.h>
#include <wlr/types/wlr_tablet_tool.h>
#include <wlr/types/wlr_tablet_v2.h>
#include <wlr/types/wlr_touch.h>
#include <wlr/util/box.h>
#include <wlr/util/edges.h>
#include <wlr/util/log.h>
#include "pentouch.h"

enum mode {
	M_NONE,       /* not on anything yet */
	M_NATIVE,     /* the program gets it as a pen or a finger */
	M_POINTER,    /* it drives the mouse pointer */
	M_EDGE,       /* went down at the screen's edge: a sweep in, or a press like any other, not known yet */
	M_DEAD,       /* cancelled while down: ignored until it's lifted */
};

struct pentouch {
	struct wlr_seat *seat;
	struct wlr_cursor *cursor;
	struct wlr_output_layout *layout;
	const struct pentouch_host *host;
	struct server *server;
	struct wl_event_loop *loop;
	struct wlr_tablet_manager_v2 *manager;
	struct wl_list devices, pens, fingers;
	const void *owner;                  /* the pen or finger holding the mouse pointer's button */
	struct wl_listener touch_down, touch_up, touch_motion, touch_cancel, touch_frame;
	struct wl_listener axis, proximity, tip, button;
	struct wl_listener keyboard_focus;
};

/* a touchscreen, a tablet, or a tablet's own buttons */
struct device {
	struct wl_list link;
	struct pentouch *pt;
	struct wlr_input_device *dev;
	struct wlr_tablet_v2_tablet *tablet;
	struct wlr_tablet_v2_tablet_pad *pad;
	struct wlr_surface *pad_focus;      /* the surface a pad's buttons go to: the one with the keyboard */
	struct wl_listener destroy, pad_button, pad_ring, pad_strip;
};

struct finger {
	struct wl_list link;
	struct wlr_touch *touch;
	int32_t id;
	enum mode mode;
	uint32_t serial;
	double x, y, down_x, down_y;
	double ox, oy;                      /* its surface's corner, last seen */
	struct pentouch *pt;
	uint32_t edges;                     /* M_EDGE: the edges it's at (two in a corner) */
	uint32_t time;                      /* …when it was last heard of */
	struct wl_event_source *rest;       /* …and how long it may stay undecided */
};

#define MAX_HELD 4

struct pen {
	struct wl_list link;
	struct pentouch *pt;
	struct wlr_tablet_tool *tool;
	struct wlr_tablet_v2_tablet_tool *v2;    /* NULL: a kind the protocol doesn't have; always the pointer */
	struct device *device;              /* the tablet it's near, or NULL */
	enum mode mode;
	int held;                           /* the tip and buttons that are down */
	uint32_t pressed[MAX_HELD];         /* the mouse buttons it holds (M_POINTER) */
	int n_pressed;
	double tilt_x, tilt_y, down_x, down_y, ox, oy;
	struct wl_listener destroy, set_cursor;
};

/* ── which screen a device belongs to ── */

static bool built_in(const struct wlr_output *o)
{
	return strncmp(o->name, "eDP", 3) == 0 || strncmp(o->name, "LVDS", 4) == 0 || strncmp(o->name, "DSI", 3) == 0;
}

static bool same_size(const struct wlr_output *o, double w, double h)
{
	return w > 0 && h > 0 && o->phys_width > 0 && o->phys_height > 0 &&
		fabs(o->phys_width - w) <= w * 0.06 && fabs(o->phys_height - h) <= h * 0.06;
}

/* A touchscreen and a pen display cover one screen, a tablet on the desk covers them all. The device's own size tells
 * them apart: it's the size of its screen. Where two screens fit, a USB tablet is the external one. A touchscreen of
 * no known size is the laptop's own panel, or the only screen there is. */
static struct wlr_output *screen_for(struct pentouch *pt, struct wlr_input_device *dev)
{
	bool touch = dev->type == WLR_INPUT_DEVICE_TOUCH, usb = false;
	const char *name = NULL;
	double w, h;
	if (touch) {
		struct wlr_touch *t = wlr_touch_from_input_device(dev);
		name = t->output_name;
		w = t->width_mm; h = t->height_mm;
	} else {
		struct wlr_tablet *t = wlr_tablet_from_input_device(dev);
		usb = t->usb_vendor_id != 0;
		w = t->width_mm; h = t->height_mm;
	}
	struct wlr_output *fits = NULL, *panel = NULL, *any = NULL;
	int n = 0;
	struct wlr_output_layout_output *lo;
	wl_list_for_each(lo, &pt->layout->outputs, link) {
		struct wlr_output *o = lo->output;
		if (name && strcmp(o->name, name) == 0) return o;
		if (same_size(o, w, h) && (!fits || built_in(o) != usb)) fits = o;
		if (built_in(o)) panel = o;
		any = o;
		n++;
	}
	if (fits || !touch) return fits;
	return panel ? panel : n == 1 ? any : NULL;
}

static void map_device(struct device *d)
{
	if (d->dev->type == WLR_INPUT_DEVICE_TABLET_PAD) return;
	wlr_cursor_map_input_to_output(d->pt->cursor, d->dev, screen_for(d->pt, d->dev));
}

void pentouch_screens_changed(struct pentouch *pt)
{
	struct device *d;
	wl_list_for_each(d, &pt->devices, link) map_device(d);
}

/* a point in a surface, for one that may have moved since; its last place while it isn't shown */
static void local_point(struct pentouch *pt, struct wlr_surface *surface, double x, double y, double *ox, double *oy,
	double *sx, double *sy)
{
	pt->host->surface_origin(pt->server, surface, ox, oy);
	*sx = x - *ox;
	*sy = y - *oy;
}

/* ── fingers ── */

static struct finger *finger_find(struct pentouch *pt, struct wlr_touch *touch, int32_t id)
{
	struct finger *f;
	wl_list_for_each(f, &pt->fingers, link) if (f->id == id && f->touch == touch) return f;
	return NULL;
}

static void finger_decided(struct finger *f)
{
	if (f->rest) wl_event_source_remove(f->rest);
	f->rest = NULL;
}

static void finger_free(struct pentouch *pt, struct finger *f)
{
	if (pt->owner == f) pt->owner = NULL;
	finger_decided(f);
	wl_list_remove(&f->link);
	free(f);
}

/* wl_touch.cancel ends every finger the program has, so they all stop here too */
static void touch_client_cancel(struct pentouch *pt, struct wlr_seat_client *client)
{
	struct finger *f;
	wl_list_for_each(f, &pt->fingers, link) {
		if (f->mode != M_NATIVE) continue;
		struct wlr_touch_point *p = wlr_seat_touch_get_point(pt->seat, f->id);
		if (!p || p->client == client) f->mode = M_DEAD;
	}
	wlr_seat_touch_notify_cancel(pt->seat, client);
}

static void finger_cancel(struct pentouch *pt, struct finger *f)
{
	if (f->mode == M_NATIVE) {
		struct wlr_touch_point *p = wlr_seat_touch_get_point(pt->seat, f->id);
		if (p) touch_client_cancel(pt, p->client);
	} else if (f->mode == M_POINTER) {
		pt->host->pointer_cancel(pt->server, BTN_LEFT);
		if (pt->owner == f) pt->owner = NULL;
	}
	finger_decided(f);
	f->mode = M_DEAD;
}

/* A finger goes down where it went down, on whatever is there. */
static void finger_press(struct pentouch *pt, struct finger *f, uint32_t time)
{
	const struct pentouch_host *h = pt->host;
	double sx, sy;
	f->mode = M_DEAD;
	struct wlr_surface *surface = h->surface_at(pt->server, f->down_x, f->down_y, &sx, &sy);
	if (surface && wlr_surface_accepts_touch(surface, pt->seat) && !h->takes_press(pt->server, f->down_x, f->down_y)) {
		f->ox = f->down_x - sx;
		f->oy = f->down_y - sy;
		h->press(pt->server, f->down_x, f->down_y);
		f->serial = wlr_seat_touch_notify_down(pt->seat, surface, time, f->id, sx, sy);
		if (f->serial) f->mode = M_NATIVE;
		return;
	}
	if (pt->owner) return;
	pt->owner = f;
	f->mode = M_POINTER;
	wlr_cursor_warp_closest(pt->cursor, NULL, f->down_x, f->down_y);
	h->pointer_move(pt->server, time);
	h->pointer_button(pt->server, time, BTN_LEFT, true);
}

static void finger_move(struct pentouch *pt, struct finger *f, uint32_t time)
{
	if (f->mode == M_NATIVE) {
		struct wlr_touch_point *p = wlr_seat_touch_get_point(pt->seat, f->id);
		if (!p || !p->surface) return;                      /* its window has gone */
		double sx, sy;
		local_point(pt, p->surface, f->x, f->y, &f->ox, &f->oy, &sx, &sy);
		wlr_seat_touch_notify_motion(pt->seat, time, f->id, sx, sy);
	} else if (f->mode == M_POINTER) {
		wlr_cursor_warp_closest(pt->cursor, NULL, f->x, f->y);
		pt->host->pointer_move(pt->server, time);
	}
}

/* ── sweeps in from the edge (tablet mode) ── */

#define EDGE_DEPTH 14          /* how near the edge a sweep starts, in points: narrower than anything meant to be touched */
#define EDGE_TRAVEL 48         /* how far in it goes */
#define EDGE_SLIP 20           /* how far along the edge before it's something else: a scroll, a drag */
#define EDGE_REST_MS 300       /* how long it may rest before it's a press */

/* The edges, of those asked for, that a point is at: of the screen it's on, whatever is beside that screen. */
static uint32_t edges_at(struct pentouch *pt, double x, double y)
{
	double unit = 1;
	uint32_t want = pt->host->edges(pt->server, &unit), at = 0;
	if (!want) return 0;
	double cx, cy;
	wlr_output_layout_closest_point(pt->layout, NULL, x, y, &cx, &cy);
	struct wlr_output *o = wlr_output_layout_output_at(pt->layout, cx, cy);
	if (!o) return 0;
	struct wlr_box b;
	wlr_output_layout_get_box(pt->layout, o, &b);
	double depth = EDGE_DEPTH * unit;
	if (x < b.x + depth) at |= WLR_EDGE_LEFT;
	if (x >= b.x + b.width - depth) at |= WLR_EDGE_RIGHT;
	if (y < b.y + depth) at |= WLR_EDGE_TOP;
	if (y >= b.y + b.height - depth) at |= WLR_EDGE_BOTTOM;
	return at & want;
}

/* It isn't a sweep: the press it was held back from, then to where it is now. */
static void edge_give_up(struct pentouch *pt, struct finger *f)
{
	finger_decided(f);
	finger_press(pt, f, f->time);
	wlr_seat_touch_notify_frame(pt->seat);
	if (f->x != f->down_x || f->y != f->down_y) finger_move(pt, f, f->time);
}

static int edge_rested(void *data)
{
	struct finger *f = data;
	struct pentouch *pt = f->pt;
	f->time += EDGE_REST_MS;
	edge_give_up(pt, f);
	wlr_seat_touch_notify_frame(pt->seat);
	return 0;
}

static void edge_move(struct pentouch *pt, struct finger *f)
{
	static const uint32_t all[] = { WLR_EDGE_LEFT, WLR_EDGE_RIGHT, WLR_EDGE_TOP, WLR_EDGE_BOTTOM };
	double unit = 1, dx = f->x - f->down_x, dy = f->y - f->down_y;
	pt->host->edges(pt->server, &unit);
	bool hope = false;
	for (int i = 0; i < 4; i++) {
		if (!(f->edges & all[i])) continue;
		double in = all[i] == WLR_EDGE_LEFT ? dx : all[i] == WLR_EDGE_RIGHT ? -dx : all[i] == WLR_EDGE_TOP ? dy : -dy;
		double along = fabs(all[i] & (WLR_EDGE_LEFT | WLR_EDGE_RIGHT) ? dy : dx);
		if (in >= EDGE_TRAVEL * unit && in > along) {
			finger_decided(f);
			f->mode = M_DEAD;                    /* the rest of it is nobody's */
			pt->host->edge_swept(pt->server, all[i]);
			return;
		}
		if (along < EDGE_SLIP * unit || in > along) hope = true;
	}
	if (!hope) edge_give_up(pt, f);
}

static void on_touch_down(struct wl_listener *l, void *data)
{
	struct pentouch *pt = wl_container_of(l, pt, touch_down);
	struct wlr_touch_down_event *e = data;
	pt->host->activity(pt->server);
	struct finger *f = finger_find(pt, e->touch, e->touch_id), *other;
	if (f) { finger_cancel(pt, f); finger_free(pt, f); }      /* it was never lifted: start again */
	/* two fingers are a pinch or a scroll, never a sweep */
	wl_list_for_each(other, &pt->fingers, link) if (other->mode == M_EDGE) edge_give_up(pt, other);
	bool alone = wl_list_empty(&pt->fingers);
	f = calloc(1, sizeof *f);
	if (!f) return;
	f->pt = pt;
	f->touch = e->touch;
	f->id = e->touch_id;
	f->time = e->time_msec;
	wlr_cursor_absolute_to_layout_coords(pt->cursor, &e->touch->base, e->x, e->y, &f->x, &f->y);
	f->down_x = f->x;
	f->down_y = f->y;
	wl_list_insert(&pt->fingers, &f->link);
	f->edges = alone && !pt->owner ? edges_at(pt, f->x, f->y) : 0;
	if (f->edges && (f->rest = wl_event_loop_add_timer(pt->loop, edge_rested, f))) {
		f->mode = M_EDGE;
		wl_event_source_timer_update(f->rest, EDGE_REST_MS);
	} else finger_press(pt, f, e->time_msec);
}

static void on_touch_motion(struct wl_listener *l, void *data)
{
	struct pentouch *pt = wl_container_of(l, pt, touch_motion);
	struct wlr_touch_motion_event *e = data;
	pt->host->activity(pt->server);
	struct finger *f = finger_find(pt, e->touch, e->touch_id);
	if (!f) return;
	wlr_cursor_absolute_to_layout_coords(pt->cursor, &e->touch->base, e->x, e->y, &f->x, &f->y);
	f->time = e->time_msec;
	if (f->mode == M_EDGE) edge_move(pt, f);
	else finger_move(pt, f, e->time_msec);
}

static void on_touch_up(struct wl_listener *l, void *data)
{
	struct pentouch *pt = wl_container_of(l, pt, touch_up);
	struct wlr_touch_up_event *e = data;
	pt->host->activity(pt->server);
	struct finger *f = finger_find(pt, e->touch, e->touch_id);
	if (!f) return;
	if (f->mode == M_EDGE) { f->time = e->time_msec; edge_give_up(pt, f); }      /* a tap */
	enum mode mode = f->mode;
	int32_t id = f->id;
	finger_free(pt, f);
	if (mode == M_NATIVE) wlr_seat_touch_notify_up(pt->seat, e->time_msec, id);
	else if (mode == M_POINTER) {
		pt->host->pointer_button(pt->server, e->time_msec, BTN_LEFT, false);
		pt->host->pointer_leave(pt->server);         /* a lifted finger points at nothing */
	}
}

static void on_touch_cancel(struct wl_listener *l, void *data)
{
	struct pentouch *pt = wl_container_of(l, pt, touch_cancel);
	struct wlr_touch_cancel_event *e = data;
	struct finger *f = finger_find(pt, e->touch, e->touch_id);
	if (!f) return;
	finger_cancel(pt, f);
	finger_free(pt, f);
}

static void on_touch_frame(struct wl_listener *l, void *data)
{
	(void)data;
	struct pentouch *pt = wl_container_of(l, pt, touch_frame);
	wlr_seat_touch_notify_frame(pt->seat);
}

/* ── pens ── */

static void pen_leave_native(struct pen *p)
{
	if (p->v2 && p->v2->focused_surface) {
		wlr_tablet_v2_tablet_tool_notify_proximity_out(p->v2);
		p->pt->host->cursor_arrow(p->pt->server);
	}
}

/* The protocol object keeps its own list of what is down and tells the next program that gets the pen: it hears of
 * every release, whoever had the press. */
static void pen_v2_release(struct pen *p, uint32_t button)
{
	for (size_t i = 0; p->v2 && i < p->v2->num_buttons; i++) {
		if (p->v2->pressed_buttons[i] != button) continue;
		wlr_tablet_v2_tablet_tool_notify_button(p->v2, button, ZWP_TABLET_PAD_V2_BUTTON_STATE_RELEASED);
		return;
	}
}

/* The pen is at the cursor's place: whoever is there, or whoever has its press, hears of it. */
static void pen_update(struct pen *p, uint32_t time)
{
	struct pentouch *pt = p->pt;
	const struct pentouch_host *h = pt->host;
	if (p->mode == M_DEAD || !p->device) return;
	double sx, sy;
	if (p->held > 0) {
		if (p->mode == M_POINTER) h->pointer_move(pt->server, time);
		else if (p->v2 && p->v2->focused_surface) {
			local_point(pt, p->v2->focused_surface, pt->cursor->x, pt->cursor->y, &p->ox, &p->oy, &sx, &sy);
			wlr_tablet_v2_tablet_tool_notify_motion(p->v2, sx, sy);
		}
		return;
	}
	struct wlr_surface *surface = h->surface_at(pt->server, pt->cursor->x, pt->cursor->y, &sx, &sy);
	if (surface && p->v2 && p->device->tablet && wlr_surface_accepts_tablet_v2(surface, p->device->tablet)) {
		if (p->mode != M_NATIVE || p->v2->focused_surface != surface) {
			h->pointer_leave(pt->server);
			h->cursor_arrow(pt->server);         /* until the program says otherwise */
			wlr_tablet_v2_tablet_tool_notify_proximity_in(p->v2, p->device->tablet, surface);
		}
		p->mode = M_NATIVE;
		p->ox = pt->cursor->x - sx;
		p->oy = pt->cursor->y - sy;
		wlr_tablet_v2_tablet_tool_notify_motion(p->v2, sx, sy);
		return;
	}
	pen_leave_native(p);
	p->mode = M_POINTER;
	h->pointer_move(pt->server, time);
}

static uint32_t mouse_button(uint32_t button)
{
	switch (button) {
	case BTN_TOUCH: return BTN_LEFT;
	case BTN_STYLUS: return BTN_RIGHT;
	case BTN_STYLUS2: return BTN_MIDDLE;
	case BTN_STYLUS3: return BTN_SIDE;
	default: return button;                      /* a tablet's mouse has a mouse's buttons */
	}
}

/* The tip (BTN_TOUCH) or a button goes down or up. */
static void pen_press(struct pen *p, uint32_t time, uint32_t button, bool down)
{
	struct pentouch *pt = p->pt;
	const struct pentouch_host *h = pt->host;
	h->activity(pt->server);
	if (down) {
		if (p->held == 0) {
			pen_update(p, time);                 /* the window under a still pen may have changed */
			bool taken = h->takes_press(pt->server, pt->cursor->x, pt->cursor->y);
			if (p->mode == M_NATIVE && !taken) h->press(pt->server, pt->cursor->x, pt->cursor->y);
			else if (pt->owner) { pen_leave_native(p); p->mode = M_DEAD; }
			else {
				if (p->mode == M_NATIVE) { pen_leave_native(p); h->pointer_move(pt->server, time); }
				p->mode = M_POINTER;
				pt->owner = p;
			}
			p->down_x = pt->cursor->x;
			p->down_y = pt->cursor->y;
		}
		p->held++;
		if (p->mode == M_NATIVE) {
			if (button == BTN_TOUCH) wlr_tablet_v2_tablet_tool_notify_down(p->v2);
			else wlr_tablet_v2_tablet_tool_notify_button(p->v2, button, ZWP_TABLET_PAD_V2_BUTTON_STATE_PRESSED);
		} else if (p->mode == M_POINTER && p->n_pressed < MAX_HELD) {
			p->pressed[p->n_pressed++] = mouse_button(button);
			h->pointer_button(pt->server, time, mouse_button(button), true);
		}
		return;
	}
	if (p->held == 0) return;
	p->held--;
	if (button != BTN_TOUCH) pen_v2_release(p, button);
	else if (p->v2) wlr_tablet_v2_tablet_tool_notify_up(p->v2);
	for (int i = 0; i < p->n_pressed; i++) {
		if (p->pressed[i] != mouse_button(button)) continue;
		p->pressed[i] = p->pressed[--p->n_pressed];
		h->pointer_button(pt->server, time, mouse_button(button), false);
		break;
	}
	if (p->held > 0) return;
	if (pt->owner == p) pt->owner = NULL;
	if (p->mode == M_DEAD) p->mode = M_NONE;
	pen_update(p, time);
}

static void pen_cancel(struct pen *p)
{
	struct pentouch *pt = p->pt;
	pen_leave_native(p);
	while (p->n_pressed > 0) pt->host->pointer_cancel(pt->server, p->pressed[--p->n_pressed]);
	if (pt->owner == p) pt->owner = NULL;
	p->mode = p->held > 0 ? M_DEAD : M_NONE;
}

/* The pen left the tablet, or the tablet itself went. */
static void pen_away(struct pen *p)
{
	pen_cancel(p);
	if (p->v2) {
		wlr_tablet_v2_tablet_tool_notify_up(p->v2);
		while (p->v2->num_buttons > 0) pen_v2_release(p, p->v2->pressed_buttons[0]);
	}
	p->held = 0;
	p->mode = M_NONE;
	p->device = NULL;
}

static void pen_destroy(struct pen *p)
{
	pen_away(p);
	wl_list_remove(&p->link);
	wl_list_remove(&p->destroy.link);
	wl_list_remove(&p->set_cursor.link);
	p->tool->data = NULL;
	free(p);
}

static void on_pen_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct pen *p = wl_container_of(l, p, destroy);
	pen_destroy(p);
}

static void on_pen_cursor(struct wl_listener *l, void *data)
{
	struct pen *p = wl_container_of(l, p, set_cursor);
	struct wlr_tablet_v2_event_cursor *e = data;
	if (!p->v2->focused_surface || wl_resource_get_client(p->v2->focused_surface->resource) != e->seat_client->client) return;
	p->pt->host->cursor_client(p->pt->server);
	wlr_cursor_set_surface(p->pt->cursor, e->surface, e->hotspot_x, e->hotspot_y);
}

static struct pen *pen_get(struct pentouch *pt, struct wlr_tablet_tool *tool, struct wlr_tablet *tablet)
{
	struct pen *p = tool->data;
	if (!p) {
		p = calloc(1, sizeof *p);
		if (!p) return NULL;
		p->pt = pt;
		p->tool = tool;
		tool->data = p;
		/* ours before the protocol object's own: it is freed when the tool goes, and is still needed then */
		p->destroy.notify = on_pen_destroy;
		wl_signal_add(&tool->events.destroy, &p->destroy);
		p->v2 = wlr_tablet_tool_create(pt->manager, pt->seat, tool);
		p->set_cursor.notify = on_pen_cursor;
		if (p->v2) wl_signal_add(&p->v2->events.set_cursor, &p->set_cursor);
		else wl_list_init(&p->set_cursor.link);
		wl_list_insert(&pt->pens, &p->link);
	}
	struct device *d;
	wl_list_for_each(d, &pt->devices, link) if (d->dev == &tablet->base) p->device = d;
	return p;
}

static void on_proximity(struct wl_listener *l, void *data)
{
	struct pentouch *pt = wl_container_of(l, pt, proximity);
	struct wlr_tablet_tool_proximity_event *e = data;
	pt->host->activity(pt->server);
	struct pen *p = pen_get(pt, e->tool, e->tablet);
	if (!p) return;
	if (e->state == WLR_TABLET_TOOL_PROXIMITY_OUT) pen_away(p);
	/* coming near: the axis event that follows says where */
}

static void on_axis(struct wl_listener *l, void *data)
{
	struct pentouch *pt = wl_container_of(l, pt, axis);
	struct wlr_tablet_tool_axis_event *e = data;
	pt->host->activity(pt->server);
	struct pen *p = pen_get(pt, e->tool, e->tablet);
	if (!p) return;
	uint32_t a = e->updated_axes;
	if (a & (WLR_TABLET_TOOL_AXIS_X | WLR_TABLET_TOOL_AXIS_Y)) {
		if (p->tool->type == WLR_TABLET_TOOL_TYPE_MOUSE || p->tool->type == WLR_TABLET_TOOL_TYPE_LENS)
			wlr_cursor_move(pt->cursor, &e->tablet->base, e->dx, e->dy);
		else
			wlr_cursor_warp_absolute(pt->cursor, &e->tablet->base, a & WLR_TABLET_TOOL_AXIS_X ? e->x : NAN,
				a & WLR_TABLET_TOOL_AXIS_Y ? e->y : NAN);
		pen_update(p, e->time_msec);
	}
	if (a & WLR_TABLET_TOOL_AXIS_TILT_X) p->tilt_x = e->tilt_x;
	if (a & WLR_TABLET_TOOL_AXIS_TILT_Y) p->tilt_y = e->tilt_y;
	if (p->mode == M_POINTER && (a & WLR_TABLET_TOOL_AXIS_WHEEL)) pt->host->pointer_wheel(pt->server, e->time_msec, e->wheel_delta);
	if (p->mode != M_NATIVE) return;
	if (a & WLR_TABLET_TOOL_AXIS_PRESSURE) wlr_tablet_v2_tablet_tool_notify_pressure(p->v2, e->pressure);
	if (a & WLR_TABLET_TOOL_AXIS_DISTANCE) wlr_tablet_v2_tablet_tool_notify_distance(p->v2, e->distance);
	if (a & (WLR_TABLET_TOOL_AXIS_TILT_X | WLR_TABLET_TOOL_AXIS_TILT_Y))
		wlr_tablet_v2_tablet_tool_notify_tilt(p->v2, p->tilt_x, p->tilt_y);
	if (a & WLR_TABLET_TOOL_AXIS_ROTATION) wlr_tablet_v2_tablet_tool_notify_rotation(p->v2, e->rotation);
	if (a & WLR_TABLET_TOOL_AXIS_SLIDER) wlr_tablet_v2_tablet_tool_notify_slider(p->v2, e->slider);
	if (a & WLR_TABLET_TOOL_AXIS_WHEEL)
		wlr_tablet_v2_tablet_tool_notify_wheel(p->v2, e->wheel_delta, (int32_t)lround(e->wheel_delta / 15));
}

static void on_tip(struct wl_listener *l, void *data)
{
	struct pentouch *pt = wl_container_of(l, pt, tip);
	struct wlr_tablet_tool_tip_event *e = data;
	struct pen *p = pen_get(pt, e->tool, e->tablet);
	if (p) pen_press(p, e->time_msec, BTN_TOUCH, e->state == WLR_TABLET_TOOL_TIP_DOWN);
}

static void on_button(struct wl_listener *l, void *data)
{
	struct pentouch *pt = wl_container_of(l, pt, button);
	struct wlr_tablet_tool_button_event *e = data;
	struct pen *p = pen_get(pt, e->tool, e->tablet);
	if (p) pen_press(p, e->time_msec, e->button, e->state == WLR_BUTTON_PRESSED);
}

/* ── a tablet's own buttons, ring and strips ── */

/* A pad doesn't say which tablet it's on. Both are named after the model ("Wacom Intuos Pro M Pen", "… Pad"): the
 * tablet whose name agrees with the pad's the longest. */
static struct device *pad_tablet(struct device *pad)
{
	struct device *d, *best = NULL;
	size_t most = 0;
	const char *name = pad->dev->name ? pad->dev->name : "";
	wl_list_for_each(d, &pad->pt->devices, link) {
		if (!d->tablet) continue;
		const char *n = d->dev->name ? d->dev->name : "";
		size_t i = 0;
		while (n[i] && n[i] == name[i]) i++;
		if (!best || i > most) { best = d; most = i; }
	}
	return best;
}

static void pad_focus(struct device *pad, struct wlr_surface *surface)
{
	if (pad->pad_focus == surface) return;
	if (pad->pad_focus) wlr_tablet_v2_tablet_pad_notify_leave(pad->pad, pad->pad_focus);
	pad->pad_focus = NULL;
	struct device *t = surface ? pad_tablet(pad) : NULL;
	if (t && wlr_tablet_v2_tablet_pad_notify_enter(pad->pad, t->tablet, surface)) pad->pad_focus = surface;
}

static void on_keyboard_focus(struct wl_listener *l, void *data)
{
	struct pentouch *pt = wl_container_of(l, pt, keyboard_focus);
	struct wlr_seat_keyboard_focus_change_event *e = data;
	struct device *d;
	wl_list_for_each(d, &pt->devices, link) if (d->pad) pad_focus(d, e->new_surface);
}

static void on_pad_button(struct wl_listener *l, void *data)
{
	struct device *d = wl_container_of(l, d, pad_button);
	struct wlr_tablet_pad_button_event *e = data;
	d->pt->host->activity(d->pt->server);
	/* a program may take up tablets only after it got the keyboard */
	if (!d->pad_focus) pad_focus(d, d->pt->seat->keyboard_state.focused_surface);
	if (!d->pad_focus) return;
	if (e->group < d->pad->group_count) wlr_tablet_v2_tablet_pad_notify_mode(d->pad, e->group, e->mode, e->time_msec);
	wlr_tablet_v2_tablet_pad_notify_button(d->pad, e->button, e->time_msec, e->state == WLR_BUTTON_PRESSED
		? ZWP_TABLET_PAD_V2_BUTTON_STATE_PRESSED : ZWP_TABLET_PAD_V2_BUTTON_STATE_RELEASED);
}

static void on_pad_ring(struct wl_listener *l, void *data)
{
	struct device *d = wl_container_of(l, d, pad_ring);
	struct wlr_tablet_pad_ring_event *e = data;
	d->pt->host->activity(d->pt->server);
	if (d->pad_focus) wlr_tablet_v2_tablet_pad_notify_ring(d->pad, e->ring, e->position,
		e->source == WLR_TABLET_PAD_RING_SOURCE_FINGER, e->time_msec);
}

static void on_pad_strip(struct wl_listener *l, void *data)
{
	struct device *d = wl_container_of(l, d, pad_strip);
	struct wlr_tablet_pad_strip_event *e = data;
	d->pt->host->activity(d->pt->server);
	if (d->pad_focus) wlr_tablet_v2_tablet_pad_notify_strip(d->pad, e->strip, e->position,
		e->source == WLR_TABLET_PAD_STRIP_SOURCE_FINGER, e->time_msec);
}

/* ── devices ── */

static void device_remove(struct device *d)
{
	struct pentouch *pt = d->pt;
	struct finger *f, *tmp;
	wl_list_for_each_safe(f, tmp, &pt->fingers, link)
		if (&f->touch->base == d->dev) { finger_cancel(pt, f); finger_free(pt, f); }
	struct pen *p;
	wl_list_for_each(p, &pt->pens, link) if (p->device == d) pen_away(p);
	if (d->pad) {
		wl_list_remove(&d->pad_button.link);
		wl_list_remove(&d->pad_ring.link);
		wl_list_remove(&d->pad_strip.link);
	}
	wl_list_remove(&d->link);
	wl_list_remove(&d->destroy.link);
	free(d);
}

static void on_device_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct device *d = wl_container_of(l, d, destroy);
	struct pentouch *pt = d->pt;
	device_remove(d);
	pt->host->capabilities(pt->server);
}

void pentouch_add(struct pentouch *pt, struct wlr_input_device *dev)
{
	struct device *d = calloc(1, sizeof *d);
	if (!d) return;
	d->pt = pt;
	d->dev = dev;
	d->destroy.notify = on_device_destroy;            /* before the protocol objects' own, as for pens */
	wl_signal_add(&dev->events.destroy, &d->destroy);
	wl_list_insert(&pt->devices, &d->link);
	if (dev->type == WLR_INPUT_DEVICE_TABLET_PAD) {
		d->pad = wlr_tablet_pad_create(pt->manager, pt->seat, dev);
		if (d->pad) {
			struct wlr_tablet_pad *pad = wlr_tablet_pad_from_input_device(dev);
			d->pad_button.notify = on_pad_button;
			wl_signal_add(&pad->events.button, &d->pad_button);
			d->pad_ring.notify = on_pad_ring;
			wl_signal_add(&pad->events.ring, &d->pad_ring);
			d->pad_strip.notify = on_pad_strip;
			wl_signal_add(&pad->events.strip, &d->pad_strip);
			pad_focus(d, pt->seat->keyboard_state.focused_surface);
		}
	} else {
		if (dev->type == WLR_INPUT_DEVICE_TABLET) d->tablet = wlr_tablet_create(pt->manager, pt->seat, dev);
		wlr_cursor_attach_input_device(pt->cursor, dev);
		map_device(d);
		/* a pad that came before its tablet had nothing to be on */
		struct device *o;
		wl_list_for_each(o, &pt->devices, link)
			if (d->tablet && o->pad && !o->pad_focus) pad_focus(o, pt->seat->keyboard_state.focused_surface);
	}
	wlr_log(WLR_INFO, "%s: %s", dev->type == WLR_INPUT_DEVICE_TOUCH ? "touchscreen"
		: dev->type == WLR_INPUT_DEVICE_TABLET ? "pen tablet" : "tablet buttons", dev->name ? dev->name : "?");
}

bool pentouch_has_touch(struct pentouch *pt)
{
	struct device *d;
	wl_list_for_each(d, &pt->devices, link) if (d->dev->type == WLR_INPUT_DEVICE_TOUCH) return true;
	return false;
}

/* ── for the compositor ── */

void pentouch_cancel(struct pentouch *pt)
{
	struct finger *f;
	wl_list_for_each(f, &pt->fingers, link) finger_cancel(pt, f);
	if (wlr_seat_touch_has_grab(pt->seat)) wlr_seat_touch_end_grab(pt->seat);
	struct pen *p;
	wl_list_for_each(p, &pt->pens, link) pen_cancel(p);
}

static bool pen_serial(const struct pen *p, uint32_t serial)
{
	if (serial == 0 || p->v2->down_serial == serial) return true;
	for (size_t i = 0; i < p->v2->num_buttons; i++) if (p->v2->pressed_serials[i] == serial) return true;
	return false;
}

bool pentouch_take_over(struct pentouch *pt, struct wl_client *client, uint32_t serial, double *x, double *y)
{
	if (pt->owner) return false;
	struct finger *f;
	wl_list_for_each(f, &pt->fingers, link) {
		struct wlr_touch_point *point = f->mode == M_NATIVE ? wlr_seat_touch_get_point(pt->seat, f->id) : NULL;
		if (!point || point->client->client != client || (serial && f->serial != serial)) continue;
		touch_client_cancel(pt, point->client);
		f->mode = M_POINTER;
		pt->owner = f;
		*x = f->down_x;
		*y = f->down_y;
		wlr_cursor_warp_closest(pt->cursor, NULL, f->x, f->y);
		return true;
	}
	struct pen *p;
	wl_list_for_each(p, &pt->pens, link) {
		if (p->mode != M_NATIVE || !p->v2->is_down || !p->v2->focused_surface || !pen_serial(p, serial) ||
			wl_resource_get_client(p->v2->focused_surface->resource) != client) continue;
		pen_leave_native(p);
		p->mode = M_POINTER;
		p->pressed[0] = BTN_LEFT;
		p->n_pressed = 1;
		pt->owner = p;
		*x = p->down_x;
		*y = p->down_y;
		return true;
	}
	return false;
}

bool pentouch_shape_allowed(struct pentouch *pt, const struct wlr_cursor_shape_manager_v1_request_set_shape_event *e)
{
	struct pen *p;
	wl_list_for_each(p, &pt->pens, link)
		if (p->v2 && p->v2 == e->tablet_tool)
			return p->v2->focused_surface &&
				wl_resource_get_client(p->v2->focused_surface->resource) == e->seat_client->client;
	return false;
}

#define ON(signal, member, handler) do { pt->member.notify = handler; wl_signal_add(signal, &pt->member); } while (0)

struct pentouch *pentouch_create(struct wl_display *display, struct wlr_seat *seat, struct wlr_cursor *cursor,
	struct wlr_output_layout *layout, const struct pentouch_host *host, struct server *server)
{
	struct pentouch *pt = calloc(1, sizeof *pt);
	if (!pt) return NULL;
	pt->seat = seat;
	pt->cursor = cursor;
	pt->layout = layout;
	pt->host = host;
	pt->server = server;
	pt->loop = wl_display_get_event_loop(display);
	wl_list_init(&pt->devices);
	wl_list_init(&pt->pens);
	wl_list_init(&pt->fingers);
	pt->manager = wlr_tablet_v2_create(display);
	if (!pt->manager) { free(pt); return NULL; }
	ON(&cursor->events.touch_down, touch_down, on_touch_down);
	ON(&cursor->events.touch_up, touch_up, on_touch_up);
	ON(&cursor->events.touch_motion, touch_motion, on_touch_motion);
	ON(&cursor->events.touch_cancel, touch_cancel, on_touch_cancel);
	ON(&cursor->events.touch_frame, touch_frame, on_touch_frame);
	ON(&cursor->events.tablet_tool_axis, axis, on_axis);
	ON(&cursor->events.tablet_tool_proximity, proximity, on_proximity);
	ON(&cursor->events.tablet_tool_tip, tip, on_tip);
	ON(&cursor->events.tablet_tool_button, button, on_button);
	ON(&seat->keyboard_state.events.focus_change, keyboard_focus, on_keyboard_focus);
	return pt;
}

void pentouch_destroy(struct pentouch *pt)
{
	if (!pt) return;
	pentouch_cancel(pt);
	struct pen *p, *next_pen;
	wl_list_for_each_safe(p, next_pen, &pt->pens, link) pen_destroy(p);
	struct device *d, *next;
	wl_list_for_each_safe(d, next, &pt->devices, link) device_remove(d);
	struct finger *f, *next_finger;
	wl_list_for_each_safe(f, next_finger, &pt->fingers, link) finger_free(pt, f);
	struct wl_listener *all[] = { &pt->touch_down, &pt->touch_up, &pt->touch_motion, &pt->touch_cancel, &pt->touch_frame,
		&pt->axis, &pt->proximity, &pt->tip, &pt->button, &pt->keyboard_focus };
	for (size_t i = 0; i < sizeof all / sizeof all[0]; i++) wl_list_remove(&all[i]->link);
	free(pt);
}
