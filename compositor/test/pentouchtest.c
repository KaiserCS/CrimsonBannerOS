/*
 * pentouchtest — pen tablets and touchscreens in redstar-comp, with the simulated ones (../simulated-input.c):
 *   • a program that only knows a mouse: a finger and a pen are its pointer, and the pen's button its right button;
 *   • one that knows them: each finger where it is, the pen's pressure, tilt, eraser and buttons, the tablet's buttons;
 *   • a press stays with the window it started on; title bars, a window's own title bar and drag-and-drop work;
 *   • tablet mode: windows fill the screen and go back, a finger swept in from an edge is the shell's and one that
 *     only taps, scrolls or rests there is the window's, and the computer's fold switch is told to the shell;
 *   • locking and unplugging end a press without a click, and nothing reaches a window behind the lock.
 * Run by run-tests.sh.
 */
#define _GNU_SOURCE
#include <linux/input-event-codes.h>
#include <math.h>
#include <poll.h>
#include <stdbool.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include "tablet-v2-client-protocol.h"
#include "xdg-decoration-unstable-v1-client-protocol.h"
#include "xdg-shell-client-protocol.h"

enum { SW = 1280, SH = 720, W = 400, H = 300 };

static struct wl_display *dpy;
static struct wl_compositor *compositor;
static struct wl_shm *shm;
static struct wl_seat *seat;
static struct xdg_wm_base *wm;
static struct zxdg_decoration_manager_v1 *decorations;
static struct wl_data_device_manager *data_manager;
static struct zwp_tablet_manager_v2 *tablets;
static uint32_t capabilities;
static int ipc = -1, passed, failed;
static char ipcbuf[65536];
static size_t ipclen;

static void check(bool ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (ok) passed++; else failed++;
	fflush(stdout);
}

static bool near(double a, double b) { return fabs(a - b) < 1.5; }

/* ── what the pointer, the fingers and the pen told us ── */

static struct { struct wl_surface *over; double x, y; uint32_t button; int presses, releases; } ptr;
static void ptr_enter(void *d, struct wl_pointer *p, uint32_t serial, struct wl_surface *s, wl_fixed_t x, wl_fixed_t y)
{
	(void)d; (void)p; (void)serial;
	ptr.over = s; ptr.x = wl_fixed_to_double(x); ptr.y = wl_fixed_to_double(y);
}
static void ptr_leave(void *d, struct wl_pointer *p, uint32_t serial, struct wl_surface *s) { (void)d; (void)p; (void)serial; (void)s; ptr.over = NULL; }
static void ptr_motion(void *d, struct wl_pointer *p, uint32_t t, wl_fixed_t x, wl_fixed_t y)
{
	(void)d; (void)p; (void)t;
	ptr.x = wl_fixed_to_double(x); ptr.y = wl_fixed_to_double(y);
}
static void ptr_button(void *d, struct wl_pointer *p, uint32_t serial, uint32_t t, uint32_t b, uint32_t state)
{
	(void)d; (void)p; (void)serial; (void)t;
	if (state) { ptr.button = b; ptr.presses++; } else ptr.releases++;
}
static void ptr_axis(void *d, struct wl_pointer *p, uint32_t t, uint32_t a, wl_fixed_t v) { (void)d; (void)p; (void)t; (void)a; (void)v; }
static const struct wl_pointer_listener ptr_listener = { .enter = ptr_enter, .leave = ptr_leave, .motion = ptr_motion, .button = ptr_button, .axis = ptr_axis };

static struct { bool down[4]; struct wl_surface *on[4]; double x[4], y[4]; uint32_t serial; int downs, ups, cancels, frames; } fing;
static void t_down(void *d, struct wl_touch *t, uint32_t serial, uint32_t time, struct wl_surface *s, int32_t id, wl_fixed_t x, wl_fixed_t y)
{
	(void)d; (void)t; (void)time;
	fing.down[id & 3] = true; fing.on[id & 3] = s; fing.serial = serial; fing.downs++;
	fing.x[id & 3] = wl_fixed_to_double(x); fing.y[id & 3] = wl_fixed_to_double(y);
}
static void t_up(void *d, struct wl_touch *t, uint32_t serial, uint32_t time, int32_t id) { (void)d; (void)t; (void)serial; (void)time; fing.down[id & 3] = false; fing.ups++; }
static void t_motion(void *d, struct wl_touch *t, uint32_t time, int32_t id, wl_fixed_t x, wl_fixed_t y)
{
	(void)d; (void)t; (void)time;
	fing.x[id & 3] = wl_fixed_to_double(x); fing.y[id & 3] = wl_fixed_to_double(y);
}
static void t_frame(void *d, struct wl_touch *t) { (void)d; (void)t; fing.frames++; }
static void t_cancel(void *d, struct wl_touch *t) { (void)d; (void)t; fing.cancels++; memset(fing.down, 0, sizeof fing.down); }
static const struct wl_touch_listener touch_listener = { .down = t_down, .up = t_up, .motion = t_motion, .frame = t_frame, .cancel = t_cancel };

