/*
 * edgetest — faults found by looking for them, each of which ended the session or got in the way of using it:
 *   • menus: one without a parent, one opened behind the lock screen;
 *   • Super+L: after unlocking, or when the shell starts again, Super isn't still held;
 *   • X11: the keyboard comes back from a menu that took it, a window hidden while minimised opens again, and menus
 *     keep their place when the accent changes;
 *   • a window hidden and shown again is an ordinary one, and full screen is on the screen it asked for;
 *   • a program that gives redstar-comp an order and hangs up at once is heard;
 *   • an emoji picked in a panel is typed into the window behind it, however that window takes text;
 *   • an unplugged screen with a panel on it, a taskbar of an impossible height, and the accent on open title bars.
 * It has a session of its own (run-tests.sh), as it needs what no other test has together: to be the session's owner
 * (only that may unlock), a virtual keyboard, X11 windows and a layer-shell panel.
 *   edgetest [name]        only the checks of that name (see main)
 */
#define _GNU_SOURCE
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <linux/input-event-codes.h>
#include <poll.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>
#include "ext-image-capture-source.h"
#include "ext-image-copy-capture.h"
#include "text-input-unstable-v3.h"
#include "wlr-layer-shell.h"
#include "xdg-decoration-unstable-v1-client-protocol.h"
#include "xdg-shell-client-protocol.h"

/* the virtual keyboard's requests, as in inputtest.c (it isn't in wayland-protocols) */
extern const struct wl_interface zwp_virtual_keyboard_v1_interface;
static const struct wl_interface *no_types[4];
static const struct wl_interface *vk_create_types[] = { &wl_seat_interface, &zwp_virtual_keyboard_v1_interface };
static const struct wl_message vk_manager_requests[] = { { "create_virtual_keyboard", "on", vk_create_types } };
static const struct wl_message vk_requests[] = {
	{ "keymap", "uhu", no_types }, { "key", "uuu", no_types }, { "modifiers", "uuuu", no_types }, { "destroy", "", no_types },
};
const struct wl_interface zwp_virtual_keyboard_v1_interface = { "zwp_virtual_keyboard_v1", 1, 4, vk_requests, 0, NULL };
static const struct wl_interface vk_manager_interface = { "zwp_virtual_keyboard_manager_v1", 1, 1, vk_manager_requests, 0, NULL };

static struct wl_display *dpy;
static struct wl_compositor *compositor;
static struct wl_shm *shm;
static struct wl_seat *seat;
static struct wl_output *output;
static struct xdg_wm_base *wm;
static struct zxdg_decoration_manager_v1 *decorations;
static struct zwlr_layer_shell_v1 *layers;
static struct zwp_text_input_manager_v3 *text_inputs;
static struct wl_proxy *vk_mgr, *vk;
static Display *x;
static Window root;
static int ipc = -1, passed, failed;
static char ipcbuf[65536];
static size_t ipclen;

static void check(bool ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (ok) passed++; else failed++;
	fflush(stdout);
}

static double now_ms(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec * 1000.0 + t.tv_nsec / 1e6;
}

/* ── the three connections ── */

static bool lost;                       /* redstar-comp went away */

static void pump(int ms)
{
	double end = now_ms() + ms;
	do {
		if (wl_display_dispatch_pending(dpy) < 0 || wl_display_flush(dpy) < 0) lost = true;
		if (lost) return;
		struct pollfd p[2] = { { wl_display_get_fd(dpy), POLLIN, 0 }, { ipc, POLLIN, 0 } };
		if (poll(p, 2, 10) <= 0) continue;
		if (p[0].revents && wl_display_dispatch(dpy) < 0) { lost = true; return; }
		if (p[1].revents) {
			if (ipclen > sizeof ipcbuf - 8192) { memmove(ipcbuf, ipcbuf + ipclen - 4096, 4096); ipclen = 4096; }
			ssize_t n = read(ipc, ipcbuf + ipclen, sizeof ipcbuf - 1 - ipclen);
			if (n <= 0) { lost = true; return; }
			ipclen += (size_t)n;
			ipcbuf[ipclen] = 0;
		}
	} while (now_ms() < end);
}

static void forget_lines(void) { ipclen = 0; ipcbuf[0] = 0; }

/* a line the shell was sent since forget_lines; copied to `line` when that's given */
static bool wait_line(const char *want, int ms, char *line, size_t size)
{
	double end = now_ms() + ms;
	for (;;) {
		char *at = strstr(ipcbuf, want);
		char *nl = at ? strchr(at, '\n') : NULL;
		if (nl) {
			while (at > ipcbuf && at[-1] != '\n') at--;
			if (line) snprintf(line, size, "%.*s", (int)(nl - at), at);
			return true;
		}
		if (lost || now_ms() >= end) return false;
		pump(20);
	}
}

static void tell(const char *line) { if (write(ipc, line, strlen(line)) < 0) lost = true; }

