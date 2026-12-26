/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * keys: presses keys inside redstar-comp with a virtual keyboard (zwp_virtual_keyboard_v1, as wtype does, and as
 * compositor/test/inputtest.c does), for shell/test/in-session.sh: Alt+Tab held, Super+Tab, Escape. Unlike wtype it
 * uses the usual US key map, so Alt is Alt to the compositor (wtype makes a map of its own for the keys it types).
 *
 *   keys STEP...      +NAME holds a key, -NAME lets it go, NAME taps it, ~MS waits; a key held at the end is let go
 *                     NAME: alt, super, shift, ctrl, tab, esc, enter, left, right, up, down, f2, f5, delete, ., a letter
 *                     or a digit
 *                     @X,Y moves the pointer there (a virtual pointer, zwlr_virtual_pointer_v1), in the layout's
 *                     pixels on a screen of @@W,H (default 1280,720, set before the first @X,Y); click and
 *                     rclick press and let go of the left or right button there, +button and -button hold and let
 *                     go of the left one (a drag: +button @X,Y ~100 @X2,Y2 -button)
 *   keys +alt tab ~800 tab ~800 -alt
 *   keys @1200,700 ~1500
 *
 * It keeps its keyboard until it ends, so what it pressed isn't cut short by the keyboard going away.
 */
#define _GNU_SOURCE
#include <linux/input-event-codes.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>

/* the virtual keyboard isn't in wayland-protocols: its few requests, by hand (request order = opcodes) */
extern const struct wl_interface zwp_virtual_keyboard_v1_interface;
static const struct wl_interface *no_types[8];
static const struct wl_interface *vk_create_types[] = { &wl_seat_interface, &zwp_virtual_keyboard_v1_interface };
static const struct wl_message vk_manager_requests[] = { { "create_virtual_keyboard", "on", vk_create_types } };
static const struct wl_message vk_requests[] = {
	{ "keymap", "uhu", no_types }, { "key", "uuu", no_types }, { "modifiers", "uuuu", no_types }, { "destroy", "", no_types },
};
const struct wl_interface zwp_virtual_keyboard_v1_interface = { "zwp_virtual_keyboard_v1", 1, 4, vk_requests, 0, NULL };
static const struct wl_interface vk_manager_interface = { "zwp_virtual_keyboard_manager_v1", 1, 1, vk_manager_requests, 0, NULL };

/* the virtual pointer (wlr-virtual-pointer-unstable-v1), by hand too: create_virtual_pointer, then motion_absolute
 * (opcode 1) and frame (4) */
extern const struct wl_interface zwlr_virtual_pointer_v1_interface;
static const struct wl_interface *vp_create_types[] = { &wl_seat_interface, &zwlr_virtual_pointer_v1_interface };
static const struct wl_message vp_manager_requests[] = { { "create_virtual_pointer", "?on", vp_create_types }, { "destroy", "", no_types } };
static const struct wl_message vp_requests[] = {
	{ "motion", "uff", no_types }, { "motion_absolute", "uuuuu", no_types }, { "button", "uuu", no_types },
	{ "axis", "uuf", no_types }, { "frame", "", no_types }, { "axis_source", "u", no_types }, { "axis_stop", "uu", no_types },
	{ "axis_discrete", "uufi", no_types }, { "destroy", "", no_types },
};
const struct wl_interface zwlr_virtual_pointer_v1_interface = { "zwlr_virtual_pointer_v1", 1, 9, vp_requests, 0, NULL };
static const struct wl_interface vp_manager_interface = { "zwlr_virtual_pointer_manager_v1", 1, 2, vp_manager_requests, 0, NULL };
static struct wl_proxy *vp_mgr, *vp;
static uint32_t screen_w = 1280, screen_h = 720;

static struct wl_display *dpy;
static struct wl_seat *seat;
static struct wl_proxy *vk_mgr, *vk;
static uint32_t mod_shift, mod_ctrl, mod_alt, mod_logo, mods_down;
static uint32_t held[16];
static int nheld;