static struct {
	struct wl_surface *on;
	uint32_t type, button, serial;
	double x, y, pressure, tx, ty;
	bool down, pressed;
	int downs, ups, outs;
} pen;
struct tool { uint32_t type; };
static void tool_type(void *d, struct zwp_tablet_tool_v2 *t, uint32_t type) { (void)t; ((struct tool *)d)->type = type; }
static void tool_serial(void *d, struct zwp_tablet_tool_v2 *t, uint32_t h, uint32_t l) { (void)d; (void)t; (void)h; (void)l; }
static void tool_capability(void *d, struct zwp_tablet_tool_v2 *t, uint32_t c) { (void)d; (void)t; (void)c; }
static void tool_nothing(void *d, struct zwp_tablet_tool_v2 *t) { (void)d; (void)t; }
static void tool_in(void *d, struct zwp_tablet_tool_v2 *t, uint32_t serial, struct zwp_tablet_v2 *tab, struct wl_surface *s)
{
	(void)t; (void)serial; (void)tab;
	pen.on = s; pen.type = ((struct tool *)d)->type;
}
static void tool_out(void *d, struct zwp_tablet_tool_v2 *t) { (void)d; (void)t; pen.on = NULL; pen.outs++; }
static void tool_down(void *d, struct zwp_tablet_tool_v2 *t, uint32_t serial) { (void)d; (void)t; pen.serial = serial; pen.down = true; pen.downs++; }
static void tool_up(void *d, struct zwp_tablet_tool_v2 *t) { (void)d; (void)t; pen.down = false; pen.ups++; }
static void tool_motion(void *d, struct zwp_tablet_tool_v2 *t, wl_fixed_t x, wl_fixed_t y) { (void)d; (void)t; pen.x = wl_fixed_to_double(x); pen.y = wl_fixed_to_double(y); }
static void tool_pressure(void *d, struct zwp_tablet_tool_v2 *t, uint32_t p) { (void)d; (void)t; pen.pressure = p / 65535.0; }
static void tool_distance(void *d, struct zwp_tablet_tool_v2 *t, uint32_t p) { (void)d; (void)t; (void)p; }
static void tool_tilt(void *d, struct zwp_tablet_tool_v2 *t, wl_fixed_t x, wl_fixed_t y) { (void)d; (void)t; pen.tx = wl_fixed_to_double(x); pen.ty = wl_fixed_to_double(y); }
static void tool_rotation(void *d, struct zwp_tablet_tool_v2 *t, wl_fixed_t r) { (void)d; (void)t; (void)r; }
static void tool_slider(void *d, struct zwp_tablet_tool_v2 *t, int32_t p) { (void)d; (void)t; (void)p; }
static void tool_wheel(void *d, struct zwp_tablet_tool_v2 *t, wl_fixed_t deg, int32_t clicks) { (void)d; (void)t; (void)deg; (void)clicks; }
static void tool_button(void *d, struct zwp_tablet_tool_v2 *t, uint32_t serial, uint32_t b, uint32_t state) { (void)d; (void)t; (void)serial; pen.button = b; pen.pressed = state; }
static void tool_frame(void *d, struct zwp_tablet_tool_v2 *t, uint32_t time) { (void)d; (void)t; (void)time; }
static const struct zwp_tablet_tool_v2_listener tool_listener = { tool_type, tool_serial, tool_serial, tool_capability, tool_nothing,
	tool_nothing, tool_in, tool_out, tool_down, tool_up, tool_motion, tool_pressure, tool_distance, tool_tilt, tool_rotation,
	tool_slider, tool_wheel, tool_button, tool_frame };

static struct { struct wl_surface *on; int buttons, presses; } pad;
static void pad_group(void *d, struct zwp_tablet_pad_v2 *p, struct zwp_tablet_pad_group_v2 *g) { (void)d; (void)p; (void)g; }
static void pad_path(void *d, struct zwp_tablet_pad_v2 *p, const char *path) { (void)d; (void)p; (void)path; }
static void pad_buttons(void *d, struct zwp_tablet_pad_v2 *p, uint32_t n) { (void)d; (void)p; pad.buttons = (int)n; }
static void pad_nothing(void *d, struct zwp_tablet_pad_v2 *p) { (void)d; (void)p; }
static void pad_button(void *d, struct zwp_tablet_pad_v2 *p, uint32_t t, uint32_t b, uint32_t state) { (void)d; (void)p; (void)t; (void)b; if (state) pad.presses++; }
static void pad_enter(void *d, struct zwp_tablet_pad_v2 *p, uint32_t serial, struct zwp_tablet_v2 *t, struct wl_surface *s) { (void)d; (void)p; (void)serial; (void)t; pad.on = s; }
static void pad_leave(void *d, struct zwp_tablet_pad_v2 *p, uint32_t serial, struct wl_surface *s) { (void)d; (void)p; (void)serial; (void)s; pad.on = NULL; }
static const struct zwp_tablet_pad_v2_listener pad_listener = { pad_group, pad_path, pad_buttons, pad_nothing, pad_button, pad_enter, pad_leave, pad_nothing };