/* everything sent so far was acted on, and redstar-comp is still there */
static bool alive(void)
{
	forget_lines();
	if (lost || wl_display_roundtrip(dpy) < 0) { lost = true; return false; }
	tell("outputs\n");
	return wait_line("outputs-end", 3000, NULL, 0);
}

/* ── Wayland windows ── */

static struct wl_surface *key_over;     /* the surface with the keyboard */
static uint32_t last_key;
static struct xkb_context *xkb;
static struct xkb_keymap *key_map;      /* what the keys mean, as redstar-comp last said */
static uint32_t typed[32];              /* the characters typed */
static int n_typed;
static void kb_keymap(void *d, struct wl_keyboard *k, uint32_t f, int32_t fd, uint32_t n)
{
	(void)d; (void)k; (void)f;
	char *map = mmap(NULL, n, PROT_READ, MAP_PRIVATE, fd, 0);
	if (!xkb) xkb = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
	xkb_keymap_unref(key_map);
	key_map = map == MAP_FAILED ? NULL : xkb_keymap_new_from_string(xkb, map, XKB_KEYMAP_FORMAT_TEXT_V1, XKB_KEYMAP_COMPILE_NO_FLAGS);
	if (map != MAP_FAILED) munmap(map, n);
	close(fd);
}
static void kb_enter(void *d, struct wl_keyboard *k, uint32_t s, struct wl_surface *over, struct wl_array *keys) { (void)d; (void)k; (void)s; (void)keys; key_over = over; }
static void kb_leave(void *d, struct wl_keyboard *k, uint32_t s, struct wl_surface *over) { (void)d; (void)k; (void)s; (void)over; key_over = NULL; }
static void kb_key(void *d, struct wl_keyboard *k, uint32_t s, uint32_t t, uint32_t key, uint32_t state)
{
	(void)d; (void)k; (void)s; (void)t;
	if (state != WL_KEYBOARD_KEY_STATE_PRESSED) return;
	last_key = key;
	const xkb_keysym_t *syms;
	if (key_map && n_typed < 32 && xkb_keymap_key_get_syms_by_level(key_map, key + 8, 0, 0, &syms) > 0) typed[n_typed++] = xkb_keysym_to_utf32(syms[0]);
}
static void kb_mods(void *d, struct wl_keyboard *k, uint32_t s, uint32_t a, uint32_t b, uint32_t c, uint32_t g) { (void)d; (void)k; (void)s; (void)a; (void)b; (void)c; (void)g; }
static const struct wl_keyboard_listener kb_listener = { .keymap = kb_keymap, .enter = kb_enter, .leave = kb_leave, .key = kb_key, .modifiers = kb_mods };

static void ping(void *d, struct xdg_wm_base *b, uint32_t serial) { (void)d; xdg_wm_base_pong(b, serial); }
static const struct xdg_wm_base_listener wm_listener = { .ping = ping };
static void surf_configure(void *d, struct xdg_surface *s, uint32_t serial) { xdg_surface_ack_configure(s, serial); *(bool *)d = true; }
static const struct xdg_surface_listener surf_listener = { .configure = surf_configure };
static void top_configure(void *d, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *st) { (void)d; (void)t; (void)w; (void)h; (void)st; }
static void top_close(void *d, struct xdg_toplevel *t) { (void)d; (void)t; }
static const struct xdg_toplevel_listener top_listener = { .configure = top_configure, .close = top_close };
static void popup_configure(void *d, struct xdg_popup *p, int32_t px, int32_t py, int32_t w, int32_t h) { (void)d; (void)p; (void)px; (void)py; (void)w; (void)h; }
static void popup_done(void *d, struct xdg_popup *p) { (void)d; (void)p; }
static const struct xdg_popup_listener popup_listener = { .configure = popup_configure, .popup_done = popup_done };
static void layer_configure(void *d, struct zwlr_layer_surface_v1 *l, uint32_t serial, uint32_t w, uint32_t h) { (void)w; (void)h; zwlr_layer_surface_v1_ack_configure(l, serial); *(bool *)d = true; }
static void layer_closed(void *d, struct zwlr_layer_surface_v1 *l) { (void)d; (void)l; }
static const struct zwlr_layer_surface_v1_listener layer_listener = { .configure = layer_configure, .closed = layer_closed };

static void global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t v)
{
	(void)d; (void)v;
#define BIND(var, type, ver) if (!strcmp(iface, type.name) && !var) { var = wl_registry_bind(r, name, &type, ver); return; }
	BIND(compositor, wl_compositor_interface, 4)
	BIND(shm, wl_shm_interface, 1)
	BIND(seat, wl_seat_interface, 1)
	BIND(output, wl_output_interface, 1)
	BIND(wm, xdg_wm_base_interface, 1)
	BIND(decorations, zxdg_decoration_manager_v1_interface, 1)
	BIND(layers, zwlr_layer_shell_v1_interface, 1)
	BIND(vk_mgr, vk_manager_interface, 1)
	BIND(text_inputs, zwp_text_input_manager_v3_interface, 1)
#undef BIND
}
static void global_remove(void *d, struct wl_registry *r, uint32_t n) { (void)d; (void)r; (void)n; }
static const struct wl_registry_listener reg_listener = { .global = global, .global_remove = global_remove };