static void global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t v)
{
	(void)d; (void)v;
	if (!strcmp(iface, wl_seat_interface.name) && !seat) seat = wl_registry_bind(r, name, &wl_seat_interface, 1);
	else if (!strcmp(iface, vk_manager_interface.name)) vk_mgr = wl_registry_bind(r, name, &vk_manager_interface, 1);
	else if (!strcmp(iface, vp_manager_interface.name)) vp_mgr = wl_registry_bind(r, name, &vp_manager_interface, 1);
}
static void global_remove(void *d, struct wl_registry *r, uint32_t n) { (void)d; (void)r; (void)n; }
static const struct wl_registry_listener reg_listener = { .global = global, .global_remove = global_remove };

static uint32_t now_ms(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return (uint32_t)(t.tv_sec * 1000 + t.tv_nsec / 1000000);
}

static void wait_ms(int ms)
{
	wl_display_flush(dpy);
	usleep((useconds_t)ms * 1000);
}

static uint32_t code_of(const char *name)
{
	static const struct { const char *name; uint32_t code; } keys[] = {
		{ "alt", KEY_LEFTALT }, { "super", KEY_LEFTMETA }, { "shift", KEY_LEFTSHIFT }, { "ctrl", KEY_LEFTCTRL },
		{ "tab", KEY_TAB }, { "esc", KEY_ESC }, { "enter", KEY_ENTER }, { "left", KEY_LEFT }, { "right", KEY_RIGHT },
		{ "up", KEY_UP }, { "down", KEY_DOWN }, { "f10", KEY_F10 }, { "f6", KEY_F6 }, { ".", KEY_DOT }, { "space", KEY_SPACE }, { "f2", KEY_F2 }, { "f5", KEY_F5 }, { "delete", KEY_DELETE },
	};
	for (size_t i = 0; i < sizeof keys / sizeof keys[0]; i++) if (!strcmp(keys[i].name, name)) return keys[i].code;
	/* one letter or digit: its key on a US keyboard (typing a password into the lock screen) */
	static const uint32_t letters[26] = { KEY_A, KEY_B, KEY_C, KEY_D, KEY_E, KEY_F, KEY_G, KEY_H, KEY_I, KEY_J, KEY_K,
		KEY_L, KEY_M, KEY_N, KEY_O, KEY_P, KEY_Q, KEY_R, KEY_S, KEY_T, KEY_U, KEY_V, KEY_W, KEY_X, KEY_Y, KEY_Z };
	static const uint32_t digits[10] = { KEY_0, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9 };
	if (name[0] >= 'a' && name[0] <= 'z' && !name[1]) return letters[name[0] - 'a'];
	if (name[0] >= '0' && name[0] <= '9' && !name[1]) return digits[name[0] - '0'];
	return 0;
}

/* a virtual keyboard reports which modifiers are held itself: the compositor doesn't work them out from the keys */
static void key(uint32_t code, bool down)
{
	wl_proxy_marshal_flags(vk, 1, NULL, 1, 0, now_ms(), code, down ? WL_KEYBOARD_KEY_STATE_PRESSED : WL_KEYBOARD_KEY_STATE_RELEASED);
	uint32_t bit = code == KEY_LEFTSHIFT ? mod_shift : code == KEY_LEFTCTRL ? mod_ctrl
		: code == KEY_LEFTALT ? mod_alt : code == KEY_LEFTMETA ? mod_logo : 0;
	if (bit) {
		mods_down = down ? (mods_down | bit) : (mods_down & ~bit);
		wl_proxy_marshal_flags(vk, 2, NULL, 1, 0, mods_down, 0u, 0u, 0u);
	}
	wait_ms(40);
}