static void seat_tablet(void *d, struct zwp_tablet_seat_v2 *s, struct zwp_tablet_v2 *t) { (void)d; (void)s; (void)t; }
static void seat_tool(void *d, struct zwp_tablet_seat_v2 *s, struct zwp_tablet_tool_v2 *t) { (void)d; (void)s; zwp_tablet_tool_v2_add_listener(t, &tool_listener, calloc(1, sizeof(struct tool))); }
static void seat_pad(void *d, struct zwp_tablet_seat_v2 *s, struct zwp_tablet_pad_v2 *p) { (void)d; (void)s; zwp_tablet_pad_v2_add_listener(p, &pad_listener, NULL); }
static const struct zwp_tablet_seat_v2_listener tablet_seat_listener = { seat_tablet, seat_tool, seat_pad };

/* drag-and-drop */
static struct { bool entered, dropped, cancelled; } dnd;
static struct wl_data_offer *offer;
static void offer_type(void *d, struct wl_data_offer *o, const char *m) { (void)d; (void)o; (void)m; }
static void offer_actions(void *d, struct wl_data_offer *o, uint32_t a) { (void)d; (void)o; (void)a; }
static const struct wl_data_offer_listener offer_listener = { offer_type, offer_actions, offer_actions };
static void dev_offer(void *d, struct wl_data_device *v, struct wl_data_offer *o) { (void)d; (void)v; offer = o; wl_data_offer_add_listener(o, &offer_listener, NULL); }
static void dev_enter(void *d, struct wl_data_device *v, uint32_t serial, struct wl_surface *s, wl_fixed_t x, wl_fixed_t y, struct wl_data_offer *o)
{
	(void)d; (void)v; (void)s; (void)x; (void)y;
	dnd.entered = true;
	if (!o) return;
	wl_data_offer_accept(o, serial, "text/plain");
	wl_data_offer_set_actions(o, WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY, WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY);
}
static void dev_leave(void *d, struct wl_data_device *v) { (void)d; (void)v; }
static void dev_motion(void *d, struct wl_data_device *v, uint32_t t, wl_fixed_t x, wl_fixed_t y) { (void)d; (void)v; (void)t; (void)x; (void)y; }
static void dev_drop(void *d, struct wl_data_device *v) { (void)d; (void)v; dnd.dropped = true; }
static void dev_selection(void *d, struct wl_data_device *v, struct wl_data_offer *o) { (void)d; (void)v; (void)o; }
static const struct wl_data_device_listener device_listener = { dev_offer, dev_enter, dev_leave, dev_motion, dev_drop, dev_selection };
static void src_target(void *d, struct wl_data_source *s, const char *m) { (void)d; (void)s; (void)m; }
static void src_send(void *d, struct wl_data_source *s, const char *m, int32_t fd) { (void)d; (void)s; (void)m; close(fd); }
static void src_cancelled(void *d, struct wl_data_source *s) { (void)d; (void)s; dnd.cancelled = true; }
static void src_nothing(void *d, struct wl_data_source *s) { (void)d; (void)s; }
static void src_action(void *d, struct wl_data_source *s, uint32_t a) { (void)d; (void)s; (void)a; }
static const struct wl_data_source_listener source_listener = { src_target, src_send, src_cancelled, src_nothing, src_nothing, src_action };

/* ── the window ── */

static bool configured, maximized, closed;
static int conf_w, conf_h;
static void ping(void *d, struct xdg_wm_base *b, uint32_t serial) { (void)d; xdg_wm_base_pong(b, serial); }
static const struct xdg_wm_base_listener wm_listener = { ping };
static void surf_configure(void *d, struct xdg_surface *s, uint32_t serial) { (void)d; xdg_surface_ack_configure(s, serial); configured = true; }
static const struct xdg_surface_listener surf_listener = { surf_configure };
static void top_configure(void *d, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *states)
{
	(void)d; (void)t;
	conf_w = w; conf_h = h;
	maximized = false;
	uint32_t *st;
	wl_array_for_each(st, states) if (*st == XDG_TOPLEVEL_STATE_MAXIMIZED) maximized = true;
}
static void top_close(void *d, struct xdg_toplevel *t) { (void)d; (void)t; closed = true; }
static const struct xdg_toplevel_listener top_listener = { .configure = top_configure, .close = top_close };

static void seat_caps(void *d, struct wl_seat *s, uint32_t c) { (void)d; (void)s; capabilities = c; }
static void seat_name(void *d, struct wl_seat *s, const char *n) { (void)d; (void)s; (void)n; }
static const struct wl_seat_listener seat_listener = { seat_caps, seat_name };