/* a buffer of one colour, and its pixels when `out` is given */
static struct wl_buffer *make_buffer(struct wl_shm *on, int w, int h, uint32_t argb, uint32_t **out)
{
	int size = w * h * 4, fd = memfd_create("edgetest", MFD_CLOEXEC);
	if (fd < 0 || ftruncate(fd, size) < 0) { perror("memfd"); exit(1); }
	uint32_t *px = mmap(NULL, (size_t)size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	for (int i = 0; i < w * h; i++) px[i] = argb;
	if (out) *out = px; else munmap(px, (size_t)size);
	struct wl_shm_pool *pool = wl_shm_create_pool(on, fd, size);
	struct wl_buffer *b = wl_shm_pool_create_buffer(pool, 0, w, h, w * 4, WL_SHM_FORMAT_XRGB8888);
	wl_shm_pool_destroy(pool);
	close(fd);
	return b;
}

struct win { struct wl_surface *s; struct xdg_surface *x; struct xdg_toplevel *t; struct xdg_popup *p; struct zxdg_toplevel_decoration_v1 *d; bool configured; };

static void show(struct win *w, int width, int height)
{
	w->configured = false;
	wl_surface_commit(w->s);
	for (int i = 0; i < 50 && !w->configured && !lost; i++) pump(20);
	if (!w->configured) return;
	struct wl_buffer *b = make_buffer(shm, width, height, 0xff1e5aa8, NULL);
	wl_surface_attach(w->s, b, 0, 0);
	wl_surface_commit(w->s);
	pump(100);
}

static struct win window(const char *title)
{
	struct win w = { .s = wl_compositor_create_surface(compositor) };
	w.x = xdg_wm_base_get_xdg_surface(wm, w.s);
	w.t = xdg_surface_get_toplevel(w.x);
	xdg_toplevel_add_listener(w.t, &top_listener, NULL);
	xdg_toplevel_set_app_id(w.t, "edgetest");
	xdg_toplevel_set_title(w.t, title);
	return w;
}

static void open_window(struct win *w, const char *title)
{
	*w = window(title);
	xdg_surface_add_listener(w->x, &surf_listener, &w->configured);
	w->d = zxdg_decoration_manager_v1_get_toplevel_decoration(decorations, w->t);
	zxdg_toplevel_decoration_v1_set_mode(w->d, ZXDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE);
	show(w, 400, 300);
}

static void close_window(struct win *w)
{
	zxdg_toplevel_decoration_v1_destroy(w->d);
	xdg_toplevel_destroy(w->t);
	xdg_surface_destroy(w->x);
	wl_surface_destroy(w->s);
	pump(50);
}

static void make_popup(struct win *p, struct xdg_surface *parent)
{
	*p = (struct win){ .s = wl_compositor_create_surface(compositor) };
	p->x = xdg_wm_base_get_xdg_surface(wm, p->s);
	xdg_surface_add_listener(p->x, &surf_listener, &p->configured);
	struct xdg_positioner *pos = xdg_wm_base_create_positioner(wm);
	xdg_positioner_set_size(pos, 150, 100);
	xdg_positioner_set_anchor_rect(pos, 20, 20, 1, 1);
	p->p = xdg_surface_get_popup(p->x, parent, pos);
	xdg_popup_add_listener(p->p, &popup_listener, NULL);
	xdg_positioner_destroy(pos);
}

static void destroy_popup(struct win *p)
{
	xdg_popup_destroy(p->p);
	xdg_surface_destroy(p->x);
	wl_surface_destroy(p->s);
}

/* ── typing ── */

static uint32_t mod_logo;
static void key(uint32_t code, bool down)
{
	wl_proxy_marshal_flags(vk, 1, NULL, 1, 0, (uint32_t)now_ms(), code, down ? WL_KEYBOARD_KEY_STATE_PRESSED : WL_KEYBOARD_KEY_STATE_RELEASED);
	if (code == KEY_LEFTMETA) wl_proxy_marshal_flags(vk, 2, NULL, 1, 0, down ? mod_logo : 0u, 0u, 0u, 0u);
	pump(40);
}

static bool make_keyboard(void)
{
	struct xkb_context *ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
	struct xkb_rule_names names = { .rules = "evdev", .model = "pc105", .layout = "us" };
	struct xkb_keymap *km = xkb_keymap_new_from_names(ctx, &names, XKB_KEYMAP_COMPILE_NO_FLAGS);
	char *map = km ? xkb_keymap_get_as_string(km, XKB_KEYMAP_FORMAT_TEXT_V1) : NULL;
	if (!map) return false;
	mod_logo = 1u << xkb_keymap_mod_get_index(km, XKB_MOD_NAME_LOGO);
	size_t size = strlen(map) + 1;
	int fd = memfd_create("keymap", MFD_CLOEXEC);
	if (fd < 0 || write(fd, map, size) != (ssize_t)size) return false;
	vk = wl_proxy_marshal_flags(vk_mgr, 0, &zwp_virtual_keyboard_v1_interface, 1, 0, seat, NULL);
	wl_proxy_marshal_flags(vk, 0, NULL, 1, 0, (uint32_t)XKB_KEYMAP_FORMAT_TEXT_V1, fd, (uint32_t)size);
	free(map);
	xkb_keymap_unref(km);
	xkb_context_unref(ctx);
	return wl_display_roundtrip(dpy) >= 0;
}

/* ── X11 ── */

static Atom A(const char *n) { return XInternAtom(x, n, False); }

static Window x_window(int px, int py, int w, int h, bool menu)
{
	XSetWindowAttributes a = { .background_pixel = 0x336699, .event_mask = StructureNotifyMask | FocusChangeMask | KeyPressMask,
		.override_redirect = menu };
	Window win = XCreateWindow(x, root, px, py, (unsigned)w, (unsigned)h, 0, CopyFromParent, InputOutput, CopyFromParent,
		CWBackPixel | CWEventMask | CWOverrideRedirect, &a);
	XStoreName(x, win, "edgetest-x11");
	XWMHints hints = { .flags = InputHint, .input = True };
	XSetWMHints(x, win, &hints);
	XMapWindow(x, win);
	XFlush(x);
	return win;
}

static int drop_errors(Display *disp, XErrorEvent *e) { (void)disp; (void)e; return 0; }

/* whether an X11 window gets a key that's pressed now */
static bool x_hears(Window w)
{
	XSync(x, False);
	while (XPending(x)) { XEvent e; XNextEvent(x, &e); }
	key(KEY_A, true);
	key(KEY_A, false);
	for (int i = 0; i < 25; i++) {
		while (XPending(x)) {
			XEvent e;
			XNextEvent(x, &e);
			if (e.type == KeyPress && e.xkey.window == w) return true;
		}
		pump(20);
	}
	return false;
}

/* ── the checks ── */

static void menu_without_parent(void)
{
	struct win p;
	make_popup(&p, NULL);               /* allowed: a layer-shell panel's menu starts like this */
	check(alive(), "a menu without a parent window doesn't end the session");
	if (lost) return;
	destroy_popup(&p);
	pump(50);
}

static void lock_role(const char *title)
{
	char line[128];
	snprintf(line, sizeof line, "role\tlock\t%d\t%s\t0\t0\t0\t0\n", (int)getpid(), title);
	tell(line);
}

static void menu_behind_lock(void)
{
	struct win w, p, lock;
	open_window(&w, "Behind the lock");
	lock_role("Edge lock");
	forget_lines();
	tell("lock\n");
	wait_line("locked\t1", 2000, NULL, 0);
	make_popup(&p, w.x);                /* a program behind the lock opens a menu that takes the keyboard and the mouse */
	xdg_popup_grab(p.p, seat, 0);
	show(&p, 150, 100);
	open_window(&lock, "Edge lock");
	pump(200);
	check(key_over == lock.s, "a menu opened behind the lock doesn't keep the keyboard from the lock screen");
	last_key = 0;
	key(KEY_A, true); key(KEY_A, false);
	check(key_over == lock.s && last_key == KEY_A, "…which can be typed into");
	forget_lines();
	tell("unlock\n");
	wait_line("locked\t0", 2000, NULL, 0);
	destroy_popup(&p);
	close_window(&lock);
	close_window(&w);
}

static void super_after_lock(void)
{
	struct win w;
	open_window(&w, "Typed into");
	tell("hello\nshortcuts\ton\n");
	pump(100);
	forget_lines();
	key(KEY_LEFTMETA, true);
	key(KEY_L, true);
	key(KEY_L, false);
	key(KEY_LEFTMETA, false);
	check(wait_line("locked\t1", 2000, NULL, 0), "Super+L locks");
	check(wait_line("key\tsuper-up", 500, NULL, 0), "…and the shell hears that Super was let go");
	forget_lines();
	tell("unlock\n");
	wait_line("locked\t0", 2000, NULL, 0);
	pump(100);
	forget_lines();
	last_key = 0;
	key(KEY_E, true);
	key(KEY_E, false);
	check(!wait_line("key\tfiles", 300, NULL, 0), "after unlocking, E is a letter, not Super+E");
	check(last_key == KEY_E, "…and reaches the window");
	key(KEY_LEFTMETA, true); key(KEY_LEFTMETA, false);          /* let go of, whatever happened */
	tell("shortcuts\toff\n");
	close_window(&w);
}

static void shell_starts_again(void)
{
	struct win w;
	open_window(&w, "Typed into again");
	tell("hello\nshortcuts\ton\n");
	pump(100);
	key(KEY_LEFTMETA, true);
	tell("shortcuts\toff\n");             /* the shell went while Super was held, and is let go of unheard */
	pump(50);
	key(KEY_LEFTMETA, false);
	tell("shortcuts\ton\n");
	pump(50);
	last_key = 0;
	key(KEY_A, true);
	key(KEY_A, false);
	check(last_key == KEY_A, "a shell that starts again doesn't find Super held");
	key(KEY_LEFTMETA, true); key(KEY_LEFTMETA, false);
	tell("shortcuts\toff\n");
	close_window(&w);
}

/* the flags in the last "window" line about a window of ours with this title */
static bool flags_of(const char *title, char *flags, size_t size)
{
	char line[512], want[128];
	snprintf(want, sizeof want, "\tedgetest\t%s", title);
	forget_lines();
	tell("hello\n");
	return wait_line(want, 2000, line, sizeof line) && sscanf(line, "window\t%*u\t%7s", flags) == 1 && size >= 8;
}

static void shown_again(void)
{
	struct win w;
	char line[256], order[64], flags[8] = "?";
	open_window(&w, "Shown again");
	forget_lines();
	tell("hello\n");
	wait_line("\tedgetest\tShown again", 2000, line, sizeof line);
	snprintf(order, sizeof order, "maximize\t%llu\n", strtoull(line + 7, NULL, 10));
	tell(order);
	pump(200);
	check(flags_of("Shown again", flags, sizeof flags) && strchr(flags, 'M'), "a window is maximised");
	wl_surface_attach(w.s, NULL, 0, 0);         /* hidden: the protocol forgets its state */
	wl_surface_commit(w.s);
	pump(100);
	xdg_toplevel_set_app_id(w.t, "edgetest");
	xdg_toplevel_set_title(w.t, "Shown again");
	show(&w, 400, 300);
	check(flags_of("Shown again", flags, sizeof flags) && !strchr(flags, 'M'), "…hidden and shown again, it's an ordinary window");
	close_window(&w);
}

static int shell_connect(void)
{
	const char *path = getenv("REDSTAR_COMP_SOCKET");
	int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
	struct sockaddr_un addr = { .sun_family = AF_UNIX };
	snprintf(addr.sun_path, sizeof addr.sun_path, "%s", path ? path : "");
	if (path && fd >= 0 && connect(fd, (struct sockaddr *)&addr, sizeof addr) == 0) return fd;
	if (fd >= 0) close(fd);
	return -1;
}

static void order_and_hang_up(void)
{
	struct win w;
	char line[256] = "", order[64], flags[8] = "?";
	open_window(&w, "Ordered");
	forget_lines();
	tell("hello\n");
	wait_line("\tedgetest\tOrdered", 2000, line, sizeof line);
	int fd = shell_connect();
	struct pollfd answered = { fd, POLLIN, 0 };
	bool sent = strlen(line) > 7 && fd >= 0 && write(fd, "hello\n", 6) == 6 && poll(&answered, 1, 2000) == 1;
	int n = snprintf(order, sizeof order, "maximize\t%llu\n", sent ? strtoull(line + 7, NULL, 10) : 0);
	sent = sent && write(fd, order, (size_t)n) == n;
	if (fd >= 0) close(fd);                     /* with the answer to "hello" unread */
	pump(200);
	check(sent && flags_of("Ordered", flags, sizeof flags) && strchr(flags, 'M'), "an order is followed though its sender hung up without reading");
	close_window(&w);
}

static struct wl_output *second;
static void second_global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t v)
{
	(void)d; (void)v;
	if (!strcmp(iface, wl_output_interface.name)) second = wl_registry_bind(r, name, &wl_output_interface, 1);     /* the newest */
}
static const struct wl_registry_listener second_listener = { .global = second_global, .global_remove = global_remove };