int main(int argc, char **argv)
{
	dpy = wl_display_connect(NULL);
	if (!dpy) { fprintf(stderr, "keys: no Wayland display\n"); return 1; }
	struct wl_registry *reg = wl_display_get_registry(dpy);
	wl_registry_add_listener(reg, &reg_listener, NULL);
	wl_display_roundtrip(dpy);
	if (!vk_mgr || !seat) { fprintf(stderr, "keys: the compositor offers no virtual keyboard\n"); return 1; }

	vk = wl_proxy_marshal_flags(vk_mgr, 0, &zwp_virtual_keyboard_v1_interface, 1, 0, seat, NULL);
	struct xkb_context *ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
	struct xkb_rule_names names = { .rules = "evdev", .model = "pc105", .layout = "us" };
	struct xkb_keymap *km = ctx ? xkb_keymap_new_from_names(ctx, &names, XKB_KEYMAP_COMPILE_NO_FLAGS) : NULL;
	char *map = km ? xkb_keymap_get_as_string(km, XKB_KEYMAP_FORMAT_TEXT_V1) : NULL;
	if (!map) { fprintf(stderr, "keys: no key map from xkbcommon\n"); return 1; }
	mod_shift = 1u << xkb_keymap_mod_get_index(km, XKB_MOD_NAME_SHIFT);
	mod_ctrl = 1u << xkb_keymap_mod_get_index(km, XKB_MOD_NAME_CTRL);
	mod_alt = 1u << xkb_keymap_mod_get_index(km, XKB_MOD_NAME_ALT);
	mod_logo = 1u << xkb_keymap_mod_get_index(km, XKB_MOD_NAME_LOGO);
	size_t size = strlen(map) + 1;
	int fd = memfd_create("keymap", MFD_CLOEXEC);
	if (fd < 0 || write(fd, map, size) != (ssize_t)size) { fprintf(stderr, "keys: keymap file\n"); return 1; }
	wl_proxy_marshal_flags(vk, 0, NULL, 1, 0, (uint32_t)XKB_KEYMAP_FORMAT_TEXT_V1, fd, (uint32_t)size);
	wl_display_roundtrip(dpy);
	wait_ms(100);

	for (int i = 1; i < argc; i++) {
		const char *a = argv[i];
		if (a[0] == '~') { wait_ms(atoi(a + 1)); continue; }
		if (a[0] == '@' && a[1] == '@') { sscanf(a + 2, "%u,%u", &screen_w, &screen_h); continue; }
		if (a[0] == '@') {
			unsigned x = 0, y = 0;
			if (!vp_mgr) { fprintf(stderr, "keys: the compositor offers no virtual pointer\n"); return 1; }
			if (!vp) vp = wl_proxy_marshal_flags(vp_mgr, 0, &zwlr_virtual_pointer_v1_interface, 1, 0, seat, NULL);
			sscanf(a + 1, "%u,%u", &x, &y);
			wl_proxy_marshal_flags(vp, 1, NULL, 1, 0, now_ms(), x, y, screen_w, screen_h);
			wl_proxy_marshal_flags(vp, 4, NULL, 1, 0);
			wait_ms(40);
			continue;
		}
		if (!strcmp(a, "click") || !strcmp(a, "rclick") || !strcmp(a, "+button") || !strcmp(a, "-button")) {
			if (!vp_mgr) { fprintf(stderr, "keys: the compositor offers no virtual pointer\n"); return 1; }
			if (!vp) vp = wl_proxy_marshal_flags(vp_mgr, 0, &zwlr_virtual_pointer_v1_interface, 1, 0, seat, NULL);
			uint32_t b = a[0] == 'r' ? BTN_RIGHT : BTN_LEFT;
			bool down = a[0] != '-', up = a[0] != '+';
			/* button (opcode 2): time, button, state (1 pressed, 0 released) */
			if (down) { wl_proxy_marshal_flags(vp, 2, NULL, 1, 0, now_ms(), b, 1u); wl_proxy_marshal_flags(vp, 4, NULL, 1, 0); wait_ms(40); }
			if (up) { wl_proxy_marshal_flags(vp, 2, NULL, 1, 0, now_ms(), b, 0u); wl_proxy_marshal_flags(vp, 4, NULL, 1, 0); wait_ms(40); }
			continue;
		}
		bool hold = a[0] == '+', let_go = a[0] == '-';
		uint32_t code = code_of(hold || let_go ? a + 1 : a);
		if (!code) { fprintf(stderr, "keys: no key called %s\n", a); return 2; }
		if (hold) { key(code, true); if (nheld < 16) held[nheld++] = code; }
		else if (let_go) {
			key(code, false);
			for (int j = 0; j < nheld; j++) if (held[j] == code) held[j] = held[--nheld];
		} else { key(code, true); key(code, false); }
	}
	while (nheld > 0) key(held[--nheld], false);
	wait_ms(100);
	wl_display_disconnect(dpy);
	return 0;
}