static void global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t v)
{
	(void)d; (void)v;
	if (!strcmp(iface, wl_compositor_interface.name)) compositor = wl_registry_bind(r, name, &wl_compositor_interface, 4);
	else if (!strcmp(iface, wl_shm_interface.name)) shm = wl_registry_bind(r, name, &wl_shm_interface, 1);
	else if (!strcmp(iface, wl_seat_interface.name)) { seat = wl_registry_bind(r, name, &wl_seat_interface, 3); wl_seat_add_listener(seat, &seat_listener, NULL); }
	else if (!strcmp(iface, xdg_wm_base_interface.name)) { wm = wl_registry_bind(r, name, &xdg_wm_base_interface, 1); xdg_wm_base_add_listener(wm, &wm_listener, NULL); }
	else if (!strcmp(iface, zxdg_decoration_manager_v1_interface.name)) decorations = wl_registry_bind(r, name, &zxdg_decoration_manager_v1_interface, 1);
	else if (!strcmp(iface, wl_data_device_manager_interface.name)) data_manager = wl_registry_bind(r, name, &wl_data_device_manager_interface, 3);
	else if (!strcmp(iface, zwp_tablet_manager_v2_interface.name)) tablets = wl_registry_bind(r, name, &zwp_tablet_manager_v2_interface, 1);
}
static void global_remove(void *d, struct wl_registry *r, uint32_t n) { (void)d; (void)r; (void)n; }
static const struct wl_registry_listener reg_listener = { global, global_remove };

static struct wl_buffer *make_buffer(void)
{
	int size = W * H * 4, fd = memfd_create("pentouchtest", MFD_CLOEXEC);
	if (fd < 0 || ftruncate(fd, size) < 0) return NULL;
	struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, size);
	struct wl_buffer *b = wl_shm_pool_create_buffer(pool, 0, W, H, W * 4, WL_SHM_FORMAT_XRGB8888);
	wl_shm_pool_destroy(pool);
	close(fd);
	return b;
}

/* ── the shell's connection, which carries the simulated devices ── */

static double now_ms(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec * 1000.0 + t.tv_nsec / 1e6;
}

static char hardware[64], swept[64];         /* the last tablet-hardware line, and the edge key since it was cleared */

static bool wait_line(const char *want, int ms)
{
	double end = now_ms() + ms;
	wl_display_flush(dpy);
	for (;;) {
		char *nl;
		while ((nl = memchr(ipcbuf, '\n', ipclen))) {
			*nl = 0;
			bool hit = strstr(ipcbuf, want) != NULL;
			if (strncmp(ipcbuf, "tablet-hardware\t", 16) == 0) snprintf(hardware, sizeof hardware, "%.60s", ipcbuf + 16);
			if (strncmp(ipcbuf, "key\tedge-", 9) == 0) snprintf(swept, sizeof swept, "%.60s", ipcbuf + 9);
			size_t used = (size_t)(nl - ipcbuf) + 1;
			memmove(ipcbuf, ipcbuf + used, ipclen - used);
			ipclen -= used;
			if (hit) return true;
		}
		if (now_ms() >= end) return false;
		struct pollfd p = { ipc, POLLIN, 0 };
		if (poll(&p, 1, 20) <= 0) continue;
		ssize_t n = read(ipc, ipcbuf + ipclen, sizeof ipcbuf - ipclen);
		if (n <= 0) return false;
		ipclen += (size_t)n;
	}
}

static void ipc_send(const char *line) { if (write(ipc, line, strlen(line)) < 0) perror("write"); }

/* Does it, and waits until the compositor has done it and we've heard all it had to say. */
__attribute__((format(printf, 1, 2))) static void sim(const char *fmt, ...)
{
	char line[256] = "test-input\t";
	va_list ap;
	va_start(ap, fmt);
	vsnprintf(line + strlen(line), sizeof line - strlen(line) - 1, fmt, ap);
	va_end(ap);
	printf("%s", getenv("PENTOUCH_VERBOSE") ? line : "");
	strcat(line, "\n");
	ipc_send(line);
	if (!wait_line("test-input-done", 2000)) check(false, line);
	wl_display_roundtrip(dpy);
	wl_display_roundtrip(dpy);
}
/* places on the screen, in pixels */
static void finger(const char *what, int id, double x, double y) { sim("touch %s %d %f %f", what, id, x / SW, y / SH); }
static void lift(int id) { sim("touch up %d", id); }
static void pen_move(double x, double y, double pressure) { sim("pen move %f %f %f 20 -10", x / SW, y / SH, pressure); }

static bool wait_for(const bool *flag, bool value)
{
	double end = now_ms() + 2000;
	while (*flag != value && now_ms() < end) { wl_display_roundtrip(dpy); usleep(5000); }
	return *flag == value;
}