static void full_screen_elsewhere(void)
{
	struct win w;
	char line[256] = "", name[64] = "";
	open_window(&w, "Slide show");
	tell("test-plug\n");
	wait_line("test-plugged", 2000, NULL, 0);
	wl_registry_add_listener(wl_display_get_registry(dpy), &second_listener, NULL);
	wl_display_roundtrip(dpy);
	forget_lines();
	xdg_toplevel_set_fullscreen(w.t, second);
	if (wait_line("screen\t", 1000, line, sizeof line)) sscanf(line, "screen\t%*u\t%63s", name);
	check(!strcmp(name, "HEADLESS-2"), "a window that asks for full screen on the other screen gets that one");
	close_window(&w);
}

static void x11_menu_gives_back(void)
{
	Window w = x_window(300, 200, 300, 200, false);
	pump(500);
	check(x_hears(w), "an X11 window is typed into");
	Window m = x_window(350, 250, 100, 100, true);
	pump(300);
	XDestroyWindow(x, m);
	XFlush(x);
	pump(300);
	check(x_hears(w), "…and again after a menu that took the keyboard has closed");
	XDestroyWindow(x, w);
	XFlush(x);
	pump(200);
}

static void x11_hidden_minimised(void)
{
	Window w = x_window(300, 200, 300, 200, false);
	pump(500);
	XIconifyWindow(x, w, DefaultScreen(x));
	XFlush(x);
	pump(300);
	XWithdrawWindow(x, w, DefaultScreen(x));    /* hidden in the tray */
	XFlush(x);
	pump(300);
	forget_lines();
	tell("hello\tall\n");
	XMapWindow(x, w);
	XFlush(x);
	char line[256] = "", want[32];
	snprintf(want, sizeof want, "window\t%lu\t", w);
	check(wait_line(want, 2000, line, sizeof line), "an X11 window hidden while minimised opens again");
	pump(300);
	char *flags = strchr(line, '\t');
	flags = flags ? strchr(flags + 1, '\t') : NULL;
	check(flags && flags[1] != 'm', "…not minimised");
	check(x_hears(w), "…and can be typed into");
	XDestroyWindow(x, w);
	XFlush(x);
	pump(200);
}

static void x11_menu_keeps_place(void)
{
	Window m = x_window(350, 250, 120, 90, true);
	pump(300);
	tell("accent\t#2060c0\n");
	pump(300);
	XWindowAttributes a;
	XSync(x, False);
	XGetWindowAttributes(x, m, &a);
	if (a.x != 350 || a.width != 120) printf("     it's %dx%d at %d,%d\n", a.width, a.height, a.x, a.y);
	check(a.x == 350 && a.y == 250 && a.width == 120 && a.height == 90, "an open X11 menu keeps its place and size when the accent changes");
	XDestroyWindow(x, m);
	XFlush(x);
	tell("accent\t#c8102e\n");
	pump(100);
}

/* Pictures of the screen come over a connection of their own: locking ends every one that can take them. */
static struct {
	struct wl_display *dpy;
	struct wl_shm *shm;
	struct wl_output *output;
	struct ext_output_image_capture_source_manager_v1 *sources;
	struct ext_image_copy_capture_manager_v1 *copies;
} cam;
static uint32_t *shot;                  /* the screen, 1280 × 720 */
static bool shot_ready;
static void cam_global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t v)
{
	(void)d; (void)v;
	if (!strcmp(iface, wl_shm_interface.name)) cam.shm = wl_registry_bind(r, name, &wl_shm_interface, 1);
	else if (!strcmp(iface, wl_output_interface.name)) cam.output = wl_registry_bind(r, name, &wl_output_interface, 1);
	else if (!strcmp(iface, ext_output_image_capture_source_manager_v1_interface.name))
		cam.sources = wl_registry_bind(r, name, &ext_output_image_capture_source_manager_v1_interface, 1);
	else if (!strcmp(iface, ext_image_copy_capture_manager_v1_interface.name))
		cam.copies = wl_registry_bind(r, name, &ext_image_copy_capture_manager_v1_interface, 1);
}
static const struct wl_registry_listener cam_listener = { .global = cam_global, .global_remove = global_remove };
static void frame_transform(void *d, struct ext_image_copy_capture_frame_v1 *f, uint32_t t) { (void)d; (void)f; (void)t; }
static void frame_damage(void *d, struct ext_image_copy_capture_frame_v1 *f, int32_t a, int32_t b, int32_t w, int32_t h) { (void)d; (void)f; (void)a; (void)b; (void)w; (void)h; }
static void frame_time(void *d, struct ext_image_copy_capture_frame_v1 *f, uint32_t a, uint32_t b, uint32_t c) { (void)d; (void)f; (void)a; (void)b; (void)c; }
static void frame_ready(void *d, struct ext_image_copy_capture_frame_v1 *f) { (void)d; (void)f; shot_ready = true; }
static void frame_failed(void *d, struct ext_image_copy_capture_frame_v1 *f, uint32_t why) { (void)d; (void)f; (void)why; }
static const struct ext_image_copy_capture_frame_v1_listener frame_listener = { .transform = frame_transform, .damage = frame_damage,
	.presentation_time = frame_time, .ready = frame_ready, .failed = frame_failed };