static void drag(struct wl_data_device *device, struct wl_surface *ws, uint32_t serial)
{
	memset(&dnd, 0, sizeof dnd);
	struct wl_data_source *src = wl_data_device_manager_create_data_source(data_manager);
	wl_data_source_add_listener(src, &source_listener, NULL);
	wl_data_source_offer(src, "text/plain");
	wl_data_source_set_actions(src, WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY);
	wl_data_device_start_drag(device, src, ws, NULL, serial);
	wl_display_roundtrip(dpy);
	wl_display_roundtrip(dpy);
}

/* a finger from one place to another, in steps, as a hand moves it */
static void sweep(double x0, double y0, double x1, double y1)
{
	swept[0] = 0;
	finger("down", 0, x0, y0);
	for (int i = 1; i <= 4; i++) finger("motion", 0, x0 + (x1 - x0) * i / 4, y0 + (y1 - y0) * i / 4);
	lift(0);
}

/* sends a line the compositor doesn't answer, and waits until it has done it */
static void tell(const char *line)
{
	ipc_send(line);
	sim("touch up 9");
}

static void tablet_mode(struct wl_surface *ws)
{
	check(strcmp(hardware, "1\t0\t0") == 0, "the shell is told of the touchscreen, and of no fold switch yet");
	sim("fold plug");
	sim("fold 1");
	check(strcmp(hardware, "1\t1\t1") == 0, "folded into a tablet: the shell is told");
	sim("fold 0");
	check(strcmp(hardware, "1\t1\t0") == 0, "…and unfolded");
	sim("fold 1");
	sim("fold unplug");
	check(strcmp(hardware, "1\t1\t0") == 0, "a switch that goes away leaves nothing folded");

	sweep(2, 300, 200, 300);
	check(!swept[0], "a finger from the edge is nobody's sweep outside tablet mode");
	check(!maximized, "…where windows have their own size");
	tell("tablet\ton\t1\tltb\n");
	check(wait_for(&maximized, true) && conf_w == SW && conf_h == SH - 48, "tablet mode: an open window fills the screen, under a taller title bar");

	int downs = fing.downs;
	sweep(2, 300, 200, 310);
	check(strcmp(swept, "left") == 0, "a finger swept in from the left is the shell's");
	sweep(600, 2, 600, 90);
	check(strcmp(swept, "top") == 0 && maximized, "…and from the top, over a title bar that would have moved");
	sweep(600, SH - 2, 610, SH - 90);
	check(strcmp(swept, "bottom") == 0, "…and from the bottom");
	check(fing.downs == downs, "…and no window hears of any of them");
	sweep(SW - 2, 300, SW - 90, 300);
	check(!swept[0], "an edge the shell didn't ask for is left alone");
	tell("tablet\ton\t1\tlrtb\n");
	sweep(SW - 2, 300, SW - 90, 300);
	check(strcmp(swept, "right") == 0 && maximized, "…until it does");
	sweep(40, 300, 200, 300);
	check(!swept[0] && fing.downs == downs + 1 && fing.on[0] == ws, "a finger from further in is the window's");

	downs = fing.downs;
	int ups = fing.ups;
	finger("down", 0, 3, 300);
	check(fing.downs == downs, "a finger at the edge is held back until it's known what it is");
	lift(0);
	check(fing.downs == downs + 1 && fing.ups == ups + 1 && near(fing.x[0], 3), "…a tap there is a tap");
	finger("down", 0, 3, 300);
	finger("motion", 0, 6, 340);
	check(fing.down[0] && near(fing.x[0], 6) && near(fing.y[0], 340 - 48), "…moving along the edge, it scrolls or drags there");
	lift(0);
	finger("down", 0, 3, 300);
	usleep(400000);
	wl_display_roundtrip(dpy);
	check(fing.down[0] && near(fing.x[0], 3), "…resting, it's a long press");
	lift(0);
	downs = fing.downs;
	finger("down", 0, 3, 300);
	finger("down", 1, 100, 300);
	check(fing.downs == downs + 2, "…and with a second finger, both are the window's");
	lift(0); lift(1);
	downs = fing.downs;
	swept[0] = 0;
	finger("down", 0, 3, 300);
	ipc_send("lock\n");
	wait_line("locked\t1", 2000);
	finger("motion", 0, 200, 300);
	lift(0);
	sweep(2, 300, 200, 300);
	check(!swept[0] && fing.downs == downs, "nothing is swept in over the lock screen");
	ipc_send("unlock\n");
	wait_line("locked\t0", 2000);

	tell("tablet\toff\n");
	check(wait_for(&maximized, false) && conf_w == W && conf_h == H, "tablet mode off: the window goes back to its own size");
	sweep(2, 300, 200, 300);
	check(!swept[0], "…and the edges are only edges");
}