static bool take_shot(void)
{
	static struct wl_buffer *b;
	if (!cam.dpy) {
		cam.dpy = wl_display_connect(NULL);
		if (!cam.dpy) return false;
		wl_registry_add_listener(wl_display_get_registry(cam.dpy), &cam_listener, NULL);
		wl_display_roundtrip(cam.dpy);
		if (!cam.shm || !cam.output || !cam.sources || !cam.copies) return false;
		b = make_buffer(cam.shm, 1280, 720, 0, &shot);
	}
	struct ext_image_capture_source_v1 *src = ext_output_image_capture_source_manager_v1_create_source(cam.sources, cam.output);
	struct ext_image_copy_capture_session_v1 *ses = ext_image_copy_capture_manager_v1_create_session(cam.copies, src, 0);
	wl_display_roundtrip(cam.dpy);
	struct ext_image_copy_capture_frame_v1 *f = ext_image_copy_capture_session_v1_create_frame(ses);
	ext_image_copy_capture_frame_v1_add_listener(f, &frame_listener, NULL);
	ext_image_copy_capture_frame_v1_attach_buffer(f, b);
	ext_image_copy_capture_frame_v1_damage_buffer(f, 0, 0, 1280, 720);
	ext_image_copy_capture_frame_v1_capture(f);
	shot_ready = false;
	for (int i = 0; i < 100 && !shot_ready && !lost; i++) { pump(20); if (wl_display_roundtrip(cam.dpy) < 0) return false; }
	ext_image_copy_capture_frame_v1_destroy(f);
	ext_image_copy_capture_session_v1_destroy(ses);
	ext_image_capture_source_v1_destroy(src);
	return shot_ready;
}

/* the accent's pixels along the top of the frame of a 400 × 300 window in the middle: more blue than red, or not */
static bool blue_rule(void)
{
	for (int y = 185; y < 200; y++) {
		uint32_t c = shot[y * 1280 + 640];
		if ((int)(c & 0xff) > (int)(c >> 16 & 0xff) + 60) return true;
	}
	return false;
}

static void accent_on_open_bars(void)
{
	struct win w;
	open_window(&w, "Accent");
	tell("chrome\tmetal\naccent\t#c8102e\n");
	pump(300);
	bool before = take_shot() && !blue_rule();
	tell("accent\t#1040ff\n");
	pump(300);
	check(before && take_shot() && blue_rule(), "a new accent shows on the title bar of the window in use at once");
	tell("accent\t#c8102e\n");
	close_window(&w);
}

static void impossible_taskbar(void)
{
	struct win w;
	char line[128];
	snprintf(line, sizeof line, "role\tdock\t%d\tEdge dock\t0\t0\t0\t4294967200\n", (int)getpid());
	tell(line);
	open_window(&w, "Edge dock");
	check(alive(), "a taskbar of an impossible height doesn't end the session");
	if (lost) return;
	close_window(&w);
}

/* named as the on-screen keyboard is, so it has a pane of glass under it that must go with it */
static void unplugged_under_panel(void)
{
	struct wl_surface *s = wl_compositor_create_surface(compositor);
	struct zwlr_layer_surface_v1 *l = zwlr_layer_shell_v1_get_layer_surface(layers, s, output, ZWLR_LAYER_SHELL_V1_LAYER_TOP, "osk");
	bool configured = false;
	zwlr_layer_surface_v1_add_listener(l, &layer_listener, &configured);
	zwlr_layer_surface_v1_set_size(l, 0, 100);
	zwlr_layer_surface_v1_set_anchor(l, ZWLR_LAYER_SURFACE_V1_ANCHOR_BOTTOM | ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT | ZWLR_LAYER_SURFACE_V1_ANCHOR_RIGHT);
	zwlr_layer_surface_v1_set_exclusive_zone(l, 100);
	wl_surface_commit(s);
	for (int i = 0; i < 50 && !configured && !lost; i++) pump(20);
	wl_surface_attach(s, make_buffer(shm, 1280, 100, 0xff333333, NULL), 0, 0);
	wl_surface_commit(s);
	pump(100);
	tell("test-unplug\n");
	pump(300);
	check(alive(), "a screen unplugged with a panel on it doesn't end the session");
	if (lost) return;
	tell("test-plug\n");
	pump(300);
	zwlr_layer_surface_v1_destroy(l);
	wl_surface_destroy(s);
	pump(50);
}

/* a text box, as GTK's */
static char boxed[64];
static void ti_enter(void *d, struct zwp_text_input_v3 *t, struct wl_surface *over) { (void)d; (void)over; zwp_text_input_v3_enable(t); zwp_text_input_v3_commit(t); }
static void ti_leave(void *d, struct zwp_text_input_v3 *t, struct wl_surface *over) { (void)d; (void)over; zwp_text_input_v3_disable(t); zwp_text_input_v3_commit(t); }
static void ti_preedit(void *d, struct zwp_text_input_v3 *t, const char *text, int32_t a, int32_t b) { (void)d; (void)t; (void)text; (void)a; (void)b; }
static void ti_text(void *d, struct zwp_text_input_v3 *t, const char *text) { (void)d; (void)t; snprintf(boxed, sizeof boxed, "%s", text ? text : ""); }
static void ti_delete(void *d, struct zwp_text_input_v3 *t, uint32_t a, uint32_t b) { (void)d; (void)t; (void)a; (void)b; }
static void ti_done(void *d, struct zwp_text_input_v3 *t, uint32_t serial) { (void)d; (void)t; (void)serial; }
static const struct zwp_text_input_v3_listener ti_listener = { .enter = ti_enter, .leave = ti_leave, .preedit_string = ti_preedit,
	.commit_string = ti_text, .delete_surrounding_text = ti_delete, .done = ti_done };

#define ROSE "type\t8J+MuQ==\n"           /* 🌹 */
#define FIST "type\t4pyK8J+PvQ==\n"       /* ✊🏽, two characters */