int main(void)
{
	dpy = wl_display_connect(NULL);
	if (!dpy) { printf("FAIL could not connect to redstar-comp\n"); return 1; }
	wl_registry_add_listener(wl_display_get_registry(dpy), &reg_listener, NULL);
	wl_display_roundtrip(dpy);
	wl_display_roundtrip(dpy);
	check(tablets != NULL, "redstar-comp offers pen tablets (tablet-v2)");
	const char *path = getenv("REDSTAR_COMP_SOCKET");
	ipc = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
	struct sockaddr_un addr = { .sun_family = AF_UNIX };
	snprintf(addr.sun_path, sizeof addr.sun_path, "%s", path ? path : "");
	if (!tablets || !seat || !wm || !shm || !decorations || !data_manager || connect(ipc, (struct sockaddr *)&addr, sizeof addr) != 0) {
		printf("FAIL something the test needs is missing\n");
		return 1;
	}
	ipc_send("hello\n");

	check(!(capabilities & WL_SEAT_CAPABILITY_TOUCH), "no touchscreen: programs aren't told of one");
	sim("touch plug");
	check(capabilities & WL_SEAT_CAPABILITY_TOUCH, "a touchscreen plugged in is announced");
	sim("pen plug");

	struct wl_surface *ws = wl_compositor_create_surface(compositor);
	struct xdg_surface *wx = xdg_wm_base_get_xdg_surface(wm, ws);
	xdg_surface_add_listener(wx, &surf_listener, NULL);
	struct xdg_toplevel *wt = xdg_surface_get_toplevel(wx);
	xdg_toplevel_add_listener(wt, &top_listener, NULL);
	xdg_toplevel_set_app_id(wt, "comptest-pentouch");
	xdg_toplevel_set_title(wt, "Pen and touch");
	zxdg_toplevel_decoration_v1_set_mode(zxdg_decoration_manager_v1_get_toplevel_decoration(decorations, wt),
		ZXDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE);
	wl_surface_commit(ws);
	wait_for(&configured, true);
	wl_surface_attach(ws, make_buffer(), 0, 0);
	wl_surface_commit(ws);
	check(wait_line("comptest-pentouch", 2000), "the test window appears");
	struct wl_pointer *pointer = wl_seat_get_pointer(seat);
	wl_pointer_add_listener(pointer, &ptr_listener, NULL);
	wl_display_roundtrip(dpy);

	/* ── a program that only knows a mouse ── */
	finger("down", 0, SW / 2, SH / 2 + 20);
	double wx0 = SW / 2 - ptr.x, wy0 = SH / 2 + 20 - ptr.y;          /* where the window is */
	check(ptr.over == ws && ptr.presses == 1 && ptr.button == BTN_LEFT, "a finger is the mouse to a program that only knows one");
	finger("down", 1, wx0 + 10, wy0 + 10);
	check(ptr.presses == 1 && near(ptr.x, SW / 2 - wx0), "…and a second finger doesn't disturb it");
	finger("motion", 0, wx0 + 50, wy0 + 60);
	check(near(ptr.x, 50) && near(ptr.y, 60), "…it drags");
	lift(1);
	check(ptr.releases == 0, "…until that finger is lifted");
	lift(0);
	check(ptr.releases == 1 && !ptr.over, "…which lets go, and points at nothing");
	sim("pen in %f %f", (wx0 + 100) / SW, (wy0 + 100) / SH);
	check(ptr.over == ws && near(ptr.x, 100), "a pen held over it is the pointer");
	sim("pen tip 1");
	check(ptr.presses == 2 && ptr.button == BTN_LEFT, "…its tip the left button");
	sim("pen tip 0");
	sim("pen button %d 1", BTN_STYLUS);
	check(ptr.presses == 3 && ptr.button == BTN_RIGHT, "…and its button the right one");
	sim("pen button %d 0", BTN_STYLUS);
	check(ptr.releases == 3, "…both let go");
	sim("pen out");

	/* ── one that knows fingers ── */
	struct wl_touch *touch = wl_seat_get_touch(seat);
	wl_touch_add_listener(touch, &touch_listener, NULL);
	wl_display_roundtrip(dpy);
	ptr.presses = 0;
	finger("down", 0, wx0 + 100, wy0 + 50);
	finger("down", 1, wx0 + 200, wy0 + 150);
	check(fing.on[0] == ws && fing.on[1] == ws && near(fing.x[0], 100) && near(fing.y[0], 50) && near(fing.x[1], 200) && near(fing.y[1], 150),
		"two fingers reach a program that knows touch, each in its place");
	check(ptr.presses == 0 && fing.frames >= 2, "…as fingers only, not as clicks too");
	finger("motion", 1, wx0 + 250, wy0 + 160);
	finger("motion", 0, wx0 - 100, wy0 - 80);
	check(near(fing.x[1], 250) && near(fing.x[0], -100) && near(fing.y[0], -80), "…they move apart, and one dragged off the window stays with it");
	lift(0); lift(1);
	check(fing.ups == 2 && !fing.down[0] && !fing.down[1], "…and are lifted");
	finger("down", 0, wx0 + 20, wy0 + 20);
	sim("touch cancel 0");
	check(fing.cancels == 1 && !fing.down[0], "a touch the screen takes back is cancelled");

	/* ── one that knows pens ── */
	struct zwp_tablet_seat_v2 *ts = zwp_tablet_manager_v2_get_tablet_seat(tablets, seat);
	zwp_tablet_seat_v2_add_listener(ts, &tablet_seat_listener, NULL);
	wl_display_roundtrip(dpy);
	wl_display_roundtrip(dpy);
	ptr.presses = 0;
	sim("pen in %f %f", (wx0 + 40) / SW, (wy0 + 30) / SH);
	check(pen.on == ws && near(pen.x, 40) && near(pen.y, 30) && pen.type == ZWP_TABLET_TOOL_V2_TYPE_PEN, "a pen reaches a program that knows them");
	check(!ptr.over, "…instead of the pointer");
	sim("pen tip 1");
	pen_move(wx0 + 60, wy0 + 70, 0.25);
	check(pen.down && fabs(pen.pressure - 0.25) < 0.01 && near(pen.x, 60) && near(pen.tx, 20) && near(pen.ty, -10), "…with how hard it presses and how it leans");
	pen_move(wx0 - 150, wy0 + 70, 0.75);
	check(pen.on == ws && near(pen.x, -150) && fabs(pen.pressure - 0.75) < 0.01, "a stroke that leaves the window stays with it");
	sim("pen tip 0");
	check(!pen.down && !pen.on, "…until it's lifted, off the window");
	pen_move(wx0 + 60, wy0 + 70, 0);
	sim("pen button %d 1", BTN_STYLUS);
	check(pen.on == ws && pen.button == BTN_STYLUS && pen.pressed, "the pen's own button is the program's to use");
	sim("pen button %d 0", BTN_STYLUS);
	check(!pen.pressed && ptr.presses == 0, "…and is let go; none of it was a click");
	sim("pen out");
	check(!pen.on, "the pen taken away leaves the window");
	sim("pen eraser %f %f", (wx0 + 60) / SW, (wy0 + 70) / SH);
	check(pen.on == ws && pen.type == ZWP_TABLET_TOOL_V2_TYPE_ERASER, "the pen turned round is an eraser");
	sim("pen out");
	sim("pen pad 1 1"); sim("pen pad 1 0");
	check(pad.buttons == 2 && pad.on == ws && pad.presses == 1, "the tablet's own buttons go to the window with the keyboard");

	/* ── title bars and moving windows ── */
	finger("down", 0, wx0 + 150, wy0 - 15);
	finger("motion", 0, wx0 + 100, wy0 + 5);
	finger("motion", 0, wx0 + 90, wy0 + 25);
	lift(0);
	wx0 -= 60; wy0 += 40;
	finger("down", 0, wx0 + 10, wy0 + 10);
	check(near(fing.x[0], 10) && near(fing.y[0], 10), "a finger on the title bar moves the window");
	lift(0);
	usleep(450000);                                  /* a second press sooner would be a double click */
	sim("pen in %f %f", (wx0 + 150) / SW, (wy0 - 15) / SH);
	sim("pen tip 1");
	pen_move(wx0 + 180, wy0 - 45, 0.5);
	sim("pen tip 0");
	wx0 += 30; wy0 -= 30;
	pen_move(wx0 + 10, wy0 + 10, 0);
	check(pen.on == ws && near(pen.x, 10) && near(pen.y, 10), "so does a pen");

	int cancels = fing.cancels;
	finger("down", 0, wx0 + 100, wy0 + 20);
	xdg_toplevel_move(wt, seat, fing.serial);
	wl_display_roundtrip(dpy);
	finger("motion", 0, wx0 + 140, wy0 + 50);
	lift(0);
	check(fing.cancels == cancels + 1, "a window's own title bar: the finger is taken from the program…");
	wx0 += 40; wy0 += 30;
	finger("down", 0, wx0 + 10, wy0 + 10);
	check(near(fing.x[0], 10) && near(fing.y[0], 10), "…and moves the window from where it went down");
	lift(0);
	pen_move(wx0 + 100, wy0 + 20, 0);
	sim("pen tip 1");
	xdg_toplevel_move(wt, seat, pen.serial);
	wl_display_roundtrip(dpy);
	check(!pen.on, "…a pen is too…");
	pen_move(wx0 + 60, wy0 - 10, 0.5);
	sim("pen tip 0");
	wx0 -= 40; wy0 -= 30;
	pen_move(wx0 + 10, wy0 + 10, 0);
	check(pen.on == ws && near(pen.x, 10) && near(pen.y, 10) && !pen.down, "…and moves it");
	ptr.over = NULL;
	xdg_toplevel_move(wt, seat, pen.serial);
	wl_display_roundtrip(dpy);
	pen_move(wx0 + 30, wy0 + 30, 0);
	check(pen.on == ws && near(pen.x, 30), "asked for with nothing down, a move is refused");

	/* ── drag and drop ── */
	struct wl_data_device *device = wl_data_device_manager_get_data_device(data_manager, seat);
	wl_data_device_add_listener(device, &device_listener, NULL);
	sim("pen out");
	finger("down", 0, wx0 + 50, wy0 + 50);
	drag(device, ws, fing.serial + 1000);
	check(!dnd.entered && fing.down[0], "a drag that names no press of ours is refused");
	drag(device, ws, fing.serial);
	finger("motion", 0, wx0 + 120, wy0 + 90);
	check(dnd.entered, "something dragged with a finger is offered to the window under it");
	lift(0);
	check(dnd.dropped && !dnd.cancelled, "…and dropped where it's lifted");
	wl_data_offer_finish(offer);
	sim("pen in %f %f", (wx0 + 50) / SW, (wy0 + 50) / SH);
	sim("pen tip 1");
	drag(device, ws, pen.serial);
	pen_move(wx0 + 120, wy0 + 90, 0.5);
	sim("pen tip 0");
	check(dnd.entered && dnd.dropped, "a pen drags and drops too");
	wl_data_offer_finish(offer);

	/* ── the lock screen ── */
	pen_move(wx0 + 50, wy0 + 50, 0);
	sim("pen tip 1");
	finger("down", 0, wx0 + 60, wy0 + 60);
	cancels = fing.cancels;
	int ups = pen.ups;
	ipc_send("lock\n");
	wait_line("locked\t1", 2000);
	wl_display_roundtrip(dpy);
	check(fing.cancels == cancels + 1 && !pen.on && pen.ups == ups + 1, "locking takes the finger and the pen from the window");
	int downs = fing.downs, pen_downs = pen.downs;
	ptr.presses = 0;
	finger("motion", 0, wx0 + 70, wy0 + 70);
	lift(0);
	pen_move(wx0 + 70, wy0 + 70, 0.5);
	sim("pen tip 0");
	finger("down", 0, wx0 + 60, wy0 + 60);
	lift(0);
	pen_move(wx0 + 80, wy0 + 80, 0.5);
	sim("pen tip 1");
	sim("pen button %d 1", BTN_STYLUS);
	sim("pen pad 0 1");
	check(fing.downs == downs && pen.downs == pen_downs && !pen.on && !ptr.over && ptr.presses == 0 && pad.presses == 1,
		"behind the lock the window hears nothing of either");
	ipc_send("unlock\n");
	check(wait_line("locked\t0", 2000), "…unlocked");
	pen_move(wx0 + 90, wy0 + 90, 0.5);
	check(!pen.on && pen.downs == pen_downs, "a pen pressed on the lock doesn't draw on the window under it");
	sim("pen button %d 0", BTN_STYLUS);
	sim("pen tip 0");
	check(pen.on == ws && !pen.down, "…until it's lifted");
	finger("down", 0, wx0 + 60, wy0 + 60);
	check(fing.down[0] && near(fing.x[0], 60), "…and fingers work again");
	lift(0);

	/* ── tablet mode ── */
	tablet_mode(ws);

	/* ── title bar buttons, and a cancelled press on one ── */
	sim("pen out");
	double cx = wx0 + W + 3 - 8 - 16, cy = wy0 - 38 + 16;               /* the close keycap (titlebar.c's slots) */
	finger("down", 0, cx, cy);
	sim("touch cancel 0");
	check(!closed, "a cancelled touch on the close button closes nothing");
	finger("down", 0, wx0 + 150, wy0 - 15); lift(0);
	finger("down", 0, wx0 + 150, wy0 - 15); lift(0);
	check(wait_for(&maximized, true), "a double tap on the title bar maximises");
	finger("down", 0, 640, 18); lift(0);
	finger("down", 0, 640, 18); lift(0);
	check(wait_for(&maximized, false), "…and restores");
	finger("down", 0, cx, cy); lift(0);
	check(wait_for(&closed, true), "a tap on the close button closes the window");

	/* ── unplugged in the middle of it ── */
	finger("down", 0, wx0 + 60, wy0 + 60);
	cancels = fing.cancels;
	sim("touch unplug");
	check(fing.cancels == cancels + 1 && !(capabilities & WL_SEAT_CAPABILITY_TOUCH), "a touchscreen unplugged while touched lets go");
	sim("pen in %f %f", (wx0 + 60) / SW, (wy0 + 60) / SH);
	sim("pen tip 1");
	sim("pen unplug");
	check(!pen.on && !pen.down, "…so does a tablet");
	sim("touch plug");
	sim("pen plug");
	check(capabilities & WL_SEAT_CAPABILITY_TOUCH, "both can come back");
	/* left pressed: redstar-comp must end cleanly with a finger and a pen still down */
	finger("down", 0, wx0 + 60, wy0 + 60);
	sim("pen in %f %f", (wx0 + 60) / SW, (wy0 + 60) / SH);
	sim("pen tip 1");

	printf("%d passed, %d failed\n", passed, failed);
	close(ipc);
	wl_display_disconnect(dpy);
	return failed ? 1 : 0;
}