/* the emoji panel (Super+.): what's picked goes to the window behind it, once it has closed */
static void emoji_typed(void)
{
	struct win w, p;
	char line[128];
	open_window(&w, "Edge letter");
	pump(300);
	snprintf(line, sizeof line, "role\tpanel\t%d\tEdge emoji\t0\t0\t0\t0\n", (int)getpid());
	tell(line);
	open_window(&p, "Edge emoji");
	pump(200);
	n_typed = 0;
	tell(FIST);
	pump(500);
	check(key_over == p.s && n_typed == 0, "nothing is typed while the panel is open");
	close_window(&p);
	pump(600);
	check(key_over == w.s && n_typed == 2 && typed[0] == 0x270a && typed[1] == 0x1f3fd, "then the emoji goes to the window behind it, as keys");
	n_typed = 0;
	key(KEY_A, true); key(KEY_A, false);
	check(n_typed == 1 && typed[0] == 'a', "and its own keyboard is back");

	n_typed = 0;
	tell("type\tCg==\n");                /* Enter */
	tell("type\t////\n");                /* not UTF-8 */
	pump(500);
	check(alive() && n_typed == 0, "no keys that do something, and no nonsense");
	if (lost) return;

	check(text_inputs != NULL, "programs can say where their text boxes are");
	if (text_inputs) {
		struct zwp_text_input_v3 *t = zwp_text_input_manager_v3_get_text_input(text_inputs, seat);
		zwp_text_input_v3_add_listener(t, &ti_listener, NULL);
		pump(200);
		n_typed = 0;
		tell(FIST);
		pump(500);
		check(strcmp(boxed, "\u270a\U0001f3fd") == 0 && n_typed == 0, "a text box gets it as text, not as keys");
		zwp_text_input_v3_destroy(t);
	}
	close_window(&w);

	Window xw = x_window(200, 200, 300, 200, false);
	pump(600);
	while (XPending(x)) { XEvent e; XNextEvent(x, &e); }
	tell(ROSE);
	KeySym heard = NoSymbol;
	for (int i = 0; i < 60 && heard == NoSymbol; i++) {
		while (XPending(x)) {
			XEvent e;
			XNextEvent(x, &e);
			if (e.type == MappingNotify) XRefreshKeyboardMapping(&e.xmapping);
			if (e.type == KeyPress && e.xkey.window == xw) heard = XLookupKeysym(&e.xkey, 0);
		}
		pump(20);
	}
	check(heard == 0x0101f339, "an X11 program gets it too");
	pump(500);
	check(x_hears(xw), "and hears its keys after");
	XDestroyWindow(x, xw);
	XFlush(x);
	pump(100);
}

static const struct { const char *name; void (*run)(void); } checks[] = {
	{ "menu-parent", menu_without_parent }, { "menu-lock", menu_behind_lock },
	{ "super-lock", super_after_lock }, { "shell-again", shell_starts_again }, { "shown-again", shown_again }, { "x11-menu-focus", x11_menu_gives_back }, { "x11-hidden", x11_hidden_minimised },
	{ "x11-menu-place", x11_menu_keeps_place }, { "accent", accent_on_open_bars }, { "emoji", emoji_typed },
	{ "hang-up", order_and_hang_up }, { "taskbar", impossible_taskbar },
	{ "full-screen", full_screen_elsewhere }, { "unplug", unplugged_under_panel },     /* last: they change the screens */
};

int main(int argc, char **argv)
{
	dpy = wl_display_connect(NULL);
	if (!dpy) { printf("FAIL could not connect to redstar-comp\n"); return 1; }
	wl_registry_add_listener(wl_display_get_registry(dpy), &reg_listener, NULL);
	wl_display_roundtrip(dpy);
	ipc = shell_connect();
	if (ipc < 0) { printf("FAIL no shell connection\n"); return 1; }
	if (!vk_mgr || !layers || !decorations || !make_keyboard()) { printf("FAIL redstar-comp lacks what the test needs\n"); return 1; }
	xdg_wm_base_add_listener(wm, &wm_listener, NULL);
	wl_keyboard_add_listener(wl_seat_get_keyboard(seat), &kb_listener, NULL);
	for (int i = 0; i < 100 && !(x = XOpenDisplay(NULL)); i++) usleep(100000);
	if (!x) { printf("FAIL could not open the X display (Xwayland)\n"); return 1; }
	XSetErrorHandler(drop_errors);
	root = DefaultRootWindow(x);
	for (int i = 0; i < 100 && XGetSelectionOwner(x, A("_NET_WM_CM_S0")) == None; i++) pump(20);
	pump(300);
	for (size_t i = 0; i < sizeof checks / sizeof checks[0] && !lost; i++)
		if (argc < 2 || strcmp(argv[1], checks[i].name) == 0) checks[i].run();
	printf("%d passed, %d failed\n", passed, failed);
	return failed ? 1 : 0;
}
