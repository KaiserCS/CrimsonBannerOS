/*
 * redstar-comp — Crimson Banner OS's Wayland compositor (wlroots 0.20).
 *
 * Phase 2 of the Wayland plan: it replaces redstar-wm + picom. Red Star's shell and apps still talk X11, through a
 * rootless Xwayland this compositor runs; native Wayland apps work too (xdg-shell), with Crimson Banner title bars.
 *
 *   redstar-comp [-d] [-- command args…]
 *
 * Runs nested (as a window on another Wayland or X11 desktop) or on the hardware from a text console, whichever
 * wlroots finds. The command (normally Red Star itself) starts with DISPLAY and WAYLAND_DISPLAY pointing here; the
 * compositor quits when it exits.
 *
 * What it does, matching redstar-wm:
 *   • title bars drawn by the compositor (title, minimise / maximise / close; double-click maximises),
 *     3 px borders, resize from the edges, soft shadows on framed windows that aren't maximised or full screen;
 *   • virtual desktops: each window is on one (or on all); the shell switches, adds and moves (Task View);
 *   • night light: the shell's warm tint as each screen's gamma ramp;
 *   • click to focus and raise; the desktop window stays at the bottom and full screen; docks and notifications on top;
 *   • Alt+drag moves, Alt+right-drag resizes, dragging to the top edge maximises, to the left/right edge snaps half,
 *     to a corner a quarter, with a preview of where it will go in the shell's accent;
 *   • pen tablets and touchscreens (pentouch.c): as themselves for programs that know them, else as the mouse;
 *   • Alt+F4 closes; Ctrl+Alt+Backspace quits; Ctrl+Alt+F1…F12 switch consoles when running on the hardware;
 *   • for X11 apps it keeps the EWMH bits the Red Star shell reads: _NET_WORKAREA (minus the taskbar's strut),
 *     _NET_FRAME_EXTENTS, _NET_MOVERESIZE_WINDOW (snapping), _NET_CLOSE_WINDOW, and the compositing-manager selection
 *     (so translucent windows are drawn translucent).
 *
 * Borrowed patterns: wlroots' tinywl (public domain), Cage (MIT) and Sway (MIT). Licence: GPL-3.0-or-later.
 */
#define _GNU_SOURCE
#include <assert.h>
#include <dirent.h>
#include <drm_fourcc.h>
#include <getopt.h>
#include "version.h"
#include <math.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/wait.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <strings.h>
#include <sys/stat.h>
#include <linux/input-event-codes.h>
#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

#include <cairo.h>
#include <wayland-server-core.h>
#include <wayland-server-protocol.h>
#include <xkbcommon/xkbcommon.h>
#include <xcb/xcb.h>
#include <xcb/xcb_icccm.h>

#include <wlr/backend.h>
#include <wlr/backend/session.h>
#include <wlr/backend/headless.h>
#include <wlr/backend/libinput.h>
#include <libinput.h>
#include <wlr/backend/multi.h>
#include <wlr/interfaces/wlr_buffer.h>
#include <wlr/render/allocator.h>
#include <wlr/render/pixman.h>
#include <wlr/render/wlr_renderer.h>
#include <wlr/render/wlr_texture.h>
#include <wlr/types/wlr_buffer.h>
#include <wlr/types/wlr_compositor.h>
#include <wlr/types/wlr_cursor.h>
#include <wlr/types/wlr_data_device.h>
#include <wlr/types/wlr_input_device.h>
#include <wlr/types/wlr_keyboard.h>
#include <wlr/types/wlr_output.h>
#include <wlr/types/wlr_output_layout.h>
#include <wlr/types/wlr_pointer.h>
#include <wlr/types/wlr_primary_selection.h>
#include <wlr/types/wlr_primary_selection_v1.h>
#include <wlr/types/wlr_scene.h>
#include <wlr/types/wlr_seat.h>
#include <wlr/types/wlr_subcompositor.h>
#include <wlr/types/wlr_switch.h>
#include <wlr/types/wlr_viewporter.h>
#include <wlr/types/wlr_xcursor_manager.h>
#include <wlr/types/wlr_cursor_shape_v1.h>
#include <wlr/types/wlr_idle_inhibit_v1.h>
#include <wlr/types/wlr_idle_notify_v1.h>
#include <wlr/types/wlr_xdg_decoration_v1.h>
#include <wlr/types/wlr_server_decoration.h>
#include <wlr/types/wlr_xdg_foreign_registry.h>
#include <wlr/types/wlr_xdg_foreign_v1.h>
#include <wlr/types/wlr_xdg_foreign_v2.h>
#include <wlr/types/wlr_xdg_output_v1.h>
#include <wlr/types/wlr_xdg_shell.h>
#include <wlr/util/box.h>
#include <wlr/util/edges.h>
#include <wlr/util/log.h>
#include <wlr/xwayland.h>
#include <wlr/types/wlr_output_management_v1.h>
#ifdef HAVE_NIGHT_COLOR_TRANSFORM
#include <wlr/render/color.h>
#endif
#include <wlr/types/wlr_screencopy_v1.h>
#include <wlr/types/wlr_export_dmabuf_v1.h>
#include <wlr/types/wlr_ext_image_capture_source_v1.h>
#include <wlr/types/wlr_ext_foreign_toplevel_list_v1.h>
#include <wlr/types/wlr_ext_image_copy_capture_v1.h>
#include <wlr/types/wlr_linux_dmabuf_v1.h>
#include <wlr/types/wlr_data_control_v1.h>
#include <wlr/types/wlr_xdg_activation_v1.h>
#include <wlr/interfaces/wlr_keyboard.h>
#include <wlr/types/wlr_virtual_keyboard_v1.h>
#include <wlr/types/wlr_session_lock_v1.h>
#include <wlr/types/wlr_layer_shell_v1.h>
#include <wlr/types/wlr_input_method_v2.h>
#include <wlr/types/wlr_text_input_v3.h>
#include <wlr/types/wlr_virtual_pointer_v1.h>
#include <wlr/types/wlr_relative_pointer_v1.h>
#include <wlr/types/wlr_pointer_constraints_v1.h>
#include <wlr/util/region.h>

#include "glassblur.h"
#include "nested.h"
#include "pentouch.h"
#include "simulated-input.h"
#include "titlebar.h"

/* ───────────────────────── types ───────────────────────── */

enum kind { K_NORMAL, K_DIALOG, K_DESKTOP, K_DOCK, K_NOTIFY, K_SPLASH, K_UTILITY, K_LOCK };
enum part { P_NONE, P_CLIENT, P_TITLE, P_MIN, P_MAX, P_CLOSE, P_EDGE };
enum grab { G_NONE, G_MOVE, G_RESIZE, G_BUTTON };

struct server;

struct view {
	struct wlr_ext_foreign_toplevel_handle_v1 *share_handle;
	struct wlr_scene *share_scene;
	struct wlr_ext_image_capture_source_v1 *share_source;
	struct wl_list link;                /* server->views, front = top of the stack */
	struct server *server;
	bool x11;
	struct wlr_xdg_toplevel *xdg;
	struct wlr_xwayland_surface *xs;
	bool unmanaged;                     /* X11 override-redirect: menus, tooltips — drawn as they are */

	struct wlr_scene_tree *tree;        /* the frame: at (x - side, y - top) */
	struct wlr_scene_tree *content;     /* the client's surfaces, inside the frame */
	struct wlr_scene_buffer *titlebar;
	struct wlr_scene_rect *border[3];   /* left, right, bottom */
	struct wlr_scene_buffer *glass_side[3];   /* the same on glass chrome: painted as the bar is (titlebar_glass_side) */
	int sides_w, sides_h, sides_active; /* what they were last drawn for (-1: draw again) */
	struct wlr_scene_tree *shadow;
	struct wlr_scene_buffer *shadow_part[8];
	struct wlr_buffer *kept[4];         /* the title bar's and glass sides' pictures (buffer_keep) */
	struct glass_pane *glass;           /* what's behind it, softened, where it's see-through (view_glass) */

	int x, y, w, h;                     /* the client area, layout coordinates */
	struct wlr_box saved;               /* before maximise / full screen / snap */
	bool mapped, decorated, maximized, fullscreen, minimized, snapped;
	bool tablet_filled;                 /* maximised by tablet mode, not by anyone: goes back when that ends */
	int zone;                           /* where it's snapped (enum zone) */
	enum kind kind;
	int hover;                          /* title-bar button under the pointer */
	int title_w, title_active, title_hover;   /* what the title bar was last drawn for */
	char title[256];
	char token[48];                     /* the shell's own identity for its window (see token_take) */
	uint32_t strut[4];                  /* X11 _NET_WM_STRUT(_PARTIAL): left, right, top, bottom */
	uint32_t id;                        /* native windows: the shell knows them as (1 << 32) + id */
	bool announced;                     /* the shell was told about it */
	bool fading;                        /* fading in after it appeared */
	bool bare;                          /* the shell asked for no frame (its switcher, splash…) */
	bool panel;                         /* one of the shell's panels (crimson-panels): above the taskbar, on top */
	int anchor;                         /* a panel's right edge (layout x); 0: centred */
	int centre;                         /* or the x it's centred on, in the middle of that screen's height */
	int desk;                           /* the virtual desktop it's on, from 0; -1: on every desktop */
	char screen[64];                    /* the screen the shell was last told it's on */
	char dock_output[64];               /* a shell's taskbar or desktop: the screen it was given (none: where it is) */
	int dock_refused_w, dock_refused_h; /* a taskbar's own smaller size, already answered once with its edge's */
	int dock_overhang;                  /* a taskbar at the foot: how far above its strut it reaches (Start's banner) */
	struct timespec fade_start;
	uint32_t drawn;                     /* commits of its surface: a picture of it is out of date when this moved */
	bool thumb_layers;                  /* its last picture had more than one surface (video in a sub-surface…):
	                                       those commit unseen here, so it's always taken again */

	struct wl_listener map, unmap, commit, destroy;
	struct wl_listener request_move, request_resize, request_maximize, request_minimize, request_fullscreen;
	struct wl_listener set_title, set_app_id;
	/* X11 only */
	struct wl_listener associate, dissociate, request_configure, request_activate, set_decorations,
		set_window_type, set_geometry;
};

struct popup {
	struct server *server;
	struct wlr_xdg_popup *popup;
	struct wlr_scene_tree *wrapper;     /* a window's menus: drawn above every window (see new_popup); none for a submenu */
	struct wlr_scene_tree *tree;        /* the menu itself, a submenu's inside its parent menu's */
	struct view *root;                  /* the window it's from; NULL for a submenu, which moves with its parent menu */
	int glass_radius;                   /* its corners where it's a pane of our glass, else 0 (popup_glass_radius) */
	struct glass_pane *glass;
	struct wl_list link;                /* server->popups */
	struct wl_listener commit, destroy, reposition;
};

struct decoration {
	struct wlr_xdg_toplevel_decoration_v1 *deco;
	struct wl_listener destroy, request_mode, commit;
};

struct output {
	struct wl_list link;
	struct server *server;
	struct wlr_output *wlr;
	struct wlr_scene_output *scene_output;
	bool in_layout;
	bool lock_submitted, lock_presented;
	uint32_t lock_seq;
	struct wl_listener present;
	struct wl_listener frame, request_state, destroy, scene_destroy;
	/* layer-shell surfaces (the on-screen keyboard): the room they keep (left, right, top, bottom) and the area
	 * they were last fitted into, so they're configured again only when it changes */
	int ls_excl[4];
	struct wlr_box ls_base;
};

struct keyboard {
	struct wl_list link;
	struct server *server;
	struct wlr_keyboard *wlr;
	struct wl_listener modifiers, key, destroy;
	bool own_keymap;                    /* a virtual keyboard's: left as it is */
};

/* a switch of the computer's: its lid, or whether it's folded into a tablet */
struct fold_switch {
	struct server *server;
	bool on;
	struct wl_listener toggle, destroy;
};

struct server {
	struct wlr_ext_foreign_toplevel_list_v1 *share_list;
	struct wl_listener share_request;
	bool software;                 /* drawing with pixman: no GPU renderer could be made */
	struct wl_display *display;
	struct wl_event_loop *loop;
	struct wlr_backend *backend;
	struct wlr_session *session;
	struct wlr_renderer *renderer;
	struct wlr_allocator *allocator;
	struct wlr_compositor *compositor;
	struct wlr_scene *scene;
	struct glass_blur *blur;                /* what shows through glass (glassblur.c) */
	struct wlr_scene_output_layout *scene_layout;
	struct wlr_output_layout *layout;
	struct wl_list outputs, views, keyboards, popups;

	struct wlr_scene_rect *background;
	struct wlr_scene_tree *l_desktop, *l_normal, *l_top, *l_full, *l_unmanaged, *l_drag;
	/* layer-shell's four layers: background, bottom (both under the windows), top (over them, under a full-screen
	 * one) and overlay (over everything but the lock) */
	struct wlr_scene_tree *l_ls[4];
	struct wlr_layer_shell_v1 *layer_shell;
	struct wl_list layers;                  /* struct layer_surf */
	struct wl_listener new_layer_surface;
	/* an input method (the on-screen keyboard) and the programs' text boxes (text-input v3), joined here */
	struct wlr_input_method_manager_v2 *im_manager;
	struct wlr_text_input_manager_v3 *ti_manager;
	struct wlr_input_method_v2 *im;
	struct wl_list text_inputs;             /* struct text_input */
	struct wl_listener new_input_method, new_text_input, im_commit, im_destroy, kb_focus_change;
	/* The desktop and the lock occupy mutually exclusive scene trees. */
	struct wlr_scene_tree *desktop_scene, *l_lock;
	struct wlr_scene_rect *lock_cover;
	bool locked, lock_pending;
	bool tablet, tablet_fills;              /* tablet mode, and whether windows fill the screen in it */
	uint32_t tablet_edges;                  /* the edges a finger sweeps in from (WLR_EDGE_*) */
	bool fold_reported, folded;             /* the hardware's tablet switch */
	struct wlr_session_lock_v1 *ext_lock;
	struct wl_list lock_views;
	struct wl_listener new_lock, lock_surface, lock_unlock, lock_destroy;
	/* the clipboard history: while the shell watches, text copied anywhere is read and handed to it, and it can
	 * put an earlier text back as the clipboard (an offer of our own, so it needs no window of the shell's) */
	bool clip_watch;
	struct clip_read *clip_read;
	char *clip_in;                          /* a text the shell is sending in parts */
	size_t clip_in_len;
	struct typing *typing;                  /* emoji on their way into the window with the keyboard (type_begin) */

	struct wlr_xdg_shell *xdg_shell;
	struct wlr_xdg_decoration_manager_v1 *deco_mgr;
	struct wlr_server_decoration_manager *kde_deco_mgr;
	/* games and 3D programs: raw mouse movement (relative pointer) and the pointer held in place or kept in a window
	   (pointer constraints); Xwayland needs both for X11 games that grab the mouse (Minecraft) */
	struct wlr_relative_pointer_manager_v1 *relative_pointer;
	struct wlr_pointer_constraints_v1 *constraints;
	struct wlr_pointer_constraint_v1 *constraint;       /* the one in force, if any */
	struct wl_listener new_constraint;
	struct pentouch *pentouch;              /* pen tablets and touchscreens */
	struct wlr_seat *seat;
	struct wlr_cursor *cursor;
	struct wlr_xcursor_manager *xcursor;
	double mouse_scale;
	bool natural_scroll;
	struct wl_list touchpads;
	char pad_options[4]; /* tap, natural scrolling, disable while typing: 0 default, 1 on, 2 off */
	const char *cursor_name;

	/* idle: the shell asks for "idle-start" after so many seconds without input; programs can hold it off (videos) */
	struct wlr_idle_notifier_v1 *idle_notifier;
	struct wl_listener new_inhibitor;
	int inhibitors, shell_inhibit;          /* idle-inhibit-v1 surfaces; the shell's own "inhibit 1" */
	int idle_timeout;                       /* seconds, 0: never */
	int64_t last_input_ms;
	struct wl_event_source *idle_timer;
	bool idle, dpms_off;

	/* keyboard layout from System Settings → Region & keyboard ("keymap"); NULL: XKB_DEFAULT_* or the system's */
	char *kb_layout, *kb_variant, *kb_options;

	struct view *focused;
	enum grab grab;
	struct view *grab_view;
	double grab_x, grab_y;
	double press_x, press_y;           /* where the last button went down (a client's move starts from there) */
	int buttons_down;
	/* The surface a button went down in keeps the pointer until every button is up (the implicit grab every
	   desktop has): a text selection dragged over the title bar, the desktop or another window stays with its
	   program, and the release reaches it. Its origin on the screen, to give it coordinates of its own. */
	struct wlr_surface *press_surface;
	double press_ox, press_oy;
	struct wlr_box grab_box;
	uint32_t grab_edges;
	int grab_button_part;
	int snap_zone;                      /* where a dragged window would snap if dropped now (ZONE_*) */
	struct wlr_scene_buffer *snap_preview;
	struct view *last_click_view;
	uint32_t last_click_time;
	struct view *hover_view;            /* the window whose title-bar buttons are lit */

	struct wlr_box workarea;            /* every screen together minus struts (taskbars), for X11's _NET_WORKAREA */
	uint64_t workarea_sig;              /* each screen's own work area, summed up: refit when it changes */
	int ndesk, curdesk;                 /* virtual desktops: how many, and the one shown */
	float night[3];                     /* night light: red, green, blue multipliers (all 1: off) */
	bool night_on;

	struct wlr_xwayland *xwayland;
	xcb_connection_t *xcb;
	xcb_window_t xroot, xcm_owner;
	struct wl_event_source *xcb_source;

	pid_t child;
	int exit_code;

	/* the Red Star shell's connection (compositor/README: the IPC lines) */
	int ipc_fd;
	char ipc_path[108];
	struct wl_event_source *ipc_source;
	struct wl_list ipc_clients;
	uint32_t next_id;
	uint64_t last_active;
	char last_stack[2048];
	bool shell_shortcuts;               /* the shell asked for Super, Alt+Tab… (it draws the Start menu and switcher) */
	bool switching, super_down, super_used;
	uint8_t swallowed[128];             /* keycodes whose press we kept from clients: keep the release too */
	struct wl_event_source *fade_timer;
	struct wlr_output_manager_v1 *output_mgr;
	struct wl_listener output_apply, output_test, xdg_activate, new_virtual_keyboard, new_virtual_pointer;

	struct wl_listener new_kde_decoration;
	struct wl_listener new_output, layout_change, new_input, new_toplevel, new_popup, new_decoration,
		request_cursor, request_selection, request_primary, request_drag, start_drag, cursor_motion,
		cursor_motion_abs, cursor_button, cursor_axis, cursor_frame, xwayland_ready, new_xsurface;
	struct wl_listener request_shape;    /* cursor-shape-v1: a program names its cursor, we draw it */
	struct wl_listener set_selection;
};

/* ───────────────────────── look (matches redstar-wm) ───────────────────────── */

static double ui_scale = 1.0;
static double title_scale = 1.0;        /* the title bars': a quarter larger in tablet mode */
static bool want_fullscreen = true;     /* on another desktop: one full-screen window (-w: an ordinary window) */
static char *host_display;              /* the X11 desktop we run on, if any (DISPLAY is ours once Xwayland is up) */
static int TH = 38, BW = 3, SHADOW = 18;   /* the title bar as tall as the skeuomorphic mockup's */
static int GLASS_BW = TITLE_GLASS_SIDE;    /* glass chrome's sides and foot: a pane round the window, not a hairline */
static int S(int v) { return (int)(v * ui_scale + 0.5); }

static const float C_BG[4] = { 0.10f, 0.10f, 0.12f, 1.0f };
#define HEX(r, g, b) (r) / 255.0, (g) / 255.0, (b) / 255.0
/* The frame (titlebar.c draws its bar; the sides and foot match the bar's foot, so frame and bar are one piece) */
static const double C_BRAND[3] = { HEX(0xc8, 0x10, 0x2e) };          /* the red star: always the brand's red, whatever the accent */
static double C_ACCENT[3] = { HEX(0xc8, 0x10, 0x2e) };     /* the shell's accent ("accent\t#RRGGBB") */
static bool frame_glass;                /* glass chrome ("chrome\tglass\t#RRGGBB"), else brushed metal ("chrome\tmetal") */
static double C_GLASS[3] = { HEX(0x10, 0x10, 0x14) };   /* the glass's tint, as the shell deepened it for white text */
static double glass_opacity = 0.6;      /* the glass's opacity, the taskbar's ("chrome\tglass\t#RRGGBB\t<percent>") */

static int deco_top(struct view *v) { return v->decorated && !v->fullscreen ? TH : 0; }
static int deco_side(struct view *v) { return v->decorated && !v->fullscreen && !v->maximized ? (frame_glass ? GLASS_BW : BW) : 0; }

static void view_update_decorations(struct view *v);
static struct view *view_from_xdg_toplevel(struct wlr_xdg_toplevel *t);
static void view_apply_geometry(struct view *v);
static void popups_follow(struct view *v);
static void focus_view(struct view *v);
static void update_workarea(struct server *srv);
static void x11_set_frame_extents(struct view *v);
static void x11_read_strut(struct view *v);
static void shell_changed(struct view *v);
static void share_update(struct view *v);
static void share_remove(struct view *v);
static void shell_gone(struct view *v);
static void shell_stack(struct server *s);
static bool positions_get(struct view *v, struct wlr_box *box);
static void positions_put(struct view *v);
static void fade_in(struct view *v);
static bool roles_check(struct view *v);
static void dock_place(struct view *v);
static void set_custom_mode(struct wlr_output *wo, struct wlr_output_state *st, int w, int h, int mhz);
static bool child_of_desktop(struct view *v);
static void update_capabilities(struct server *s);
struct ipc_client;
static void view_refit(struct view *v);
static void tablet_fill(struct view *v);
static void tablet_set(struct server *s, bool on, bool fills, const char *edges);
struct touchpad {
	struct wl_list link;
	struct wl_listener destroy;
	struct libinput_device *device;
};

static void apply_touchpad(struct touchpad *pad, const char *options)
{
	struct libinput_device *d = pad->device;
	libinput_device_config_tap_set_enabled(d, options[0] == '0' ?
		libinput_device_config_tap_get_default_enabled(d) :
		(options[0] == '1' ? LIBINPUT_CONFIG_TAP_ENABLED : LIBINPUT_CONFIG_TAP_DISABLED));
	if (libinput_device_config_scroll_has_natural_scroll(d))
		libinput_device_config_scroll_set_natural_scroll_enabled(d, options[1] == '0' ?
			libinput_device_config_scroll_get_default_natural_scroll_enabled(d) : options[1] == '1');
	if (libinput_device_config_dwt_is_available(d))
		libinput_device_config_dwt_set_enabled(d, options[2] == '0' ?
			libinput_device_config_dwt_get_default_enabled(d) :
			(options[2] == '1' ? LIBINPUT_CONFIG_DWT_ENABLED : LIBINPUT_CONFIG_DWT_DISABLED));
}

static void touchpad_destroy(struct wl_listener *listener, void *data)
{
	(void)data;
	struct touchpad *pad = wl_container_of(listener, pad, destroy);
	wl_list_remove(&pad->destroy.link);
	wl_list_remove(&pad->link);
	free(pad);
}

static void track_touchpad(struct server *s, struct wlr_input_device *dev)
{
	if (!wlr_input_device_is_libinput(dev)) return;
	struct libinput_device *d = wlr_libinput_get_device_handle(dev);
	if (!d || libinput_device_config_tap_get_finger_count(d) <= 0) return;
	struct touchpad *pad = calloc(1, sizeof(*pad));
	if (!pad) return;
	pad->device = d;
	pad->destroy.notify = touchpad_destroy;
	wl_signal_add(&dev->events.destroy, &pad->destroy);
	wl_list_insert(&s->touchpads, &pad->link);
	apply_touchpad(pad, s->pad_options);
}

static void shell_tablet_line(struct server *s, struct ipc_client *only);
static void desk_switch(struct server *s, int d, struct view *keep);
static void shell_desk_line(struct view *v, struct ipc_client *only);
static void night_set(struct server *s, struct ipc_client *c, char *arg);
static bool token_take(struct view *v, const char *title);
static void shell_token_line(struct view *v, struct ipc_client *only);
static void role_command(struct server *s, char *arg, bool owner);
static void lock_set(struct server *s, bool on);
static int64_t mono_ms(void);
static void dock_place(struct view *v);
static void shell_screen_line(struct view *v, struct ipc_client *only);
static bool stack_listed(struct view *v);
static bool native_listed(struct view *v);
static uint64_t view_shell_id(struct view *v);
static void clip_read_end(struct server *s);
static void clip_selection_read(struct server *s);
static void clip_in_part(struct server *s, const char *b64);
static void clip_in_end(struct server *s);
static void type_begin(struct server *s, const char *b64);
static void type_end(struct server *s);
static void outputs_describe(struct server *s, struct ipc_client *c);
static void output_set_from_ipc(struct server *s, struct ipc_client *c, char *args);
static void outputs_save(struct server *s);
static void output_manager_update(struct server *s);

/* ───────────────────────── cairo-backed buffers (title bars, shadows) ───────────────────────── */

struct cairo_buffer {
	struct wlr_buffer base;
	cairo_surface_t *surface;
};

static void cbuf_destroy(struct wlr_buffer *b)
{
	struct cairo_buffer *cb = wl_container_of(b, cb, base);
	cairo_surface_destroy(cb->surface);
	free(cb);
}

static bool cbuf_begin(struct wlr_buffer *b, uint32_t flags, void **data, uint32_t *format, size_t *stride)
{
	(void)flags;
	struct cairo_buffer *cb = wl_container_of(b, cb, base);
	*data = cairo_image_surface_get_data(cb->surface);
	*stride = cairo_image_surface_get_stride(cb->surface);
	*format = DRM_FORMAT_ARGB8888;
	return true;
}

static void cbuf_end(struct wlr_buffer *b) { (void)b; }

static const struct wlr_buffer_impl cbuf_impl = {
	.destroy = cbuf_destroy,
	.begin_data_ptr_access = cbuf_begin,
	.end_data_ptr_access = cbuf_end,
};

static struct cairo_buffer *cbuf_create(int w, int h)
{
	struct cairo_buffer *cb = calloc(1, sizeof *cb);
	if (!cb) return NULL;
	cb->surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
	wlr_buffer_init(&cb->base, &cbuf_impl, w, h);
	return cb;
}

/* Holds a picture of ours while it's on the screen. The scene lets go of one once it's a texture, but what's behind
 * a pane of glass is drawn from the pictures (glassblur.c), so they have to stay. b NULL: lets go. */
static void buffer_keep(struct wlr_buffer **slot, struct wlr_buffer *b)
{
	if (b) wlr_buffer_lock(b);
	if (*slot) wlr_buffer_unlock(*slot);
	*slot = b;
}

/* One shadow picture, sliced into 8 parts (corners + stretched edges) for every framed window. */
static struct cairo_buffer *shadow_image;
static int SH_TILE;                     /* the shadow image is SH_TILE × SH_TILE: 2 × SHADOW + 2 */

static void make_shadow_image(void)
{
	SH_TILE = 2 * SHADOW + 2;
	shadow_image = cbuf_create(SH_TILE, SH_TILE);
	cairo_t *cr = cairo_create(shadow_image->surface);
	/* a soft rectangle: stacked rounded rects with falling alpha approximate a blur */
	for (int i = SHADOW; i > 0; i--) {
		double a = 0.30 * pow(1.0 - (double)i / SHADOW, 2.2) / SHADOW * 3.0;
		double inset = SHADOW - i;
		cairo_set_source_rgba(cr, 0, 0, 0, a);
		cairo_rectangle(cr, inset, inset + 3, SH_TILE - 2 * inset, SH_TILE - 2 * inset - 3);
		cairo_fill(cr);
	}
	cairo_destroy(cr);
	cairo_surface_flush(shadow_image->surface);
	wlr_buffer_lock(&shadow_image->base);        /* for good: see buffer_keep */
}

static bool no_input(struct wlr_scene_buffer *b, double *sx, double *sy)
{
	(void)b; (void)sx; (void)sy;
	return false;
}

/* ───────────────────────── title bar ───────────────────────── */

/* The title bar is drawn by titlebar.c (brushed metal, a glossy accent rule, the star, an engraved title and keycap
 * buttons, dark or light with the theme); here is only what it needs to know about the window. */
static bool frame_light;                /* the shell's theme ("theme\tlight|dark"): the title bars follow it */

/* A window that can't be resized: its minimum and maximum sizes are the same */
static bool fixed_size(struct view *v)
{
	if (v->x11) {
		xcb_size_hints_t *h = v->xs ? v->xs->size_hints : NULL;
		return h && h->min_width > 0 && h->min_width == h->max_width && h->min_height == h->max_height;
	}
	if (v->xdg) {
		struct wlr_xdg_toplevel_state *st = &v->xdg->current;
		return st->min_width > 0 && st->min_width == st->max_width && st->min_height == st->max_height;
	}
	return false;
}

/* Popups (dialogs, tool windows, splashes) and windows that can't be resized aren't maximised or snapped to half
 * the screen, whoever asks: the title bar, a double-click, Super+Up, a drag to an edge, the program itself. */
static bool can_maximize(struct view *v)
{
	return v->kind == K_NORMAL && !v->unmanaged && !fixed_size(v);
}

/* The title bar's buttons, from the right: Close; Maximise (when it can be); Minimise (main windows only). -1: none */
static void title_buttons(struct view *v, int fw, int *x_min, int *x_max, int *x_close)
{
	int slot;
	titlebar_slots(fw, title_scale, can_maximize(v), v->kind == K_NORMAL, frame_glass, &slot, x_min, x_max, x_close);
}

/* How a window's frame looks now: its bar's look, which glass chrome's sides and foot share. */
static void title_look_for(struct view *v, int fw, bool active, struct title_look *l)
{
	*l = (struct title_look){
		.width = fw, .height = TH, .scale = title_scale, .active = active, .maximized = v->maximized,
		.light = frame_light, .hover = v->hover == P_MIN ? TITLE_MIN : v->hover == P_MAX ? TITLE_MAX
			: v->hover == P_CLOSE ? TITLE_CLOSE : TITLE_NONE,
		.title = v->title,
		.accent = { C_ACCENT[0], C_ACCENT[1], C_ACCENT[2] },
		.brand = { C_BRAND[0], C_BRAND[1], C_BRAND[2] },
		.glass = frame_glass,
		.tint = { C_GLASS[0], C_GLASS[1], C_GLASS[2] },
		.opacity = glass_opacity,
		.side = deco_side(v),
	};
	titlebar_slots(fw, title_scale, can_maximize(v), v->kind == K_NORMAL, frame_glass, &l->slot, &l->x_min, &l->x_max,
		&l->x_close);
}

/* Glass chrome's sides and foot: three buffers painted as one pane with the bar, drawn again when the frame's size
 * or the window's focus changes (or the chrome does: sides_w = -1). The left and right sides stop above the foot, so
 * no corner is painted twice. */
static void draw_glass_sides(struct view *v, int fw, int fh, int top, int side)
{
	bool active = v->server->focused == v;
	bool have = v->glass_side[0] && v->glass_side[1] && v->glass_side[2];
	if (have && v->sides_w == fw && v->sides_h == fh && v->sides_active == active) return;
	v->sides_w = fw;
	v->sides_h = fh;
	v->sides_active = active;
	struct title_look l;
	title_look_for(v, fw, active, &l);
	int tall = fh - top - side > 0 ? fh - top - side : 1;
	struct { int x, y, w, h; } part[3] = {
		{ 0, top, side, tall }, { fw - side, top, side, tall }, { 0, fh - side, fw, side },
	};
	for (int i = 0; i < 3; i++) {
		struct cairo_buffer *cb = cbuf_create(part[i].w, part[i].h);
		if (!cb) continue;
		cairo_t *cr = cairo_create(cb->surface);
		titlebar_glass_side(cr, &l, fh, part[i].x, part[i].y);
		cairo_destroy(cr);
		cairo_surface_flush(cb->surface);
		buffer_keep(&v->kept[1 + i], &cb->base);
		if (v->glass_side[i]) wlr_scene_buffer_set_buffer(v->glass_side[i], &cb->base);
		else v->glass_side[i] = wlr_scene_buffer_create(v->tree, &cb->base);
		wlr_buffer_drop(&cb->base);
		if (v->glass_side[i]) wlr_scene_node_set_position(&v->glass_side[i]->node, part[i].x, part[i].y);
	}
}

static void draw_titlebar(struct view *v)
{
	int fw = v->w + 2 * deco_side(v);
	bool active = v->server->focused == v;
	if (fw < 1) fw = 1;
	if (v->title_w == fw && v->title_active == active && v->title_hover == v->hover && v->titlebar &&
		v->titlebar->buffer) {
		return;
	}
	v->title_w = fw;
	v->title_active = active;
	v->title_hover = v->hover;

	struct cairo_buffer *cb = cbuf_create(fw, TH);
	cairo_t *cr = cairo_create(cb->surface);
	struct title_look l;
	title_look_for(v, fw, active, &l);
	titlebar_paint(cr, &l);
	cairo_destroy(cr);
	cairo_surface_flush(cb->surface);
	buffer_keep(&v->kept[0], &cb->base);

	if (v->titlebar) {
		wlr_scene_buffer_set_buffer(v->titlebar, &cb->base);
	} else {
		v->titlebar = wlr_scene_buffer_create(v->tree, &cb->base);
	}
	wlr_buffer_drop(&cb->base);
}

/* Which part of a framed window is at frame-relative (fx, fy). */
static int frame_part(struct view *v, double fx, double fy, uint32_t *edges)
{
	int side = deco_side(v), top = deco_top(v);
	int fw = v->w + 2 * side, fh = v->h + top + side;
	*edges = WLR_EDGE_NONE;
	if (!v->decorated || v->fullscreen) return P_CLIENT;
	if (!v->maximized) {
		int grip = side > S(4) ? side : S(4);
		if (fx < grip) *edges |= WLR_EDGE_LEFT;
		if (fx >= fw - grip) *edges |= WLR_EDGE_RIGHT;
		if (fy < S(4)) *edges |= WLR_EDGE_TOP;
		if (fy >= fh - grip) *edges |= WLR_EDGE_BOTTOM;
	}
	if (fy < top) {
		int x_close, x_max, x_min;
		title_buttons(v, fw, &x_min, &x_max, &x_close);
		if (fy >= S(4) || *edges == WLR_EDGE_NONE) {
			if (fx >= x_close) return P_CLOSE;
			if (x_max >= 0 && fx >= x_max) return P_MAX;
			if (x_min >= 0 && fx >= x_min) return P_MIN;
		}
		if (*edges) return P_EDGE;
		return P_TITLE;
	}
	if (*edges) return P_EDGE;
	return P_CLIENT;
}

/* ───────────────────────── views ───────────────────────── */

static struct wlr_surface *view_surface(struct view *v)
{
	if (v->x11) return v->xs ? v->xs->surface : NULL;
	return v->xdg ? v->xdg->base->surface : NULL;
}

static struct wlr_scene_tree *layer_for(struct view *v)
{
	struct server *s = v->server;
	if (v->kind == K_LOCK) return s->l_lock;
	if (v->unmanaged) return s->l_unmanaged;
	if (v->fullscreen && s->focused == v) return s->l_full;
	if (v->panel) return s->l_top;
	switch (v->kind) {
	case K_DESKTOP: return s->l_desktop;
	case K_DOCK:
	case K_NOTIFY:
	case K_SPLASH: return s->l_top;
	default: return s->l_normal;
	}
}

static struct wlr_output *output_for_view(struct view *v)
{
	struct server *s = v->server;
	struct wlr_output *o = wlr_output_layout_output_at(s->layout, v->x + v->w / 2.0, v->y + v->h / 2.0);
	if (!o) o = wlr_output_layout_get_center_output(s->layout);
	return o;
}

static struct wlr_box output_box_for(struct view *v)
{
	struct wlr_box box = {0};
	struct wlr_output *o = output_for_view(v);
	if (o) wlr_output_layout_get_box(v->server->layout, o, &box);
	return box;
}

static struct wlr_output *output_named(struct server *s, const char *name)
{
	struct wlr_output_layout_output *lo;
	if (!name || !*name) return NULL;
	wl_list_for_each(lo, &s->layout->outputs, link) if (strcmp(lo->output->name, name) == 0) return lo->output;
	return NULL;
}

/* the first screen: the shell's notifications go there */
static struct wlr_output *output_first(struct server *s)
{
	if (wl_list_empty(&s->layout->outputs)) return NULL;
	struct wlr_output_layout_output *lo = wl_container_of(s->layout->outputs.next, lo, link);
	return lo->output;
}

static struct wlr_output *output_at_cursor(struct server *s)
{
	struct wlr_output *o = wlr_output_layout_output_at(s->layout, s->cursor->x, s->cursor->y);
	return o ? o : wlr_output_layout_get_center_output(s->layout);
}

/* The work area of one screen: the screen minus the taskbars on it (each screen has its own taskbar, which keeps
 * its space on its own screen only). */
/* The screen minus the windows' struts (taskbars), without the layer surfaces' room. */
static struct wlr_box workarea_views_on(struct server *s, struct wlr_output *o)
{
	struct wlr_box box = {0};
	if (o) wlr_output_layout_get_box(s->layout, o, &box);
	if (box.width <= 0) { wlr_output_layout_get_box(s->layout, NULL, &box); return box; }
	int l = 0, r = 0, t = 0, b = 0;
	struct view *v;
	wl_list_for_each(v, &s->views, link) {
		if (!v->mapped || !(v->strut[0] || v->strut[1] || v->strut[2] || v->strut[3])) continue;
		if (output_for_view(v) != o) continue;
		if ((int)v->strut[0] > l) l = v->strut[0];
		if ((int)v->strut[1] > r) r = v->strut[1];
		if ((int)v->strut[2] > t) t = v->strut[2];
		if ((int)v->strut[3] > b) b = v->strut[3];
	}
	struct wlr_box wa = { box.x + l, box.y + t, box.width - l - r, box.height - t - b };
	return wa.width < 100 || wa.height < 100 ? box : wa;
}

/* The work area: the screen minus its taskbar and the room layer surfaces keep (the on-screen keyboard). */
static struct wlr_box workarea_on(struct server *s, struct wlr_output *o)
{
	struct wlr_box wa = workarea_views_on(s, o);
	struct output *out = o ? o->data : NULL;
	if (!out) return wa;
	const int *e = out->ls_excl;
	struct wlr_box less = { wa.x + e[0], wa.y + e[2], wa.width - e[0] - e[1], wa.height - e[2] - e[3] };
	return less.width < 100 || less.height < 100 ? wa : less;
}

/* The work area on the view's screen: the screen minus its taskbar. */
static struct wlr_box workarea_for(struct view *v)
{
	return workarea_on(v->server, output_for_view(v));
}

/* Which edge of a screen the shell's taskbar on it runs along, as the struts count them: 0 left, 1 right, 2 top,
 * 3 bottom (3 when there's none). */
static int dock_edge_on(struct server *s, struct wlr_output *o)
{
	struct view *v;
	wl_list_for_each(v, &s->views, link) {
		if (!v->mapped || v->x11 || v->kind != K_DOCK || output_for_view(v) != o) continue;
		for (int i = 0; i < 4; i++) if (v->strut[i]) return i;
	}
	return 3;
}

static void set_cursor(struct server *s, const char *name)
{
	if (s->cursor_name && strcmp(s->cursor_name, name) == 0) return;
	s->cursor_name = name;
	wlr_cursor_set_xcursor(s->cursor, s->xcursor, name);
}

/* Moves the frame and asks the client for its new size. */
static void view_apply_geometry(struct view *v)
{
	if (!v->tree || v->unmanaged) return;           /* an X11 menu places itself */
	int side = deco_side(v), top = deco_top(v);
	wlr_scene_node_set_position(&v->tree->node, v->x - side, v->y - top);
	popups_follow(v);
	shell_screen_line(v, NULL);
	if (v->x11) {
		if (v->xs) wlr_xwayland_surface_configure(v->xs, v->x, v->y, v->w > 0 ? v->w : 1, v->h > 0 ? v->h : 1);
		x11_set_frame_extents(v);
	} else if (v->xdg && v->xdg->base->initialized) {
		/* a panel sizes itself to what it shows (0×0: the client chooses) */
		wlr_xdg_toplevel_set_size(v->xdg, v->panel || v->w < 0 ? 0 : v->w, v->panel || v->h < 0 ? 0 : v->h);
	}
	view_update_decorations(v);
}

/* The pane of softened background under a window that can be see-through: a framed one's (all of it on glass chrome,
 * else inside its frame), the taskbar, the shell's panels and its notifications. The shell's other frameless windows
 * and programs that draw their own frame are left alone: they can be any shape. One that turns out to be solid costs
 * nothing, as the pane under it isn't drawn. */
static void view_glass(struct view *v)
{
	bool sign = v->panel && v->kind == K_NOTIFY;                /* smoked glass of its own, nearly solid */
	bool framed = v->decorated && (v->kind == K_NORMAL || v->kind == K_DIALOG);
	bool shells = !v->x11 && !sign && (v->panel || v->kind == K_DOCK || v->kind == K_NOTIFY);
	if (!v->content || (!framed && !shells)) { glass_pane_hide(v->glass); return; }
	if (!v->glass) glass_pane_create(v->server->blur, v->tree, &v->glass);
	if (!v->glass) return;
	int side = deco_side(v), top = deco_top(v);
	struct wlr_box box = { side, top, v->w, v->h };
	int round_top = 0, round_foot = 0;
	if (framed && frame_glass) {
		box = (struct wlr_box){ 0, 0, v->w + 2 * side, v->h + top + side };
		round_top = side > 0 ? (int)(8 * title_scale + 0.5) : 0;            /* titlebar.c's corners */
	} else if (v->kind == K_DOCK) {
		box.y += v->dock_overhang;                      /* Start's banner stands on the bar; round it is nothing */
		box.height -= v->dock_overhang;
	} else if (shells) round_top = round_foot = S(v->panel ? 14 : 12);      /* .crimson-panel's and .toast's corners */
	glass_pane_place(v->glass, &box, round_top, round_foot);
	/* over the window's shadow, under the rest of it */
	if (v->shadow) wlr_scene_node_place_above(glass_pane_node(v->glass), &v->shadow->node);
}

static void view_update_decorations(struct view *v)
{
	if (!v->tree) return;
	bool show = v->decorated && !v->fullscreen;
	int side = deco_side(v), top = deco_top(v);
	int fw = v->w + 2 * side, fh = v->h + top + side;

	/* the client inside the frame. An xdg window's content tree starts at its window geometry: wlroots' xdg scene
	 * tree already moves the surface up and left by the geometry's offset (a self-drawn window's shadow margin), so
	 * it isn't subtracted again here; doing so put such windows up and left of where they were placed or snapped */
	if (v->content) wlr_scene_node_set_position(&v->content->node, side, top);

	if (show) {
		draw_titlebar(v);
		wlr_scene_node_set_enabled(&v->titlebar->node, true);
		wlr_scene_node_set_position(&v->titlebar->node, 0, 0);
		/* glass: the sides and foot painted as the bar is; metal: plain rects in the bar's foot colour */
		bool glass_sides = frame_glass && side > 0;
		if (glass_sides) draw_glass_sides(v, fw, fh, top, side);
		for (int i = 0; i < 3; i++)
			if (v->glass_side[i]) wlr_scene_node_set_enabled(&v->glass_side[i]->node, glass_sides);
		float bc[4];
		titlebar_border(frame_light, bc);
		for (int i = 0; i < 3; i++) {
			if (!v->border[i]) v->border[i] = wlr_scene_rect_create(v->tree, 1, 1, bc);
			wlr_scene_rect_set_color(v->border[i], bc);
			wlr_scene_node_set_enabled(&v->border[i]->node, side > 0 && !glass_sides);
		}
		if (side > 0 && !glass_sides) {
			wlr_scene_rect_set_size(v->border[0], side, fh - top);
			wlr_scene_node_set_position(&v->border[0]->node, 0, top);
			wlr_scene_rect_set_size(v->border[1], side, fh - top);
			wlr_scene_node_set_position(&v->border[1]->node, fw - side, top);
			wlr_scene_rect_set_size(v->border[2], fw, side);
			wlr_scene_node_set_position(&v->border[2]->node, 0, fh - side);
		}
	} else {
		if (v->titlebar) wlr_scene_node_set_enabled(&v->titlebar->node, false);
		for (int i = 0; i < 3; i++) {
			if (v->border[i]) wlr_scene_node_set_enabled(&v->border[i]->node, false);
			if (v->glass_side[i]) wlr_scene_node_set_enabled(&v->glass_side[i]->node, false);
		}
	}

	/* the shadow: framed windows that aren't maximised or full screen */
	bool shadow = show && !v->maximized && shadow_image;
	if (shadow && !v->shadow) {
		v->shadow = wlr_scene_tree_create(v->tree);
		wlr_scene_node_lower_to_bottom(&v->shadow->node);
		for (int i = 0; i < 8; i++) {
			v->shadow_part[i] = wlr_scene_buffer_create(v->shadow, &shadow_image->base);
			v->shadow_part[i]->point_accepts_input = no_input;   /* clicks go through the shadow */
		}
	}
	if (v->shadow) {
		wlr_scene_node_set_enabled(&v->shadow->node, shadow);
		if (shadow) {
			int R = SHADOW, T = SH_TILE, c = R + 1;          /* corner size; the middle row/column is 0 px of image */
			/* corners: top-left, top-right, bottom-left, bottom-right; edges: top, bottom, left, right */
			/* corners (c × c) sit just outside the frame's corners; edges stretch the 1 px middle row/column */
			struct { double sx, sy, sw, sh; int dx, dy, dw, dh; } p[8] = {
				{ 0, 0, c, c, -R, -R, c, c },
				{ T - c, 0, c, c, fw - 1, -R, c, c },
				{ 0, T - c, c, c, -R, fh - 1, c, c },
				{ T - c, T - c, c, c, fw - 1, fh - 1, c, c },
				{ c - 1, 0, 1, c, 1, -R, fw - 2, c },
				{ c - 1, T - c, 1, c, 1, fh - 1, fw - 2, c },
				{ 0, c - 1, c, 1, -R, 1, c, fh - 2 },
				{ T - c, c - 1, c, 1, fw - 1, 1, c, fh - 2 },
			};
			for (int i = 0; i < 8; i++) {
				struct wlr_fbox src = { p[i].sx, p[i].sy, p[i].sw, p[i].sh };
				int dw = p[i].dw > 0 ? p[i].dw : 1, dh = p[i].dh > 0 ? p[i].dh : 1;
				wlr_scene_buffer_set_source_box(v->shadow_part[i], &src);
				wlr_scene_buffer_set_dest_size(v->shadow_part[i], dw, dh);
				wlr_scene_node_set_position(&v->shadow_part[i]->node, p[i].dx, p[i].dy);
			}
		}
	}
	view_glass(v);
}

static struct view *view_parent(struct view *v);

static void raise_one(struct view *v)
{
	wl_list_remove(&v->link);
	wl_list_insert(&v->server->views, &v->link);
	wlr_scene_node_raise_to_top(&v->tree->node);
	if (v->x11 && v->xs) wlr_xwayland_surface_restack(v->xs, NULL, XCB_STACK_MODE_ABOVE);
}

/* Raising a window raises its dialogs with it, above it: a dialog the program waits on (a "Delete for good?")
 * must never end up behind its window, which would then look frozen, ignoring every click. */
static void view_raise(struct view *v)
{
	if (!v->tree || v->kind == K_DESKTOP) return;
	raise_one(v);
	/* its dialogs (and theirs), in the order they were stacked so the top one stays on top; collected first, as
	 * raising reorders the list */
	struct view *kids[16];
	int n = 0;
	struct view *c;
	wl_list_for_each_reverse(c, &v->server->views, link) {
		if (n == 16) break;
		if (c == v || !c->mapped || !c->tree || c->minimized || c->kind != K_DIALOG) continue;
		for (struct view *p = view_parent(c); p; p = view_parent(p)) if (p == v) { kids[n++] = c; break; }
	}
	for (int i = 0; i < n; i++) raise_one(kids[i]);
}

static void view_set_activated(struct view *v, bool on)
{
	if (v->x11) { if (v->xs) wlr_xwayland_surface_activate(v->xs, on); }
	else if (v->xdg) wlr_xdg_toplevel_set_activated(v->xdg, on);
}

/* A program's pointer constraint is in force while it has both the pointer and the keyboard: switching to another
 * window (Alt+Tab, Super) always lets the pointer go. */
static void update_constraint(struct server *s)
{
	struct wlr_surface *focus = s->seat->pointer_state.focused_surface;
	struct wlr_pointer_constraint_v1 *c = NULL;
	if (focus && focus == s->seat->keyboard_state.focused_surface)
		c = wlr_pointer_constraints_v1_constraint_for_surface(s->constraints, focus, s->seat);
	if (c == s->constraint) return;
	if (s->constraint) wlr_pointer_constraint_v1_send_deactivated(s->constraint);
	s->constraint = c;
	if (c) wlr_pointer_constraint_v1_send_activated(c);
}

static void input_grabs_end(struct server *s)
{
	if (wlr_seat_keyboard_has_grab(s->seat)) wlr_seat_keyboard_end_grab(s->seat);
	if (wlr_seat_pointer_has_grab(s->seat)) wlr_seat_pointer_end_grab(s->seat);
	if (wlr_seat_touch_has_grab(s->seat)) wlr_seat_touch_end_grab(s->seat);
}

static void keyboard_enter(struct server *s, struct wlr_surface *surface)
{
	struct wlr_keyboard *kb = wlr_seat_get_keyboard(s->seat);
	/* twice at most: a program behind the lock can open a menu that keeps the keyboard, and the lock screen needs it */
	for (int i = 0; i < 2; i++) {
		if (kb) wlr_seat_keyboard_notify_enter(s->seat, surface, kb->keycodes, kb->num_keycodes, &kb->modifiers);
		else wlr_seat_keyboard_notify_enter(s->seat, surface, NULL, 0, NULL);
		if (!s->locked || s->seat->keyboard_state.focused_surface == surface) break;
		input_grabs_end(s);
	}
	update_constraint(s);
}

struct constraint_ref {
	struct server *s;
	struct wlr_pointer_constraint_v1 *c;
	struct wl_listener destroy;
};

static void constraint_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct constraint_ref *r = wl_container_of(l, r, destroy);
	struct server *s = r->s;
	if (s->constraint == r->c) {
		/* unlocked: the pointer goes where the program asked, if it said (inside its window) */
		struct wlr_pointer_constraint_v1 *c = r->c;
		if (c->current.cursor_hint.enabled && c->surface == s->seat->pointer_state.focused_surface) {
			double dx = s->cursor->x - s->seat->pointer_state.sx, dy = s->cursor->y - s->seat->pointer_state.sy;
			wlr_cursor_warp(s->cursor, NULL, dx + c->current.cursor_hint.x, dy + c->current.cursor_hint.y);
		}
		s->constraint = NULL;
	}
	wl_list_remove(&r->destroy.link);
	free(r);
}

static void new_constraint(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, new_constraint);
	struct constraint_ref *r = calloc(1, sizeof *r);
	if (!r) return;
	r->s = s;
	r->c = data;
	r->destroy.notify = constraint_destroy;
	wl_signal_add(&r->c->events.destroy, &r->destroy);
	update_constraint(s);
}

/* ───────────────────────── virtual desktops ─────────────────────────
 * Each window is on one desktop (desk, from 0) or on all of them (-1: the shell's desktop, docks, toasts, menus). Only
 * the shown desktop's windows are drawn; the shell lists them all (stack) with the desktop each is on (on-desktop). */
static bool view_sticky(struct view *v)
{
	return v->unmanaged || v->desk < 0 || v->panel || v->kind == K_DESKTOP || v->kind == K_DOCK || v->kind == K_NOTIFY || v->kind == K_SPLASH
		|| v->kind == K_LOCK;
}

static bool view_on_desk(struct view *v) { return view_sticky(v) || v->desk == v->server->curdesk; }

/* drawn when it's neither minimised nor on another desktop (and its menus with it) */
static void view_show_state(struct view *v)
{
	if (!v->tree) return;
	wlr_scene_node_set_enabled(&v->tree->node, !v->minimized && view_on_desk(v));
	popups_follow(v);
}

static void focus_view(struct view *v)
{
	struct server *s = v ? v->server : NULL;
	if (!v || !v->mapped || v->minimized) return;
	if (s->ext_lock || s->locked != (v->kind == K_LOCK)) return;          /* locked: only the lock screen gets the keyboard */
	if (!v->unmanaged && !view_on_desk(v)) desk_switch(s, v->desk, v);     /* on another desktop: go there */
	if (v->unmanaged) {
		/* menus and popups that ask for the keyboard get it without changing the active window */
		struct wlr_surface *surf = view_surface(v);
		if (surf) keyboard_enter(s, surf);
		return;
	}
	struct view *prev = s->focused;
	if (prev != v) {
		s->focused = v;
		if (prev) {
			view_set_activated(prev, false);
			if (prev->fullscreen && prev->tree) wlr_scene_node_reparent(&prev->tree->node, layer_for(prev));
			view_update_decorations(prev);
		}
	}
	view_raise(v);
	if (v->fullscreen && v->tree) wlr_scene_node_reparent(&v->tree->node, layer_for(v));
	view_set_activated(v, true);
	view_update_decorations(v);
	struct wlr_surface *surf = view_surface(v);
	if (surf) keyboard_enter(s, surf);
	shell_stack(s);
}

/* The window to focus when the active one goes away: the top visible normal one, else the desktop. */
static void focus_next(struct server *s, struct view *except)
{
	if (s->ext_lock) return;
	struct view *v, *desktop = NULL;
	wl_list_for_each(v, &s->views, link) {
		if (v == except || !v->mapped || v->minimized || v->unmanaged || !view_on_desk(v)) continue;
		if (s->locked != (v->kind == K_LOCK)) continue;
		if (v->kind == K_DESKTOP) { if (!desktop) desktop = v; continue; }
		if (v->kind == K_DOCK || v->kind == K_NOTIFY) continue;
		focus_view(v);
		return;
	}
	if (desktop) focus_view(desktop);
	else {
		s->focused = NULL;
		wlr_seat_keyboard_notify_clear_focus(s->seat);
		update_constraint(s);
		shell_stack(s);
	}
}

static void view_set_maximized(struct view *v, bool on)
{
	if (v->kind == K_DESKTOP || v->fullscreen || v->maximized == on) return;
	v->tablet_filled = false;               /* from here on it's whoever asks who chose its size */
	if (on && !can_maximize(v)) {
		/* a popup asked to be maximised: it's told it isn't, so its own maximise state stays right */
		if (!v->x11 && v->xdg && v->xdg->base->initialized) wlr_xdg_surface_schedule_configure(v->xdg->base);
		return;
	}
	if (on) {
		if (!v->snapped) v->saved = (struct wlr_box){ v->x, v->y, v->w, v->h };
		v->maximized = true;
		v->snapped = false;
		struct wlr_box wa = workarea_for(v);
		v->x = wa.x;
		v->y = wa.y + (v->decorated ? TH : 0);
		v->w = wa.width;
		v->h = wa.height - (v->decorated ? TH : 0);
	} else {
		v->maximized = false;
		if (v->saved.width > 0) { v->x = v->saved.x; v->y = v->saved.y; v->w = v->saved.width; v->h = v->saved.height; }
	}
	if (v->x11) { if (v->xs) wlr_xwayland_surface_set_maximized(v->xs, on, on); }
	else if (v->xdg) wlr_xdg_toplevel_set_maximized(v->xdg, on);
	view_apply_geometry(v);
	shell_changed(v);
}

static void view_set_fullscreen(struct view *v, bool on)
{
	if (v->fullscreen == on || v->kind == K_DESKTOP) return;
	if (on) {
		if (!v->maximized && !v->snapped) v->saved = (struct wlr_box){ v->x, v->y, v->w, v->h };
		struct wlr_box ob = {0};
		/* on the screen the program names (a slide show on the projector), else the one it's on */
		if (!v->x11 && v->xdg && v->xdg->requested.fullscreen && v->xdg->requested.fullscreen_output)
			wlr_output_layout_get_box(v->server->layout, v->xdg->requested.fullscreen_output, &ob);
		if (wlr_box_empty(&ob)) ob = output_box_for(v);
		v->fullscreen = true;
		v->x = ob.x; v->y = ob.y; v->w = ob.width; v->h = ob.height;
	} else {
		v->fullscreen = false;
		if (v->maximized || (v->snapped && v->zone)) view_refit(v);
		else if (v->saved.width > 0) {
			v->x = v->saved.x; v->y = v->saved.y; v->w = v->saved.width; v->h = v->saved.height;
		}
	}
	if (v->x11) { if (v->xs) wlr_xwayland_surface_set_fullscreen(v->xs, on); }
	else if (v->xdg) wlr_xdg_toplevel_set_fullscreen(v->xdg, on);
	if (v->tree) wlr_scene_node_reparent(&v->tree->node, layer_for(v));
	view_apply_geometry(v);
	shell_changed(v);
}

static void view_set_minimized(struct view *v, bool on)
{
	if (v->kind == K_DESKTOP || v->minimized == on) return;
	v->minimized = on;
	view_show_state(v);
	if (v->x11 && v->xs) wlr_xwayland_surface_set_minimized(v->xs, on);
	if (on) {
		if (v->server->focused == v) {
			view_set_activated(v, false);
			v->server->focused = NULL;
			focus_next(v->server, v);
		}
	} else focus_view(v);
	shell_changed(v);
	shell_stack(v->server);
}

/* Where a window can snap, as on Windows: a half (left, right), the whole work area (top), or a quarter (corners). */
enum { ZONE_NONE, ZONE_LEFT, ZONE_RIGHT, ZONE_TOP, ZONE_TL, ZONE_TR, ZONE_BL, ZONE_BR };
static const char *ZONE_NAMES[] = { "none", "left", "right", "maximize", "top-left", "top-right", "bottom-left", "bottom-right" };

/* The part of the work area a zone covers (frames included). */
static struct wlr_box zone_box(struct wlr_box wa, int zone)
{
	int hw = wa.width / 2, hh = wa.height / 2;
	switch (zone) {
	case ZONE_LEFT: return (struct wlr_box){ wa.x, wa.y, hw, wa.height };
	case ZONE_RIGHT: return (struct wlr_box){ wa.x + hw, wa.y, wa.width - hw, wa.height };
	case ZONE_TL: return (struct wlr_box){ wa.x, wa.y, hw, hh };
	case ZONE_TR: return (struct wlr_box){ wa.x + hw, wa.y, wa.width - hw, hh };
	case ZONE_BL: return (struct wlr_box){ wa.x, wa.y + hh, hw, wa.height - hh };
	case ZONE_BR: return (struct wlr_box){ wa.x + hw, wa.y + hh, wa.width - hw, wa.height - hh };
	default: return wa;
	}
}

/* The zone under the pointer while a window is dragged: an edge of the work area, or near one of its corners. */
static int zone_at(struct wlr_box wa, double cx, double cy)
{
	int corner = S(64);
	bool left = cx <= wa.x + 1, right = cx >= wa.x + wa.width - 2, top = cy <= wa.y + 1;
	bool high = cy < wa.y + corner, low = cy > wa.y + wa.height - corner;
	if (left) return high ? ZONE_TL : low ? ZONE_BL : ZONE_LEFT;
	if (right) return high ? ZONE_TR : low ? ZONE_BR : ZONE_RIGHT;
	if (top) return cx < wa.x + corner ? ZONE_TL : cx > wa.x + wa.width - corner ? ZONE_TR : ZONE_TOP;
	return ZONE_NONE;
}

static void ipc_send(struct server *s, struct ipc_client *only, const char *fmt, ...);
static uint64_t view_shell_id(struct view *v);

/* A half or a quarter of the screen (Super+arrows, or a window dropped at an edge or corner). The shell hears of it
 * ("snapped\tID\tZONE"), to offer the other windows for the space left (Snap Assist). */
static void view_snap_zone(struct view *v, int zone, bool tell)
{
	if (v->kind == K_DESKTOP || v->fullscreen || zone == ZONE_NONE || !can_maximize(v)) return;
	if (zone == ZONE_TOP) { view_set_maximized(v, true); return; }
	if (v->maximized) view_set_maximized(v, false);
	if (!v->snapped) v->saved = (struct wlr_box){ v->x, v->y, v->w, v->h };
	v->snapped = true;
	v->zone = zone;
	struct wlr_box b = zone_box(workarea_for(v), zone);
	int top = deco_top(v), side = deco_side(v);
	v->x = b.x + side;
	v->y = b.y + top;
	v->w = b.width - 2 * side;
	v->h = b.height - top - side;
	view_apply_geometry(v);
	if (tell) ipc_send(v->server, NULL, "snapped\t%llu\t%s", (unsigned long long)view_shell_id(v), ZONE_NAMES[zone]);
}

/* The room for windows changed, or the title bars' height: a maximised or snapped one takes its place again. What it
 * goes back to, and who maximised it, stay as they were. */
static void view_refit(struct view *v)
{
	if (v->fullscreen) return;                   /* fitted when it leaves full screen */
	struct wlr_box saved = v->saved;
	bool filled = v->tablet_filled;
	if (v->maximized) {
		v->maximized = false;
		view_set_maximized(v, true);
	} else if (v->snapped) view_snap_zone(v, v->zone, false);
	v->saved = saved;
	v->tablet_filled = filled;
}

static void view_snap(struct view *v, int dir) { view_snap_zone(v, dir < 0 ? ZONE_LEFT : ZONE_RIGHT, false); }

/* The preview of a snap while dragging: the zone, inset a little, a soft wash of the accent with a brighter edge,
 * under the dragged window and over the rest. */
static void snap_preview_hide(struct server *s)
{
	if (s->snap_preview) { wlr_scene_node_destroy(&s->snap_preview->node); s->snap_preview = NULL; }
	s->snap_zone = ZONE_NONE;
}

static void snap_preview_show(struct server *s, struct view *v, int zone)
{
	if (zone == s->snap_zone) return;
	snap_preview_hide(s);
	if (zone == ZONE_NONE || !v->tree) return;
	s->snap_zone = zone;
	struct wlr_box b = zone_box(workarea_for(v), zone);
	int inset = S(6), w = b.width - 2 * inset, h = b.height - 2 * inset;
	if (w <= 0 || h <= 0) return;
	struct cairo_buffer *cb = cbuf_create(w, h);
	if (!cb) return;
	cairo_t *cr = cairo_create(cb->surface);
	double r = S(10), lw = S(2), x0 = lw / 2, y0 = lw / 2, x1 = w - lw / 2, y1 = h - lw / 2;
	cairo_new_sub_path(cr);
	cairo_arc(cr, x1 - r, y0 + r, r, -M_PI / 2, 0);
	cairo_arc(cr, x1 - r, y1 - r, r, 0, M_PI / 2);
	cairo_arc(cr, x0 + r, y1 - r, r, M_PI / 2, M_PI);
	cairo_arc(cr, x0 + r, y0 + r, r, M_PI, 3 * M_PI / 2);
	cairo_close_path(cr);
	cairo_set_source_rgba(cr, C_ACCENT[0], C_ACCENT[1], C_ACCENT[2], 0.24);
	cairo_fill_preserve(cr);
	cairo_set_line_width(cr, lw);
	cairo_set_source_rgba(cr, C_ACCENT[0] + (1 - C_ACCENT[0]) * 0.25, C_ACCENT[1] + (1 - C_ACCENT[1]) * 0.25, C_ACCENT[2] + (1 - C_ACCENT[2]) * 0.25, 0.95);
	cairo_stroke(cr);
	cairo_destroy(cr);
	cairo_surface_flush(cb->surface);
	struct wlr_scene_tree *layer = layer_for(v);
	s->snap_preview = wlr_scene_buffer_create(layer, &cb->base);
	wlr_buffer_drop(&cb->base);
	if (!s->snap_preview) return;
	wlr_scene_node_set_position(&s->snap_preview->node, b.x + inset, b.y + inset);
	wlr_scene_node_place_below(&s->snap_preview->node, &v->tree->node);
}

static void view_close(struct view *v)
{
	if (v->kind == K_DESKTOP) return;
	if (v->x11) { if (v->xs) wlr_xwayland_surface_close(v->xs); }
	else if (v->xdg) wlr_xdg_toplevel_send_close(v->xdg);
}

/* A new window: centred in the work area (dialogs over their parent), shifted a step when it would land exactly
 * on another one. */
static void view_place(struct view *v, bool has_position)
{
	struct server *s = v->server;
	if (v->kind == K_DESKTOP) {
		/* on the screen its role names (the shell's desktop for each screen), else its own */
		struct wlr_box ob = {0};
		struct wlr_output *named = output_named(s, v->dock_output);
		if (named) wlr_output_layout_get_box(s->layout, named, &ob);
		else ob = output_box_for(v);
		if (ob.width <= 0) wlr_output_layout_get_box(s->layout, NULL, &ob);
		v->x = ob.x; v->y = ob.y; v->w = ob.width; v->h = ob.height;
		return;
	}
	/* a new window opens on the screen with the pointer; one that has its place stays on its screen */
	struct wlr_box wa = workarea_on(s, has_position ? output_for_view(v) : output_at_cursor(s));
	if (v->kind == K_NOTIFY && !v->x11 && !v->panel) wa = workarea_on(s, output_first(s));
	if (v->panel && v->centre > 0) {
		struct wlr_output *o = wlr_output_layout_output_at(s->layout, v->centre, s->cursor->y);
		struct wlr_output_layout_output *lo;
		if (!o) wl_list_for_each(lo, &s->layout->outputs, link) {
			struct wlr_box ob;
			wlr_output_layout_get_box(s->layout, lo->output, &ob);
			if (v->centre >= ob.x && v->centre < ob.x + ob.width) { o = lo->output; break; }
		}
		wa = workarea_on(s, o ? o : output_at_cursor(s));
		int gap = S(8);
		if (v->w > wa.width - 2 * gap) v->w = wa.width - 2 * gap;
		if (v->h > wa.height - 2 * gap) v->h = wa.height - 2 * gap;
		v->x = v->centre - v->w / 2;
		if (v->x + v->w > wa.x + wa.width - gap) v->x = wa.x + wa.width - gap - v->w;
		if (v->x < wa.x + gap) v->x = wa.x + gap;
		v->y = wa.y + (wa.height - v->h) / 2;
		return;
	}
	struct wlr_output *panel_on = NULL;
	if (v->panel) {
		/* a panel: on the screen of the taskbar button it belongs to (its anchor), else the pointer's */
		struct wlr_output *o = v->anchor > 0 ? wlr_output_layout_output_at(s->layout, v->anchor - 1, s->cursor->y) : NULL;
		if (!o && v->anchor > 0) {
			struct wlr_output_layout_output *lo;
			wl_list_for_each(lo, &s->layout->outputs, link) {
				struct wlr_box ob;
				wlr_output_layout_get_box(s->layout, lo->output, &ob);
				if (v->anchor - 1 >= ob.x && v->anchor - 1 < ob.x + ob.width) { o = lo->output; break; }
			}
		}
		panel_on = o ? o : output_at_cursor(s);
		wa = workarea_on(s, panel_on);
	}
	if (v->kind == K_NOTIFY && !v->x11 && !v->panel) {
		/* the shell's notification: in the bottom right corner, just above the taskbar (it grows upwards) */
		int gap = S(8);
		v->x = wa.x + wa.width - gap - v->w;
		v->y = wa.y + wa.height - gap - v->h;
		return;
	}
	if (v->panel) {
		/* a panel: its right edge at the taskbar button it belongs to (centred without one), just above the taskbar;
		 * just below it when the taskbar is at the top; beside one at a side, at the foot, where its clock is (a
		 * right edge inside the taskbar at the left puts it GAP clear of that taskbar) */
		int gap = S(8);
		if (v->w > wa.width - 2 * gap) v->w = wa.width - 2 * gap;
		if (v->h > wa.height - 2 * gap) v->h = wa.height - 2 * gap;
		v->x = v->anchor > 0 ? v->anchor - v->w : wa.x + (wa.width - v->w) / 2;
		if (v->x + v->w > wa.x + wa.width - gap) v->x = wa.x + wa.width - gap - v->w;
		if (v->x < wa.x + gap) v->x = wa.x + gap;
		bool from_top = dock_edge_on(s, panel_on) == 2;
		v->y = v->anchor <= 0 ? wa.y + (wa.height - v->h) / 2 : from_top ? wa.y + gap : wa.y + wa.height - gap - v->h;
		return;
	}
	int top = deco_top(v);
	if (v->w > wa.width) v->w = wa.width;
	if (v->h + top > wa.height) v->h = wa.height - top;
	if (has_position) {
		if (v->y - top < wa.y) v->y = wa.y + top;       /* keep the title bar on screen */
		return;
	}
	struct wlr_box saved;
	if (v->kind == K_NORMAL && positions_get(v, &saved)) {
		/* where this app's window was last time (when it still fits on the screens there are now) */
		v->x = saved.x; v->y = saved.y; v->w = saved.width; v->h = saved.height;
		return;
	}
	v->x = wa.x + (wa.width - v->w) / 2;
	v->y = wa.y + (wa.height - v->h - top) / 2 + top;
	if (v->kind != K_NORMAL) return;
	for (int tries = 0; tries < 12; tries++) {
		bool clash = false;
		struct view *o;
		wl_list_for_each(o, &s->views, link) {
			if (o != v && o->mapped && !o->unmanaged && o->kind == K_NORMAL && o->x == v->x && o->y == v->y) { clash = true; break; }
		}
		if (!clash) break;
		v->x += S(28); v->y += S(28);
		if (v->x + v->w > wa.x + wa.width || v->y + v->h > wa.y + wa.height) {
			v->x = wa.x + S(28); v->y = wa.y + top + S(28);
		}
	}
}

/* Builds the frame when a window appears. */
static void view_map(struct view *v, struct wlr_surface *surface)
{
	struct server *s = v->server;
	v->mapped = true;
	v->desk = s->curdesk;                        /* opens on the desktop in use */
	v->tree = wlr_scene_tree_create(layer_for(v));
	v->tree->node.data = v;
	if (v->unmanaged) {
		struct wlr_scene_surface *ss = wlr_scene_surface_create(v->tree, surface);
		v->content = NULL;
		(void)ss;
		wlr_scene_node_set_position(&v->tree->node, v->xs->x, v->xs->y);
		wl_list_insert(&s->views, &v->link);
		if (wlr_xwayland_surface_override_redirect_wants_focus(v->xs)) focus_view(v);
		return;
	}
	if (v->x11) {
		v->content = wlr_scene_tree_create(v->tree);
		wlr_scene_surface_create(v->content, surface);
	} else {
		v->content = wlr_scene_xdg_surface_create(v->tree, v->xdg->base);
		v->xdg->base->data = v->content;
	}
	wl_list_insert(&s->views, &v->link);
	if (v->kind == K_DESKTOP) wlr_scene_node_lower_to_bottom(&v->tree->node);
	view_apply_geometry(v);
	if (v->kind != K_DESKTOP && v->kind != K_DOCK) fade_in(v);
	/* a window that reserves space (the taskbar's, set on the desktop window, possibly before it appeared) */
	if (v->strut[0] || v->strut[1] || v->strut[2] || v->strut[3]) update_workarea(s);
	if (v->kind == K_DOCK || v->kind == K_NOTIFY || v->kind == K_SPLASH) {
		/* panels and toasts don't take the keyboard from the window being used */
		if (v->kind == K_DOCK) update_workarea(s);
		return;
	}
	shell_changed(v);
	shell_desk_line(v, NULL);
	focus_view(v);
}

static void view_unmap(struct view *v)
{
	struct server *s = v->server;
	if (!v->mapped) return;
	positions_put(v);
	share_remove(v);
	shell_gone(v);
	v->mapped = false;
	v->fading = false;
	if (s->grab_view == v) { s->grab = G_NONE; s->grab_view = NULL; snap_preview_hide(s); }
	if (s->last_click_view == v) s->last_click_view = NULL;
	if (s->hover_view == v) s->hover_view = NULL;
	v->hover = P_NONE;
	wl_list_remove(&v->link);
	wl_list_init(&v->link);
	bool was_focused = s->focused == v;
	if (was_focused) s->focused = NULL;
	struct wlr_surface *surface = view_surface(v);
	bool had_keyboard = surface && s->seat->keyboard_state.focused_surface == surface;
	/* shown again, it isn't minimised; and a Wayland window has none of its other states either (xdg_surface) */
	v->minimized = false;
	if (!v->x11) {
		v->maximized = v->fullscreen = v->snapped = v->tablet_filled = false;
		v->zone = ZONE_NONE;
		v->saved = (struct wlr_box){0};
	}
	if (v->tree) wlr_scene_node_destroy(&v->tree->node);
	v->tree = NULL; v->content = NULL; v->titlebar = NULL; v->shadow = NULL;
	memset(v->border, 0, sizeof v->border);
	memset(v->glass_side, 0, sizeof v->glass_side);
	memset(v->shadow_part, 0, sizeof v->shadow_part);
	for (int i = 0; i < 4; i++) buffer_keep(&v->kept[i], NULL);
	v->title_w = -1;
	v->sides_w = -1;
	if (v->strut[0] || v->strut[1] || v->strut[2] || v->strut[3]) update_workarea(s);
	if (was_focused) focus_next(s, v);
	else if (v->unmanaged && had_keyboard) {        /* an X11 menu took the keyboard: back to the window in use */
		if (s->focused) focus_view(s->focused);
		else focus_next(s, v);
	} else shell_stack(s);
}

static void view_set_title(struct view *v, const char *t)
{
	snprintf(v->title, sizeof v->title, "%s", t ? t : "");
	v->title_w = -1;                     /* redraw */
	view_update_decorations(v);
	shell_changed(v);
}

/* The view (and part of it) under the pointer. */
static struct view *view_at(struct server *s, double lx, double ly, struct wlr_surface **surface, double *sx, double *sy,
	int *part, uint32_t *edges)
{
	*surface = NULL;
	*part = P_NONE;
	*edges = 0;
	struct wlr_scene_node *node = wlr_scene_node_at(&s->scene->tree.node, lx, ly, sx, sy);
	if (!node) return NULL;
	if (node->type == WLR_SCENE_NODE_BUFFER) {
		struct wlr_scene_buffer *buf = wlr_scene_buffer_from_node(node);
		struct wlr_scene_surface *ss = wlr_scene_surface_try_from_buffer(buf);
		if (ss) *surface = ss->surface;
	}
	struct wlr_scene_tree *tree = node->parent;
	while (tree && !tree->node.data) tree = tree->node.parent;
	if (!tree) return NULL;
	struct view *v = tree->node.data;
	if (v->unmanaged) { *part = P_CLIENT; return v; }
	if (*surface && v->content) {
		/* inside the client (its own surfaces, popups included): still check the frame's resize grips */
		double fx = lx - (v->x - deco_side(v)), fy = ly - (v->y - deco_top(v));
		uint32_t e;
		int p = frame_part(v, fx, fy, &e);
		int fw = v->w + 2 * deco_side(v), fh = v->h + deco_top(v) + deco_side(v);
		if (p == P_EDGE && fy >= deco_top(v) && fx >= 0 && fx < fw && fy < fh &&
			(fx < deco_side(v) || fx >= v->w + deco_side(v) || fy >= v->h + deco_top(v))) {
			*part = P_EDGE; *edges = e; *surface = NULL;
			return v;
		}
		*part = P_CLIENT;
		return v;
	}
	double fx = lx - (v->x - deco_side(v)), fy = ly - (v->y - deco_top(v));
	*part = frame_part(v, fx, fy, edges);
	*surface = NULL;
	return v;
}

/* ───────────────────────── interactive move / resize ───────────────────────── */

static bool can_grab(struct view *v, enum grab mode)
{
	return !v->fullscreen && v->kind != K_DESKTOP && v->kind != K_DOCK && !(mode == G_RESIZE && v->maximized);
}

static void begin_grab(struct view *v, enum grab mode, uint32_t edges)
{
	struct server *s = v->server;
	if (!can_grab(v, mode)) return;
	s->grab = mode;
	s->grab_view = v;
	s->grab_x = s->cursor->x;
	s->grab_y = s->cursor->y;
	s->grab_box = (struct wlr_box){ v->x, v->y, v->w, v->h };
	s->grab_edges = edges;
	if (mode == G_RESIZE) v->zone = ZONE_NONE;      /* its own size from now on, when the screen's room changes */
	if (mode == G_RESIZE && !v->x11 && v->xdg) wlr_xdg_toplevel_set_resizing(v->xdg, true);
}

static void grab_motion(struct server *s);

/* A client's own title bar asks to be moved or resized (xdg_toplevel.move/resize, or Xwayland's). Clients ask
 * once the pointer has passed their drag threshold, so:
 *  - with no button down any more (a quick flick), it's ignored: starting it would leave the window stuck to the
 *    pointer until the next click;
 *  - it starts from where the button went down, so the window doesn't trail the pointer;
 *  - the client's pointer focus is cleared, so it isn't left thinking the button is still held on its title bar
 *    (it never gets the release, which ends the move here); the next press then reaches it as a fresh one.
 * A pen or finger pressing the title bar becomes the pointer for the rest of the move (pentouch_take_over). */
static void client_grab(struct view *v, enum grab mode, uint32_t edges)
{
	struct server *s = v->server;
	struct wlr_surface *surface = view_surface(v);
	if (s->grab != G_NONE || !can_grab(v, mode)) return;
	if (s->buttons_down <= 0) {
		if (!surface || !pentouch_take_over(s->pentouch, wl_resource_get_client(surface->resource), 0,
			&s->press_x, &s->press_y)) return;
		s->buttons_down = 1;
	}
	begin_grab(v, mode, edges);
	s->grab_x = s->press_x;
	s->grab_y = s->press_y;
	wlr_seat_pointer_notify_clear_focus(s->seat);
	grab_motion(s);
}

static void end_grab(struct server *s)
{
	struct view *v = s->grab_view;
	if (v && s->grab == G_MOVE) {
		/* dropped at an edge or corner: top maximises, the sides take a half, the corners a quarter */
		int zone = zone_at(workarea_for(v), s->cursor->x, s->cursor->y);
		snap_preview_hide(s);
		if (zone != ZONE_NONE) view_snap_zone(v, zone, zone != ZONE_TOP);
		shell_screen_line(v, NULL);
	}
	if (v && s->grab == G_RESIZE && !v->x11 && v->xdg) wlr_xdg_toplevel_set_resizing(v->xdg, false);
	snap_preview_hide(s);
	s->grab = G_NONE;
	s->grab_view = NULL;
}

static void grab_motion(struct server *s)
{
	struct view *v = s->grab_view;
	if (!v) return;
	double dx = s->cursor->x - s->grab_x, dy = s->cursor->y - s->grab_y;
	if (s->grab == G_MOVE) {
		if (v->maximized || v->snapped) {
			if (fabs(dx) < S(8) && fabs(dy) < S(8)) return;
			/* dragging a maximised or snapped window restores it under the pointer */
			double rel = (s->cursor->x - v->x) / (v->w ? v->w : 1);
			if (v->maximized) view_set_maximized(v, false);
			else if (v->saved.width > 0) { v->w = v->saved.width; v->h = v->saved.height; v->snapped = false; }
			v->x = (int)(s->cursor->x - rel * v->w);
			v->y = (int)s->cursor->y + TH / 2;
			s->grab_x = s->cursor->x; s->grab_y = s->cursor->y;
			s->grab_box = (struct wlr_box){ v->x, v->y, v->w, v->h };
			view_apply_geometry(v);
			return;
		}
		v->x = s->grab_box.x + (int)dx;
		v->y = s->grab_box.y + (int)dy;
		if (v->y - deco_top(v) < s->workarea.y) v->y = s->workarea.y + deco_top(v);
		wlr_scene_node_set_position(&v->tree->node, v->x - deco_side(v), v->y - deco_top(v));
		popups_follow(v);
		if (v->x11 && v->xs) wlr_xwayland_surface_configure(v->xs, v->x, v->y, v->w, v->h);
		snap_preview_show(s, v, can_maximize(v) ? zone_at(workarea_for(v), s->cursor->x, s->cursor->y) : ZONE_NONE);
	} else if (s->grab == G_RESIZE) {
		struct wlr_box b = s->grab_box;
		int x = b.x, y = b.y, w = b.width, h = b.height;
		if (s->grab_edges & WLR_EDGE_LEFT) { w = b.width - (int)dx; x = b.x + (int)dx; }
		if (s->grab_edges & WLR_EDGE_RIGHT) w = b.width + (int)dx;
		if (s->grab_edges & WLR_EDGE_TOP) { h = b.height - (int)dy; y = b.y + (int)dy; }
		if (s->grab_edges & WLR_EDGE_BOTTOM) h = b.height + (int)dy;
		int minw = S(160), minh = S(60);
		if (v->x11 && v->xs && v->xs->size_hints) {
			if (v->xs->size_hints->min_width > minw) minw = v->xs->size_hints->min_width;
			if (v->xs->size_hints->min_height > minh) minh = v->xs->size_hints->min_height;
		} else if (!v->x11 && v->xdg) {
			if (v->xdg->current.min_width > minw) minw = v->xdg->current.min_width;
			if (v->xdg->current.min_height > minh) minh = v->xdg->current.min_height;
		}
		if (w < minw) { if (s->grab_edges & WLR_EDGE_LEFT) x -= minw - w; w = minw; }
		if (h < minh) { if (s->grab_edges & WLR_EDGE_TOP) y -= minh - h; h = minh; }
		v->x = x; v->y = y; v->w = w; v->h = h;
		view_apply_geometry(v);
	}
}

/* ───────────────────────── xdg-shell (native Wayland apps) ───────────────────────── */

static void kde_deco_apply(struct wlr_server_decoration *d);

static void xdg_commit(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, commit);
	struct wlr_xdg_toplevel *t = v->xdg;
	v->drawn++;
	if (t->base->initial_commit) {
		/* first commit: answer with a configure (size 0×0 = the client chooses) */
		wlr_xdg_toplevel_set_wm_capabilities(t, XDG_TOPLEVEL_WM_CAPABILITIES_MAXIMIZE |
			XDG_TOPLEVEL_WM_CAPABILITIES_MINIMIZE | XDG_TOPLEVEL_WM_CAPABILITIES_FULLSCREEN);
		wlr_xdg_toplevel_set_size(t, 0, 0);
		/* GTK 4 asks for the server's title bar (KDE's protocol) before its window has a role, when there's no view
		   to give it to yet: look its choice up now */
		struct wlr_server_decoration *kd;
		wl_list_for_each(kd, &v->server->kde_deco_mgr->decorations, link)
			if (kd->surface == t->base->surface) kde_deco_apply(kd);
		return;
	}
	if (!v->mapped) return;
	struct wlr_box g = t->base->geometry;
	if (!v->x11 && v->kind == K_DOCK && (v->strut[0] || v->strut[1] || v->strut[2] || v->strut[3]) &&
		(g.width != v->w || g.height != v->h) && g.width > 0 && t->current.width == v->w && t->current.height == v->h &&
		(g.width != v->dock_refused_w || g.height != v->dock_refused_h)) {
		/* a taskbar that took its edge's size and then picked a smaller one of its own (GTK 4 resizes a window to
		 * its default size whenever that is set again) would leave the rest of the edge bare: it's told the edge's
		 * size again, once for each size it picks, so a client that insists isn't configured over and over */
		v->dock_refused_w = g.width;
		v->dock_refused_h = g.height;
		wlr_xdg_toplevel_set_size(t, v->w, v->h);
		view_update_decorations(v);
		return;
	}
	if (v->kind == K_DOCK && g.width == v->w && g.height == v->h) v->dock_refused_w = v->dock_refused_h = 0;
	if (!v->maximized && !v->fullscreen && (g.width != v->w || g.height != v->h) && g.width > 0) {
		/* the client picked its own size (or finished a resize) */
		if (v->server->grab == G_RESIZE && v->server->grab_view == v && (v->server->grab_edges & WLR_EDGE_LEFT))
			v->x += v->w - g.width;
		if (v->server->grab == G_RESIZE && v->server->grab_view == v && (v->server->grab_edges & WLR_EDGE_TOP))
			v->y += v->h - g.height;
		v->w = g.width;
		v->h = g.height;
		/* a panel (and the shell's notification) grows away from the taskbar */
		if (v->panel || (v->kind == K_NOTIFY && !v->x11)) view_place(v, false);
		wlr_scene_node_set_position(&v->tree->node, v->x - deco_side(v), v->y - deco_top(v));
		popups_follow(v);
	}
	view_update_decorations(v);
}

static void xdg_map(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, map);
	struct wlr_box g = v->xdg->base->geometry;
	v->w = g.width > 0 ? g.width : 640;
	v->h = g.height > 0 ? g.height : 480;
	/* a window with a parent is a dialog — except the shell's own app windows, whose parent is the desktop */
	v->kind = v->xdg->parent && !child_of_desktop(v) ? K_DIALOG : K_NORMAL;
	if (!token_take(v, v->xdg->title)) view_set_title(v, v->xdg->title);
	if (roles_check(v)) {
		/* one of the shell's own windows with a role (its desktop, running natively on Wayland); a frameless one
		 * still gets the state it asked for (the lock screen and slide show are full-screen); a taskbar goes along
		 * its edge, not where a window would */
		if (v->kind == K_DOCK && (v->strut[0] || v->strut[1] || v->strut[2] || v->strut[3])) dock_place(v);
		else view_place(v, false);
		view_map(v, v->xdg->base->surface);
		if (v->kind == K_UTILITY && v->xdg->requested.maximized) view_set_maximized(v, true);
		if (v->kind == K_UTILITY && v->xdg->requested.fullscreen) view_set_fullscreen(v, true);
		if (v->kind == K_LOCK) { view_set_fullscreen(v, true); focus_view(v); }
		return;
	}
	if (v->kind == K_DIALOG) {
		/* a dialog: over its parent */
		struct view *pv = view_from_xdg_toplevel(v->xdg->parent);
		if (pv && pv->mapped) {
			v->x = pv->x + (pv->w - v->w) / 2;
			v->y = pv->y + (pv->h - v->h) / 2;
			view_place(v, true);
		} else view_place(v, false);
	} else view_place(v, false);
	view_map(v, v->xdg->base->surface);
	if (v->token[0]) shell_token_line(v, NULL);
	if (v->xdg->requested.maximized) view_set_maximized(v, true);
	if (v->xdg->requested.fullscreen) view_set_fullscreen(v, true);
	else tablet_fill(v);
}

static void xdg_unmap(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, unmap);
	view_unmap(v);
}

static void xdg_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, destroy);
	view_unmap(v);
	wl_list_remove(&v->commit.link);
	wl_list_remove(&v->map.link);
	wl_list_remove(&v->unmap.link);
	wl_list_remove(&v->destroy.link);
	wl_list_remove(&v->request_move.link);
	wl_list_remove(&v->request_resize.link);
	wl_list_remove(&v->request_maximize.link);
	wl_list_remove(&v->request_minimize.link);
	wl_list_remove(&v->request_fullscreen.link);
	wl_list_remove(&v->set_title.link);
	wl_list_remove(&v->set_app_id.link);
	free(v);
}

static void xdg_request_move(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, request_move);
	client_grab(v, G_MOVE, 0);
}

static void xdg_request_resize(struct wl_listener *l, void *data)
{
	struct wlr_xdg_toplevel_resize_event *e = data;
	struct view *v = wl_container_of(l, v, request_resize);
	client_grab(v, G_RESIZE, e->edges);
}

static void xdg_request_maximize(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, request_maximize);
	if (!v->xdg->base->initialized) return;
	if (!v->mapped) { wlr_xdg_surface_schedule_configure(v->xdg->base); return; }
	view_set_maximized(v, v->xdg->requested.maximized);
	wlr_xdg_surface_schedule_configure(v->xdg->base);   /* the protocol wants an answer even when nothing changes */
}

static void xdg_request_minimize(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, request_minimize);
	if (v->mapped) view_set_minimized(v, true);
}

static void xdg_request_fullscreen(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, request_fullscreen);
	if (!v->xdg->base->initialized) return;
	if (!v->mapped) { wlr_xdg_surface_schedule_configure(v->xdg->base); return; }
	view_set_fullscreen(v, v->xdg->requested.fullscreen);
	wlr_xdg_surface_schedule_configure(v->xdg->base);
}

static void xdg_set_title(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, set_title);
	if (token_take(v, v->xdg->title)) return;          /* the shell naming its window, not a title to show */
	view_set_title(v, v->xdg->title);
	roles_check(v);
}

static void xdg_set_app_id(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, set_app_id);
	shell_changed(v);
}

static void new_toplevel(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, new_toplevel);
	struct wlr_xdg_toplevel *t = data;
	struct view *v = calloc(1, sizeof *v);
	if (!v) return;
	v->server = s;
	v->xdg = t;
	v->decorated = false;               /* until it agrees to server-side decorations */
	v->title_w = -1;
	wl_list_init(&v->link);
	t->base->data = NULL;

	v->commit.notify = xdg_commit;
	wl_signal_add(&t->base->surface->events.commit, &v->commit);
	v->map.notify = xdg_map;
	wl_signal_add(&t->base->surface->events.map, &v->map);
	v->unmap.notify = xdg_unmap;
	wl_signal_add(&t->base->surface->events.unmap, &v->unmap);
	v->destroy.notify = xdg_destroy;
	wl_signal_add(&t->events.destroy, &v->destroy);
	v->request_move.notify = xdg_request_move;
	wl_signal_add(&t->events.request_move, &v->request_move);
	v->request_resize.notify = xdg_request_resize;
	wl_signal_add(&t->events.request_resize, &v->request_resize);
	v->request_maximize.notify = xdg_request_maximize;
	wl_signal_add(&t->events.request_maximize, &v->request_maximize);
	v->request_minimize.notify = xdg_request_minimize;
	wl_signal_add(&t->events.request_minimize, &v->request_minimize);
	v->request_fullscreen.notify = xdg_request_fullscreen;
	wl_signal_add(&t->events.request_fullscreen, &v->request_fullscreen);
	v->set_title.notify = xdg_set_title;
	wl_signal_add(&t->events.set_title, &v->set_title);
	v->set_app_id.notify = xdg_set_app_id;
	wl_signal_add(&t->events.set_app_id, &v->set_app_id);
	v->id = ++s->next_id;

	/* remember the view for decoration and dialog lookups */
	t->base->surface->data = v;
}

static struct view *view_from_xdg_toplevel(struct wlr_xdg_toplevel *t)
{
	return t && t->base && t->base->surface ? t->base->surface->data : NULL;
}

/* Red Star opens its app windows as children of its desktop window (so they stay with it): they are ordinary
 * windows, not dialogs — on the taskbar, in Alt+Tab, with their own place. */
static struct view *view_parent(struct view *v)
{
	if (v->x11) return v->xs && v->xs->parent ? v->xs->parent->data : NULL;
	return v->xdg && v->xdg->parent ? view_from_xdg_toplevel(v->xdg->parent) : NULL;
}

static bool child_of_desktop(struct view *v)
{
	struct view *p = view_parent(v);
	return p && p->kind == K_DESKTOP;
}

/* popups (menus): kept inside the screen */
static void popup_unconstrain(struct wlr_xdg_popup *popup)
{
	struct wlr_xdg_surface *parent = wlr_xdg_surface_try_from_wlr_surface(popup->parent);
	while (parent && parent->role == WLR_XDG_SURFACE_ROLE_POPUP)
		parent = wlr_xdg_surface_try_from_wlr_surface(parent->popup->parent);
	if (!parent || parent->role != WLR_XDG_SURFACE_ROLE_TOPLEVEL) return;
	struct view *v = view_from_xdg_toplevel(parent->toplevel);
	if (!v || !v->tree) return;
	struct wlr_box ob = output_box_for(v);
	struct wlr_box box = { ob.x - v->x, ob.y - v->y, ob.width, ob.height };   /* relative to the window geometry */
	wlr_xdg_popup_unconstrain_from_box(popup, &box);
}

/* where the root window's geometry starts, in layout coordinates (a popup's position is relative to it, and its scene
 * tree is placed from there) */
static void popup_place_wrapper(struct popup *p)
{
	struct view *v = p->root;
	if (!p->wrapper || !v || !v->mapped || !v->xdg) return;
	wlr_scene_node_set_position(&p->wrapper->node, v->x, v->y);
	/* a minimised window, or one on another workspace, takes its menus with it */
	wlr_scene_node_set_enabled(&p->wrapper->node, !v->tree || v->tree->node.enabled);
}

/* a window that moves (dragged, resized from the left or top, placed) takes its open menus along */
static void popups_follow(struct view *v)
{
	struct popup *p;
	wl_list_for_each(p, &v->server->popups, link)
		if (p->root == v) popup_place_wrapper(p);
}

/* Whether a window's menus are panes of glass, by their corners' radius (0: not). Our own programs' are
 * (crimson-gtk/data/glass-menus.css), and Start and the window previews, which open from the taskbar with corners of 14
 * and 10; the larger does for all of its, as the blur must not show outside a corner. Other programs' menus can be any
 * shape, with a shadow inside what they say is theirs, so they're left alone. */
static int popup_glass_radius(struct view *v)
{
	if (v->kind == K_DOCK) return 14;
	/* the application's id or, as GTK gives it for some, the name of its program */
	static const char *const ours[] = { "org.redstaros.", "org.crimsonbanner.", "crimson-", "redstar-" };
	const char *id = v->xdg && v->xdg->app_id ? v->xdg->app_id : "";
	for (size_t i = 0; i < sizeof ours / sizeof *ours; i++)
		if (strncmp(id, ours[i], strlen(ours[i])) == 0) return 12;
	return 0;
}

static void popup_glass(struct popup *p)
{
	if (!p->tree || !p->glass_radius) return;
	if (!p->popup->base->surface->mapped) { glass_pane_hide(p->glass); return; }
	if (!p->glass) glass_pane_create(p->server->blur, p->tree, &p->glass);
	struct wlr_box box = { 0, 0, p->popup->current.geometry.width, p->popup->current.geometry.height };
	glass_pane_place(p->glass, &box, S(p->glass_radius), S(p->glass_radius));
}

static void popup_commit(struct wl_listener *l, void *data)
{
	(void)data;
	struct popup *p = wl_container_of(l, p, commit);
	if (p->popup->base->initial_commit) popup_unconstrain(p->popup);
	popup_place_wrapper(p);
	popup_glass(p);
}

static void popup_reposition(struct wl_listener *l, void *data)
{
	(void)data;
	struct popup *p = wl_container_of(l, p, reposition);
	popup_unconstrain(p->popup);
}

static void popup_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct popup *p = wl_container_of(l, p, destroy);
	wl_list_remove(&p->commit.link);
	wl_list_remove(&p->destroy.link);
	wl_list_remove(&p->reposition.link);
	wl_list_remove(&p->link);
	/* before p: the pane clears p->glass as it goes */
	if (p->glass) wlr_scene_node_destroy(glass_pane_node(p->glass));
	if (p->wrapper) wlr_scene_node_destroy(&p->wrapper->node);
	free(p);
}

static void new_popup(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, new_popup);
	struct wlr_xdg_popup *xp = data;
	if (!xp->parent) return;                         /* allowed: a layer surface's menu gets its parent later */
	struct wlr_xdg_surface *parent = wlr_xdg_surface_try_from_wlr_surface(xp->parent);
	if (!parent || !parent->data) return;            /* parent tree: a toplevel's content tree or a popup's tree */
	struct wlr_scene_tree *parent_tree = parent->data;
	struct popup *p = calloc(1, sizeof *p);
	if (!p) return;
	p->server = s;
	p->popup = xp;
	wl_list_insert(&s->popups, &p->link);
	/* A window's menus go in the top layer, at the window's position, not inside its frame: there the frame's
	 * borders were drawn over a menu that reaches past the window, and the bottom resize grip took its clicks.
	 * (The desktop is the bottom window, so its menus would open under every other window otherwise, too.)
	 * Nested menus (submenus) go inside their parent menu's tree, so they're in the top layer as well. */
	if (parent->role == WLR_XDG_SURFACE_ROLE_TOPLEVEL) {
		struct view *root = view_from_xdg_toplevel(parent->toplevel);
		if (root) {
			p->root = root;
			p->glass_radius = popup_glass_radius(root);
			p->wrapper = wlr_scene_tree_create(s->l_unmanaged);
			parent_tree = p->wrapper;
			popup_place_wrapper(p);
		}
	} else {
		struct popup *up;
		wl_list_for_each(up, &s->popups, link)
			if (up->popup->base == parent) p->glass_radius = up->glass_radius;
	}
	xp->base->data = p->tree = wlr_scene_xdg_surface_create(parent_tree, xp->base);
	p->commit.notify = popup_commit;
	wl_signal_add(&xp->base->surface->events.commit, &p->commit);
	p->destroy.notify = popup_destroy;
	wl_signal_add(&xp->events.destroy, &p->destroy);
	p->reposition.notify = popup_reposition;
	wl_signal_add(&xp->events.reposition, &p->reposition);
}

/* Decorations for native apps: a Red Star frame unless the app asks to draw its own (Chrome's tab strip, GNOME apps
 * using xdg-decoration); apps with no preference get the Red Star frame. Apps that don't use xdg-decoration at all
 * draw their own and get none. REDSTAR_FORCE_FRAMES=1 frames everything. */
static void deco_apply(struct decoration *d)
{
	const char *force = getenv("REDSTAR_FORCE_FRAMES");
	bool own = d->deco->requested_mode == WLR_XDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE && !(force && strcmp(force, "1") == 0);
	wlr_xdg_toplevel_decoration_v1_set_mode(d->deco, own ? WLR_XDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE
		: WLR_XDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE);
	struct view *v = view_from_xdg_toplevel(d->deco->toplevel);
	if (v && v->bare) own = true;
	if (v && v->decorated != !own) {
		v->decorated = !own;
		v->title_w = -1;
		if (v->mapped) view_apply_geometry(v);
	}
}

static void deco_commit(struct wl_listener *l, void *data)
{
	(void)data;
	struct decoration *d = wl_container_of(l, d, commit);
	if (d->deco->toplevel->base->initial_commit) deco_apply(d);
}

static void deco_request_mode(struct wl_listener *l, void *data)
{
	(void)data;
	struct decoration *d = wl_container_of(l, d, request_mode);
	if (d->deco->toplevel->base->initialized) deco_apply(d);
}

static void deco_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct decoration *d = wl_container_of(l, d, destroy);
	wl_list_remove(&d->destroy.link);
	wl_list_remove(&d->request_mode.link);
	wl_list_remove(&d->commit.link);
	free(d);
}

static void new_decoration(struct wl_listener *l, void *data)
{
	(void)l;
	struct wlr_xdg_toplevel_decoration_v1 *deco = data;
	struct decoration *d = calloc(1, sizeof *d);
	if (!d) return;
	d->deco = deco;
	d->destroy.notify = deco_destroy;
	wl_signal_add(&deco->events.destroy, &d->destroy);
	d->request_mode.notify = deco_request_mode;
	wl_signal_add(&deco->events.request_mode, &d->request_mode);
	d->commit.notify = deco_commit;
	wl_signal_add(&deco->toplevel->base->surface->events.commit, &d->commit);
}

/* KDE's server-decoration protocol, offered with "server" as the default: GTK 3 and 4 then leave the title bar to
 * us (the Crimson frame) unless a window has its own (a header bar with controls in it, like Crimson Online's
 * address bar), which it says by asking for client-side. GTK doesn't speak xdg-decoration. */
struct kde_decoration {
	struct wlr_server_decoration *deco;
	struct wl_listener mode, destroy;
};

static void kde_deco_apply(struct wlr_server_decoration *d)
{
	struct wlr_xdg_toplevel *t = wlr_xdg_toplevel_try_from_wlr_surface(d->surface);
	struct view *v = t ? view_from_xdg_toplevel(t) : NULL;
	if (!v) return;
	bool framed = d->mode == WLR_SERVER_DECORATION_MANAGER_MODE_SERVER && !v->bare;
	if (v->decorated != framed) {
		v->decorated = framed;
		v->title_w = -1;
		if (v->mapped) view_apply_geometry(v);
	}
}

static void kde_deco_mode(struct wl_listener *l, void *data)
{
	(void)data;
	struct kde_decoration *k = wl_container_of(l, k, mode);
	kde_deco_apply(k->deco);
}

static void kde_deco_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct kde_decoration *k = wl_container_of(l, k, destroy);
	wl_list_remove(&k->mode.link);
	wl_list_remove(&k->destroy.link);
	free(k);
}

static void new_kde_decoration(struct wl_listener *l, void *data)
{
	(void)l;
	struct wlr_server_decoration *d = data;
	struct kde_decoration *k = calloc(1, sizeof *k);
	if (!k) return;
	k->deco = d;
	k->mode.notify = kde_deco_mode;
	wl_signal_add(&d->events.mode, &k->mode);
	k->destroy.notify = kde_deco_destroy;
	wl_signal_add(&d->events.destroy, &k->destroy);
	kde_deco_apply(d);
}

/* ───────────────────────── Xwayland (Red Star's own windows, X11 apps) ───────────────────────── */

enum {
	A_NET_WM_WINDOW_TYPE_DESKTOP, A_NET_WM_WINDOW_TYPE_DOCK, A_NET_WM_WINDOW_TYPE_DIALOG,
	A_NET_WM_WINDOW_TYPE_NOTIFICATION, A_NET_WM_WINDOW_TYPE_SPLASH, A_NET_WM_WINDOW_TYPE_UTILITY,
	A_NET_WM_WINDOW_TYPE_TOOLBAR, A_NET_WM_WINDOW_TYPE_MENU, A_NET_WM_WINDOW_TYPE_DROPDOWN_MENU,
	A_NET_WM_WINDOW_TYPE_POPUP_MENU, A_NET_WM_WINDOW_TYPE_TOOLTIP,
	A_NET_WM_STRUT, A_NET_WM_STRUT_PARTIAL, A_NET_WORKAREA, A_NET_FRAME_EXTENTS, A_NET_MOVERESIZE_WINDOW,
	A_NET_CLOSE_WINDOW, A_NET_WM_CM_S0, A_NET_NUMBER_OF_DESKTOPS, A_NET_CURRENT_DESKTOP, A_COUNT
};
static const char *atom_names[A_COUNT] = {
	"_NET_WM_WINDOW_TYPE_DESKTOP", "_NET_WM_WINDOW_TYPE_DOCK", "_NET_WM_WINDOW_TYPE_DIALOG",
	"_NET_WM_WINDOW_TYPE_NOTIFICATION", "_NET_WM_WINDOW_TYPE_SPLASH", "_NET_WM_WINDOW_TYPE_UTILITY",
	"_NET_WM_WINDOW_TYPE_TOOLBAR", "_NET_WM_WINDOW_TYPE_MENU", "_NET_WM_WINDOW_TYPE_DROPDOWN_MENU",
	"_NET_WM_WINDOW_TYPE_POPUP_MENU", "_NET_WM_WINDOW_TYPE_TOOLTIP",
	"_NET_WM_STRUT", "_NET_WM_STRUT_PARTIAL", "_NET_WORKAREA", "_NET_FRAME_EXTENTS", "_NET_MOVERESIZE_WINDOW",
	"_NET_CLOSE_WINDOW", "_NET_WM_CM_S0", "_NET_NUMBER_OF_DESKTOPS", "_NET_CURRENT_DESKTOP",
};
static xcb_atom_t atoms[A_COUNT];

static bool has_type(struct wlr_xwayland_surface *xs, int a)
{
	for (size_t i = 0; i < xs->window_type_len; i++)
		if (xs->window_type[i] == atoms[a]) return true;
	return false;
}

static void x11_classify(struct view *v)
{
	struct wlr_xwayland_surface *xs = v->xs;
	v->kind = K_NORMAL;
	if (has_type(xs, A_NET_WM_WINDOW_TYPE_DESKTOP)) v->kind = K_DESKTOP;
	else if (has_type(xs, A_NET_WM_WINDOW_TYPE_DOCK) || has_type(xs, A_NET_WM_WINDOW_TYPE_TOOLBAR)) v->kind = K_DOCK;
	else if (has_type(xs, A_NET_WM_WINDOW_TYPE_NOTIFICATION)) v->kind = K_NOTIFY;
	else if (has_type(xs, A_NET_WM_WINDOW_TYPE_SPLASH)) v->kind = K_SPLASH;
	else if (has_type(xs, A_NET_WM_WINDOW_TYPE_UTILITY)) v->kind = K_UTILITY;
	else if (has_type(xs, A_NET_WM_WINDOW_TYPE_DIALOG) || (xs->parent && !child_of_desktop(v))) v->kind = K_DIALOG;
	/* title bars for normal windows, dialogs and utilities — unless the app asked for none (Motif hints) */
	v->decorated = (v->kind == K_NORMAL || v->kind == K_DIALOG || v->kind == K_UTILITY) &&
		xs->decorations == WLR_XWAYLAND_SURFACE_DECORATIONS_ALL;
}

static void x11_set_frame_extents(struct view *v)
{
	struct server *s = v->server;
	if (!s->xcb || !v->xs || v->unmanaged) return;
	uint32_t ext[4] = { (uint32_t)deco_side(v), (uint32_t)deco_side(v), (uint32_t)deco_top(v), (uint32_t)deco_side(v) };
	xcb_change_property(s->xcb, XCB_PROP_MODE_REPLACE, v->xs->window_id, atoms[A_NET_FRAME_EXTENTS],
		XCB_ATOM_CARDINAL, 32, 4, ext);
	xcb_flush(s->xcb);
}

/* How deep a taskbar can say it is. Any program can send a number, and one past INT_MAX came out negative. */
#define MAX_STRUT 8192
static uint32_t strut_depth(unsigned long n) { return n > MAX_STRUT ? MAX_STRUT : (uint32_t)n; }

static void x11_read_strut(struct view *v)
{
	struct server *s = v->server;
	memset(v->strut, 0, sizeof v->strut);
	if (!s->xcb || !v->xs) return;
	for (int which = 0; which < 2; which++) {
		xcb_get_property_cookie_t ck = xcb_get_property(s->xcb, 0, v->xs->window_id,
			atoms[which ? A_NET_WM_STRUT : A_NET_WM_STRUT_PARTIAL], XCB_ATOM_CARDINAL, 0, 12);
		xcb_get_property_reply_t *r = xcb_get_property_reply(s->xcb, ck, NULL);
		if (!r) continue;
		int n = xcb_get_property_value_length(r) / 4;
		if (r->format == 32 && n >= 4) {
			uint32_t *val = xcb_get_property_value(r);
			for (int i = 0; i < 4; i++) v->strut[i] = strut_depth(val[i]);
			free(r);
			return;
		}
		free(r);
	}
}

/* The usable area: the whole layout minus every mapped window's strut (Red Star's taskbar). */
static void layers_arrange_all(struct server *s, bool force);

static void update_workarea(struct server *s)
{
	layers_arrange_all(s, false);
	struct wlr_box all;
	wlr_output_layout_get_box(s->layout, NULL, &all);
	int l = 0, r = 0, t = 0, b = 0;
	struct view *v;
	wl_list_for_each(v, &s->views, link) {
		if (!v->mapped) continue;
		if ((int)v->strut[0] > l) l = v->strut[0];
		if ((int)v->strut[1] > r) r = v->strut[1];
		if ((int)v->strut[2] > t) t = v->strut[2];
		if ((int)v->strut[3] > b) b = v->strut[3];
	}
	struct wlr_box wa = { all.x + l, all.y + t, all.width - l - r, all.height - t - b };
	if (wa.width < 100 || wa.height < 100) wa = all;
	uint64_t sig = 1469598103934665603ULL;
	struct wlr_output_layout_output *lo;
	wl_list_for_each(lo, &s->layout->outputs, link) {
		struct wlr_box one = workarea_on(s, lo->output);
		int parts[4] = { one.x, one.y, one.width, one.height };
		for (int i = 0; i < 4; i++) sig = (sig ^ (uint64_t)(uint32_t)parts[i]) * 1099511628211ULL;
	}
	bool changed = memcmp(&wa, &s->workarea, sizeof wa) != 0 || sig != s->workarea_sig;
	s->workarea = wa;
	s->workarea_sig = sig;
	if (s->xcb && s->xroot) {
		uint32_t w[4] = { (uint32_t)wa.x, (uint32_t)wa.y, (uint32_t)wa.width, (uint32_t)wa.height };
		xcb_change_property(s->xcb, XCB_PROP_MODE_REPLACE, s->xroot, atoms[A_NET_WORKAREA], XCB_ATOM_CARDINAL, 32, 4, w);
		xcb_flush(s->xcb);
	}
	if (!changed) return;
	/* refit maximised windows, the desktop and the shell's notification (one shown before the taskbar was there) */
	wl_list_for_each(v, &s->views, link) {
		if (!v->mapped || v->unmanaged) continue;
		if (v->maximized || v->snapped) view_refit(v);
		else if (v->kind == K_DESKTOP || (v->kind == K_NOTIFY && !v->x11 && !v->panel)) { view_place(v, false); view_apply_geometry(v); }
	}
}

static void x_associate(struct wl_listener *l, void *data);
static void x_dissociate(struct wl_listener *l, void *data);

static void x_map(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, map);
	struct wlr_xwayland_surface *xs = v->xs;
	v->unmanaged = xs->override_redirect;
	if (v->unmanaged) {
		view_map(v, xs->surface);
		return;
	}
	if (xs->minimized) wlr_xwayland_surface_set_minimized(xs, false);      /* it was when it was last hidden */
	x11_classify(v);
	view_set_title(v, xs->title);
	x11_read_strut(v);
	if (v->server->xcb) {
		/* watch its properties (strut changes) */
		uint32_t mask = XCB_EVENT_MASK_PROPERTY_CHANGE;
		xcb_change_window_attributes(v->server->xcb, xs->window_id, XCB_CW_EVENT_MASK, &mask);
		xcb_flush(v->server->xcb);
	}
	v->x = xs->x; v->y = xs->y; v->w = xs->width; v->h = xs->height;
	bool positioned = false;
	if (xs->size_hints && (xs->size_hints->flags & (XCB_ICCCM_SIZE_HINT_US_POSITION | XCB_ICCCM_SIZE_HINT_P_POSITION)))
		positioned = true;
	if (v->x != 0 || v->y != 0) positioned = true;
	if (xs->parent && !positioned) {
		struct view *pv = xs->parent->data;
		if (pv && pv->mapped) {
			v->x = pv->x + (pv->w - v->w) / 2;
			v->y = pv->y + (pv->h - v->h) / 2;
			positioned = true;
		}
	}
	view_place(v, positioned);
	view_map(v, xs->surface);
	if (xs->maximized_vert && xs->maximized_horz) view_set_maximized(v, true);
	if (xs->fullscreen) view_set_fullscreen(v, true);
	else tablet_fill(v);
	if (v->kind == K_DOCK || v->strut[3] || v->strut[2]) update_workarea(v->server);
}

static void x_unmap(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, unmap);
	view_unmap(v);
}

static void x_commit(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, commit);
	v->drawn++;
	if (!v->mapped || v->unmanaged || !v->xs->surface) return;
	int w = v->xs->surface->current.width, h = v->xs->surface->current.height;
	if (w > 0 && h > 0 && (w != v->w || h != v->h) && !v->maximized && !v->fullscreen && v->server->grab_view != v) {
		v->w = w; v->h = h;
		view_update_decorations(v);
	}
}

static void x_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, destroy);
	view_unmap(v);
	if (v->xs && v->xs->surface) x_dissociate(&v->dissociate, NULL);
	wl_list_remove(&v->associate.link);
	wl_list_remove(&v->dissociate.link);
	wl_list_remove(&v->destroy.link);
	wl_list_remove(&v->request_configure.link);
	wl_list_remove(&v->request_move.link);
	wl_list_remove(&v->request_resize.link);
	wl_list_remove(&v->request_maximize.link);
	wl_list_remove(&v->request_minimize.link);
	wl_list_remove(&v->request_fullscreen.link);
	wl_list_remove(&v->request_activate.link);
	wl_list_remove(&v->set_title.link);
	wl_list_remove(&v->set_decorations.link);
	wl_list_remove(&v->set_window_type.link);
	wl_list_remove(&v->set_geometry.link);
	if (v->xs) v->xs->data = NULL;
	free(v);
}

static void x_request_configure(struct wl_listener *l, void *data)
{
	struct wlr_xwayland_surface_configure_event *e = data;
	struct view *v = wl_container_of(l, v, request_configure);
	if (!v->mapped || v->unmanaged) {
		wlr_xwayland_surface_configure(v->xs, e->x, e->y, e->width, e->height);
		return;
	}
	if (v->maximized || v->fullscreen || v->kind == K_DESKTOP) {
		view_apply_geometry(v);              /* keep it where it is, but answer */
		return;
	}
	v->snapped = false;
	v->x = e->x; v->y = e->y; v->w = e->width; v->h = e->height;
	if (v->y - deco_top(v) < v->server->workarea.y) v->y = v->server->workarea.y + deco_top(v);
	view_apply_geometry(v);
}

static void x_request_move(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, request_move);
	if (v->mapped) client_grab(v, G_MOVE, 0);
}

static void x_request_resize(struct wl_listener *l, void *data)
{
	struct wlr_xwayland_resize_event *e = data;
	struct view *v = wl_container_of(l, v, request_resize);
	if (v->mapped) client_grab(v, G_RESIZE, e->edges);
}

static void x_request_maximize(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, request_maximize);
	if (!v->mapped) return;
	view_set_maximized(v, v->xs->maximized_vert || v->xs->maximized_horz);
}

static void x_request_minimize(struct wl_listener *l, void *data)
{
	struct wlr_xwayland_minimize_event *e = data;
	struct view *v = wl_container_of(l, v, request_minimize);
	if (v->mapped) view_set_minimized(v, e->minimize);
}

static void x_request_fullscreen(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, request_fullscreen);
	if (v->mapped) view_set_fullscreen(v, v->xs->fullscreen);
}

static void x_request_activate(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, request_activate);
	if (!v->mapped) return;
	if (v->minimized) view_set_minimized(v, false);
	else focus_view(v);
}

static void x_set_title(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, set_title);
	view_set_title(v, v->xs->title);
}

static void x_set_decorations(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, set_decorations);
	if (!v->mapped || v->unmanaged) return;
	bool was = v->decorated;
	x11_classify(v);
	share_update(v);
	if (was != v->decorated) view_apply_geometry(v);
}

static void x_set_window_type(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, set_window_type);
	if (!v->mapped || v->unmanaged) return;
	enum kind before = v->kind;
	x11_classify(v);
	if (before == v->kind) return;
	share_update(v);
	/* Red Star marks its desktop window after it appears: move it to the bottom and full screen */
	if (v->tree) wlr_scene_node_reparent(&v->tree->node, layer_for(v));
	if (v->kind == K_DESKTOP) {
		view_place(v, false);
		if (v->tree) wlr_scene_node_lower_to_bottom(&v->tree->node);
	}
	view_apply_geometry(v);
}

static void x_set_geometry(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, set_geometry);
	if (v->unmanaged && v->tree) wlr_scene_node_set_position(&v->tree->node, v->xs->x, v->xs->y);
}

static void x_associate(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, associate);
	v->map.notify = x_map;
	wl_signal_add(&v->xs->surface->events.map, &v->map);
	v->unmap.notify = x_unmap;
	wl_signal_add(&v->xs->surface->events.unmap, &v->unmap);
	v->commit.notify = x_commit;
	wl_signal_add(&v->xs->surface->events.commit, &v->commit);
	/* Xwayland may have committed the window's first picture before the window and its surface were matched up: then
	 * the surface is mapped already and its map signal has gone by. Without this the window was never framed or
	 * placed, and a dock's strut never reached the work area (an intermittent failure in the headless tests). */
	if (v->xs->surface->mapped) x_map(&v->map, NULL);
}

static void x_dissociate(struct wl_listener *l, void *data)
{
	(void)data;
	struct view *v = wl_container_of(l, v, dissociate);
	wl_list_remove(&v->map.link);
	wl_list_remove(&v->unmap.link);
	wl_list_remove(&v->commit.link);
	wl_list_init(&v->map.link);
	wl_list_init(&v->unmap.link);
	wl_list_init(&v->commit.link);
}

static void new_xsurface(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, new_xsurface);
	struct wlr_xwayland_surface *xs = data;
	struct view *v = calloc(1, sizeof *v);
	if (!v) return;
	v->server = s;
	v->x11 = true;
	v->xs = xs;
	v->title_w = -1;
	xs->data = v;
	wl_list_init(&v->link);
	wl_list_init(&v->map.link);
	wl_list_init(&v->unmap.link);
	wl_list_init(&v->commit.link);

#define LISTEN(sig, field, fn) do { v->field.notify = fn; wl_signal_add(&xs->events.sig, &v->field); } while (0)
	LISTEN(associate, associate, x_associate);
	LISTEN(dissociate, dissociate, x_dissociate);
	LISTEN(destroy, destroy, x_destroy);
	LISTEN(request_configure, request_configure, x_request_configure);
	LISTEN(request_move, request_move, x_request_move);
	LISTEN(request_resize, request_resize, x_request_resize);
	LISTEN(request_maximize, request_maximize, x_request_maximize);
	LISTEN(request_minimize, request_minimize, x_request_minimize);
	LISTEN(request_fullscreen, request_fullscreen, x_request_fullscreen);
	LISTEN(request_activate, request_activate, x_request_activate);
	LISTEN(set_title, set_title, x_set_title);
	LISTEN(set_decorations, set_decorations, x_set_decorations);
	LISTEN(set_window_type, set_window_type, x_set_window_type);
	LISTEN(set_geometry, set_geometry, x_set_geometry);
#undef LISTEN
}

static struct view *view_by_window(struct server *s, xcb_window_t w)
{
	struct view *v;
	wl_list_for_each(v, &s->views, link)
		if (v->x11 && v->xs && v->xs->window_id == w) return v;
	return NULL;
}

/* Our own X connection: EWMH requests the wlroots window manager leaves to the compositor. */
static int xcb_readable(int fd, uint32_t mask, void *data)
{
	(void)fd;
	struct server *s = data;
	if (mask & (WL_EVENT_HANGUP | WL_EVENT_ERROR)) {
		/* Xwayland went away (it restarts lazily when the next X11 app starts; we reconnect on "ready") */
		wl_event_source_remove(s->xcb_source);
		s->xcb_source = NULL;
		xcb_disconnect(s->xcb);
		s->xcb = NULL;
		s->xcm_owner = 0;
		return 0;
	}
	/* no mask: the check after every turn of the loop, for events that came in with the reply to a question of ours
	 * (x11_read_strut) and so left nothing to read on the connection */
	xcb_generic_event_t *ev;
	while ((ev = mask ? xcb_poll_for_event(s->xcb) : xcb_poll_for_queued_event(s->xcb))) {
		uint8_t type = ev->response_type & 0x7f;
		if (type == XCB_CLIENT_MESSAGE) {
			xcb_client_message_event_t *cm = (xcb_client_message_event_t *)ev;
			struct view *v = view_by_window(s, cm->window);
			if (v && v->mapped && !v->unmanaged) {
				if (cm->type == atoms[A_NET_CLOSE_WINDOW]) view_close(v);
				else if (cm->type == atoms[A_NET_MOVERESIZE_WINDOW]) {
					/* snapping from the shell: x / y / width / height, each if its flag is set (client-area sizes) */
					uint32_t fl = cm->data.data32[0];
					int x = v->x, y = v->y, w = v->w, h = v->h;
					if (fl & (1 << 8)) x = (int32_t)cm->data.data32[1] + deco_side(v);
					if (fl & (1 << 9)) y = (int32_t)cm->data.data32[2] + deco_top(v);
					if (fl & (1 << 10)) w = cm->data.data32[3];
					if (fl & (1 << 11)) h = cm->data.data32[4];
					if (v->maximized) { v->maximized = false; wlr_xwayland_surface_set_maximized(v->xs, false, false); }
					if (!v->snapped) v->saved = (struct wlr_box){ v->x, v->y, v->w, v->h };
					v->snapped = true;
					v->zone = 0;                         /* wherever the shell put it */
					v->x = x; v->y = y; v->w = w; v->h = h;
					view_apply_geometry(v);
				}
			}
		} else if (type == XCB_PROPERTY_NOTIFY) {
			xcb_property_notify_event_t *pn = (xcb_property_notify_event_t *)ev;
			if (pn->atom == atoms[A_NET_WM_STRUT] || pn->atom == atoms[A_NET_WM_STRUT_PARTIAL]) {
				struct view *v = view_by_window(s, pn->window);
				if (v) { x11_read_strut(v); update_workarea(s); }
			}
		}
		free(ev);
	}
	xcb_flush(s->xcb);
	return 0;
}

static void xwayland_ready(struct wl_listener *l, void *data)
{
	(void)data;
	struct server *s = wl_container_of(l, s, xwayland_ready);
	wlr_xwayland_set_seat(s->xwayland, s->seat);
	struct wlr_xcursor *xc = wlr_xcursor_manager_get_xcursor(s->xcursor, "default", 1);
	if (xc) {
		struct wlr_xcursor_image *img = xc->images[0];
		wlr_xwayland_set_cursor(s->xwayland, wlr_xcursor_image_get_buffer(img), img->hotspot_x, img->hotspot_y);
	}

	if (s->xcb_source) { wl_event_source_remove(s->xcb_source); s->xcb_source = NULL; }
	if (s->xcb) { xcb_disconnect(s->xcb); s->xcb = NULL; s->xcm_owner = 0; }
	s->xcb = xcb_connect(s->xwayland->display_name, NULL);
	if (xcb_connection_has_error(s->xcb)) {
		wlr_log(WLR_ERROR, "could not open our own X connection; snapping and the taskbar's work area won't work");
		xcb_disconnect(s->xcb);
		s->xcb = NULL;
		return;
	}
	xcb_intern_atom_cookie_t ck[A_COUNT];
	for (int i = 0; i < A_COUNT; i++) ck[i] = xcb_intern_atom(s->xcb, 0, strlen(atom_names[i]), atom_names[i]);
	for (int i = 0; i < A_COUNT; i++) {
		xcb_intern_atom_reply_t *r = xcb_intern_atom_reply(s->xcb, ck[i], NULL);
		atoms[i] = r ? r->atom : XCB_ATOM_NONE;
		free(r);
	}
	xcb_screen_t *screen = xcb_setup_roots_iterator(xcb_get_setup(s->xcb)).data;
	s->xroot = screen->root;
	uint32_t mask = XCB_EVENT_MASK_SUBSTRUCTURE_NOTIFY | XCB_EVENT_MASK_PROPERTY_CHANGE;
	xcb_change_window_attributes(s->xcb, s->xroot, XCB_CW_EVENT_MASK, &mask);

	/* a compositing manager is running (Avalonia only draws see-through windows when one is) */
	xcb_get_selection_owner_reply_t *own = xcb_get_selection_owner_reply(s->xcb,
		xcb_get_selection_owner(s->xcb, atoms[A_NET_WM_CM_S0]), NULL);
	if (own && own->owner == XCB_WINDOW_NONE) {
		s->xcm_owner = xcb_generate_id(s->xcb);
		xcb_create_window(s->xcb, XCB_COPY_FROM_PARENT, s->xcm_owner, s->xroot, -1, -1, 1, 1, 0,
			XCB_WINDOW_CLASS_INPUT_ONLY, XCB_COPY_FROM_PARENT, 0, NULL);
		xcb_set_selection_owner(s->xcb, s->xcm_owner, atoms[A_NET_WM_CM_S0], XCB_CURRENT_TIME);
	}
	free(own);

	uint32_t one = 1, zero = 0;
	xcb_change_property(s->xcb, XCB_PROP_MODE_REPLACE, s->xroot, atoms[A_NET_NUMBER_OF_DESKTOPS], XCB_ATOM_CARDINAL, 32, 1, &one);
	xcb_change_property(s->xcb, XCB_PROP_MODE_REPLACE, s->xroot, atoms[A_NET_CURRENT_DESKTOP], XCB_ATOM_CARDINAL, 32, 1, &zero);
	xcb_flush(s->xcb);
	s->xcb_source = wl_event_loop_add_fd(s->loop, xcb_get_file_descriptor(s->xcb), WL_EVENT_READABLE, xcb_readable, s);
	if (s->xcb_source) wl_event_source_check(s->xcb_source);
	update_workarea(s);
	wlr_log(WLR_INFO, "Xwayland ready on %s", s->xwayland->display_name);
}

/* ───────────────────────── the Red Star shell's connection ─────────────────────────
 *
 * A Unix socket ($REDSTAR_COMP_SOCKET, set for everything redstar-comp starts) carrying one line per message,
 * fields separated by tabs. The shell sees X11 windows itself (EWMH); this adds what it can't see:
 *
 *   compositor → shell
 *     window <id> <flags> <pid> <app_id> <title>   a native Wayland window appeared or changed (an X11 one too,
 *                                                    its class for the app id, for a client that said "hello all")
 *                                                    (flags: "-" or any of m minimised, M maximised, f full screen)
 *     gone <id>                                      it closed
 *     active <id>                                    the active window (a native id, an X11 window id, or 0)
 *     stack <id> <id> …                              taskbar windows, most recently used first (native and X11)
 *     key <name>                                     a global shortcut: start, switcher-open, switcher-open-prev,
 *                                                    switcher-next, switcher-prev, switcher-commit, switcher-cancel,
 *                                                    snap-left, snap-right, maximize, minimize, clipboard, emoji, desktop,
 *                                                    files, lock, terminal, search, task-view, desktop-next,
 *                                                    desktop-prev, desktop-move-next, desktop-move-prev,
 *                                                    desktop-new, desktop-close, and in tablet mode
 *                                                    edge-left, edge-right, edge-top, edge-bottom: a finger swept
 *                                                    in from that edge of the screen
 *     desktops <count> <shown>                       the virtual desktops: how many, and the one shown (from 0)
 *     on-desktop <id> <n>                            the desktop a taskbar window is on (-1: every desktop)
 *     screen <id> <name>                             the screen a taskbar window is on (its output's name), when
 *                                                    it changes and on hello
 *     nightlight <applied> <failed>                  the answer to nightlight: screens tinted, and screens without a
 *                                                    gamma ramp (nested, headless)
 *     tablet-hardware <touch> <reports> <folded>     (each 1 or 0) whether there is a touchscreen, whether a switch has
 *                                                    ever said if the computer is folded into a tablet, and whether it
 *                                                    is; on hello, and when one changes
 *     locked 1|0                                     the session was locked (Super+L, or the shell asked) or
 *                                                    unlocked; sent on hello too while locked
 *     clip <base64>                                  part of a text copied anywhere (while the shell watches; not
 *     clip-end                                       a password manager's), then the end of it
 *     snapped <id> <zone>                            a window was dropped at an edge or corner and snapped (left,
 *                                                    right, top-left, top-right, bottom-left, bottom-right): the
 *                                                    shell offers the other windows for the space left
 *   shell → compositor
 *     hello [all]                                    answered with every window, then active and stack; with
 *                                                    "all", X11 windows are told too (crimson-shell reads no X11)
 *     focused                                        answered "focused <id>", the active window as in active (0 while
 *                                                    locked): for a program that asks once, as the Fish settings do
 *     shortcuts on|off                               take Super / Alt+Tab / Ctrl+Alt+T for the shell (whatever has
 *                                                    the keyboard, X11 or Wayland)
 *     activate|close|minimize|maximize|restore|left|right|top-left|top-right|bottom-left|bottom-right <id>
 *     accent #RRGGBB                                 the shell's accent: snap previews and the active title bar
 *     chrome metal|glass [#RRGGBB [percent]]         the title bars' material: brushed metal, or glass in the tint
 *                                                    and as opaque as the taskbar (30–100)
 *     blur <percent>                                 how soft what's behind glass is: 0 clear, 50 at first, to 100
 *     tablet on|off [1|0 [<edges>]]                  tablet mode: title bars a quarter larger; with 1, main windows
 *                                                    fill the screen as they open (those open now do too, and go
 *                                                    back when it's off); a finger swept in from one of the edges
 *                                                    named (letters of "lrtb") is the shell's, as a key line
 *     peek on|off                                    every window nearly see-through, or solid again (Show desktop)
 *     switcher-end                                   the switcher was closed with the mouse
 *     desktops <n>                                   how many virtual desktops (1–20; windows on ones that go move to
 *                                                    the last one left)
 *     desktop <n>                                    show desktop n (from 0)
 *     to-desktop <n> <id>                            move a window to desktop n (-1: every desktop)
 *     nightlight <red> <green> <blue>                tint every screen (multipliers 0.1–1, all 1: off)
 *     lock                                           cover every screen and take input from every window; only the
 *                                                    shell's windows with the "lock" role show and get the keyboard
 *     unlock                                         after the lock screen checked the password
 *     clip-watch on|off                              hand the shell what's copied (clip lines) or stop
 *     clip <base64>, clip-end                        make this text the clipboard (sent in parts, up to 64 KiB)
 *     type <base64>                                  type this text (an emoji) into the window that has the keyboard
 *                                                    once the panel it was picked in has closed; only from the shell
 *     thumb <id> <width> <height> [<drawn>]          a picture of a window, fitting in width × height: answered
 *                                                    "thumb <id> <w> <h> <file> <drawn>" (premultiplied BGRA after
 *                                                    a 16-byte header; the shell removes it), "thumb <id> =" when it
 *                                                    hasn't drawn since frame <drawn>, or "thumb <id> -"
 *
 * Native ids are (1 << 32) + n, so they never collide with X11 window ids.
 */
#define NATIVE_BASE (1ULL << 32)

struct ipc_client {
	struct wl_list link;
	struct server *server;
	int fd;
	struct wl_event_source *source;
	char buf[4096];
	size_t len;
	bool session_owner;                 /* kernel credentials of the direct session child */
	bool dead;                          /* a write failed: freed when the loop is idle */
	bool all;                           /* "hello\tall": told of X11 windows too (crimson-shell reads no X11) */
};

static void ipc_client_free(struct ipc_client *c)
{
	wl_event_source_remove(c->source);
	close(c->fd);
	wl_list_remove(&c->link);
	free(c);
}

static void ipc_reap(void *data)
{
	struct server *s = data;
	struct ipc_client *c, *tmp;
	wl_list_for_each_safe(c, tmp, &s->ipc_clients, link) if (c->dead) ipc_client_free(c);
}

static void ipc_kill(struct ipc_client *c)
{
	if (c->dead) return;
	c->dead = true;
	wl_event_loop_add_idle(c->server->loop, ipc_reap, c->server);
}

static void ipc_write(struct ipc_client *c, const char *line, size_t len)
{
	/* the shell reads all the time; a client that stops reading (full buffer) is dropped rather than block us */
	while (len > 0 && !c->dead) {
		ssize_t n = send(c->fd, line, len, MSG_DONTWAIT | MSG_NOSIGNAL);
		if (n < 0 && errno == EINTR) continue;
		if (n < 0 && (errno == EPIPE || errno == ECONNRESET)) return;     /* hung up: ipc_readable reads what it left */
		if (n <= 0) { ipc_kill(c); return; }
		line += n; len -= (size_t)n;
	}
}

static void ipc_vsend(struct server *s, struct ipc_client *only, const char *fmt, va_list ap)
{
	char line[4096];
	int n = vsnprintf(line, sizeof line - 1, fmt, ap);
	if (n < 0) return;
	if (n > (int)sizeof line - 2) n = sizeof line - 2;
	line[n++] = '\n';
	if (only) { ipc_write(only, line, (size_t)n); return; }
	struct ipc_client *c, *tmp;
	wl_list_for_each_safe(c, tmp, &s->ipc_clients, link) ipc_write(c, line, (size_t)n);
}

static void ipc_send(struct server *s, struct ipc_client *only, const char *fmt, ...)
{
	if (wl_list_empty(&s->ipc_clients)) return;
	va_list ap;
	va_start(ap, fmt);
	ipc_vsend(s, only, fmt, ap);
	va_end(ap);
}

static void clean(char *dst, size_t size, const char *src)
{
	size_t i = 0;
	for (; src && *src && i + 1 < size; src++) dst[i++] = (*src == '\t' || *src == '\n' || *src == '\r') ? ' ' : *src;
	dst[i] = 0;
}

/* a window the taskbar lists: a native Wayland top-level window (X11 ones the C# shell reads itself) */
static bool native_listed(struct view *v)
{
	return !v->x11 && v->xdg && v->mapped && v->kind == K_NORMAL && (!v->xdg->parent || child_of_desktop(v));
}

/* an X11 window the taskbar lists, for the clients that asked for them ("hello\tall") */
static bool x11_listed(struct view *v)
{
	return v->x11 && v->xs && v->mapped && !v->unmanaged && v->kind == K_NORMAL;
}

static uint64_t view_shell_id(struct view *v)
{
	if (v->x11) return v->xs ? v->xs->window_id : 0;
	return NATIVE_BASE + v->id;
}

static void shell_window_line(struct view *v, struct ipc_client *only)
{
	char flags[4] = "-", app[128], title[300];
	int f = 0;
	if (v->minimized) flags[f++] = 'm';
	if (v->maximized) flags[f++] = 'M';
	if (v->fullscreen) flags[f++] = 'f';
	if (f) flags[f] = 0;
	pid_t pid = 0;
	if (v->x11) {
		pid = v->xs->pid;
		clean(app, sizeof app, v->xs->class ? v->xs->class : v->xs->instance);
	} else {
		if (v->xdg->base->resource) wl_client_get_credentials(wl_resource_get_client(v->xdg->base->resource), &pid, NULL, NULL);
		clean(app, sizeof app, v->xdg->app_id);
	}
	clean(title, sizeof title, v->title);
	ipc_send(v->server, only, "window\t%llu\t%s\t%d\t%s\t%s", (unsigned long long)view_shell_id(v), flags, (int)pid, app, title);
}

/* A capture output renders the entire scene containing its node. Give it
 * a private scene with just this surface and its subsurfaces, never a crop
 * of the desktop. wlroots frees the source when its node is destroyed. */
static void share_stop(struct view *v)
{
	if (v->share_scene) wlr_scene_node_destroy(&v->share_scene->tree.node);
	v->share_scene = NULL;
	v->share_source = NULL;
}

static void share_remove(struct view *v)
{
	share_stop(v);
	if (v->share_handle) wlr_ext_foreign_toplevel_handle_v1_destroy(v->share_handle);
	v->share_handle = NULL;
}

static void share_update(struct view *v)
{
	if (!v->server->share_list || v->panel || v->bare || !(native_listed(v) || x11_listed(v))) {
		share_remove(v);
		return;
	}
	/* The portal uses one line per choice. A title must not insert rows. */
	char title[sizeof v->title], app[128];
	clean(title, sizeof title, v->title);
	clean(app, sizeof app, v->x11 ? v->xs->class : v->xdg->app_id);
	struct wlr_ext_foreign_toplevel_handle_v1_state state = {
		.title = *title ? title : (*app ? app : "Untitled"), .app_id = app,
	};
	if (v->share_handle) {
		wlr_ext_foreign_toplevel_handle_v1_update_state(v->share_handle, &state);
	} else {
		v->share_handle = wlr_ext_foreign_toplevel_handle_v1_create(v->server->share_list, &state);
		if (v->share_handle) v->share_handle->data = v;
	}
}

static void share_request(struct wl_listener *listener, void *data)
{
	struct server *s = wl_container_of(listener, s, share_request);
	struct wlr_ext_foreign_toplevel_image_capture_source_manager_v1_request *req = data;
	struct view *v = req->toplevel_handle->data;
	if (!v || s->locked || v->share_handle != req->toplevel_handle || !view_surface(v)) {
		wlr_ext_foreign_toplevel_image_capture_source_manager_v1_request_accept(req, NULL);
		return;
	}
	if (!v->share_source) {
		v->share_scene = wlr_scene_create();
		if (v->share_scene && wlr_scene_subsurface_tree_create(&v->share_scene->tree, view_surface(v)))
			v->share_source = wlr_ext_image_capture_source_v1_create_with_scene_node(
				&v->share_scene->tree.node, s->loop, s->allocator, s->renderer);
		if (!v->share_source) {
			share_stop(v);
			wl_client_post_no_memory(req->client);
			return;
		}
	}
	wlr_ext_foreign_toplevel_image_capture_source_manager_v1_request_accept(req, v->share_source);
}

static void shell_changed(struct view *v)
{
	share_update(v);
	if (native_listed(v)) {
		v->announced = true;
		shell_window_line(v, NULL);
	} else if (x11_listed(v)) {
		struct ipc_client *c, *tmp;
		v->announced = true;
		wl_list_for_each_safe(c, tmp, &v->server->ipc_clients, link) if (c->all && !c->dead) shell_window_line(v, c);
	}
	shell_screen_line(v, NULL);
}

/* "screen <id> <name>": the screen a taskbar window is on, when it changes (each screen's taskbar shows its own) */
static void shell_screen_line(struct view *v, struct ipc_client *only)
{
	if (!stack_listed(v)) return;
	struct wlr_output *o = output_for_view(v);
	const char *name = o ? o->name : "";
	if (!only && strcmp(v->screen, name) == 0) return;
	snprintf(v->screen, sizeof v->screen, "%s", name);
	ipc_send(v->server, only, "screen\t%llu\t%s", (unsigned long long)view_shell_id(v), name);
}

static void shell_gone(struct view *v)
{
	if (!v->announced) return;
	v->announced = false;
	v->screen[0] = 0;
	ipc_send(v->server, NULL, "gone\t%llu", (unsigned long long)view_shell_id(v));
}

static bool stack_listed(struct view *v)
{
	if (!v->mapped || v->unmanaged) return false;
	if (v->x11) return v->kind == K_NORMAL && v->xs;
	return native_listed(v);
}

static void shell_stack(struct server *s)
{
	if (wl_list_empty(&s->ipc_clients)) return;
	uint64_t active = s->focused && stack_listed(s->focused) ? view_shell_id(s->focused) : 0;
	if (active != s->last_active) {
		s->last_active = active;
		ipc_send(s, NULL, "active\t%llu", (unsigned long long)active);
	}
	/* views are kept most recently raised first: that's the Alt+Tab order */
	char line[2048] = "stack";
	size_t len = strlen(line);
	struct view *v;
	wl_list_for_each(v, &s->views, link) {
		if (!stack_listed(v)) continue;
		int n = snprintf(line + len, sizeof line - len, "\t%llu", (unsigned long long)view_shell_id(v));
		if (n < 0 || len + (size_t)n >= sizeof line) { line[len] = 0; break; }      /* no half of an id */
		len += (size_t)n;
	}
	if (strcmp(line, s->last_stack) == 0) return;
	memcpy(s->last_stack, line, len + 1);
	ipc_send(s, NULL, "%s", line);
}

static struct view *view_by_shell_id(struct server *s, uint64_t id)
{
	struct view *v;
	wl_list_for_each(v, &s->views, link)
		if (v->mapped && !v->unmanaged && view_shell_id(v) == id) return v;
	return NULL;
}

/* ───────────────────────── window pictures ("thumb") ─────────────────────────
 *
 * A small picture of one window for the shell's Task View, taskbar previews and Snap Assist: its surfaces (the
 * client area, no frame or shadow) read back from their textures, scaled down on the CPU and laid over one another.
 * Reading the textures, rather than drawing into a buffer of our own, works the same with the GPU renderer and with
 * pixman, and needs no buffer format the allocator might refuse. A minimised window, or one on another desktop,
 * gives the picture it last showed. The picture goes to a file beside the socket (premultiplied BGRA, the header
 * "RSTHUMB1", then the width and height as little-endian 32-bit numbers) and the shell reads it, then removes it.
 */
struct thumb {
	uint8_t *px;                        /* premultiplied B, G, R, A */
	int w, h;
	double scale;                       /* picture pixels per layout pixel */
	struct wlr_renderer *renderer;
	int surfaces;                       /* how many were drawn */
};

static bool thumb_read(struct wlr_texture *tex, uint8_t *data, bool *swap)
{
	uint32_t stride = tex->width * 4;
	*swap = false;
	if (wlr_texture_read_pixels(tex, &(struct wlr_texture_read_pixels_options){
			.data = data, .format = DRM_FORMAT_ARGB8888, .stride = stride }))
		return true;
	*swap = true;                       /* GLES without BGRA reads: R and B the other way round */
	return wlr_texture_read_pixels(tex, &(struct wlr_texture_read_pixels_options){
			.data = data, .format = DRM_FORMAT_ABGR8888, .stride = stride });
}

static void thumb_buffer(struct wlr_scene_buffer *sb, int bx, int by, struct thumb *t)
{
	if (!sb->buffer) return;
	t->surfaces++;
	struct wlr_client_buffer *cb = wlr_client_buffer_get(sb->buffer);
	struct wlr_texture *tex = cb ? cb->texture : NULL, *own = NULL;
	if (!tex) tex = own = wlr_texture_from_buffer(t->renderer, sb->buffer);
	if (!tex || tex->width == 0 || tex->height == 0) { if (own) wlr_texture_destroy(own); return; }
	int tw = (int)tex->width, th = (int)tex->height;
	uint8_t *src = malloc((size_t)tw * th * 4);
	bool swap = false;
	if (!src || !thumb_read(tex, src, &swap)) {
		wlr_log(WLR_DEBUG, "thumb: a surface's pixels couldn't be read");
		free(src);
		if (own) wlr_texture_destroy(own);
		return;
	}
	if (own) wlr_texture_destroy(own);

	/* where it sits (layout pixels, in the content tree) and which part of the texture it shows */
	int dw = sb->dst_width > 0 ? sb->dst_width : tw, dh = sb->dst_height > 0 ? sb->dst_height : th;
	double sx0 = 0, sy0 = 0, sw = tw, sh = th;
	if (!wlr_fbox_empty(&sb->src_box)) { sx0 = sb->src_box.x; sy0 = sb->src_box.y; sw = sb->src_box.width; sh = sb->src_box.height; }
	bool all_opaque = pixman_region32_contains_rectangle(&sb->opaque_region,
		&(pixman_box32_t){ 0, 0, dw, dh }) == PIXMAN_REGION_IN;

	/* each picture pixel the surface covers: the average of the texture pixels under it (up to 4 × 4 samples) */
	int x0 = (int)floor(bx * t->scale), y0 = (int)floor(by * t->scale);
	int x1 = (int)ceil((bx + dw) * t->scale), y1 = (int)ceil((by + dh) * t->scale);
	if (x0 < 0) x0 = 0;
	if (y0 < 0) y0 = 0;
	if (x1 > t->w) x1 = t->w;
	if (y1 > t->h) y1 = t->h;
	double per_x = sw / dw / t->scale, per_y = sh / dh / t->scale;    /* texture pixels per picture pixel */
	int nx = per_x > 4 ? 4 : per_x < 1 ? 1 : (int)per_x, ny = per_y > 4 ? 4 : per_y < 1 ? 1 : (int)per_y;
	for (int py = y0; py < y1; py++) {
		double ly = (py + 0.5) / t->scale - by;                 /* layout pixels into the surface */
		if (ly < 0 || ly >= dh) continue;
		for (int px = x0; px < x1; px++) {
			double lx = (px + 0.5) / t->scale - bx;
			if (lx < 0 || lx >= dw) continue;
			unsigned sum[4] = { 0, 0, 0, 0 }, n = 0;
			for (int j = 0; j < ny; j++) for (int i = 0; i < nx; i++) {
				int ux = (int)(sx0 + (lx - 0.5 / t->scale + (i + 0.5) / (nx * t->scale)) * sw / dw);
				int uy = (int)(sy0 + (ly - 0.5 / t->scale + (j + 0.5) / (ny * t->scale)) * sh / dh);
				if (ux < 0) ux = 0;
				if (uy < 0) uy = 0;
				if (ux >= tw) ux = tw - 1;
				if (uy >= th) uy = th - 1;
				const uint8_t *q = src + ((size_t)uy * tw + ux) * 4;
				for (int k = 0; k < 4; k++) sum[k] += q[k];
				n++;
			}
			uint8_t c[4];
			for (int k = 0; k < 4; k++) c[k] = (uint8_t)(sum[k] / n);
			if (swap) { uint8_t r = c[0]; c[0] = c[2]; c[2] = r; }
			/* a format without alpha (or a region the client called opaque) reads with any alpha at all */
			if (all_opaque || pixman_region32_contains_point(&sb->opaque_region, (int)lx, (int)ly, NULL)) c[3] = 255;
			uint8_t *d = t->px + ((size_t)py * t->w + px) * 4;
			unsigned inv = 255 - c[3];                                  /* over what's already there */
			for (int k = 0; k < 4; k++) d[k] = (uint8_t)(c[k] + (d[k] * inv + 127) / 255);
		}
	}
	free(src);
}

/* the content tree, its hidden parts left out (the tree itself may be hidden: minimised, another desktop) */
static void thumb_walk(struct wlr_scene_node *node, int x, int y, struct thumb *t)
{
	if (node->type == WLR_SCENE_NODE_TREE) {
		struct wlr_scene_tree *tree = wlr_scene_tree_from_node(node);
		struct wlr_scene_node *child;
		wl_list_for_each(child, &tree->children, link)
			if (child->enabled) thumb_walk(child, x + child->x, y + child->y, t);
	} else if (node->type == WLR_SCENE_NODE_BUFFER) {
		thumb_buffer(wlr_scene_buffer_from_node(node), x, y, t);
	}
}

/* "thumb <id> <width> <height> [<drawn>]": answered "thumb <id> <w> <h> <file> <drawn>" (the picture fits in
 * width × height and keeps the window's shape; drawn says which of its frames it shows), "thumb <id> =" when the
 * window hasn't drawn since the picture of frame <drawn> (nothing is read), or "thumb <id> -" when there's none */
static void thumb_command(struct server *s, struct ipc_client *c, char *arg)
{
	char *f2 = arg ? strchr(arg, '\t') : NULL, *f3 = f2 ? strchr(f2 + 1, '\t') : NULL, *f4 = f3 ? strchr(f3 + 1, '\t') : NULL;
	uint64_t id = arg ? strtoull(arg, NULL, 10) : 0;
	int maxw = f2 ? atoi(f2 + 1) : 0, maxh = f3 ? atoi(f3 + 1) : 0;
	struct view *v = view_by_shell_id(s, id);
	if (s->locked || !c->session_owner || !v || v->kind == K_LOCK || !v->content || v->w <= 0 || v->h <= 0 || maxw <= 0 || maxh <= 0 || maxw > 4096 || maxh > 4096) {
		ipc_send(s, c, "thumb\t%llu\t-", (unsigned long long)id);
		return;
	}
	if (f4 && !v->thumb_layers && (uint32_t)strtoul(f4 + 1, NULL, 10) == v->drawn) {
		ipc_send(s, c, "thumb\t%llu\t=", (unsigned long long)id);
		return;
	}
	double scale = fmin((double)maxw / v->w, (double)maxh / v->h);
	if (scale > 1) scale = 1;
	struct thumb t = {
		.w = (int)lround(v->w * scale), .h = (int)lround(v->h * scale), .scale = scale, .renderer = s->renderer,
	};
	if (t.w < 1) t.w = 1;
	if (t.h < 1) t.h = 1;
	t.px = calloc((size_t)t.w * t.h, 4);
	if (!t.px) { ipc_send(s, c, "thumb\t%llu\t-", (unsigned long long)id); return; }
	thumb_walk(&v->content->node, 0, 0, &t);
	v->thumb_layers = t.surfaces > 1;

	char path[sizeof s->ipc_path + 48], tmp[sizeof path + 8];
	snprintf(path, sizeof path, "%s.thumb-%llu", s->ipc_path, (unsigned long long)id);
	snprintf(tmp, sizeof tmp, "%s.part", path);
	bool ok = false;
	int fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
	if (fd >= 0) {
		uint8_t head[16] = { 'R', 'S', 'T', 'H', 'U', 'M', 'B', '1' };
		for (int k = 0; k < 4; k++) { head[8 + k] = (uint8_t)(t.w >> (8 * k)); head[12 + k] = (uint8_t)(t.h >> (8 * k)); }
		size_t len = (size_t)t.w * t.h * 4;
		ok = write(fd, head, sizeof head) == (ssize_t)sizeof head && write(fd, t.px, len) == (ssize_t)len;
		ok = close(fd) == 0 && ok && rename(tmp, path) == 0;
		if (!ok) unlink(tmp);
	}
	free(t.px);
	if (ok) ipc_send(s, c, "thumb\t%llu\t%d\t%d\t%s\t%u", (unsigned long long)id, t.w, t.h, path, v->drawn);
	else ipc_send(s, c, "thumb\t%llu\t-", (unsigned long long)id);
}

/* "on-desktop <id> <n>" for a window the taskbar lists (-1: on every desktop) */
static void shell_desk_line(struct view *v, struct ipc_client *only)
{
	if (!stack_listed(v)) return;
	ipc_send(v->server, only, "on-desktop\t%llu\t%d", (unsigned long long)view_shell_id(v), view_sticky(v) ? -1 : v->desk);
}

static void shell_desks_line(struct server *s, struct ipc_client *only)
{
	ipc_send(s, only, "desktops\t%d\t%d", s->ndesk, s->curdesk);
}

/* after the shown desktop changed: draw its windows, hide the others', and give the keyboard to the window used last
 * there (unless the caller focuses one: keep) */
static void desk_refresh(struct server *s, struct view *keep)
{
	struct view *v;
	wl_list_for_each(v, &s->views, link) if (v->mapped && !v->unmanaged) view_show_state(v);
	struct view *f = s->focused;
	if (f && !view_on_desk(f)) {
		view_set_activated(f, false);
		s->focused = NULL;
		view_update_decorations(f);
	}
	if (!keep) focus_next(s, NULL);
	shell_desks_line(s, NULL);
	shell_stack(s);
}

static void desk_switch(struct server *s, int d, struct view *keep)
{
	if (d < 0 || d >= s->ndesk || d == s->curdesk) return;
	s->curdesk = d;
	desk_refresh(s, keep);
}

static void view_to_desk(struct view *v, int d)
{
	struct server *s = v->server;
	if (v->unmanaged || v->kind == K_DESKTOP || v->kind == K_DOCK || v->kind == K_NOTIFY || v->kind == K_SPLASH) return;
	v->desk = d < 0 ? -1 : d >= s->ndesk ? s->ndesk - 1 : d;
	view_show_state(v);
	if (s->focused == v && !view_on_desk(v)) {
		view_set_activated(v, false);
		s->focused = NULL;
		view_update_decorations(v);
		focus_next(s, v);
	}
	shell_desk_line(v, NULL);
}

/* how many desktops (1–20); windows on desktops that go move to the last one left */
static void desk_count(struct server *s, int n)
{
	if (n < 1) n = 1;
	if (n > 20) n = 20;
	if (n == s->ndesk) return;
	s->ndesk = n;
	struct view *v;
	wl_list_for_each(v, &s->views, link)
		if (v->mapped && !v->unmanaged && v->desk >= n) { v->desk = n - 1; shell_desk_line(v, NULL); }
	if (s->curdesk >= n) s->curdesk = n - 1;
	desk_refresh(s, s->focused && view_on_desk(s->focused) ? s->focused : NULL);
}

static void cursor_theme_set(struct server *s, const char *theme, int size);
static void idle_rearm(struct server *s);
static void input_activity(struct server *s);
static void keymap_set(struct server *s, const char *layout, const char *variant, const char *options);
static void dpms_set(struct server *s, bool on);

static void peek_buffer(struct wlr_scene_buffer *b, int sx, int sy, void *data)
{
	(void)sx; (void)sy;
	wlr_scene_buffer_set_opacity(b, *(float *)data);
}

/* The tests (REDSTAR_TEST_HOTPLUG, on the headless backend): every screen unplugged, as a monitor that's switched
 * off goes from DisplayPort or HDMI, and a screen plugged in again. */
static void test_unplug(struct server *s, struct ipc_client *c)
{
	struct output *o, *tmp;
	wl_list_for_each_safe(o, tmp, &s->outputs, link) wlr_output_destroy(o->wlr);
	ipc_send(s, c, "test-unplugged");
}

static void find_headless(struct wlr_backend *b, void *data)
{
	if (wlr_backend_is_headless(b)) *(struct wlr_backend **)data = b;
}

static void test_plug(struct server *s, struct ipc_client *c)
{
	struct wlr_backend *h = NULL;
	if (wlr_backend_is_multi(s->backend)) wlr_multi_for_each_backend(s->backend, find_headless, &h);
	else if (wlr_backend_is_headless(s->backend)) h = s->backend;
	ipc_send(s, c, "%s", h && wlr_headless_add_output(h, 1280, 720) ? "test-plugged" : "test-plug-failed");
}

static void ipc_command(struct ipc_client *c, char *line)
{
	struct server *s = c->server;
	char *arg = strchr(line, '\t');
	if (!arg) arg = strchr(line, ' ');
	if (arg) *arg++ = 0;
	if (strcmp(line, "hello") == 0) {
		struct view *v;
		c->all = arg && strcmp(arg, "all") == 0;
		wl_list_for_each_reverse(v, &s->views, link) {
			if (native_listed(v) || (c->all && x11_listed(v))) { v->announced = true; shell_window_line(v, c); }
			if (v->mapped && v->token[0]) shell_token_line(v, c);
			shell_desk_line(v, c);
			if (native_listed(v) || (c->all && x11_listed(v))) shell_screen_line(v, c);
		}
		shell_desks_line(s, c);
		uint64_t active = s->focused && stack_listed(s->focused) ? view_shell_id(s->focused) : 0;
		ipc_send(s, c, "active\t%llu", (unsigned long long)active);
		s->last_active = active;
		s->last_stack[0] = 0;
		shell_tablet_line(s, c);
		if (s->locked && !s->ext_lock) ipc_send(s, c, "locked\t1");    /* a shell that started again shows its lock screen */
		shell_stack(s);
		return;
	}
	if (strcmp(line, "thumb") == 0) { thumb_command(s, c, arg); return; }
	if (strcmp(line, "focused") == 0) {        /* asks only: "hello" would also reset what the shell was last told */
		uint64_t active = !s->locked && s->focused && stack_listed(s->focused) ? view_shell_id(s->focused) : 0;
		ipc_send(s, c, "focused\t%llu", (unsigned long long)active);
		return;
	}
	if (s->locked && !c->session_owner && strcmp(line, "outputs") != 0) return;
	if (strcmp(line, "shortcuts") == 0) {
		s->shell_shortcuts = arg && strcmp(arg, "on") == 0;
		s->super_down = s->super_used = s->switching = false;      /* a shell that starts again saw nothing pressed */
		wlr_log(WLR_INFO, "global shortcuts %s for the shell", s->shell_shortcuts ? "taken" : "released");
		return;
	}
	if (strcmp(line, "switcher-end") == 0) { s->switching = false; return; }
	if (strcmp(line, "clip-watch") == 0) {
		s->clip_watch = arg && strcmp(arg, "on") == 0;
		if (!s->clip_watch) clip_read_end(s);
		else clip_selection_read(s);
		return;
	}
	if (strcmp(line, "clip") == 0) { clip_in_part(s, arg ? arg : ""); return; }
	if (strcmp(line, "clip-end") == 0) { clip_in_end(s); return; }
	/* as with virtual keyboards, no other program may type into a window */
	if (strcmp(line, "type") == 0) { if (c->session_owner && arg) type_begin(s, arg); return; }
	if (strcmp(line, "keymap") == 0) {               /* "keymap\tLAYOUTS\tVARIANTS\tOPTIONS" */
		char *layout = arg ? arg : (char *)"", *variant = strchr(layout, '\t'), *options = NULL;
		if (variant) { *variant++ = 0; options = strchr(variant, '\t'); if (options) *options++ = 0; }
		keymap_set(s, layout, variant, options);
		return;
	}
	if (strcmp(line, "idle-timeout") == 0) {          /* seconds without input before "idle-start"; 0: never */
		s->idle_timeout = arg ? atoi(arg) : 0;
		if (s->idle_timeout < 0) s->idle_timeout = 0;
		idle_rearm(s);
		return;
	}
	if (strcmp(line, "dpms") == 0) { dpms_set(s, !(arg && strcmp(arg, "off") == 0)); return; }
	if (strcmp(line, "inhibit") == 0) {                /* the shell holds idle off (its own video player, a D-Bus inhibitor) */
		s->shell_inhibit = arg && atoi(arg) > 0;
		wlr_idle_notifier_v1_set_inhibited(s->idle_notifier, s->inhibitors > 0 || s->shell_inhibit);
		return;
	}
	if (strcmp(line, "touchpad") == 0) {
		if (arg && strlen(arg) == 3 && strspn(arg, "012") == 3) {
			memcpy(s->pad_options, arg, sizeof(s->pad_options));
			struct touchpad *pad;
			wl_list_for_each(pad, &s->touchpads, link) apply_touchpad(pad, arg);
		}
		return;
	}
	if (strcmp(line, "mouse") == 0) {
		int speed, reverse;
		if (arg && sscanf(arg, "%3d\t%1d", &speed, &reverse) == 2 &&
				speed >= 50 && speed <= 200 && (reverse == 0 || reverse == 1)) {
			s->mouse_scale = speed / 100.0;
			s->natural_scroll = reverse;
		}
		return;
	}
	if (strcmp(line, "cursor") == 0) {
		char *theme = arg ? arg : (char *)"", *size = strchr(theme, '\t');
		if (size) *size++ = 0;
		cursor_theme_set(s, theme, size ? atoi(size) : 24);
		return;
	}
	if (strcmp(line, "accent") == 0) {               /* "accent\t#RRGGBB": snap previews and title bars */
		unsigned int r, g, b;
		if (arg && sscanf(arg, "#%02x%02x%02x", &r, &g, &b) == 3) {
			C_ACCENT[0] = r / 255.0; C_ACCENT[1] = g / 255.0; C_ACCENT[2] = b / 255.0;
			struct view *v;
			wl_list_for_each(v, &s->views, link) if (v->mapped) {
				v->title_w = -1;                     /* drawn again, in the new accent */
				view_update_decorations(v);
			}
		}
		return;
	}
	if (strcmp(line, "theme") == 0) {                /* "theme\tlight|dark": the title bars follow the shell's theme */
		bool light = arg && strcmp(arg, "light") == 0;
		if (light != frame_light) {
			frame_light = light;
			struct view *v;
			wl_list_for_each(v, &s->views, link) if (v->mapped) {
				v->title_w = -1;                     /* drawn again, in the other theme */
				view_update_decorations(v);
			}
		}
		return;
	}
	if (strcmp(line, "blur") == 0) { if (arg) glass_blur_set_strength(s->blur, atoi(arg)); return; }
	if (strcmp(line, "chrome") == 0) {               /* "chrome\tmetal" or "chrome\tglass\t#RRGGBB\t<percent>" */
		char *kind = arg ? arg : (char *)"metal", *tint = strchr(kind, '\t'), *percent = NULL;
		if (tint) *tint++ = 0;
		if (tint && (percent = strchr(tint, '\t'))) *percent++ = 0;
		int pc = percent ? atoi(percent) : 60;
		double op = (pc < 30 ? 30 : pc > 100 ? 100 : pc) / 100.0;
		bool glass = strcmp(kind, "glass") == 0;
		unsigned int r = 0x10, g = 0x10, b = 0x14;
		if (glass && tint && sscanf(tint, "#%02x%02x%02x", &r, &g, &b) != 3) { r = 0x10; g = 0x10; b = 0x14; }
		double c[3] = { r / 255.0, g / 255.0, b / 255.0 };
		if (glass != frame_glass || (glass && (memcmp(c, C_GLASS, sizeof c) != 0 || op != glass_opacity))) {
			frame_glass = glass;
			memcpy(C_GLASS, c, sizeof c);
			glass_opacity = op;
			struct view *v;
			wl_list_for_each(v, &s->views, link) if (v->mapped) {
				v->title_w = -1;                     /* drawn again, in the other material or tint */
				v->sides_w = -1;
				view_apply_geometry(v);              /* glass's sides are thicker: the frame changes size */
			}
		}
		return;
	}
	if (strcmp(line, "tablet") == 0) {               /* "tablet\ton|off\t<fill 0|1>\t<edges>" */
		char *fill = arg ? strchr(arg, '\t') : NULL, *edges = NULL;
		if (fill) *fill++ = 0;
		if (fill && (edges = strchr(fill, '\t'))) *edges++ = 0;
		tablet_set(s, arg && strcmp(arg, "on") == 0, fill && *fill == '1', edges ? edges : "");
		return;
	}
	if (strcmp(line, "peek") == 0) {                 /* "peek\ton|off": every window nearly see-through (Show desktop) */
		float op = arg && strcmp(arg, "on") == 0 ? 0.08f : 1.0f;
		struct view *v;
		wl_list_for_each(v, &s->views, link)
			if (v->tree && v->kind != K_DESKTOP && v->kind != K_DOCK && v->kind != K_NOTIFY)
				wlr_scene_node_for_each_buffer(&v->tree->node, peek_buffer, &op);
		return;
	}
	if (strcmp(line, "desktops") == 0) { if (arg) desk_count(s, atoi(arg)); return; }
	if (strcmp(line, "desktop") == 0) { if (arg) desk_switch(s, atoi(arg), NULL); return; }
	if (strcmp(line, "to-desktop") == 0) {           /* "to-desktop\t<desktop>\t<id>"; desktop -1: every desktop */
		char *id = arg ? strchr(arg, '\t') : NULL;
		struct view *v = id ? view_by_shell_id(s, strtoull(id + 1, NULL, 10)) : NULL;
		if (v) view_to_desk(v, atoi(arg));
		return;
	}
	if (strcmp(line, "nightlight") == 0) { night_set(s, c, arg); return; }
	if (strcmp(line, "outputs") == 0) { outputs_describe(s, c); return; }
	if (getenv("REDSTAR_TEST_HOTPLUG") && strcmp(line, "test-unplug") == 0) { test_unplug(s, c); return; }
	if (getenv("REDSTAR_TEST_HOTPLUG") && strcmp(line, "test-plug") == 0) { test_plug(s, c); return; }
	if (getenv("REDSTAR_TEST_HOTPLUG") && arg && strcmp(line, "test-input") == 0) {
		ipc_send(s, c, simulated_input(s->backend, arg) ? "test-input-done" : "test-input-failed");
		return;
	}
	if (strcmp(line, "role") == 0) { if (arg) role_command(s, arg, c->session_owner); return; }
	if (strcmp(line, "lock") == 0) { lock_set(s, true); return; }
	if (strcmp(line, "unlock") == 0) { if (c->session_owner && !s->ext_lock) lock_set(s, false); return; }
	if (strcmp(line, "outputs-save") == 0) { outputs_save(s); return; }
	if (strcmp(line, "output-set") == 0) { output_set_from_ipc(s, c, arg ? arg : (char *)""); return; }
	if (!arg) return;
	struct view *v = view_by_shell_id(s, strtoull(arg, NULL, 10));
	if (!v) return;
	if (strcmp(line, "activate") == 0) { if (v->minimized) view_set_minimized(v, false); else focus_view(v); }
	else if (strcmp(line, "close") == 0) view_close(v);
	else if (strcmp(line, "minimize") == 0) view_set_minimized(v, true);
	else if (strcmp(line, "maximize") == 0) view_set_maximized(v, true);
	else if (strcmp(line, "restore") == 0) { if (v->maximized) view_set_maximized(v, false); }
	else if (strcmp(line, "left") == 0) view_snap(v, -1);
	else if (strcmp(line, "right") == 0) view_snap(v, 1);
	else for (int z = ZONE_TL; z <= ZONE_BR; z++) if (strcmp(line, ZONE_NAMES[z]) == 0) { view_snap_zone(v, z, false); break; }
}

static int ipc_readable(int fd, uint32_t mask, void *data)
{
	struct ipc_client *c = data;
	if (c->dead) return 0;
	/* a client may write a line and hang up at once (crimson-panels saying where its panel goes): what it wrote
	 * is read before the hang-up ends it. Hanging up with something of ours unread is an error rather than an end,
	 * and what it wrote is still there */
	ssize_t n = read(fd, c->buf + c->len, sizeof c->buf - 1 - c->len);
	if (n <= 0) { if (n < 0 && (errno == EAGAIN || errno == EINTR) && !(mask & (WL_EVENT_HANGUP | WL_EVENT_ERROR))) return 0; ipc_kill(c); return 0; }
	c->len += (size_t)n;
	c->buf[c->len] = 0;
	char *start = c->buf, *nl;
	while ((nl = strchr(start, '\n'))) {
		*nl = 0;
		if (nl > start && nl[-1] == '\r') nl[-1] = 0;
		if (!c->dead) ipc_command(c, start);
		start = nl + 1;
	}
	c->len = strlen(start);
	memmove(c->buf, start, c->len + 1);
	if (c->len >= sizeof c->buf - 1) c->len = 0;        /* an overlong line: forget it */
	/* hung up: the rest comes on the next call (more to read), or the read finds the end and ends it */
	return 0;
}

static int ipc_accept(int fd, uint32_t mask, void *data)
{
	(void)mask;
	struct server *s = data;
	int cfd = accept(fd, NULL, NULL);
	if (cfd < 0) return 0;
	fcntl(cfd, F_SETFD, FD_CLOEXEC);
	fcntl(cfd, F_SETFL, O_NONBLOCK);
	struct ipc_client *c = calloc(1, sizeof *c);
	if (!c) { close(cfd); return 0; }
	c->server = s;
	c->fd = cfd;
	struct ucred peer;
	socklen_t len = sizeof peer;
	c->session_owner = s->child > 0 && getsockopt(cfd, SOL_SOCKET, SO_PEERCRED, &peer, &len) == 0 &&
		len == sizeof peer && peer.pid == s->child;
	c->source = wl_event_loop_add_fd(s->loop, cfd, WL_EVENT_READABLE, ipc_readable, c);
	wl_list_insert(&s->ipc_clients, &c->link);
	return 0;
}

static void ipc_start(struct server *s, const char *socket_name)
{
	snprintf(s->ipc_path, sizeof s->ipc_path, "%s/redstar-comp.%s.sock", getenv("XDG_RUNTIME_DIR"), socket_name);
	int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
	if (fd < 0) return;
	struct sockaddr_un addr = { .sun_family = AF_UNIX };
	snprintf(addr.sun_path, sizeof addr.sun_path, "%s", s->ipc_path);
	unlink(s->ipc_path);
	if (bind(fd, (struct sockaddr *)&addr, sizeof addr) < 0 || listen(fd, 8) < 0) {
		wlr_log(WLR_ERROR, "no shell connection: could not open %s", s->ipc_path);
		close(fd);
		return;
	}
	s->ipc_fd = fd;
	s->ipc_source = wl_event_loop_add_fd(s->loop, fd, WL_EVENT_READABLE, ipc_accept, s);
	setenv("REDSTAR_COMP_SOCKET", s->ipc_path, true);
}

static void ipc_stop(struct server *s)
{
	struct ipc_client *c, *tmp;
	wl_list_for_each_safe(c, tmp, &s->ipc_clients, link) ipc_client_free(c);
	if (s->ipc_source) wl_event_source_remove(s->ipc_source);
	if (s->ipc_fd >= 0) { close(s->ipc_fd); unlink(s->ipc_path); }
}

/* ── tokens: a stable identity for the shell's own windows ──
 * Titles repeat ("Files — Documents" twice), so the shell names each of its windows once: it sets the title to an
 * invisible marker (U+2063) + "rs:" + a token, redstar-comp keeps the token for that window for good — never showing
 * that title — and answers "token <token> <id>"; then the shell puts the real title back. */
#define TOKEN_MARK "\xE2\x81\xA3rs:"

static void shell_token_line(struct view *v, struct ipc_client *only)
{
	if (!v->token[0] || v->x11) return;
	ipc_send(v->server, only, "token\t%s\t%llu", v->token, (unsigned long long)view_shell_id(v));
}

static bool token_take(struct view *v, const char *title)
{
	size_t n = strlen(TOKEN_MARK);
	if (v->x11 || !title || strncmp(title, TOKEN_MARK, n) != 0) return false;
	size_t i = 0;
	for (const char *t = title + n; *t && i + 1 < sizeof v->token; t++)
		if ((*t >= 'a' && *t <= 'z') || (*t >= 'A' && *t <= 'Z') || (*t >= '0' && *t <= '9') || *t == '-') v->token[i++] = *t;
	v->token[i] = 0;
	if (v->mapped) shell_token_line(v, NULL);
	return true;
}

/* ── roles: the shell's own windows when it runs natively on Wayland (no X11 window types there) ──
 *   role <desktop|dock|notification|dialog|bare|normal|lock> <pid> <title> <strut left> <right> <top> <bottom> [screen]
 *        [overhang]                                 (a dock with a screen, its output's name: along that screen's foot;
 *                                                   a desktop with one: covering that screen; a dock at the foot with an
 *                                                   overhang is that much taller than its strut, reaching above the
 *                                                   space it keeps, where Start's banner hangs over windows, its input
 *                                                   region leaving the rest of that strip to them)
 *   role panel <pid> <title> <right edge> <centre> 0 0   one of the shell's panels (crimson-panels sends its
 *                                                   own): no frame, not on the taskbar, above windows, its right
 *                                                   edge at the taskbar button it belongs to and just above the
 *                                                   taskbar (0: centred on the screen); or with a centre, centred
 *                                                   on that x and in the middle of its screen's height (Snap Assist
 *                                                   in the half left over)
 *   role sign <pid> <title> 0 0 0 0                 like a centred panel, but it doesn't take the keyboard (the
 *                                                   desktop's name for a moment after switching)
 * The first native window of that process with that title gets the role (before or after it appears). */
struct shell_role { bool used, bare, panel; enum kind kind; int pid; char title[256]; uint32_t strut[4]; int anchor, centre; char output[64]; int overhang; };
#define MAX_ROLES 24
static struct shell_role roles[MAX_ROLES];

static int view_pid(struct view *v)
{
	pid_t pid = 0;
	if (!v->x11 && v->xdg && v->xdg->base->resource)
		wl_client_get_credentials(wl_resource_get_client(v->xdg->base->resource), &pid, NULL, NULL);
	return (int)pid;
}

/* a shell's taskbar: along the edge of the screen it was given (or the one it's on) that its strut names — the
 * bottom, the top, the left or the right (Settings' taskbar position), as deep as the strut */
static void dock_place(struct view *v)
{
	if (v->x11 || v->kind != K_DOCK) return;
	const uint32_t *st = v->strut;
	if (!st[0] && !st[1] && !st[2] && !st[3]) return;
	struct wlr_box ob = {0};
	struct wlr_output *o = output_named(v->server, v->dock_output);
	if (o) wlr_output_layout_get_box(v->server->layout, o, &ob);
	else ob = output_box_for(v);
	if (ob.width <= 0) return;
	if (st[3]) { v->x = ob.x; v->w = ob.width; v->h = (int)st[3] + v->dock_overhang; v->y = ob.y + ob.height - v->h; }
	else if (st[2]) { v->x = ob.x; v->y = ob.y; v->w = ob.width; v->h = (int)st[2]; }
	else if (st[0]) { v->x = ob.x; v->y = ob.y; v->w = (int)st[0]; v->h = ob.height; }
	else { v->w = (int)st[1]; v->x = ob.x + ob.width - v->w; v->y = ob.y; v->h = ob.height; }
	if (v->mapped && v->tree) view_apply_geometry(v);
}

static void role_apply(struct view *v, struct shell_role *r)
{
	struct server *s = v->server;
	bool changed = v->kind != r->kind;
	/* the desktop, the taskbar and notifications are never full-screen or maximised; the shell's other frameless
	 * windows keep what they asked for (its lock screen is full-screen: the role can arrive after it mapped) */
	bool keeps_state = r->kind == K_NORMAL || r->kind == K_UTILITY || r->kind == K_LOCK;
	bool wants_full = keeps_state && (v->fullscreen || (!v->x11 && v->xdg && v->xdg->requested.fullscreen));
	memcpy(v->strut, r->strut, sizeof v->strut);
	if (r->panel && !v->panel) {
		v->panel = true;
		v->anchor = r->anchor;
		v->centre = r->centre;
		v->decorated = false;
		if (v->mapped && v->tree) {
			wlr_scene_node_reparent(&v->tree->node, layer_for(v));
			view_place(v, false);
			view_apply_geometry(v);
		}
	} else if (r->panel) { v->anchor = r->anchor; v->centre = r->centre; }
	if (r->bare && !v->bare) {
		/* no frame and not on the taskbar: the shell's switcher and other chrome of its own */
		v->bare = true;
		v->decorated = false;
		if (v->mapped && v->tree) { view_apply_geometry(v); view_update_decorations(v); }
	}
	/* a taskbar's or a desktop's screen (none: where it is) */
	if (r->kind == K_DOCK || r->kind == K_DESKTOP) snprintf(v->dock_output, sizeof v->dock_output, "%s", r->output);
	v->dock_overhang = r->kind == K_DOCK ? r->overhang : 0;
	if (changed) {
		shell_gone(v);
		v->kind = r->kind;
		v->decorated = r->kind == K_NORMAL || r->kind == K_DIALOG ? v->decorated : false;
		v->title_w = -1;
		if (!keeps_state) v->maximized = v->fullscreen = false;
		if (v->mapped && v->tree) {
			wlr_scene_node_reparent(&v->tree->node, layer_for(v));
			if (v->kind == K_DESKTOP) { view_place(v, false); wlr_scene_node_lower_to_bottom(&v->tree->node); }
			if (v->kind == K_NOTIFY) view_place(v, false);
			view_apply_geometry(v);
		}
	}
	share_update(v);
	if (r->kind == K_DOCK) dock_place(v);
	else if (r->kind == K_DESKTOP && !changed && v->mapped && v->tree) { view_place(v, false); view_apply_geometry(v); }
	if ((wants_full || r->kind == K_LOCK) && v->mapped && !v->fullscreen) view_set_fullscreen(v, true);
	if (r->kind == K_LOCK && v->mapped) focus_view(v);
	if (v->mapped) update_workarea(s);
}

/* gives the view its role if the shell asked for one; true when it has one */
static bool roles_check(struct view *v)
{
	if (v->x11 || !v->xdg || !v->xdg->title) return false;
	int pid = view_pid(v);
	for (int i = 0; i < MAX_ROLES; i++) {
		struct shell_role *r = &roles[i];
		if (!r->used || r->pid != pid || strcmp(r->title, v->xdg->title) != 0) continue;
		/* one desktop for each title (each screen's has its own): another of the shell's windows that happens to
		 * share its title (a dialog called "Crimson Banner OS") stays an ordinary window, not a second desktop */
		if (r->kind == K_DESKTOP && v->kind != K_DESKTOP) {
			struct view *o;
			bool taken = false;
			wl_list_for_each(o, &v->server->views, link)
				if (o != v && o->kind == K_DESKTOP && o->xdg && o->xdg->title && strcmp(o->xdg->title, r->title) == 0) taken = true;
			if (taken) return false;
		}
		role_apply(v, r);
		return r->kind != K_NORMAL;
	}
	return false;
}

static void role_command(struct server *s, char *arg, bool owner)
{
	char *f[9] = {0};
	int n = 0;
	for (char *t = arg; t && n < 9; n++) {
		f[n] = t;
		t = strchr(t, '\t');
		if (t) *t++ = 0;
	}
	if (n < 3) return;
	/* "sign": a panel that doesn't take the keyboard (the desktop's name for a moment after switching) */
	bool sign = strcmp(f[0], "sign") == 0;
	bool panel = sign || strcmp(f[0], "panel") == 0;
	bool bare = panel || strcmp(f[0], "bare") == 0;
	/* "dialog": one of the shell's own prompts (Ctrl+Alt+Delete's menu), framed like a popup, with only Close */
	enum kind k = strcmp(f[0], "desktop") == 0 ? K_DESKTOP : strcmp(f[0], "dock") == 0 ? K_DOCK
		: strcmp(f[0], "notification") == 0 || sign ? K_NOTIFY : strcmp(f[0], "dialog") == 0 ? K_DIALOG : strcmp(f[0], "lock") == 0 ? K_LOCK : bare ? K_UTILITY : K_NORMAL;
	int pid = atoi(f[1]);
	/* A PID or title in a role message is just a claim. Protect the shell's
	 * roles too, so another connection cannot replace its lock role. */
	if ((k == K_LOCK && (!owner || pid != s->child)) || (!owner && pid == s->child)) return;
	struct shell_role *r = NULL;
	for (int i = 0; i < MAX_ROLES && !r; i++)
		if (roles[i].used && roles[i].pid == pid && strcmp(roles[i].title, f[2]) == 0) r = &roles[i];
	for (int i = 0; i < MAX_ROLES && !r; i++) if (!roles[i].used) r = &roles[i];
	if (!r) return;
	r->used = true;
	r->bare = bare;
	r->panel = panel;
	r->kind = k;
	r->pid = pid;
	snprintf(r->title, sizeof r->title, "%s", f[2]);
	for (int i = 0; i < 4; i++) r->strut[i] = f[3 + i] ? (uint32_t)strtoul(f[3 + i], NULL, 10) : 0;
	snprintf(r->output, sizeof r->output, "%s", f[7] ? f[7] : "");
	/* a taskbar's overhang above its strut at the foot (Start's banner), at most 64 */
	r->overhang = f[8] ? atoi(f[8]) : 0;
	if (r->overhang < 0 || r->overhang > 64 || k != K_DOCK) r->overhang = 0;
	/* a panel reserves no space: its first number is where it goes */
	r->anchor = panel ? (int)r->strut[0] : 0;
	r->centre = panel ? (int)r->strut[1] : 0;
	if (panel) memset(r->strut, 0, sizeof r->strut);
	for (int i = 0; i < 4; i++) r->strut[i] = strut_depth(r->strut[i]);
	struct view *v;
	wl_list_for_each(v, &s->views, link) if (v->mapped && !v->x11) roles_check(v);
}

/* ── global shortcuts for the shell: the same keys and rules as its X11 key grabs (Services/X11Desktop.cs) ── */
static bool swallowed(struct server *s, uint32_t kc) { return kc < 1024 && (s->swallowed[kc / 8] & (1u << (kc % 8))); }
static void set_swallowed(struct server *s, uint32_t kc, bool on)
{
	if (kc >= 1024) return;
	if (on) s->swallowed[kc / 8] |= (uint8_t)(1u << (kc % 8));
	else s->swallowed[kc / 8] &= (uint8_t)~(1u << (kc % 8));
}

static void shell_key(struct server *s, const char *name) { ipc_send(s, NULL, "key\t%s", name); }

/* Capture uses dedicated Wayland connections. Registry filtering covers both
 * advertisement and bind, including names learned before the lock. */
static bool capture_interface(const char *name)
{
	static const char *const prefixes[] = {
		"zwlr_screencopy_", "zwlr_export_dmabuf_", "ext_image_copy_capture_",
		"ext_image_capture_source_", "ext_output_image_capture_source_",
		"ext_foreign_toplevel_image_capture_source_", "ext_foreign_toplevel_list_",
		"ext_foreign_toplevel_handle_",
	};
	for (size_t i = 0; i < sizeof prefixes / sizeof prefixes[0]; i++)
		if (strncmp(name, prefixes[i], strlen(prefixes[i])) == 0) return true;
	return false;
}

/* Match installed executables by device and inode, never client-supplied
 * app IDs, argv or process names. The picker lives in the portal backend. */
static bool runs_binary(pid_t pid, const char *path)
{
	char proc[64];
	struct stat exe, trusted;
	snprintf(proc, sizeof proc, "/proc/%d/exe", (int)pid);
	return path && pid > 0 && stat(proc, &exe) == 0 && stat(path, &trusted) == 0 &&
		exe.st_dev == trusted.st_dev && exe.st_ino == trusted.st_ino;
}

static pid_t parent_pid(pid_t pid)
{
	char path[64], line[256];
	snprintf(path, sizeof path, "/proc/%d/status", (int)pid);
	FILE *f = fopen(path, "re");
	if (!f) return -1;
	int parent = -1;
	while (fgets(line, sizeof line, f))
		if (sscanf(line, "PPid: %d", &parent) == 1) break;
	fclose(f);
	return parent;
}

static bool privileged_global_filter(const struct wl_client *client, const struct wl_global *global, void *data)
{
	struct server *s = data;
	const char *name = wl_global_get_interface(global)->name;
	/* An arbitrary client must not be able to click Share or type into
	 * the picker. Trust is set when launching the compositor, not by apps. */
	if (strcmp(name, "zwp_virtual_keyboard_manager_v1") == 0 ||
		strcmp(name, "zwlr_virtual_pointer_manager_v1") == 0) {
		pid_t peer;
		wl_client_get_credentials(client, &peer, NULL, NULL);
		const char *tool = getenv("REDSTAR_TRUSTED_INPUT");
		return runs_binary(peer, "/usr/bin/squeekboard") ||
			(tool && tool[0] == '/' && runs_binary(peer, tool));
	}
	if (!capture_interface(name)) return true;
	if (s->locked) return false;
	pid_t pid;
	wl_client_get_credentials(client, &pid, NULL, NULL);
	/* Headless integration tests designate one capture executable at startup. */
	const char *backend = getenv("WLR_BACKENDS");
	if (backend && strcmp(backend, "headless") == 0 && runs_binary(pid, getenv("REDSTAR_TEST_CAPTURE"))) return true;
	const char *portal = "/usr/lib/xdg-desktop-portal-wlr";
	if (runs_binary(pid, portal)) return true;
	if (strncmp(name, "ext_foreign_toplevel_", sizeof("ext_foreign_toplevel_") - 1) == 0) return false;
	/* The local Screenshot and Recorder buttons launch these helpers. A
	 * random Wayland client invoking the same command gets no permission. */
	bool grim = runs_binary(pid, "/usr/bin/grim");
	if (!grim && !runs_binary(pid, "/usr/bin/wf-recorder")) return false;
	pid_t parent = parent_pid(pid);
	if (runs_binary(parent, "/usr/bin/crimson-screen-recorder")) return true;
	return grim && ((parent > 0 && parent == s->child) ||
		runs_binary(parent, "/usr/bin/crimson-screenshot") || runs_binary(parent, portal));
}

static enum wl_iterator_result find_capture(struct wl_resource *resource, void *data)
{
	if (!capture_interface(wl_resource_get_class(resource))) return WL_ITERATOR_CONTINUE;
	*(bool *)data = true;
	return WL_ITERATOR_STOP;
}

static bool has_capture(struct wl_client *client)
{
	bool found = false;
	wl_client_for_each_resource(client, find_capture, &found);
	return found;
}

static void revoke_capture(struct server *s)
{
	/* Removing a global alone leaves existing sessions, frames and bound
	 * managers usable. Tear them down before committing any locked pixels. */
	struct wl_list *clients = wl_display_get_client_list(s->display);
	struct wl_list *link = clients->next;
	while (link != clients) {
		struct wl_client *client = wl_client_from_link(link);
		link = link->next;
		if (has_capture(client)) wl_client_destroy(client);
	}
}

/* Locks or unlocks the session. Locking covers every screen at once, takes the keyboard and pointer from every
 * window, and stops the shell's shortcuts; the shell's lock windows (role "lock") then show above the cover. */
static void lock_set(struct server *s, bool on)
{
	if (s->locked == on) return;
	pentouch_cancel(s->pentouch);            /* a pen or finger still down belongs to neither side any more */
	s->locked = on;
	if (on) {
		revoke_capture(s);
		struct view *v;
		wl_list_for_each(v, &s->views, link) share_stop(v);
	}
	wlr_scene_node_set_enabled(&s->desktop_scene->node, !on);
	wlr_scene_node_set_enabled(&s->l_lock->node, on);
	wlr_log(WLR_INFO, "%s", on ? "locked" : "unlocked");
	if (on) {
		if (s->grab != G_NONE) { s->grab = G_NONE; s->grab_view = NULL; snap_preview_hide(s); }
		s->press_surface = NULL;
		s->switching = false;
		/* Super's release goes to the lock (lock_shortcut): without this it was still held after unlocking, and the
		 * next letter typed was a shortcut */
		if (s->super_down) shell_key(s, "super-up");
		s->super_down = s->super_used = false;
		input_grabs_end(s);
		wlr_seat_pointer_clear_focus(s->seat);
		wlr_seat_keyboard_clear_focus(s->seat);
		update_constraint(s);
		struct view *v, *lock = NULL;
		wl_list_for_each(v, &s->views, link) if (v->mapped && v->kind == K_LOCK && !lock) lock = v;
		if (lock && !s->ext_lock) focus_view(lock);
		else {
			if (s->focused) { view_set_activated(s->focused, false); view_update_decorations(s->focused); }
			s->focused = NULL;
			wlr_seat_keyboard_notify_clear_focus(s->seat);
		}
	} else {
		s->focused = NULL;
		focus_next(s, NULL);
	}
	if (!s->ext_lock) ipc_send(s, NULL, "locked\t%d", on ? 1 : 0);
}

/* ext-session-lock-v1. A client owns its protocol lock until unlock_and_destroy.
 * Losing the client transfers the still-covered session to the built-in prompt. */
struct lock_view {
	struct server *server;
	struct wlr_session_lock_surface_v1 *surface;
	struct wlr_scene_tree *tree;
	struct wl_list link;
	struct wl_listener map, destroy;
	int width, height;
};

static void lock_ready(struct server *s)
{
	if (!s->lock_pending) return;
	struct output *o;
	wl_list_for_each(o, &s->outputs, link)
		if (o->wlr->enabled && !o->lock_presented) return;
	s->lock_pending = false;
	wlr_session_lock_v1_send_locked(s->ext_lock);
}

static void lock_present(struct wl_listener *l, void *data)
{
	struct output *o = wl_container_of(l, o, present);
	struct wlr_output_event_present *e = data;
	if (!o->server->lock_pending || !o->lock_submitted || !e->presented ||
		(int32_t)(e->commit_seq - o->lock_seq) < 0) return;
	o->lock_presented = true;
	lock_ready(o->server);
}

static void lock_arrange(struct lock_view *v)
{
	struct wlr_box box;
	wlr_output_layout_get_box(v->server->layout, v->surface->output, &box);
	bool visible = box.width > 0 && box.height > 0;
	wlr_scene_node_set_enabled(&v->tree->node, visible);
	if (!visible) return;
	wlr_scene_node_set_position(&v->tree->node, box.x, box.y);
	if (v->width != box.width || v->height != box.height) {
		v->width = box.width;
		v->height = box.height;
		wlr_session_lock_surface_v1_configure(v->surface, box.width, box.height);
	}
}

static void lock_map(struct wl_listener *l, void *data)
{
	struct lock_view *v = wl_container_of(l, v, map);
	keyboard_enter(v->server, v->surface->surface);
}

static void lock_view_destroy(struct wl_listener *l, void *data)
{
	struct lock_view *v = wl_container_of(l, v, destroy);
	struct server *s = v->server;
	wl_list_remove(&v->link);
	wl_list_remove(&v->map.link);
	wl_list_remove(&v->destroy.link);
	wlr_scene_node_destroy(&v->tree->node);
	free(v);
	struct lock_view *next;
	wl_list_for_each(next, &s->lock_views, link) {
		if (next->surface->surface->mapped) {
			keyboard_enter(s, next->surface->surface);
			return;
		}
	}
	wlr_seat_keyboard_clear_focus(s->seat);
}

static void lock_new_surface(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, lock_surface);
	struct wlr_session_lock_surface_v1 *surface = data;
	struct lock_view *v = calloc(1, sizeof *v);
	if (!v) { wl_resource_post_no_memory(surface->resource); return; }
	v->server = s;
	v->surface = surface;
	v->tree = wlr_scene_tree_create(s->l_lock);
	if (!v->tree || !wlr_scene_subsurface_tree_create(v->tree, surface->surface)) {
		if (v->tree) wlr_scene_node_destroy(&v->tree->node);
		free(v);
		wl_resource_post_no_memory(surface->resource);
		return;
	}
	wl_list_insert(&s->lock_views, &v->link);
	v->map.notify = lock_map;
	wl_signal_add(&surface->surface->events.map, &v->map);
	v->destroy.notify = lock_view_destroy;
	wl_signal_add(&surface->events.destroy, &v->destroy);
	lock_arrange(v);
}

static void lock_finish(struct server *s, bool unlock)
{
	s->lock_pending = false;
	wl_list_remove(&s->lock_surface.link);
	wl_list_remove(&s->lock_unlock.link);
	wl_list_remove(&s->lock_destroy.link);
	struct lock_view *v, *tmp;
	wl_list_for_each_safe(v, tmp, &s->lock_views, link) lock_view_destroy(&v->destroy, NULL);
	s->ext_lock = NULL;
	wlr_seat_pointer_clear_focus(s->seat);
	s->press_surface = NULL;
	if (unlock) lock_set(s, false);
	else ipc_send(s, NULL, "locked\t1");
}

static void lock_unlock(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, lock_unlock);
	lock_finish(s, true);
}

static void lock_destroy(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, lock_destroy);
	lock_finish(s, false);
}

static void new_lock(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, new_lock);
	struct wlr_session_lock_v1 *lock = data;
	if (s->locked || has_capture(wl_resource_get_client(lock->resource))) {
		wlr_session_lock_v1_destroy(lock);
		return;
	}
	s->ext_lock = lock;
	s->lock_surface.notify = lock_new_surface;
	wl_signal_add(&lock->events.new_surface, &s->lock_surface);
	s->lock_unlock.notify = lock_unlock;
	wl_signal_add(&lock->events.unlock, &s->lock_unlock);
	s->lock_destroy.notify = lock_destroy;
	wl_signal_add(&lock->events.destroy, &s->lock_destroy);
	lock_set(s, true);
	s->lock_pending = true;
	struct output *o;
	wl_list_for_each(o, &s->outputs, link) {
		o->lock_submitted = o->lock_presented = false;
		if (o->wlr->enabled) wlr_output_schedule_frame(o->wlr);
	}
	lock_ready(s);
}

/* the keyboard's volume and light keys: the shell changes the level and shows it. NULL for any other key */
static const char *level_key(xkb_keysym_t sym)
{
	switch (sym) {
	case XKB_KEY_XF86AudioRaiseVolume: return "volume-up";
	case XKB_KEY_XF86AudioLowerVolume: return "volume-down";
	case XKB_KEY_XF86AudioMute: return "volume-mute";
	case XKB_KEY_XF86KbdBrightnessUp: return "keyboard-light-up";
	case XKB_KEY_XF86KbdBrightnessDown: return "keyboard-light-down";
	default: return NULL;
	}
}

/* while locked, the only keys the compositor keeps: the volume and keyboard light keys (still the shell's) */
static bool lock_shortcut(struct server *s, xkb_keysym_t sym, bool pressed, uint32_t mods)
{
	const char *level = level_key(sym);
	if (level) {
		if (pressed) shell_key(s, level);
		return true;
	}
	/* Super and its combinations stay away from the lock screen, as from every window */
	return sym == XKB_KEY_Super_L || sym == XKB_KEY_Super_R || (mods & WLR_MODIFIER_LOGO);
}

static bool shell_shortcut(struct server *s, xkb_keysym_t sym, bool pressed, uint32_t mods)
{
	if (s->locked) return lock_shortcut(s, sym, pressed, mods);
	if (!s->shell_shortcuts || wl_list_empty(&s->ipc_clients)) return false;
	bool alt = mods & WLR_MODIFIER_ALT, ctrl = mods & WLR_MODIFIER_CTRL, shift = mods & WLR_MODIFIER_SHIFT;
	xkb_keysym_t lower = xkb_keysym_to_lower(sym);

	if (s->switching) {                     /* Alt+Tab switcher open: every key is the switcher's */
		if (!pressed && (sym == XKB_KEY_Alt_L || sym == XKB_KEY_Alt_R || sym == XKB_KEY_Meta_L)) {
			s->switching = false;
			shell_key(s, "switcher-commit");
		} else if (pressed && sym == XKB_KEY_Escape) {
			s->switching = false;
			shell_key(s, "switcher-cancel");
		} else if (pressed && (sym == XKB_KEY_Tab || sym == XKB_KEY_ISO_Left_Tab))
			shell_key(s, shift || sym == XKB_KEY_ISO_Left_Tab ? "switcher-prev" : "switcher-next");
		else if (pressed && (sym == XKB_KEY_Right || sym == XKB_KEY_Down)) shell_key(s, "switcher-next");
		else if (pressed && (sym == XKB_KEY_Left || sym == XKB_KEY_Up)) shell_key(s, "switcher-prev");
		return true;
	}
	if (pressed && alt && !ctrl && (sym == XKB_KEY_Tab || sym == XKB_KEY_ISO_Left_Tab)) {
		s->switching = true;
		shell_key(s, shift || sym == XKB_KEY_ISO_Left_Tab ? "switcher-open-prev" : "switcher-open");
		return true;
	}
	if (sym == XKB_KEY_Super_L || sym == XKB_KEY_Super_R) {
		/* super-down / super-up: held a moment, the taskbar shows its Super+1…9 numbers */
		if (pressed) { if (!s->super_down) shell_key(s, "super-down"); s->super_down = true; s->super_used = false; }
		else {
			shell_key(s, "super-up");
			if (s->super_down && !s->super_used) shell_key(s, "start");
			s->super_down = false;
		}
		return true;
	}
	if (pressed && (s->super_down || (mods & WLR_MODIFIER_LOGO))) {
		s->super_used = true;
		const char *name = NULL;
		/* virtual desktops, as on Windows: Super+Ctrl+Left/Right switch, with Shift the active window goes along,
		 * Super+Ctrl+D adds one, Super+Ctrl+F4 closes this one, Super+Tab shows Task View */
		if (ctrl && (lower == XKB_KEY_Left || lower == XKB_KEY_Right)) {
			bool next = lower == XKB_KEY_Right;
			shell_key(s, shift ? (next ? "desktop-move-next" : "desktop-move-prev") : (next ? "desktop-next" : "desktop-prev"));
			return true;
		}
		if (ctrl && lower == XKB_KEY_d) { shell_key(s, "desktop-new"); return true; }
		if (ctrl && sym == XKB_KEY_F4) { shell_key(s, "desktop-close"); return true; }
		if (ctrl && lower == XKB_KEY_o) { shell_key(s, "keyboard"); return true; }   /* the on-screen keyboard */
		if (sym == XKB_KEY_Tab || sym == XKB_KEY_ISO_Left_Tab) { shell_key(s, "task-view"); return true; }
		/* Super+1…9: the taskbar's n-th app (opens it, or brings its window forward), as on Windows */
		if (!ctrl && !alt && lower >= XKB_KEY_1 && lower <= XKB_KEY_9) {
			char key[16];
			snprintf(key, sizeof key, "taskbar-%d", (int)(lower - XKB_KEY_0));
			shell_key(s, key);
			return true;
		}
		switch (lower) {
		case XKB_KEY_Left: name = "snap-left"; break;
		case XKB_KEY_Right: name = "snap-right"; break;
		case XKB_KEY_Up: name = "maximize"; break;
		case XKB_KEY_Down: name = "minimize"; break;
		case XKB_KEY_v: name = "clipboard"; break;
		case XKB_KEY_t: name = "focus-taskbar"; break;
		case XKB_KEY_n: name = "sidebar"; break;           /* the clock and notifications, as Windows' Super+N */
		case XKB_KEY_d: name = "desktop"; break;
		case XKB_KEY_e: name = "files"; break;
		case XKB_KEY_l: name = "lock"; lock_set(s, true); break;      /* at once, even if the shell is busy */
		case XKB_KEY_b: name = "focus-tray"; break;
		case XKB_KEY_Return: name = "terminal"; break;
		case XKB_KEY_s: name = alt ? "screen-reader" : "search"; break;        /* Super+Alt+S: Orca, as on GNOME */
		case XKB_KEY_space: name = "search"; break;
		default: break;
		}
		if (lower == XKB_KEY_s && shift && !ctrl && !alt) name = "screenshot-area";
		if (!name && !ctrl && !alt && !shift) switch (lower) {      /* the rest of Windows' that have a place here */
		case XKB_KEY_i: name = "settings"; break;
		case XKB_KEY_x: name = "quick-menu"; break;
		case XKB_KEY_a: name = "quick-settings"; break;
		case XKB_KEY_r: name = "search"; break;            /* Run: Start's search starts programs by name */
		case XKB_KEY_m: name = "minimize-all"; break;
		case XKB_KEY_p: name = "displays"; break;
		case XKB_KEY_period: case XKB_KEY_semicolon: name = "emoji"; break;      /* both, as on Windows */
		default: break;
		}
		if (name) shell_key(s, name);
		return true;                         /* like the X11 keyboard grab: Super+anything stays with the shell */
	}
	if (pressed && ctrl && alt && lower == XKB_KEY_t) { shell_key(s, "terminal"); return true; }
	if (pressed && ctrl && shift && !alt && sym == XKB_KEY_Escape) { shell_key(s, "task-manager"); return true; }
	/* Ctrl+Alt+Delete: the shell's Lock / Log off / Restart / Shut down / Task Manager menu */
	if (ctrl && alt && (sym == XKB_KEY_Delete || sym == XKB_KEY_KP_Delete)) {
		if (pressed) shell_key(s, "power-menu");
		return true;
	}
	const char *level = level_key(sym);
	if (level) {
		if (pressed) shell_key(s, level);
		return true;
	}
	if (sym == XKB_KEY_Print) {                 /* Print: screenshot (Shift+Print: just the active window) */
		if (!pressed) return true;
		struct view *f = s->focused;
		if (shift && f && f->mapped && f->kind != K_DESKTOP) {
			int side = deco_side(f), top = deco_top(f);
			ipc_send(s, NULL, "key\tscreenshot-window\t%d,%d %dx%d", f->x - side, f->y - top, f->w + 2 * side, f->h + top + side);
		} else shell_key(s, "screenshot");
		return true;
	}
	return false;
}

/* ───────────────────────── remembered window positions ─────────────────────────
 * Other programs' windows open where they were last closed: ~/.config/redstaros/window-positions, one line per
 * app ("app-id x y width height"). Red Star's own windows remember theirs in its settings. */
#define MAX_POSITIONS 200
static struct { char key[96]; struct wlr_box box; } positions[MAX_POSITIONS];
static int n_positions;
static char positions_file[512];

static const char *view_key(struct view *v)
{
	const char *k = v->x11 ? (v->xs ? v->xs->class : NULL) : (v->xdg ? v->xdg->app_id : NULL);
	if (!k || !*k || strchr(k, ' ') || strchr(k, '\n')) return NULL;
	if (strcasecmp(k, "RedStarOS") == 0 || strcasecmp(k, "redstaros") == 0) return NULL;
	return k;
}

static void positions_load(void)
{
	const char *cfg = getenv("XDG_CONFIG_HOME"), *home = getenv("HOME");
	if (cfg && *cfg) snprintf(positions_file, sizeof positions_file, "%s/redstaros/window-positions", cfg);
	else if (home) snprintf(positions_file, sizeof positions_file, "%s/.config/redstaros/window-positions", home);
	else return;
	FILE *f = fopen(positions_file, "r");
	if (!f) return;
	char key[96];
	int x, y, w, h;
	while (n_positions < MAX_POSITIONS && fscanf(f, "%95s %d %d %d %d", key, &x, &y, &w, &h) == 5) {
		snprintf(positions[n_positions].key, sizeof positions[n_positions].key, "%s", key);
		positions[n_positions].box = (struct wlr_box){ x, y, w, h };
		n_positions++;
	}
	fclose(f);
}

static bool positions_get(struct view *v, struct wlr_box *box)
{
	const char *k = view_key(v);
	if (!k) return false;
	for (int i = 0; i < n_positions; i++) {
		if (strcmp(positions[i].key, k) != 0) continue;
		struct wlr_box b = positions[i].box;
		/* only when the title bar lands on a screen that's still there */
		if (b.width < 100 || b.height < 60 || !wlr_output_layout_contains_point(v->server->layout, NULL,
				b.x + b.width / 2, b.y - deco_top(v) / 2)) return false;
		*box = b;
		return true;
	}
	return false;
}

static void positions_put(struct view *v)
{
	if (v->kind != K_NORMAL || !v->decorated || v->maximized || v->fullscreen || v->snapped || !positions_file[0]) return;
	const char *k = view_key(v);
	if (!k || v->w < 100 || v->h < 60) return;
	int i;
	for (i = 0; i < n_positions; i++) if (strcmp(positions[i].key, k) == 0) break;
	if (i == n_positions) {
		if (n_positions == MAX_POSITIONS) {      /* full: forget the oldest */
			memmove(&positions[0], &positions[1], sizeof positions[0] * (MAX_POSITIONS - 1));
			i = MAX_POSITIONS - 1;
		} else n_positions++;
		snprintf(positions[i].key, sizeof positions[i].key, "%s", k);
	}
	positions[i].box = (struct wlr_box){ v->x, v->y, v->w, v->h };
	char tmp[520];
	snprintf(tmp, sizeof tmp, "%s", positions_file);
	char *slash = strrchr(tmp, '/');
	if (slash) { *slash = 0; mkdir(tmp, 0755); }
	snprintf(tmp, sizeof tmp, "%s.new", positions_file);
	FILE *f = fopen(tmp, "w");
	if (!f) return;
	for (int j = 0; j < n_positions; j++)
		fprintf(f, "%s %d %d %d %d\n", positions[j].key, positions[j].box.x, positions[j].box.y,
			positions[j].box.width, positions[j].box.height);
	if (fclose(f) == 0) rename(tmp, positions_file);
}

/* ───────────────────────── fades ─────────────────────────
 * A new window fades in over 150 ms (Settings → Accessibility → Reduce motion turns it off). */
static bool reduce_motion;
#define FADE_MS 150

static void set_opacity(struct wlr_scene_buffer *b, int sx, int sy, void *data)
{
	(void)sx; (void)sy;
	wlr_scene_buffer_set_opacity(b, *(float *)data);
}

static int fade_tick(void *data)
{
	struct server *s = data;
	struct timespec now;
	clock_gettime(CLOCK_MONOTONIC, &now);
	bool more = false;
	struct view *v;
	wl_list_for_each(v, &s->views, link) {
		if (!v->fading || !v->tree) continue;
		double ms = (now.tv_sec - v->fade_start.tv_sec) * 1000.0 + (now.tv_nsec - v->fade_start.tv_nsec) / 1e6;
		float a = ms >= FADE_MS ? 1.0f : (float)(1.0 - pow(1.0 - ms / FADE_MS, 3));   /* ease out */
		wlr_scene_node_for_each_buffer(&v->tree->node, set_opacity, &a);
		if (ms >= FADE_MS) v->fading = false; else more = true;
	}
	if (more) wl_event_source_timer_update(s->fade_timer, 16);
	return 0;
}

static void fade_in(struct view *v)
{
	struct server *s = v->server;
	if (reduce_motion || !v->tree || !s->fade_timer) return;
	v->fading = true;
	clock_gettime(CLOCK_MONOTONIC, &v->fade_start);
	float zero = 0.0f;
	wlr_scene_node_for_each_buffer(&v->tree->node, set_opacity, &zero);
	wl_event_source_timer_update(s->fade_timer, 16);
}

/* ───────────────────────── input ───────────────────────── */

static void keyboard_modifiers(struct wl_listener *l, void *data)
{
	(void)data;
	struct keyboard *k = wl_container_of(l, k, modifiers);
	wlr_seat_set_keyboard(k->server->seat, k->wlr);
	wlr_seat_keyboard_notify_modifiers(k->server->seat, &k->wlr->modifiers);
}

static bool handle_keybinding(struct server *s, xkb_keysym_t sym, uint32_t mods)
{
	/* console switching on the hardware: Ctrl+Alt+F1…F12 */
	if (sym >= XKB_KEY_XF86Switch_VT_1 && sym <= XKB_KEY_XF86Switch_VT_12) {
		if (s->session) wlr_session_change_vt(s->session, sym - XKB_KEY_XF86Switch_VT_1 + 1);
		return true;
	}
	if ((mods & WLR_MODIFIER_CTRL) && (mods & WLR_MODIFIER_ALT) && sym == XKB_KEY_BackSpace) {
		wl_display_terminate(s->display);
		return true;
	}
	if ((mods & WLR_MODIFIER_ALT) && !(mods & (WLR_MODIFIER_CTRL | WLR_MODIFIER_LOGO)) && sym == XKB_KEY_F4) {
		if (s->locked) return true;                      /* the lock screen can't be closed */
		if (s->focused && s->focused->kind != K_DESKTOP) view_close(s->focused);
		return true;
	}
	return false;
}

static void keyboard_key(struct wl_listener *l, void *data)
{
	struct keyboard *k = wl_container_of(l, k, key);
	struct server *s = k->server;
	struct wlr_keyboard_key_event *e = data;
	uint32_t keycode = e->keycode + 8;
	input_activity(s);
	const xkb_keysym_t *syms;
	int n = xkb_state_key_get_syms(k->wlr->xkb_state, keycode, &syms);
	bool handled = false, pressed = e->state == WL_KEYBOARD_KEY_STATE_PRESSED;
	uint32_t mods = wlr_keyboard_get_modifiers(k->wlr);
	if (pressed)
		for (int i = 0; i < n && !handled; i++) handled = handle_keybinding(s, syms[i], mods);
	if (!handled) {
		/* the shell's shortcuts go by the unshifted key (Super+Shift+Left is still "Left") */
		const xkb_keysym_t *base;
		xkb_layout_index_t layout = xkb_state_key_get_layout(k->wlr->xkb_state, keycode);
		int nb = xkb_keymap_key_get_syms_by_level(k->wlr->keymap, keycode, layout == XKB_LAYOUT_INVALID ? 0 : layout, 0, &base);
		xkb_keysym_t sym = nb > 0 ? base[0] : (n > 0 ? syms[0] : XKB_KEY_NoSymbol);
		handled = shell_shortcut(s, sym, pressed, mods);
	}
	/* a key whose press a client never saw doesn't get its release either (and the other way round) */
	if (pressed) set_swallowed(s, keycode, handled);
	else { handled = swallowed(s, keycode); set_swallowed(s, keycode, false); }
	if (!handled) {
		wlr_seat_set_keyboard(s->seat, k->wlr);
		wlr_seat_keyboard_notify_key(s->seat, e->time_msec, e->keycode, e->state);
	}
}

static void keyboard_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct keyboard *k = wl_container_of(l, k, destroy);
	wl_list_remove(&k->modifiers.link);
	wl_list_remove(&k->key.link);
	wl_list_remove(&k->destroy.link);
	wl_list_remove(&k->link);
	struct server *srv = k->server;
	free(k);
	update_capabilities(srv);
}

/* own_keymap: a virtual keyboard brings its own key map (the protocol requires it) */
/* the keyboard layouts in use: "us,de" with variants ",nodeadkeys" and options such as "grp:alt_shift_toggle" */
static struct xkb_keymap *server_keymap(struct server *s)
{
	struct xkb_context *ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
	struct xkb_rule_names names = { .layout = s->kb_layout, .variant = s->kb_variant, .options = s->kb_options };
	struct xkb_keymap *km = xkb_keymap_new_from_names(ctx, &names, XKB_KEYMAP_COMPILE_NO_FLAGS);
	xkb_context_unref(ctx);
	return km;
}

static void keymap_set(struct server *s, const char *layout, const char *variant, const char *options)
{
	char *ol = s->kb_layout, *ov = s->kb_variant, *oo = s->kb_options;
	s->kb_layout = layout && *layout ? strdup(layout) : NULL;
	s->kb_variant = variant && *variant ? strdup(variant) : NULL;
	s->kb_options = options && *options ? strdup(options) : NULL;
	struct xkb_keymap *km = server_keymap(s);
	if (!km) {
		wlr_log(WLR_ERROR, "keyboard layout %s (%s) couldn't be made; keeping the old one", layout ? layout : "", variant ? variant : "");
		free(s->kb_layout); free(s->kb_variant); free(s->kb_options);
		s->kb_layout = ol; s->kb_variant = ov; s->kb_options = oo;
		return;
	}
	free(ol); free(ov); free(oo);
	struct keyboard *k;
	wl_list_for_each(k, &s->keyboards, link) if (!k->own_keymap) wlr_keyboard_set_keymap(k->wlr, km);
	xkb_keymap_unref(km);
	wlr_log(WLR_INFO, "keyboard layout %s", layout && *layout ? layout : "(default)");
}

static void add_keyboard(struct server *s, struct wlr_input_device *dev, bool own_keymap)
{
	struct wlr_keyboard *wk = wlr_keyboard_from_input_device(dev);
	struct keyboard *k = calloc(1, sizeof *k);
	if (!k) return;
	k->server = s;
	k->wlr = wk;
	k->own_keymap = own_keymap;
	if (!own_keymap) {
		/* the layout chosen in Settings, else XKB_DEFAULT_LAYOUT etc. (or the system default) */
		struct xkb_keymap *km = server_keymap(s);
		if (!km) {
			char *ol = s->kb_layout, *ov = s->kb_variant, *oo = s->kb_options;
			s->kb_layout = s->kb_variant = s->kb_options = NULL;
			km = server_keymap(s);
			s->kb_layout = ol; s->kb_variant = ov; s->kb_options = oo;
		}
		if (km) { wlr_keyboard_set_keymap(wk, km); xkb_keymap_unref(km); }
		wlr_keyboard_set_repeat_info(wk, 25, 600);
	}
	k->modifiers.notify = keyboard_modifiers;
	wl_signal_add(&wk->events.modifiers, &k->modifiers);
	k->key.notify = keyboard_key;
	wl_signal_add(&wk->events.key, &k->key);
	k->destroy.notify = keyboard_destroy;
	wl_signal_add(&dev->events.destroy, &k->destroy);
	wlr_seat_set_keyboard(s->seat, wk);
	wl_list_insert(&s->keyboards, &k->link);
	update_capabilities(s);
}

static void new_keyboard(struct server *s, struct wlr_input_device *dev) { add_keyboard(s, dev, false); }

/* ───────────────────────── tablet mode ─────────────────────────
 *
 * The shell decides when it's on (Settings' Tablet mode) and says so with "tablet"; here are the parts only the
 * compositor can do: the hardware's own switch, windows that fill the screen, title bars a finger can hit, and
 * sweeps in from the screen's edges (pentouch.c). */

static void shell_tablet_line(struct server *s, struct ipc_client *only)
{
	ipc_send(s, only, "tablet-hardware\t%d\t%d\t%d", pentouch_has_touch(s->pentouch), s->fold_reported, s->folded);
}

/* An ordinary window fills the screen, unless it's already placed: snapped beside another, or full screen. */
static void tablet_fill(struct view *v)
{
	if (!v->server->tablet || !v->server->tablet_fills || !v->mapped || v->maximized || v->snapped || v->fullscreen ||
		!can_maximize(v)) return;
	view_set_maximized(v, true);
	v->tablet_filled = v->maximized;
}

static void tablet_set(struct server *s, bool on, bool fills, const char *edges)
{
	static const struct { char letter; uint32_t edge; } names[] = {
		{ 'l', WLR_EDGE_LEFT }, { 'r', WLR_EDGE_RIGHT }, { 't', WLR_EDGE_TOP }, { 'b', WLR_EDGE_BOTTOM } };
	s->tablet_edges = 0;
	for (size_t i = 0; on && i < sizeof names / sizeof names[0]; i++)
		if (strchr(edges, names[i].letter)) s->tablet_edges |= names[i].edge;
	fills = on && fills;
	if (on == s->tablet && fills == s->tablet_fills) return;
	bool resized = on != s->tablet;
	s->tablet = on;
	s->tablet_fills = fills;
	if (resized) {
		title_scale = on ? ui_scale * 1.25 : ui_scale;
		TH = (int)(38 * title_scale + 0.5);
	}
	struct view *v;
	wl_list_for_each(v, &s->views, link) {
		if (!v->mapped || v->unmanaged) continue;
		if (resized && v->decorated) {
			v->title_w = -1;                             /* drawn again, at the other size */
			if (v->maximized || v->snapped) view_refit(v);
			else if (!v->fullscreen) {
				struct wlr_box wa = workarea_for(v);     /* a taller bar mustn't go off the top */
				if (v->y - TH < wa.y) v->y = wa.y + TH;
				view_apply_geometry(v);
			}
		}
		if (fills) tablet_fill(v);
		else if (v->tablet_filled && v->maximized) view_set_maximized(v, false);
	}
	wlr_log(WLR_INFO, "tablet mode %s", on ? "on" : "off");
}

static void on_switch(struct wl_listener *l, void *data)
{
	struct fold_switch *f = wl_container_of(l, f, toggle);
	struct wlr_switch_toggle_event *e = data;
	if (e->switch_type != WLR_SWITCH_TYPE_TABLET_MODE) return;       /* the lid is logind's */
	f->server->fold_reported = true;
	f->server->folded = f->on = e->switch_state == WLR_SWITCH_STATE_ON;
	shell_tablet_line(f->server, NULL);
}

static void on_switch_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct fold_switch *f = wl_container_of(l, f, destroy);
	if (f->on) { f->server->folded = false; shell_tablet_line(f->server, NULL); }
	wl_list_remove(&f->toggle.link);
	wl_list_remove(&f->destroy.link);
	free(f);
}

static void new_switch(struct server *s, struct wlr_input_device *dev)
{
	struct fold_switch *f = calloc(1, sizeof *f);
	if (!f) return;
	f->server = s;
	f->toggle.notify = on_switch;
	wl_signal_add(&wlr_switch_from_input_device(dev)->events.toggle, &f->toggle);
	f->destroy.notify = on_switch_destroy;
	wl_signal_add(&dev->events.destroy, &f->destroy);
}

static void update_capabilities(struct server *s)
{
	if (!s->pentouch) return;                    /* on the way out: the keyboards go after it */
	uint32_t caps = WL_SEAT_CAPABILITY_POINTER;
	if (!wl_list_empty(&s->keyboards)) caps |= WL_SEAT_CAPABILITY_KEYBOARD;
	bool touch = pentouch_has_touch(s->pentouch), had = s->seat->capabilities & WL_SEAT_CAPABILITY_TOUCH;
	if (touch) caps |= WL_SEAT_CAPABILITY_TOUCH;
	wlr_seat_set_capabilities(s->seat, caps);
	if (touch != had) shell_tablet_line(s, NULL);
}

/* Virtual input (wtype, ydotool-style tools, and the headless tests, which press Alt+Tab and click outside menus):
 * a keyboard or pointer a client creates, handled exactly like a real one. */
static void new_virtual_keyboard(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, new_virtual_keyboard);
	struct wlr_virtual_keyboard_v1 *vk = data;
	add_keyboard(s, &vk->keyboard.base, true);
}

static void new_virtual_pointer(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, new_virtual_pointer);
	struct wlr_virtual_pointer_v1_new_pointer_event *e = data;
	struct wlr_input_device *dev = &e->new_pointer->pointer.base;
	wlr_cursor_attach_input_device(s->cursor, dev);
	if (e->suggested_output) wlr_cursor_map_input_to_output(s->cursor, dev, e->suggested_output);
}

static void new_input(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, new_input);
	struct wlr_input_device *dev = data;
	switch (dev->type) {
	case WLR_INPUT_DEVICE_KEYBOARD: new_keyboard(s, dev); break;
	case WLR_INPUT_DEVICE_POINTER:
		track_touchpad(s, dev);
		wlr_cursor_attach_input_device(s->cursor, dev);
		break;
	case WLR_INPUT_DEVICE_TOUCH:
	case WLR_INPUT_DEVICE_TABLET:
	case WLR_INPUT_DEVICE_TABLET_PAD: pentouch_add(s->pentouch, dev); break;
	case WLR_INPUT_DEVICE_SWITCH: new_switch(s, dev); break;
	default: break;
	}
	update_capabilities(s);
}

static const char *edge_cursor(uint32_t e)
{
	if (e == (WLR_EDGE_TOP | WLR_EDGE_LEFT)) return "nw-resize";
	if (e == (WLR_EDGE_TOP | WLR_EDGE_RIGHT)) return "ne-resize";
	if (e == (WLR_EDGE_BOTTOM | WLR_EDGE_LEFT)) return "sw-resize";
	if (e == (WLR_EDGE_BOTTOM | WLR_EDGE_RIGHT)) return "se-resize";
	if (e & WLR_EDGE_TOP) return "n-resize";
	if (e & WLR_EDGE_BOTTOM) return "s-resize";
	if (e & WLR_EDGE_LEFT) return "w-resize";
	if (e & WLR_EDGE_RIGHT) return "e-resize";
	return "default";
}

static void set_hover(struct server *s, struct view *v, int part)
{
	int btn = (part == P_MIN || part == P_MAX || part == P_CLOSE) ? part : P_NONE;
	struct view *hv = s->hover_view;
	if (hv && hv != v && hv->mapped) { hv->hover = P_NONE; view_update_decorations(hv); }
	s->hover_view = v;
	if (v && v->hover != btn) { v->hover = btn; view_update_decorations(v); }
}

/* REDSTAR_COMP_TRACE_POINTER=1: every change of the surface the pointer is over, on stderr (for chasing hover bugs) */
static bool trace_pointer;

static void trace_focus(struct server *s, struct wlr_surface *before, struct view *v, int part)
{
	struct wlr_surface *now = s->seat->pointer_state.focused_surface;
	if (!trace_pointer || now == before) return;
	const char *what = !v ? "-" : v->unmanaged ? "x11-unmanaged" : v->xdg && v->xdg->app_id ? v->xdg->app_id : v->title;
	fprintf(stderr, "pointer\t%.1f,%.1f\t%p -> %p\tview %s\tpart %d\n", s->cursor->x, s->cursor->y, (void *)before, (void *)now,
		what ? what : "?", part);
}

/* where a surface is drawn now, in layout coordinates */
struct surface_find { struct wlr_surface *surface; int x, y; bool found; };

static void surface_find_iter(struct wlr_scene_buffer *b, int x, int y, void *data)
{
	struct surface_find *f = data;
	struct wlr_scene_surface *ss = f->found ? NULL : wlr_scene_surface_try_from_buffer(b);
	if (ss && ss->surface == f->surface) { f->x = x; f->y = y; f->found = true; }
}

/* false, and the point left alone, when it isn't shown */
static bool surface_origin(struct server *s, struct wlr_surface *surface, double *x, double *y)
{
	struct surface_find f = { surface, 0, 0, false };
	wlr_scene_node_for_each_buffer(&s->scene->tree.node, surface_find_iter, &f);
	if (f.found) { *x = f.x; *y = f.y; }
	return f.found;
}

static void process_motion(struct server *s, uint32_t time)
{
	if (s->grab == G_MOVE || s->grab == G_RESIZE) {
		grab_motion(s);
		return;
	}
	if (s->press_surface && s->buttons_down > 0 && s->seat->pointer_state.focused_surface == s->press_surface) {
		/* measured from where the surface is now: one that moves while held (Start growing upwards from its
		 * top edge) got points from where it was at the press, so each step of a resize undid the last */
		surface_origin(s, s->press_surface, &s->press_ox, &s->press_oy);
		wlr_seat_pointer_notify_motion(s->seat, time, s->cursor->x - s->press_ox, s->cursor->y - s->press_oy);
		return;
	}
	double sx, sy;
	struct wlr_surface *surface = NULL;
	int part;
	uint32_t edges;
	struct view *v = view_at(s, s->cursor->x, s->cursor->y, &surface, &sx, &sy, &part, &edges);
	if (s->grab != G_BUTTON) set_hover(s, v, part);
	struct wlr_surface *before = s->seat->pointer_state.focused_surface;
	if (!surface) {
		set_cursor(s, part == P_EDGE ? edge_cursor(edges) : "default");
		wlr_seat_pointer_clear_focus(s->seat);
		trace_focus(s, before, v, part);
		if (before) update_constraint(s);
		return;
	}
	s->cursor_name = NULL;                   /* the client sets its own cursor */
	wlr_seat_pointer_notify_enter(s->seat, surface, sx, sy);
	if (s->locked && s->seat->pointer_state.focused_surface != surface) {      /* as in keyboard_enter */
		input_grabs_end(s);
		wlr_seat_pointer_notify_enter(s->seat, surface, sx, sy);
	}
	wlr_seat_pointer_notify_motion(s->seat, time, sx, sy);
	trace_focus(s, before, v, part);
	if (before != surface) update_constraint(s);
}

static void cursor_motion(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, cursor_motion);
	struct wlr_pointer_motion_event *e = data;
	double scale = s->mouse_scale > 0 ? s->mouse_scale : 1.0;
	double dx = e->delta_x * scale, dy = e->delta_y * scale;
	/* the raw movement, for games, whatever happens to the pointer */
	wlr_relative_pointer_manager_v1_send_relative_motion(s->relative_pointer, s->seat, (uint64_t)e->time_msec * 1000,
		dx, dy, e->unaccel_dx, e->unaccel_dy);
	input_activity(s);
	struct wlr_pointer_constraint_v1 *c = s->constraint;
	if (c && s->grab == G_NONE && c->surface == s->seat->pointer_state.focused_surface) {
		if (c->type == WLR_POINTER_CONSTRAINT_V1_LOCKED) return;       /* held in place: only the raw movement counts */
		/* kept inside the window (its region) */
		double sx = s->seat->pointer_state.sx, sy = s->seat->pointer_state.sy, cx, cy;
		if (wlr_region_confine(&c->region, sx, sy, sx + dx, sy + dy, &cx, &cy)) { dx = cx - sx; dy = cy - sy; }
	}
	wlr_cursor_move(s->cursor, &e->pointer->base, dx, dy);
	process_motion(s, e->time_msec);
}

static void cursor_motion_abs(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, cursor_motion_abs);
	struct wlr_pointer_motion_absolute_event *e = data;
	wlr_cursor_warp_absolute(s->cursor, &e->pointer->base, e->x, e->y);
	input_activity(s);
	process_motion(s, e->time_msec);
}

/* A click outside a menu closes it (popup_done), like on X11. wlroots only does this for clicks in another app;
 * clicks elsewhere in the same app are left to the app, and Avalonia (Red Star running natively) leaves its menus
 * open, so every right-click added another. A submenu and the menus it opened from stay open. */
static void dismiss_popups(struct server *s, struct wlr_surface *clicked)
{
	if (wl_list_empty(&s->popups)) return;
	struct wlr_surface *chain[32];
	int n = 0;
	for (struct wlr_surface *cur = clicked ? wlr_surface_get_root_surface(clicked) : NULL; cur && n < 32;) {
		chain[n++] = cur;
		struct wlr_xdg_popup *pp = wlr_xdg_popup_try_from_wlr_surface(cur);
		cur = pp && pp->parent ? wlr_surface_get_root_surface(pp->parent) : NULL;
	}
	/* the outermost menus not on the clicked chain (closing one closes the menus opened from it) */
	struct wlr_xdg_popup *close_these[32];
	int m = 0;
	struct popup *p;
	wl_list_for_each(p, &s->popups, link) {
		struct wlr_surface *ps = p->popup->base->surface;
		bool keep = false;
		for (int i = 0; i < n && !keep; i++) keep = chain[i] == ps;
		if (keep) continue;
		struct wlr_xdg_popup *parent = p->popup->parent ? wlr_xdg_popup_try_from_wlr_surface(p->popup->parent) : NULL;
		if (parent) {
			bool parent_kept = false;
			for (int i = 0; i < n && !parent_kept; i++) parent_kept = chain[i] == parent->base->surface;
			if (!parent_kept) continue;          /* goes with its parent */
		}
		if (m < 32) close_these[m++] = p->popup;
	}
	for (int i = 0; i < m; i++) {
		bool alive = false;                  /* closing an earlier one may have taken this one with it */
		wl_list_for_each(p, &s->popups, link) if (p->popup == close_these[i]) { alive = true; break; }
		if (alive) wlr_xdg_popup_destroy(close_these[i]);
	}
}

/* A press brings its window to the front and closes the menus it wasn't on. */
static void press_on(struct server *s, struct view *v, struct wlr_surface *surface)
{
	dismiss_popups(s, surface);
	if (v && !v->unmanaged) focus_view(v);
	else if (v && v->unmanaged && wlr_xwayland_surface_override_redirect_wants_focus(v->xs)) focus_view(v);
}

/* Alt+drag moves and resizes this window, whatever is under the pointer */
static bool alt_drags(struct server *s, struct view *v)
{
	struct wlr_keyboard *kb = wlr_seat_get_keyboard(s->seat);
	return !s->locked && v && !v->unmanaged && v->kind != K_DESKTOP &&
		kb && (wlr_keyboard_get_modifiers(kb) & WLR_MODIFIER_ALT);
}

/* A mouse button, or a pen or finger standing in for one. */
static void pointer_button(struct server *s, uint32_t time, uint32_t button, uint32_t state)
{
	bool pressed = state == WL_POINTER_BUTTON_STATE_PRESSED;
	if (pressed) { s->buttons_down++; s->press_x = s->cursor->x; s->press_y = s->cursor->y; }
	else if (s->buttons_down > 0) s->buttons_down--;

	if (!pressed) {
		if (s->buttons_down == 0 && s->grab != G_NONE) s->press_surface = NULL;
		if (s->grab == G_BUTTON) {
			struct view *v = s->grab_view;
			double sx, sy; struct wlr_surface *surf; int part; uint32_t edges;
			struct view *under = view_at(s, s->cursor->x, s->cursor->y, &surf, &sx, &sy, &part, &edges);
			if (v && under == v && part == s->grab_button_part) {
				if (part == P_CLOSE) view_close(v);
				else if (part == P_MAX) view_set_maximized(v, !v->maximized);
				else if (part == P_MIN) view_set_minimized(v, true);
			}
			s->grab = G_NONE;
			s->grab_view = NULL;
			return;
		}
		if (s->grab == G_MOVE || s->grab == G_RESIZE) {
			end_grab(s);
			/* a client's own move or resize (client_grab cleared its pointer focus): the seat's count of held
			   buttons kept right, with no client to hear it, then the window under the pointer gets focus back */
			if (!s->seat->pointer_state.focused_surface) {
				wlr_seat_pointer_notify_button(s->seat, time, button, state);
				process_motion(s, time);
			}
			return;
		}
		wlr_seat_pointer_notify_button(s->seat, time, button, state);
		if (s->buttons_down == 0 && s->press_surface) {
			/* all buttons up: the pointer goes back to whatever is under it */
			s->press_surface = NULL;
			process_motion(s, time);
		}
		return;
	}

	double sx, sy;
	struct wlr_surface *surface = NULL;
	int part;
	uint32_t edges;
	struct view *v = view_at(s, s->cursor->x, s->cursor->y, &surface, &sx, &sy, &part, &edges);
	press_on(s, v, surface);

	if (alt_drags(s, v) && (button == BTN_LEFT || button == BTN_RIGHT)) {
		/* Alt+drag moves, Alt+right-drag resizes (from the nearest corner) */
		if (button == BTN_LEFT) begin_grab(v, G_MOVE, 0);
		else {
			uint32_t ed = 0;
			ed |= s->cursor->x < v->x + v->w / 2.0 ? WLR_EDGE_LEFT : WLR_EDGE_RIGHT;
			ed |= s->cursor->y < v->y + v->h / 2.0 ? WLR_EDGE_TOP : WLR_EDGE_BOTTOM;
			begin_grab(v, G_RESIZE, ed);
		}
		return;
	}
	if (!v || part == P_CLIENT || surface) {
		/* the first button down in a surface: it keeps the pointer until they're all up */
		if (surface && s->buttons_down == 1) {
			if (s->seat->pointer_state.focused_surface != surface) wlr_seat_pointer_notify_enter(s->seat, surface, sx, sy);
			s->press_surface = surface;
			s->press_ox = s->cursor->x - sx;
			s->press_oy = s->cursor->y - sy;
		}
		wlr_seat_pointer_notify_button(s->seat, time, button, state);
		return;
	}
	if (button != BTN_LEFT) return;
	switch (part) {
	case P_MIN:
	case P_MAX:
	case P_CLOSE:
		s->grab = G_BUTTON;
		s->grab_view = v;
		s->grab_button_part = part;
		break;
	case P_EDGE:
		begin_grab(v, G_RESIZE, edges);
		break;
	case P_TITLE:
		if (s->last_click_view == v && time - s->last_click_time < 400) {
			s->last_click_view = NULL;
			view_set_maximized(v, !v->maximized);
			break;
		}
		s->last_click_view = v;
		s->last_click_time = time;
		begin_grab(v, G_MOVE, 0);
		break;
	default:
		break;
	}
}

static void cursor_button(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, cursor_button);
	struct wlr_pointer_button_event *e = data;
	input_activity(s);
	pointer_button(s, e->time_msec, e->button, e->state);
}

/* ── what pen tablets and touchscreens ask of us (pentouch.h) ── */

static struct wlr_surface *pt_surface_at(struct server *s, double lx, double ly, double *sx, double *sy)
{
	struct wlr_surface *surface;
	int part;
	uint32_t edges;
	view_at(s, lx, ly, &surface, sx, sy, &part, &edges);
	return surface;
}

static bool pt_takes_press(struct server *s, double lx, double ly)
{
	struct wlr_surface *surface;
	double sx, sy;
	int part;
	uint32_t edges;
	return alt_drags(s, view_at(s, lx, ly, &surface, &sx, &sy, &part, &edges));
}

static void pt_press(struct server *s, double lx, double ly)
{
	struct wlr_surface *surface;
	double sx, sy;
	int part;
	uint32_t edges;
	struct view *v = view_at(s, lx, ly, &surface, &sx, &sy, &part, &edges);
	press_on(s, v, surface);
}

static void pt_pointer_move(struct server *s, uint32_t time)
{
	process_motion(s, time);
	wlr_seat_pointer_notify_frame(s->seat);
}

static void pt_pointer_button(struct server *s, uint32_t time, uint32_t button, bool pressed)
{
	pointer_button(s, time, button, pressed ? WL_POINTER_BUTTON_STATE_PRESSED : WL_POINTER_BUTTON_STATE_RELEASED);
	wlr_seat_pointer_notify_frame(s->seat);
}

static void pt_pointer_wheel(struct server *s, uint32_t time, double degrees)
{
	wlr_seat_pointer_notify_axis(s->seat, time, WL_POINTER_AXIS_VERTICAL_SCROLL, degrees,
		(int32_t)lround(degrees / 15 * WLR_POINTER_AXIS_DISCRETE_STEP), WL_POINTER_AXIS_SOURCE_WHEEL,
		WL_POINTER_AXIS_RELATIVE_DIRECTION_IDENTICAL);
	wlr_seat_pointer_notify_frame(s->seat);
}

static void pt_pointer_leave(struct server *s)
{
	if (s->buttons_down > 0) return;             /* the mouse is dragging something */
	set_hover(s, NULL, P_NONE);
	if (!s->seat->pointer_state.focused_surface) return;
	wlr_seat_pointer_notify_clear_focus(s->seat);
	update_constraint(s);
}

static void pt_pointer_cancel(struct server *s, uint32_t button)
{
	struct view *v = s->grab_view;
	if (v && s->grab == G_RESIZE && !v->x11 && v->xdg) wlr_xdg_toplevel_set_resizing(v->xdg, false);
	snap_preview_hide(s);
	s->grab = G_NONE;
	s->grab_view = NULL;
	s->press_surface = NULL;
	if (s->buttons_down > 0) s->buttons_down--;
	/* no program may take the release for a click, nor a drag for a drop */
	if (wlr_seat_pointer_has_grab(s->seat)) wlr_seat_pointer_end_grab(s->seat);
	wlr_seat_pointer_clear_focus(s->seat);
	wlr_seat_pointer_notify_button(s->seat, (uint32_t)mono_ms(), button, WL_POINTER_BUTTON_STATE_RELEASED);
	update_constraint(s);
}

static uint32_t pt_edges(struct server *s, double *unit)
{
	*unit = ui_scale;
	return s->locked || s->ext_lock ? 0 : s->tablet_edges;
}

static void pt_edge_swept(struct server *s, uint32_t edge)
{
	dismiss_popups(s, NULL);             /* as a press outside a menu does: it would stay over what opens */
	shell_key(s, edge == WLR_EDGE_LEFT ? "edge-left" : edge == WLR_EDGE_RIGHT ? "edge-right"
		: edge == WLR_EDGE_TOP ? "edge-top" : "edge-bottom");
}

static void pt_cursor_arrow(struct server *s) { set_cursor(s, "default"); }
static void pt_cursor_client(struct server *s) { s->cursor_name = NULL; }

static const struct pentouch_host pentouch_host = {
	.surface_at = pt_surface_at, .surface_origin = surface_origin, .takes_press = pt_takes_press, .press = pt_press,
	.pointer_move = pt_pointer_move, .pointer_button = pt_pointer_button, .pointer_wheel = pt_pointer_wheel,
	.pointer_leave = pt_pointer_leave, .pointer_cancel = pt_pointer_cancel,
	.cursor_arrow = pt_cursor_arrow, .cursor_client = pt_cursor_client,
	.activity = input_activity, .capabilities = update_capabilities,
	.edges = pt_edges, .edge_swept = pt_edge_swept,
};

static void cursor_axis(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, cursor_axis);
	struct wlr_pointer_axis_event *e = data;
	input_activity(s);
	bool reverse = s->natural_scroll && e->source == WL_POINTER_AXIS_SOURCE_WHEEL;
	enum wl_pointer_axis_relative_direction direction = e->relative_direction;
	if (reverse) direction = direction == WL_POINTER_AXIS_RELATIVE_DIRECTION_IDENTICAL
		? WL_POINTER_AXIS_RELATIVE_DIRECTION_INVERTED : WL_POINTER_AXIS_RELATIVE_DIRECTION_IDENTICAL;
	wlr_seat_pointer_notify_axis(s->seat, e->time_msec, e->orientation,
		reverse ? -e->delta : e->delta, reverse ? -e->delta_discrete : e->delta_discrete, e->source, direction);
}

static void cursor_frame(struct wl_listener *l, void *data)
{
	(void)data;
	struct server *s = wl_container_of(l, s, cursor_frame);
	wlr_seat_pointer_notify_frame(s->seat);
}

static void request_cursor(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, request_cursor);
	struct wlr_seat_pointer_request_set_cursor_event *e = data;
	if (s->seat->pointer_state.focused_client == e->seat_client)
		wlr_cursor_set_surface(s->cursor, e->surface, e->hotspot_x, e->hotspot_y);
}

/* cursor-shape-v1: programs (GTK 4, Qt 6, Chromium) name the cursor they want and redstar-comp draws it from its own
 * theme, at its own size (XCURSOR_SIZE; 48 with Settings → Accessibility → Large mouse pointer): every program's
 * pointer matches instead of each drawing its own at whatever size its toolkit picked */
static void request_shape(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, request_shape);
	struct wlr_cursor_shape_manager_v1_request_set_shape_event *e = data;
	if (e->device_type == WLR_CURSOR_SHAPE_MANAGER_V1_DEVICE_TYPE_TABLET_TOOL) {
		if (!pentouch_shape_allowed(s->pentouch, e)) return;
	} else if (s->seat->pointer_state.focused_client != e->seat_client) return;
	s->cursor_name = NULL;                   /* a client's choice: the next frame-drawn cursor is set again */
	wlr_cursor_set_xcursor(s->cursor, s->xcursor, wlr_cursor_shape_v1_name(e->shape));
}

/* "cursor\tTHEME\tSIZE" (System Settings → Mouse): the pointer's theme and size from now on, for redstar-comp's
 * own pointer, the programs that let it draw theirs (cursor-shape-v1), X11 programs' default pointer and programs
 * started from here. An empty theme is the default one. */
static void cursor_theme_set(struct server *s, const char *theme, int size)
{
	if (size < 12 || size > 256) size = 24;
	struct wlr_xcursor_manager *m = wlr_xcursor_manager_create(theme && *theme ? theme : NULL, size);
	if (!m || !wlr_xcursor_manager_load(m, 1)) {
		wlr_log(WLR_ERROR, "cursor theme %s (%d) couldn't be loaded", theme && *theme ? theme : "(default)", size);
		if (m) wlr_xcursor_manager_destroy(m);
		return;
	}
	struct wlr_xcursor_manager *old = s->xcursor;
	s->xcursor = m;
	const char *name = s->cursor_name ? s->cursor_name : "default";
	s->cursor_name = NULL;
	set_cursor(s, name);                     /* the cursor stops pointing into the old manager before it goes */
	wlr_xcursor_manager_destroy(old);
	if (s->xwayland) {
		struct wlr_xcursor *xc = wlr_xcursor_manager_get_xcursor(s->xcursor, "default", 1);
		if (xc) {
			struct wlr_xcursor_image *img = xc->images[0];
			wlr_xwayland_set_cursor(s->xwayland, wlr_xcursor_image_get_buffer(img), img->hotspot_x, img->hotspot_y);
		}
	}
	if (theme && *theme) setenv("XCURSOR_THEME", theme, 1); else unsetenv("XCURSOR_THEME");
	char sz[16];
	snprintf(sz, sizeof sz, "%d", size);
	setenv("XCURSOR_SIZE", sz, 1);
	wlr_log(WLR_INFO, "cursor theme %s, size %d", theme && *theme ? theme : "(default)", size);
}

// ── idle ──

static int64_t mono_ms(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

/* Screens off (DPMS) and on again, without touching the layout: windows stay where they are. */
static void dpms_set(struct server *s, bool on)
{
	if (s->dpms_off == !on) return;
	struct output *o;
	wl_list_for_each(o, &s->outputs, link) {
		if (!o->in_layout) continue;
		struct wlr_output_state st;
		wlr_output_state_init(&st);
		wlr_output_state_set_enabled(&st, on);
		if (!wlr_output_commit_state(o->wlr, &st)) wlr_log(WLR_ERROR, "screen %s couldn't be turned %s", o->wlr->name, on ? "on" : "off");
		wlr_output_state_finish(&st);
		if (on) wlr_output_schedule_frame(o->wlr);
	}
	s->dpms_off = !on;
	wlr_log(WLR_INFO, "screens %s", on ? "on" : "off");
}

static int idle_fire(void *data)
{
	struct server *s = data;
	if (s->idle_timeout <= 0 || s->idle) return 0;
	int64_t left = s->last_input_ms + (int64_t)s->idle_timeout * 1000 - mono_ms();
	if (s->inhibitors > 0 || s->shell_inhibit) left = (int64_t)s->idle_timeout * 1000;      /* a video is playing: ask again later */
	else if (left <= 0) {
		s->idle = true;
		ipc_send(s, NULL, "idle-start");
		return 0;
	}
	wl_event_source_timer_update(s->idle_timer, (int)(left > 0 ? left : 1000));
	return 0;
}

static void idle_rearm(struct server *s)
{
	if (!s->idle_timer) return;
	wl_event_source_timer_update(s->idle_timer, s->idle_timeout > 0 ? s->idle_timeout * 1000 : 0);
}

/* any input: the screens come back, the shell hears "idle-end" once, and the countdown starts again */
static void input_activity(struct server *s)
{
	s->last_input_ms = mono_ms();
	if (s->idle_notifier) wlr_idle_notifier_v1_notify_activity(s->idle_notifier, s->seat);
	if (s->dpms_off) dpms_set(s, true);
	if (s->idle) {
		s->idle = false;
		ipc_send(s, NULL, "idle-end");
		idle_rearm(s);
	}
}

struct inhibitor { struct server *server; struct wl_listener destroy; };

static void inhibitor_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct inhibitor *in = wl_container_of(l, in, destroy);
	struct server *s = in->server;
	s->inhibitors--;
	wlr_idle_notifier_v1_set_inhibited(s->idle_notifier, s->inhibitors > 0 || s->shell_inhibit);
	wl_list_remove(&in->destroy.link);
	free(in);
}

static void new_inhibitor(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, new_inhibitor);
	struct wlr_idle_inhibitor_v1 *inh = data;
	struct inhibitor *in = calloc(1, sizeof *in);
	if (!in) return;
	in->server = s;
	in->destroy.notify = inhibitor_destroy;
	wl_signal_add(&inh->events.destroy, &in->destroy);
	s->inhibitors++;
	wlr_idle_notifier_v1_set_inhibited(s->idle_notifier, true);
}

/* ───────────────────────── the clipboard history ───────────────────────── */

#define CLIP_MAX (64 * 1024)

static const char B64[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

/* base64 of len bytes into out (4 * ceil(len / 3) + 1 bytes), with the closing NUL */
static void b64_encode(const unsigned char *in, size_t len, char *out)
{
	size_t i = 0;
	for (; i + 2 < len; i += 3) {
		*out++ = B64[in[i] >> 2];
		*out++ = B64[((in[i] & 3) << 4) | (in[i + 1] >> 4)];
		*out++ = B64[((in[i + 1] & 15) << 2) | (in[i + 2] >> 6)];
		*out++ = B64[in[i + 2] & 63];
	}
	if (i < len) {
		*out++ = B64[in[i] >> 2];
		if (i + 1 < len) {
			*out++ = B64[((in[i] & 3) << 4) | (in[i + 1] >> 4)];
			*out++ = B64[(in[i + 1] & 15) << 2];
		} else {
			*out++ = B64[(in[i] & 3) << 4];
			*out++ = '=';
		}
		*out++ = '=';
	}
	*out = 0;
}

/* decodes base64 into out (at least 3 * strlen(in) / 4 bytes); the length, or -1 for anything that isn't base64 */
static long b64_decode(const char *in, unsigned char *out)
{
	long n = 0;
	unsigned v = 0;
	int bits = 0;
	for (; *in && *in != '='; in++) {
		const char *p = strchr(B64, *in);
		if (!p) return -1;
		v = (v << 6) | (unsigned)(p - B64);
		bits += 6;
		if (bits >= 8) { bits -= 8; out[n++] = (unsigned char)(v >> bits); }
	}
	return n;
}

struct clip_read {
	struct server *server;
	int fd;
	struct wl_event_source *source;
	char *data;
	size_t len;
};

static void clip_read_end(struct server *s)
{
	struct clip_read *r = s->clip_read;
	if (!r) return;
	wl_event_source_remove(r->source);
	close(r->fd);
	free(r->data);
	free(r);
	s->clip_read = NULL;
}

static void clip_send_text(struct server *s, const char *text, size_t len)
{
	/* lines are at most 4096 bytes: 3000 bytes of base64 a line */
	char part[4004];
	for (size_t at = 0; at < len; at += 2250) {
		size_t n = len - at < 2250 ? len - at : 2250;
		b64_encode((const unsigned char *)text + at, n, part);
		ipc_send(s, NULL, "clip\t%s", part);
	}
	ipc_send(s, NULL, "clip-end");
}

static int clip_readable(int fd, uint32_t mask, void *data)
{
	struct clip_read *r = data;
	struct server *s = r->server;
	char buf[4096];
	ssize_t n = read(fd, buf, sizeof buf);
	if (n < 0 && (errno == EAGAIN || errno == EINTR) && !(mask & (WL_EVENT_HANGUP | WL_EVENT_ERROR))) return 0;
	if (n > 0) {
		if (r->len + (size_t)n > CLIP_MAX) { clip_read_end(s); return 0; }  /* too long to keep: left out */
		char *grown = realloc(r->data, r->len + (size_t)n);
		if (!grown) { clip_read_end(s); return 0; }
		r->data = grown;
		memcpy(r->data + r->len, buf, (size_t)n);
		r->len += (size_t)n;
		return 0;
	}
	if (n == 0 && r->len > 0) clip_send_text(s, r->data, r->len);
	clip_read_end(s);
	return 0;
}

static bool clip_has_type(struct wlr_data_source *src, const char *type)
{
	char **t;
	wl_array_for_each(t, &src->mime_types) if (strcmp(*t, type) == 0) return true;
	return false;
}

static const struct wlr_data_source_impl clip_offer_impl;

/* reads the clipboard's text, if the shell watches and it has text (and isn't a password manager's secret) */
static void clip_selection_read(struct server *s)
{
	clip_read_end(s);
	struct wlr_data_source *src = s->seat->selection_source;
	if (!s->clip_watch || !src || src->impl == &clip_offer_impl) return;
	/* KDE's convention, which KeePassXC and others follow: a password copied from a password manager */
	if (clip_has_type(src, "x-kde-passwordManagerHint")) return;
	static const char *const types[] = { "text/plain;charset=utf-8", "UTF8_STRING", "text/plain", "TEXT", "STRING" };
	const char *type = NULL;
	for (size_t i = 0; i < sizeof types / sizeof *types && !type; i++) if (clip_has_type(src, types[i])) type = types[i];
	if (!type) return;
	int p[2];
	if (pipe(p) < 0) return;
	fcntl(p[0], F_SETFD, FD_CLOEXEC);
	fcntl(p[1], F_SETFD, FD_CLOEXEC);
	fcntl(p[0], F_SETFL, O_NONBLOCK);                  /* ours only: the write end is the copying program's */
	struct clip_read *r = calloc(1, sizeof *r);
	if (!r) { close(p[0]); close(p[1]); return; }
	r->server = s;
	r->fd = p[0];
	r->source = wl_event_loop_add_fd(s->loop, p[0], WL_EVENT_READABLE, clip_readable, r);
	s->clip_read = r;
	wlr_data_source_send(src, type, p[1]);              /* it closes p[1] */
}

static void set_selection(struct wl_listener *l, void *data)
{
	(void)data;
	struct server *s = wl_container_of(l, s, set_selection);
	clip_selection_read(s);
}

/* our own offer: a text the shell put back from the history */
struct clip_offer {
	struct wlr_data_source base;
	struct server *server;
	char *text;
	size_t len;
};

struct clip_write {
	struct wl_event_source *source;
	int fd;
	char *text;
	size_t len, at;
};

static void clip_write_end(struct clip_write *w)
{
	wl_event_source_remove(w->source);
	close(w->fd);
	free(w->text);
	free(w);
}

static int clip_writable(int fd, uint32_t mask, void *data)
{
	struct clip_write *w = data;
	if (mask & (WL_EVENT_HANGUP | WL_EVENT_ERROR)) { clip_write_end(w); return 0; }
	ssize_t n = write(fd, w->text + w->at, w->len - w->at);
	if (n < 0 && (errno == EAGAIN || errno == EINTR)) return 0;
	if (n <= 0) { clip_write_end(w); return 0; }
	w->at += (size_t)n;
	if (w->at >= w->len) clip_write_end(w);
	return 0;
}

static void clip_offer_send(struct wlr_data_source *base, const char *type, int32_t fd)
{
	(void)type;
	struct clip_offer *o = wl_container_of(base, o, base);
	struct clip_write *w = calloc(1, sizeof *w);
	char *copy = w ? malloc(o->len ? o->len : 1) : NULL;
	if (!copy) { free(w); close(fd); return; }
	memcpy(copy, o->text, o->len);
	fcntl(fd, F_SETFL, O_NONBLOCK);
	w->fd = fd;
	w->text = copy;
	w->len = o->len;
	/* written as the reader takes it, so a program that's slow to read never holds us up */
	w->source = wl_event_loop_add_fd(o->server->loop, fd, WL_EVENT_WRITABLE, clip_writable, w);
}

static void clip_offer_destroy(struct wlr_data_source *base)
{
	struct clip_offer *o = wl_container_of(base, o, base);
	free(o->text);
	free(o);
}

static const struct wlr_data_source_impl clip_offer_impl = {
	.send = clip_offer_send,
	.destroy = clip_offer_destroy,
};

static void clip_offer_set(struct server *s, char *text, size_t len)
{
	struct clip_offer *o = calloc(1, sizeof *o);
	if (!o) { free(text); return; }
	wlr_data_source_init(&o->base, &clip_offer_impl);
	o->server = s;
	o->text = text;
	o->len = len;
	static const char *const types[] = { "text/plain;charset=utf-8", "text/plain", "UTF8_STRING", "TEXT", "STRING" };
	for (size_t i = 0; i < sizeof types / sizeof *types; i++) {
		char **slot = wl_array_add(&o->base.mime_types, sizeof *slot);
		if (slot) *slot = strdup(types[i]);
		if (!slot || !*slot) { wlr_data_source_destroy(&o->base); return; }
	}
	wlr_seat_set_selection(s->seat, &o->base, wl_display_next_serial(s->display));
}

static void clip_in_part(struct server *s, const char *b64)
{
	size_t room = strlen(b64) / 4 * 3 + 3;
	if (s->clip_in_len + room > CLIP_MAX + 3) { free(s->clip_in); s->clip_in = NULL; s->clip_in_len = SIZE_MAX / 2; return; }
	char *grown = realloc(s->clip_in, s->clip_in_len + room);
	if (!grown) return;
	s->clip_in = grown;
	long n = b64_decode(b64, (unsigned char *)s->clip_in + s->clip_in_len);
	if (n < 0) { s->clip_in_len = SIZE_MAX / 2; return; }   /* spoilt: this text is dropped at clip-end */
	s->clip_in_len += (size_t)n;
}

static void clip_in_end(struct server *s)
{
	char *text = s->clip_in;
	size_t len = s->clip_in_len;
	s->clip_in = NULL;
	s->clip_in_len = 0;
	if (!text || len > CLIP_MAX) { free(text); return; }
	clip_offer_set(s, text, len);
}

static void request_selection(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, request_selection);
	struct wlr_seat_request_set_selection_event *e = data;
	wlr_seat_set_selection(s->seat, e->source, e->serial);
}

static void request_primary(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, request_primary);
	struct wlr_seat_request_set_primary_selection_event *e = data;
	wlr_seat_set_primary_selection(s->seat, e->source, e->serial);
}

static void request_drag(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, request_drag);
	struct wlr_seat_request_start_drag_event *e = data;
	if (!s->locked && wlr_seat_validate_pointer_grab_serial(s->seat, e->origin, e->serial))
		wlr_seat_start_pointer_drag(s->seat, e->drag, e->serial);
	else if (!s->locked && s->buttons_down == 0 && e->origin && pentouch_take_over(s->pentouch,
		wl_resource_get_client(e->origin->resource), e->serial, &s->press_x, &s->press_y)) {
		/* a pen or finger drags as the pointer; its press is the drag's own, which no window hears */
		uint32_t now = (uint32_t)mono_ms();
		s->buttons_down = 1;
		s->press_surface = NULL;
		wlr_seat_start_pointer_drag(s->seat, e->drag, e->serial);
		wlr_seat_pointer_notify_button(s->seat, now, BTN_LEFT, WL_POINTER_BUTTON_STATE_PRESSED);
		process_motion(s, now);
	} else
		wlr_data_source_destroy(e->drag->source);
}

static void start_drag(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, start_drag);
	struct wlr_drag *drag = data;
	if (drag->icon) wlr_scene_drag_icon_create(s->l_drag, drag->icon);
}

/* ───────────────────────── display settings ─────────────────────────
 * The same changes three ways: Red Star's Settings → Displays (the shell's connection: outputs / output-set /
 * outputs-save), tools such as wlr-randr and kanshi (wlr-output-management), and at start-up from what was saved
 * (~/.config/redstaros/outputs: "name enabled width height mHz x y scale transform", one screen per line).
 * Running nested (a window on another desktop) the host decides the size, so none of this applies there. */

struct output_conf { char name[64]; bool enabled; int w, h, mhz, x, y, transform; double scale; };
#define MAX_SAVED_OUTPUTS 16
static struct output_conf saved_outputs[MAX_SAVED_OUTPUTS];
static int n_saved_outputs;
static char outputs_file[512];

static void outputs_load(void)
{
	const char *cfg = getenv("XDG_CONFIG_HOME"), *home = getenv("HOME");
	if (cfg && *cfg) snprintf(outputs_file, sizeof outputs_file, "%s/redstaros/outputs", cfg);
	else if (home) snprintf(outputs_file, sizeof outputs_file, "%s/.config/redstaros/outputs", home);
	else return;
	FILE *f = fopen(outputs_file, "r");
	if (!f) return;
	struct output_conf c;
	int en;
	while (n_saved_outputs < MAX_SAVED_OUTPUTS &&
			fscanf(f, "%63s %d %d %d %d %d %d %lf %d", c.name, &en, &c.w, &c.h, &c.mhz, &c.x, &c.y, &c.scale, &c.transform) == 9) {
		c.enabled = en != 0;
		if (c.scale < 0.5 || c.scale > 4) c.scale = 1;
		if (c.transform < 0 || c.transform > 7) c.transform = 0;
		saved_outputs[n_saved_outputs++] = c;
	}
	fclose(f);
}

static struct output_conf *saved_output(const char *name)
{
	for (int i = 0; i < n_saved_outputs; i++)
		if (strcmp(saved_outputs[i].name, name) == 0) return &saved_outputs[i];
	return NULL;
}

static void output_scene_destroyed(struct wl_listener *l, void *data)
{
	(void)data;
	struct output *o = wl_container_of(l, o, scene_destroy);
	wl_list_remove(&o->scene_destroy.link);
	wl_list_init(&o->scene_destroy.link);
	o->scene_output = NULL;
}

/* puts the screen into the layout at (x, y) — or anywhere free when auto — drawing it from the scene */
static void output_place(struct output *o, bool automatic, int x, int y)
{
	struct server *s = o->server;
	if (!o->scene_output) {
		o->scene_output = wlr_scene_output_create(s->scene, o->wlr);
		o->scene_destroy.notify = output_scene_destroyed;
		wl_signal_add(&o->scene_output->events.destroy, &o->scene_destroy);
	}
	struct wlr_output_layout_output *lo = automatic ? wlr_output_layout_add_auto(s->layout, o->wlr)
		: wlr_output_layout_add(s->layout, o->wlr, x, y);
	if (lo && !o->in_layout) wlr_scene_output_layout_add_output(s->scene_layout, lo, o->scene_output);
	o->in_layout = lo != NULL;
}

static void output_unplace(struct output *o)
{
	if (o->in_layout) wlr_output_layout_remove(o->server->layout, o->wlr);
	o->in_layout = false;
	if (o->scene_output) wlr_scene_output_destroy(o->scene_output);   /* → output_scene_destroyed */
}

static int enabled_outputs(struct server *s, struct output *except)
{
	int n = 0;
	struct output *o;
	wl_list_for_each(o, &s->outputs, link) if (o != except && o->wlr->enabled) n++;
	return n;
}

static struct wlr_output_mode *find_mode(struct wlr_output *wo, int w, int h, int mhz)
{
	struct wlr_output_mode *m, *best = NULL;
	wl_list_for_each(m, &wo->modes, link) {
		if (m->width != w || m->height != h) continue;
		if (mhz <= 0) { if (!best || m->preferred || m->refresh > best->refresh) best = m; continue; }
		if (!best || abs(m->refresh - mhz) < abs(best->refresh - mhz)) best = m;
	}
	return best;
}

/* one screen's new settings: mode (or a custom size), scale, rotation, position, on/off */
static bool output_configure(struct output *o, bool enabled, struct wlr_output_mode *mode, int w, int h, int mhz,
	double scale, int transform, bool automatic, int x, int y, bool test_only, char *why, size_t whysize)
{
	if (!enabled && enabled_outputs(o->server, o) == 0) {
		snprintf(why, whysize, "at least one screen has to stay on");
		return false;
	}
	struct wlr_output_state st;
	wlr_output_state_init(&st);
	wlr_output_state_set_enabled(&st, enabled);
	if (enabled) {
		if (!mode && w > 0 && h > 0) mode = find_mode(o->wlr, w, h, mhz);
		if (mode && mode->refresh > 0) wlr_output_state_set_mode(&st, mode);
		else if (mode) set_custom_mode(o->wlr, &st, mode->width, mode->height, 0);
		else if (w > 0 && h > 0) set_custom_mode(o->wlr, &st, w, h, mhz);
		if (scale >= 0.5 && scale <= 4) wlr_output_state_set_scale(&st, (float)scale);
		if (transform >= 0 && transform <= 7) wlr_output_state_set_transform(&st, (enum wl_output_transform)transform);
	}
	bool ok = test_only ? wlr_output_test_state(o->wlr, &st) : wlr_output_commit_state(o->wlr, &st);
	wlr_output_state_finish(&st);
	if (!ok) { snprintf(why, whysize, "the screen didn't accept that mode"); return false; }
	if (test_only) return true;
	never_zero_hz(o->wlr);
	if (enabled) output_place(o, automatic, x, y);
	else output_unplace(o);
	return true;
}

static void output_manager_update(struct server *s)
{
	if (!s->output_mgr) return;
	struct wlr_output_configuration_v1 *config = wlr_output_configuration_v1_create();
	struct output *o;
	wl_list_for_each(o, &s->outputs, link) {
		struct wlr_output_configuration_head_v1 *head = wlr_output_configuration_head_v1_create(config, o->wlr);
		if (!head) continue;
		struct wlr_box box;
		wlr_output_layout_get_box(s->layout, o->wlr, &box);
		head->state.enabled = o->wlr->enabled && o->in_layout;
		head->state.x = box.x;
		head->state.y = box.y;
	}
	wlr_output_manager_v1_set_configuration(s->output_mgr, config);
}

static void output_manager_apply_or_test(struct server *s, struct wlr_output_configuration_v1 *config, bool test_only)
{
	bool ok = true;
	char why[128] = "";
	struct wlr_output_configuration_head_v1 *head;
	wl_list_for_each(head, &config->heads, link) {
		struct output *o = head->state.output->data;
		if (!o) { ok = false; continue; }
		ok &= output_configure(o, head->state.enabled, head->state.mode, head->state.custom_mode.width,
			head->state.custom_mode.height, head->state.custom_mode.refresh, head->state.scale, head->state.transform,
			false, head->state.x, head->state.y, test_only, why, sizeof why);
	}
	if (ok) wlr_output_configuration_v1_send_succeeded(config);
	else { wlr_log(WLR_ERROR, "display change refused: %s", why); wlr_output_configuration_v1_send_failed(config); }
	wlr_output_configuration_v1_destroy(config);
	if (!test_only) output_manager_update(s);
}

static void output_manager_apply(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, output_apply);
	output_manager_apply_or_test(s, data, false);
}

static void output_manager_test(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, output_test);
	output_manager_apply_or_test(s, data, true);
}

static void outputs_describe(struct server *s, struct ipc_client *c)
{
	struct output *o;
	wl_list_for_each_reverse(o, &s->outputs, link) {
		struct wlr_output *wo = o->wlr;
		char modes[2048] = "", desc[160];
		size_t len = 0;
		struct wlr_output_mode *m;
		wl_list_for_each(m, &wo->modes, link) {
			int n = snprintf(modes + len, sizeof modes - len, "%s%dx%d@%d%s", len ? "," : "", m->width, m->height,
				m->refresh, m->preferred ? "*" : "");
			if (n < 0 || len + (size_t)n >= sizeof modes) break;
			len += (size_t)n;
		}
		snprintf(desc, sizeof desc, "%s %s", wo->make ? wo->make : "", wo->model ? wo->model : "");
		clean(desc, sizeof desc, desc);
		struct wlr_box box = {0};
		if (o->in_layout) wlr_output_layout_get_box(s->layout, wo, &box);
		ipc_send(s, c, "output\t%s\t%s\t%d\t%dx%d@%d\t%.3f\t%d\t%d\t%d\t%d\t%s", wo->name, desc,
			wo->enabled && o->in_layout ? 1 : 0, wo->width, wo->height, wo->refresh, wo->scale, box.x, box.y,
			(int)wo->transform, nested_output(wo) ? 1 : 0, modes);
	}
	ipc_send(s, c, "outputs-end");
}

/* output-set <name> <0|1> <W>x<H>@<mHz> <x> <y> <scale> <transform> */
static void output_set_from_ipc(struct server *s, struct ipc_client *c, char *args)
{
	char name[64] = "", mode[64] = "", why[128] = "unknown screen";
	int en = 1, w = 0, h = 0, mhz = 0, x = 0, y = 0, transform = 0;
	double scale = 1;
	for (char *p = args; *p; p++) if (*p == '\t') *p = ' ';
	if (sscanf(args, "%63s %d %63s %d %d %lf %d", name, &en, mode, &x, &y, &scale, &transform) != 7 ||
			sscanf(mode, "%dx%d@%d", &w, &h, &mhz) < 2) {
		ipc_send(s, c, "output-failed\t%s\tcould not read the request", name);
		return;
	}
	struct output *o;
	wl_list_for_each(o, &s->outputs, link) {
		if (strcmp(o->wlr->name, name) != 0) continue;
		if (nested_output(o->wlr)) { snprintf(why, sizeof why, "running in a window: the other desktop sets its size"); break; }
		if (output_configure(o, en != 0, NULL, w, h, mhz, scale, transform, false, x, y, false, why, sizeof why)) {
			output_manager_update(s);
			ipc_send(s, c, "output-ok\t%s", name);
			return;
		}
		break;
	}
	ipc_send(s, c, "output-failed\t%s\t%s", name, why);
}

static void outputs_save(struct server *s)
{
	if (!outputs_file[0]) return;
	struct output *o;
	wl_list_for_each(o, &s->outputs, link) {
		if (nested_output(o->wlr)) continue;
		struct output_conf *c = saved_output(o->wlr->name);
		if (!c) {
			if (n_saved_outputs == MAX_SAVED_OUTPUTS) continue;
			c = &saved_outputs[n_saved_outputs++];
			snprintf(c->name, sizeof c->name, "%s", o->wlr->name);
		}
		struct wlr_box box = {0};
		if (o->in_layout) wlr_output_layout_get_box(s->layout, o->wlr, &box);
		c->enabled = o->wlr->enabled && o->in_layout;
		if (c->enabled) {
			c->w = o->wlr->width; c->h = o->wlr->height; c->mhz = o->wlr->refresh;
			c->x = box.x; c->y = box.y; c->scale = o->wlr->scale; c->transform = (int)o->wlr->transform;
		}
	}
	char tmp[520];
	snprintf(tmp, sizeof tmp, "%s", outputs_file);
	char *slash = strrchr(tmp, '/');
	if (slash) { *slash = 0; mkdir(tmp, 0755); }
	snprintf(tmp, sizeof tmp, "%s.new", outputs_file);
	FILE *f = fopen(tmp, "w");
	if (!f) return;
	for (int i = 0; i < n_saved_outputs; i++) {
		struct output_conf *c = &saved_outputs[i];
		fprintf(f, "%s %d %d %d %d %d %d %.3f %d\n", c->name, c->enabled ? 1 : 0, c->w, c->h, c->mhz, c->x, c->y, c->scale, c->transform);
	}
	if (fclose(f) == 0) rename(tmp, outputs_file);
}

/* ───────────────────────── night light ─────────────────────────
 * The shell works out the tint (from the colour temperature it fades to) and sends three multipliers; each screen
 * gets them as its gamma ramp, in the display hardware, so it costs nothing to draw. Screens without one (a window on
 * another desktop, the headless test screen) say so in the answer. */
static void night_apply_output(struct server *s, struct output *o, int *ok, int *failed)
{
	if (!o->wlr->enabled) return;
#if defined(HAVE_NIGHT_COLOR_TRANSFORM) || defined(HAVE_NIGHT_GAMMA_LUT)
	size_t size = 256;
#ifdef HAVE_GAMMA_SIZE
	size_t hw = wlr_output_get_gamma_size(o->wlr);
	if (hw == 0) { (*failed)++; return; }
	size = hw;
#endif
	uint16_t *r = calloc(size * 3, sizeof *r);
	if (!r) { (*failed)++; return; }
	uint16_t *g = r + size, *b = g + size;
	for (size_t i = 0; i < size; i++) {
		double x = size > 1 ? (double)i / (double)(size - 1) : 1.0;
		r[i] = (uint16_t)(x * s->night[0] * 65535.0 + 0.5);
		g[i] = (uint16_t)(x * s->night[1] * 65535.0 + 0.5);
		b[i] = (uint16_t)(x * s->night[2] * 65535.0 + 0.5);
	}
	struct wlr_output_state st;
	wlr_output_state_init(&st);
#ifdef HAVE_NIGHT_COLOR_TRANSFORM
	struct wlr_color_transform *t = s->night_on ? wlr_color_transform_init_lut_3x1d(size, r, g, b) : NULL;
	wlr_output_state_set_color_transform(&st, t);
	if (t) wlr_color_transform_unref(t);
#else
	if (s->night_on) wlr_output_state_set_gamma_lut(&st, size, r, g, b);
	else wlr_output_state_set_gamma_lut(&st, 0, NULL, NULL, NULL);
#endif
	bool good = wlr_output_test_state(o->wlr, &st) && wlr_output_commit_state(o->wlr, &st);
	wlr_output_state_finish(&st);
	free(r);
	if (good) (*ok)++;
	else (*failed)++;
#else
	(void)s;
	(*failed)++;                                     /* wlroots without a way to set it */
#endif
}

/* "nightlight <red> <green> <blue>" (multipliers; all 1: off), answered with how many screens took it */
static void night_set(struct server *s, struct ipc_client *c, char *arg)
{
	float m[3] = { 1, 1, 1 };
	if (arg) sscanf(arg, "%f %f %f", &m[0], &m[1], &m[2]);
	for (int i = 0; i < 3; i++) s->night[i] = m[i] < 0.1f ? 0.1f : m[i] > 1 ? 1 : m[i];
	s->night_on = s->night[0] < 0.999f || s->night[1] < 0.999f || s->night[2] < 0.999f;
	int ok = 0, failed = 0;
	struct output *o;
	wl_list_for_each(o, &s->outputs, link) night_apply_output(s, o, &ok, &failed);
	ipc_send(s, c, "nightlight\t%d\t%d", ok, failed);
}

/* ───────────────────────── outputs ───────────────────────── */

static void output_frame(struct wl_listener *l, void *data)
{
	(void)data;
	struct output *o = wl_container_of(l, o, frame);
	if (!o->wlr->enabled || !o->scene_output) return;
	/* keep drag icons under the pointer */
	wlr_scene_node_set_position(&o->server->l_drag->node, (int)o->server->cursor->x, (int)o->server->cursor->y);
	/* A previous desktop frame may still be in flight. Arm the sequence
	 * before commit, as some backends report presentation synchronously. */
	if (o->server->lock_pending && !o->lock_submitted) {
		o->lock_seq = o->wlr->commit_seq + 1;
		o->lock_submitted = true;
	}
	glass_blur_update(o->server->blur);
	if (!wlr_scene_output_commit(o->scene_output, NULL) && o->server->lock_pending) {
		o->lock_submitted = false;
		wlr_output_schedule_frame(o->wlr);
	}
	struct timespec now;
	clock_gettime(CLOCK_MONOTONIC, &now);
	wlr_scene_output_send_frame_done(o->scene_output, &now);
}

static void output_request_state(struct wl_listener *l, void *data)
{
	struct output *o = wl_container_of(l, o, request_state);
	struct wlr_output_event_request_state *e = data;
	wlr_output_commit_state(o->wlr, e->state);         /* the nested window was resized */
	never_zero_hz(o->wlr);
}

static void output_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct output *o = wl_container_of(l, o, destroy);
	wl_list_remove(&o->present.link);
	wl_list_remove(&o->frame.link);
	wl_list_remove(&o->request_state.link);
	wl_list_remove(&o->destroy.link);
	wl_list_remove(&o->scene_destroy.link);
	wl_list_remove(&o->link);
	struct server *s = o->server;
	bool nested = nested_output(o->wlr);
	o->wlr->data = NULL;                               /* it's still in the layout, where the panels on it look it up */
	free(o);
	lock_ready(s);
	output_manager_update(s);
	/* Running in a window on another desktop, closing that window ends the session. On the hardware the last
	 * screen going is a monitor switched off or unplugged (DisplayPort and HDMI monitors disconnect when they're
	 * off): everything carries on, and comes back on the screen when it's plugged in again. */
	if (nested && wl_list_empty(&s->outputs)) wl_display_terminate(s->display);
}

/* A custom mode at 60 Hz rather than 0, which GTK 4 divides by; but the nested backends (a window on another
 * desktop) refuse custom refresh rates, so there it stays 0. */
static void set_custom_mode(struct wlr_output *wo, struct wlr_output_state *st, int w, int h, int mhz)
{
	wlr_output_state_set_custom_mode(st, w, h, mhz > 0 ? mhz : 60000);
	if (mhz <= 0 && !wlr_output_test_state(wo, st)) wlr_output_state_set_custom_mode(st, w, h, 0);
}

/* What clients are told the refresh rate is. A window on another desktop has none (its backend refuses custom
 * rates, so wlroots says 0 Hz), and GTK 4 programs divide by it and crash: tell them 60 Hz. wl_output reads this
 * field when it sends the mode; nothing else in the nested backends uses it (they pace frames by the host).
 * Programs already running were just told 0 with the new size: they hear the mode again before the "done" that
 * makes it count, which wlroots sends when the loop is idle. */
void never_zero_hz(struct wlr_output *wo)
{
	if (!wo->enabled || wo->refresh > 0) return;
	wo->refresh = 60000;
	struct wl_resource *r;
	wl_resource_for_each(r, &wo->resources)
		wl_output_send_mode(r, WL_OUTPUT_MODE_CURRENT, wo->width, wo->height, wo->refresh);
}

static void new_output(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, new_output);
	struct wlr_output *wo = data;
	if (wo->non_desktop) return;
	if (!wlr_output_init_render(wo, s->allocator, s->renderer)) {
		wlr_log(WLR_ERROR, "could not set up drawing for output %s", wo->name);
		return;
	}
	struct output_conf *saved = nested_output(wo) ? NULL : saved_output(wo->name);
	struct wlr_output_state st;
	wlr_output_state_init(&st);
	wlr_output_state_set_enabled(&st, true);
	struct wlr_output_mode *mode = wlr_output_preferred_mode(wo);
	if (saved && saved->enabled && find_mode(wo, saved->w, saved->h, saved->mhz)) mode = find_mode(wo, saved->w, saved->h, saved->mhz);
	int nw, nh;
	nested_initial_size(&nw, &nh);
	/* outputs without modes (a window on another desktop, the headless test screen) say 60 Hz rather than 0:
	 * GTK 4 divides by the refresh rate */
	if (mode && mode->refresh > 0) wlr_output_state_set_mode(&st, mode);
	else if (mode) set_custom_mode(wo, &st, mode->width, mode->height, 0);
	else if (nw > 0 && nh > 0) set_custom_mode(wo, &st, nw, nh, 0);   /* our host window's size */
	else if (wo->width > 0 && wo->height > 0) set_custom_mode(wo, &st, wo->width, wo->height, 0);
	if (saved && saved->enabled) {
		wlr_output_state_set_scale(&st, (float)saved->scale);
		wlr_output_state_set_transform(&st, (enum wl_output_transform)saved->transform);
	}
	bool committed = wlr_output_commit_state(wo, &st);
	if (!committed) wlr_log(WLR_ERROR, "output %s: its first setting was refused%s", wo->name, saved ? ", trying its preferred mode" : "");
	if (!committed && saved) {
		/* what was saved doesn't work any more (another monitor on that port?): its preferred mode, unscaled */
		wlr_output_state_finish(&st);
		wlr_output_state_init(&st);
		wlr_output_state_set_enabled(&st, true);
		if (wlr_output_preferred_mode(wo)) wlr_output_state_set_mode(&st, wlr_output_preferred_mode(wo));
		wlr_output_commit_state(wo, &st);
		saved = NULL;
	}
	wlr_output_state_finish(&st);
	never_zero_hz(wo);

	struct output *o = calloc(1, sizeof *o);
	if (!o) return;
	o->server = s;
	o->wlr = wo;
	wo->data = o;
	o->present.notify = lock_present;
	wl_signal_add(&wo->events.present, &o->present);
	o->frame.notify = output_frame;
	wl_signal_add(&wo->events.frame, &o->frame);
	o->request_state.notify = output_request_state;
	wl_signal_add(&wo->events.request_state, &o->request_state);
	o->destroy.notify = output_destroy;
	wl_signal_add(&wo->events.destroy, &o->destroy);
	wl_list_insert(&s->outputs, &o->link);

	wl_list_init(&o->scene_destroy.link);
	output_place(o, !saved || !saved->enabled, saved ? saved->x : 0, saved ? saved->y : 0);
	if (saved && !saved->enabled && enabled_outputs(s, o) > 0) {
		char why[64];
		output_configure(o, false, NULL, 0, 0, 0, 1, 0, true, 0, 0, false, why, sizeof why);   /* it was turned off */
	}
	output_manager_update(s);
	if (s->night_on) { int ok = 0, failed = 0; night_apply_output(s, o, &ok, &failed); }   /* a screen plugged in at night */
	nested_x11_output(s->loop, wo, host_display, want_fullscreen);     /* no-op unless nested on X11 */
}

static void host_closed(void *data)
{
	struct server *s = data;
	wl_display_terminate(s->display);
}

/* ───────────────────────── layer-shell (the on-screen keyboard's place) ───────────────────────── */

struct layer_surf {
	struct wl_list link;
	struct server *server;
	struct wlr_layer_surface_v1 *ls;
	struct wlr_scene_layer_surface_v1 *scene;
	struct wl_listener map, unmap, commit, destroy, output_destroy;
	int layer;
	struct glass_pane *glass;           /* what's behind the on-screen keyboard, softened (layer_glass) */
};

/* Fit one screen's layer surfaces: those keeping room first (in the area the taskbar leaves), from the top layer
 * down, then the rest; the room they keep comes off the work area. */
static void layers_arrange(struct server *s, struct output *o, bool force)
{
	struct wlr_box full = {0};
	wlr_output_layout_get_box(s->layout, o->wlr, &full);
	if (full.width <= 0) return;
	struct wlr_box base = workarea_views_on(s, o->wlr);
	if (!force && memcmp(&base, &o->ls_base, sizeof base) == 0) return;
	o->ls_base = base;
	struct wlr_box usable = base;
	for (int pass = 0; pass < 2; pass++)
		for (int layer = ZWLR_LAYER_SHELL_V1_LAYER_OVERLAY; layer >= 0; layer--) {
			struct layer_surf *l;
			wl_list_for_each(l, &s->layers, link) {
				if (l->ls->output != o->wlr || !l->ls->initialized || (int)l->ls->current.layer != layer) continue;
				bool keeps = l->ls->current.exclusive_zone > 0;
				if (keeps != (pass == 0)) continue;
				wlr_scene_layer_surface_v1_configure(l->scene, &full, &usable);
			}
		}
	o->ls_excl[0] = usable.x - base.x;
	o->ls_excl[2] = usable.y - base.y;
	o->ls_excl[1] = (base.x + base.width) - (usable.x + usable.width);
	o->ls_excl[3] = (base.y + base.height) - (usable.y + usable.height);
}

static void layers_arrange_all(struct server *s, bool force)
{
	struct output *o;
	wl_list_for_each(o, &s->outputs, link) if (o->wlr->enabled) layers_arrange(s, o, force);
}

static void layer_changed(struct server *s, struct wlr_output *wo)
{
	struct output *o = wo ? wo->data : NULL;
	if (o) layers_arrange(s, o, true);
	s->workarea_sig = 0;                     /* refit maximised windows to what's left */
	memset(&s->workarea, 0, sizeof s->workarea);
	update_workarea(s);
}

/* The on-screen keyboard is a pane of our glass (crimson-gtk/data/squeekboard), square and as large as its surface. In a
 * look of its own it's solid, and the pane under it isn't drawn. Other layer surfaces can be any shape. */
static void layer_glass(struct layer_surf *ls)
{
	struct wlr_surface *surface = ls->ls->surface;
	if (!surface->mapped || strcmp(ls->ls->namespace, "osk") != 0) { glass_pane_hide(ls->glass); return; }
	if (!ls->glass) glass_pane_create(ls->server->blur, ls->scene->tree, &ls->glass);
	struct wlr_box box = { 0, 0, surface->current.width, surface->current.height };
	glass_pane_place(ls->glass, &box, 0, 0);
}

static void layer_map(struct wl_listener *l, void *data)
{
	(void)data;
	struct layer_surf *ls = wl_container_of(l, ls, map);
	struct server *s = ls->server;
	layer_glass(ls);
	layer_changed(s, ls->ls->output);
	/* a surface that asks for the keyboard outright (a launcher, a lock of its own) gets it, unless locked */
	if (ls->ls->current.keyboard_interactive == ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_EXCLUSIVE &&
		ls->layer >= ZWLR_LAYER_SHELL_V1_LAYER_TOP && !s->locked)
		keyboard_enter(s, ls->ls->surface);
}

static void layer_unmap(struct wl_listener *l, void *data)
{
	(void)data;
	struct layer_surf *ls = wl_container_of(l, ls, unmap);
	struct server *s = ls->server;
	glass_pane_hide(ls->glass);
	if (s->seat->keyboard_state.focused_surface == ls->ls->surface) {
		if (s->focused) { struct view *v = s->focused; s->focused = NULL; focus_view(v); }
		else wlr_seat_keyboard_notify_clear_focus(s->seat);
	}
	layer_changed(s, ls->ls->output);
}

static void layer_commit(struct wl_listener *l, void *data)
{
	(void)data;
	struct layer_surf *ls = wl_container_of(l, ls, commit);
	struct server *s = ls->server;
	struct wlr_layer_surface_v1 *w = ls->ls;
	if (!w->initialized) return;
	if (w->current.layer != (uint32_t)ls->layer) {
		ls->layer = w->current.layer;
		wlr_scene_node_reparent(&ls->scene->tree->node, s->l_ls[ls->layer]);
	}
	layer_glass(ls);
	/* configured again only when it asked for something new: each configure brings another commit */
	if (w->initial_commit || w->current.committed) layer_changed(s, w->output);
}

static void layer_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct layer_surf *ls = wl_container_of(l, ls, destroy);
	wl_list_remove(&ls->map.link);
	wl_list_remove(&ls->unmap.link);
	wl_list_remove(&ls->commit.link);
	wl_list_remove(&ls->destroy.link);
	wl_list_remove(&ls->output_destroy.link);
	wl_list_remove(&ls->link);
	free(ls);
}

/* its screen went: the surface is closed (as the protocol asks), and its client can ask again */
static void layer_output_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct layer_surf *ls = wl_container_of(l, ls, output_destroy);
	wl_list_remove(&ls->output_destroy.link);
	wl_list_init(&ls->output_destroy.link);
	ls->ls->output = NULL;
	wlr_layer_surface_v1_destroy(ls->ls);
}

static void new_layer_surface(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, new_layer_surface);
	struct wlr_layer_surface_v1 *w = data;
	/* no screen named: the one with the pointer */
	if (!w->output) w->output = output_at_cursor(s);
	if (!w->output) { wlr_layer_surface_v1_destroy(w); return; }
	struct layer_surf *ls = calloc(1, sizeof *ls);
	ls->server = s;
	ls->ls = w;
	ls->layer = w->pending.layer <= ZWLR_LAYER_SHELL_V1_LAYER_OVERLAY ? (int)w->pending.layer : ZWLR_LAYER_SHELL_V1_LAYER_TOP;
	ls->scene = wlr_scene_layer_surface_v1_create(s->l_ls[ls->layer], w);
	w->data = ls;
	ls->map.notify = layer_map;
	wl_signal_add(&w->surface->events.map, &ls->map);
	ls->unmap.notify = layer_unmap;
	wl_signal_add(&w->surface->events.unmap, &ls->unmap);
	ls->commit.notify = layer_commit;
	wl_signal_add(&w->surface->events.commit, &ls->commit);
	ls->destroy.notify = layer_destroy;
	wl_signal_add(&w->events.destroy, &ls->destroy);
	ls->output_destroy.notify = layer_output_destroy;
	wl_signal_add(&w->output->events.destroy, &ls->output_destroy);
	wl_list_insert(&s->layers, &ls->link);
}

/* ───────────────────────── input method and text boxes (text-input v3) ───────────────────────── */

struct text_input {
	struct wl_list link;
	struct server *server;
	struct wlr_text_input_v3 *ti;
	struct wl_listener enable, commit, disable, destroy;
};

/* the text box the input method types into: enabled, in the surface with the keyboard */
static struct text_input *text_input_active(struct server *s)
{
	if (s->locked) return NULL;
	struct text_input *t;
	wl_list_for_each(t, &s->text_inputs, link)
		if (t->ti->current_enabled && t->ti->focused_surface &&
			t->ti->focused_surface == s->seat->keyboard_state.focused_surface) return t;
	return NULL;
}

static void im_send_state(struct server *s, struct text_input *t)
{
	struct wlr_input_method_v2 *im = s->im;
	if (!im) return;
	struct wlr_text_input_v3 *ti = t->ti;
	if (ti->active_features & WLR_TEXT_INPUT_V3_FEATURE_SURROUNDING_TEXT)
		wlr_input_method_v2_send_surrounding_text(im, ti->current.surrounding.text ? ti->current.surrounding.text : "",
			ti->current.surrounding.cursor, ti->current.surrounding.anchor);
	wlr_input_method_v2_send_text_change_cause(im, ti->current.text_change_cause);
	if (ti->active_features & WLR_TEXT_INPUT_V3_FEATURE_CONTENT_TYPE)
		wlr_input_method_v2_send_content_type(im, ti->current.content_type.hint, ti->current.content_type.purpose);
	wlr_input_method_v2_send_done(im);
}

static void ti_enable(struct wl_listener *l, void *data)
{
	(void)data;
	struct text_input *t = wl_container_of(l, t, enable);
	struct server *s = t->server;
	if (!s->im || text_input_active(s) != t) return;
	wlr_input_method_v2_send_activate(s->im);
	im_send_state(s, t);
}

static void ti_commit(struct wl_listener *l, void *data)
{
	(void)data;
	struct text_input *t = wl_container_of(l, t, commit);
	if (t->server->im && text_input_active(t->server) == t) im_send_state(t->server, t);
}

static void ti_disable(struct wl_listener *l, void *data)
{
	(void)data;
	struct text_input *t = wl_container_of(l, t, disable);
	struct server *s = t->server;
	if (!s->im || !t->ti->focused_surface || t->ti->focused_surface != s->seat->keyboard_state.focused_surface) return;
	wlr_input_method_v2_send_deactivate(s->im);
	wlr_input_method_v2_send_done(s->im);
}

static void ti_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct text_input *t = wl_container_of(l, t, destroy);
	struct server *s = t->server;
	if (s->im && t->ti->current_enabled && t->ti->focused_surface &&
		t->ti->focused_surface == s->seat->keyboard_state.focused_surface) {
		wlr_input_method_v2_send_deactivate(s->im);
		wlr_input_method_v2_send_done(s->im);
	}
	wl_list_remove(&t->enable.link);
	wl_list_remove(&t->commit.link);
	wl_list_remove(&t->disable.link);
	wl_list_remove(&t->destroy.link);
	wl_list_remove(&t->link);
	free(t);
}

/* text boxes follow the keyboard: the one in the surface it went to hears enter, the one it left hears leave */
static void text_inputs_focus(struct server *s, struct wlr_surface *surface)
{
	struct text_input *t;
	wl_list_for_each(t, &s->text_inputs, link) {
		struct wlr_text_input_v3 *ti = t->ti;
		if (ti->focused_surface == surface) continue;
		if (ti->focused_surface) {
			if (ti->current_enabled && s->im) {
				wlr_input_method_v2_send_deactivate(s->im);
				wlr_input_method_v2_send_done(s->im);
			}
			wlr_text_input_v3_send_leave(ti);
		}
		if (surface && wl_resource_get_client(ti->resource) == wl_resource_get_client(surface->resource))
			wlr_text_input_v3_send_enter(ti, surface);
	}
}

static void kb_focus_change(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, kb_focus_change);
	struct wlr_seat_keyboard_focus_change_event *e = data;
	text_inputs_focus(s, e->new_surface);
}

static void new_text_input(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, new_text_input);
	struct wlr_text_input_v3 *ti = data;
	struct text_input *t = calloc(1, sizeof *t);
	t->server = s;
	t->ti = ti;
	t->enable.notify = ti_enable;
	wl_signal_add(&ti->events.enable, &t->enable);
	t->commit.notify = ti_commit;
	wl_signal_add(&ti->events.commit, &t->commit);
	t->disable.notify = ti_disable;
	wl_signal_add(&ti->events.disable, &t->disable);
	t->destroy.notify = ti_destroy;
	wl_signal_add(&ti->events.destroy, &t->destroy);
	wl_list_insert(&s->text_inputs, &t->link);
	struct wlr_surface *focus = s->seat->keyboard_state.focused_surface;
	if (focus && wl_resource_get_client(ti->resource) == wl_resource_get_client(focus->resource))
		wlr_text_input_v3_send_enter(ti, focus);
}

/* what the input method typed goes to the text box */
static void im_commit(struct wl_listener *l, void *data)
{
	(void)data;
	struct server *s = wl_container_of(l, s, im_commit);
	struct text_input *t = text_input_active(s);
	if (!t || !s->im) return;
	struct wlr_input_method_v2_state *st = &s->im->current;
	if (st->preedit.text)
		wlr_text_input_v3_send_preedit_string(t->ti, st->preedit.text, st->preedit.cursor_begin, st->preedit.cursor_end);
	if (st->commit_text) wlr_text_input_v3_send_commit_string(t->ti, st->commit_text);
	if (st->delete.before_length || st->delete.after_length)
		wlr_text_input_v3_send_delete_surrounding_text(t->ti, st->delete.before_length, st->delete.after_length);
	wlr_text_input_v3_send_done(t->ti);
}

static void im_destroy(struct wl_listener *l, void *data)
{
	(void)data;
	struct server *s = wl_container_of(l, s, im_destroy);
	wl_list_remove(&s->im_commit.link);
	wl_list_remove(&s->im_destroy.link);
	wl_list_init(&s->im_commit.link);
	wl_list_init(&s->im_destroy.link);
	s->im = NULL;
}

static void new_input_method(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, new_input_method);
	struct wlr_input_method_v2 *im = data;
	if (s->im) { wlr_input_method_v2_send_unavailable(im); return; }   /* one at a time */
	s->im = im;
	s->im_commit.notify = im_commit;
	wl_signal_add(&im->events.commit, &s->im_commit);
	s->im_destroy.notify = im_destroy;
	wl_signal_add(&im->events.destroy, &s->im_destroy);
	struct text_input *t = text_input_active(s);
	if (t) { wlr_input_method_v2_send_activate(im); im_send_state(s, t); }
}

/* ───────────────────────── typing an emoji ─────────────────────────
 * What was picked in the emoji panel (Super+.) goes into the window that has the keyboard once the panel has closed: to
 * its text box when it has told us of one (text-input), as an input method's text would go. Other programs (X11's, and
 * those that don't use text-input) get it as keys, from a keyboard made for the moment whose keys are those characters. */

/* where those keys sit (letters and figures: never Escape, Enter or a modifier, for programs that go by the key alone) */
static const struct { uint8_t code; char name[5]; } TYPE_KEYS[] = {
	{ 2, "AE01" }, { 3, "AE02" }, { 4, "AE03" }, { 5, "AE04" }, { 6, "AE05" }, { 7, "AE06" }, { 8, "AE07" }, { 9, "AE08" }, { 10, "AE09" }, { 11, "AE10" },
	{ 16, "AD01" }, { 17, "AD02" }, { 18, "AD03" }, { 19, "AD04" }, { 20, "AD05" }, { 21, "AD06" }, { 22, "AD07" }, { 23, "AD08" }, { 24, "AD09" }, { 25, "AD10" },
	{ 30, "AC01" }, { 31, "AC02" }, { 32, "AC03" }, { 33, "AC04" }, { 34, "AC05" }, { 35, "AC06" }, { 36, "AC07" }, { 37, "AC08" }, { 38, "AC09" },
	{ 44, "AB01" }, { 45, "AB02" }, { 46, "AB03" }, { 47, "AB04" }, { 48, "AB05" }, { 49, "AB06" }, { 50, "AB07" },
};
#define N_TYPE_KEYS (sizeof TYPE_KEYS / sizeof TYPE_KEYS[0])
#define TYPE_MAX 1024                    /* bytes */
#define TYPE_WAIT 2000                   /* ms for the panel to close, else it's dropped */
#define TYPE_SETTLE 60                   /* ms after the window got the keyboard, for its text box to say it's there */
#define TYPE_NO_BOX 200                  /* ms after that with no text box: keys */

struct typing {
	struct wl_event_source *timer;
	char text[TYPE_MAX + 1];
	uint32_t points[TYPE_MAX];
	int n, at, end;                      /* the characters, the next one, and the end of those on the keyboard now */
	int64_t since, deadline;             /* when the window got the keyboard; when to give up */
	struct wlr_surface *into;            /* only compared, never followed */
	enum { TYPE_WAITING, TYPE_KEYMAP, TYPE_PRESS, TYPE_RESTORE } stage;
	struct wlr_keyboard keyboard;
	bool have_keyboard;
};

static const struct wlr_keyboard_impl type_keyboard_impl = { .name = "emoji" };

/* the person's own keyboard back in the window */
static void type_restore(struct server *s)
{
	struct keyboard *k;
	wl_list_for_each(k, &s->keyboards, link) {
		if (k->own_keymap) continue;
		wlr_seat_set_keyboard(s->seat, k->wlr);
		wlr_seat_keyboard_notify_modifiers(s->seat, &k->wlr->modifiers);
		return;
	}
}

static void type_end(struct server *s)
{
	struct typing *t = s->typing;
	if (!t) return;
	s->typing = NULL;
	if (t->have_keyboard) {
		if (s->seat->keyboard_state.keyboard == &t->keyboard) type_restore(s);
		wlr_keyboard_finish(&t->keyboard);
	}
	wl_event_source_remove(t->timer);
	free(t);
}

/* a keyboard with the next characters on it, as many different ones as it has keys, given to the window */
static bool type_keymap(struct server *s, struct typing *t)
{
	uint32_t on[N_TYPE_KEYS];
	size_t used = 0;
	for (t->end = t->at; t->end < t->n; t->end++) {
		size_t i = 0;
		while (i < used && on[i] != t->points[t->end]) i++;
		if (i < used) continue;
		if (used == N_TYPE_KEYS) break;
		on[used++] = t->points[t->end];
	}
	/* an ordinary keyboard but for those keys: Xwayland won't take one with nothing else on it */
	char map[4096];
	int len = snprintf(map, sizeof map, "xkb_keymap { xkb_keycodes { include \"evdev\" }; xkb_types { include \"complete\" }; "
		"xkb_compatibility { include \"complete\" }; xkb_symbols { include \"pc+us+inet(evdev)\"\n");
	for (size_t i = 0; i < used; i++)
		len += snprintf(map + len, sizeof map - len, "replace key <%s> { type = \"ONE_LEVEL\", [ U%04X ] };\n", TYPE_KEYS[i].name, on[i]);
	snprintf(map + len, sizeof map - len, "}; };\n");
	struct xkb_context *ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
	struct xkb_keymap *km = ctx ? xkb_keymap_new_from_string(ctx, map, XKB_KEYMAP_FORMAT_TEXT_V1, XKB_KEYMAP_COMPILE_NO_FLAGS) : NULL;
	xkb_context_unref(ctx);
	if (!km) return false;
	if (!t->have_keyboard) wlr_keyboard_init(&t->keyboard, &type_keyboard_impl, "emoji");
	t->have_keyboard = true;
	bool ok = wlr_keyboard_set_keymap(&t->keyboard, km);
	xkb_keymap_unref(km);
	if (!ok) return false;
	wlr_seat_set_keyboard(s->seat, &t->keyboard);
	wlr_seat_keyboard_notify_modifiers(s->seat, &t->keyboard.modifiers);     /* a Shift still held isn't theirs */
	return true;
}

static void type_press(struct server *s, struct typing *t)
{
	uint32_t on[N_TYPE_KEYS];
	size_t used = 0;
	for (; t->at < t->end; t->at++) {
		size_t i = 0;
		while (i < used && on[i] != t->points[t->at]) i++;
		if (i == used) on[used++] = t->points[t->at];
		uint32_t now = (uint32_t)mono_ms();
		wlr_seat_keyboard_notify_key(s->seat, now, TYPE_KEYS[i].code, WL_KEYBOARD_KEY_STATE_PRESSED);
		wlr_seat_keyboard_notify_key(s->seat, now, TYPE_KEYS[i].code, WL_KEYBOARD_KEY_STATE_RELEASED);
	}
}

static int type_tick(void *data)
{
	struct server *s = data;
	struct typing *t = s->typing;
	if (!t) return 0;
	int64_t now = (int64_t)mono_ms();
	struct wlr_surface *surface = s->seat->keyboard_state.focused_surface;
	struct view *v = s->focused;
	if (s->locked || s->ext_lock) { type_end(s); return 0; }
	if (t->stage == TYPE_WAITING) {
		bool window = surface && v && v->mapped && !v->panel && v->kind != K_DESKTOP && v->kind != K_DOCK && v->kind != K_NOTIFY;
		if (!window) t->into = NULL;
		else if (t->into != surface) { t->into = surface; t->since = now; }
		if (window && now - t->since >= TYPE_SETTLE) {
			struct text_input *box = text_input_active(s);
			if (box) {
				wlr_text_input_v3_send_commit_string(box->ti, t->text);
				wlr_text_input_v3_send_done(box->ti);
				type_end(s);
				return 0;
			}
			if (now - t->since >= TYPE_NO_BOX) t->stage = TYPE_KEYMAP;
		}
		if (t->stage == TYPE_WAITING) {
			if (now >= t->deadline) type_end(s);
			else wl_event_source_timer_update(t->timer, 20);
			return 0;
		}
	}
	if (surface != t->into) { type_end(s); return 0; }     /* another window came forward: not into that one */
	/* X11 programs ask for the new keys after they're told of them, so each step waits for that */
	bool x11 = v && v->x11;
	while (true) {
		switch (t->stage) {
		case TYPE_KEYMAP:
			if (!type_keymap(s, t)) { type_end(s); return 0; }
			t->stage = TYPE_PRESS;
			break;
		case TYPE_PRESS:
			/* typed on their own keyboard meanwhile: ours again first */
			if (s->seat->keyboard_state.keyboard != &t->keyboard) { t->stage = TYPE_KEYMAP; continue; }
			type_press(s, t);
			t->stage = TYPE_RESTORE;
			break;
		default:
			if (t->at >= t->n) { type_end(s); return 0; }
			t->stage = TYPE_KEYMAP;
			continue;
		}
		if (x11) { wl_event_source_timer_update(t->timer, 120); return 0; }
	}
}

static void type_begin(struct server *s, const char *b64)
{
	if (s->locked || s->ext_lock || strlen(b64) > TYPE_MAX / 3 * 4) return;
	type_end(s);
	struct typing *t = calloc(1, sizeof *t);
	if (!t) return;
	long len = b64_decode(b64, (unsigned char *)t->text);
	/* its characters; anything that isn't UTF-8, or is a control character, spoils it */
	const unsigned char *p = (const unsigned char *)t->text;
	bool ok = len > 0;
	for (long i = 0; ok && i < len;) {
		int more = p[i] < 0x80 ? 0 : (p[i] & 0xe0) == 0xc0 ? 1 : (p[i] & 0xf0) == 0xe0 ? 2 : (p[i] & 0xf8) == 0xf0 ? 3 : -1;
		uint32_t c = more <= 0 ? p[i] : p[i] & (0x3f >> more);
		ok = more >= 0 && i + more < len;
		for (int j = 1; ok && j <= more; j++) { ok = (p[i + j] & 0xc0) == 0x80; c = c << 6 | (p[i + j] & 0x3f); }
		ok = ok && c >= 0x20 && (c < 0x7f || c >= 0xa0) && c <= 0x10ffff && !(c >= 0xd800 && c < 0xe000);
		if (ok) t->points[t->n++] = c;
		i += more + 1;
	}
	t->timer = ok ? wl_event_loop_add_timer(s->loop, type_tick, s) : NULL;
	if (!t->timer) { free(t); return; }
	t->deadline = (int64_t)mono_ms() + TYPE_WAIT;
	s->typing = t;
	wl_event_source_timer_update(t->timer, 20);
}

static void layout_change(struct wl_listener *l, void *data)
{
	(void)data;
	struct server *s = wl_container_of(l, s, layout_change);
	struct lock_view *lv;
	wl_list_for_each(lv, &s->lock_views, link) lock_arrange(lv);
	lock_ready(s);
	if (s->pentouch) pentouch_screens_changed(s->pentouch);
	struct wlr_box all;
	wlr_output_layout_get_box(s->layout, NULL, &all);
	output_manager_update(s);
	/* no screen (the monitor is off or unplugged): leave the windows where they are until one comes back */
	if (all.width <= 0 || all.height <= 0) return;
	if (s->lock_cover) {
		wlr_scene_node_set_position(&s->lock_cover->node, all.x, all.y);
		wlr_scene_rect_set_size(s->lock_cover, all.width, all.height);
	}
	if (s->background) {
		wlr_scene_node_set_position(&s->background->node, all.x, all.y);
		wlr_scene_rect_set_size(s->background, all.width, all.height);
	}
	struct view *v;
	wl_list_for_each(v, &s->views, link) if (v->mapped && v->kind == K_DOCK) dock_place(v);
	memset(&s->workarea, 0, sizeof s->workarea);      /* force a refit */
	update_workarea(s);
	wl_list_for_each(v, &s->views, link) {
		if (!v->mapped || v->unmanaged) continue;
		if (v->fullscreen) {
			struct wlr_box ob = output_box_for(v);
			v->x = ob.x; v->y = ob.y; v->w = ob.width; v->h = ob.height;
			view_apply_geometry(v);
		}
		shell_screen_line(v, NULL);
	}
}

/* An app asks to be brought to the front (xdg-activation: a click on its taskbar button, a link opened in it…).
 * Red Star is the user's own desktop, so any request is honoured. */
static void xdg_activate(struct wl_listener *l, void *data)
{
	struct server *s = wl_container_of(l, s, xdg_activate);
	(void)s;
	struct wlr_xdg_activation_v1_request_activate_event *e = data;
	struct wlr_xdg_toplevel *t = wlr_xdg_toplevel_try_from_wlr_surface(e->surface);
	struct view *v = t ? view_from_xdg_toplevel(t) : NULL;
	if (!v || !v->mapped) return;
	if (v->minimized) view_set_minimized(v, false);
	else focus_view(v);
}

/* ───────────────────────── the program it runs ───────────────────────── */

static int child_exited(int sig, void *data)
{
	(void)sig;
	struct server *s = data;
	int status;
	pid_t pid;
	while ((pid = waitpid(-1, &status, WNOHANG)) > 0) {
		if (pid == s->child) {
			s->exit_code = WIFEXITED(status) ? WEXITSTATUS(status) : 128 + (WIFSIGNALED(status) ? WTERMSIG(status) : 0);
			s->child = 0;
			wl_display_terminate(s->display);
		}
	}
	return 0;
}

static int terminate(int sig, void *data)
{
	(void)sig;
	struct server *s = data;
	wl_display_terminate(s->display);
	return 0;
}

static void spawn(struct server *s, char **argv)
{
	pid_t pid = fork();
	if (pid == 0) {
		sigset_t set;
		sigemptyset(&set);
		sigprocmask(SIG_SETMASK, &set, NULL);
		setsid();
		setenv("REDSTAR_COMPOSITOR_RUNNING", "redstar-comp", 1);
		execvp(argv[0], argv);
		fprintf(stderr, "redstar-comp: could not start %s\n", argv[0]);
		_exit(127);
	}
	s->child = pid;
}

static void usage(const char *me)
{
	fprintf(stderr,
		"Usage: %s [-d] [-w] [-v] [-- command args…]\n"
		"  Crimson Banner OS's Wayland compositor. Runs the command with DISPLAY (Xwayland) and WAYLAND_DISPLAY set,\n"
		"  and quits when it exits.\n"
		"  -d   debug messages\n"
		"  -w   on another desktop, open as an ordinary window instead of full screen (or REDSTAR_COMP_WINDOWED=1)\n"
		"  -v   print the version (also --version)\n"
		"  Keys: Alt+F4 close, Alt+drag move, Alt+right-drag resize, Ctrl+Alt+Backspace quit.\n", me);
}

/* True when there are GPU render nodes but every one is a virtual machine's display adapter (as in the shell's
 * Graphics.SoftwareOnlyDrivers). VMware's vmwgfx offers a render node even without 3D; wlroots' GPU renderer, and
 * the GPU buffers it hands Xwayland, then fail and take the session down, so we draw in software from the start.
 * REDSTAR_COMP_SYS_DRM points this at another folder (the tests). */
static bool only_software_drm_drivers(const char *sys_drm)
{
	static const char *const vm[] = { "vmwgfx", "qxl", "bochs", "bochs-drm", "cirrus", "cirrus-qemu", "simpledrm",
		"hyperv_drm", "vboxvideo", "udl", "ast", "mgag200", NULL };
	const char *over = getenv("REDSTAR_COMP_SYS_DRM");
	if (over && *over) sys_drm = over;
	DIR *dir = opendir(sys_drm);
	if (!dir) return false;
	int nodes = 0, vm_nodes = 0;
	struct dirent *e;
	while ((e = readdir(dir))) {
		if (strncmp(e->d_name, "renderD", 7) != 0) continue;
		nodes++;
		char link[512], target[512];
		snprintf(link, sizeof link, "%s/%s/device/driver", sys_drm, e->d_name);
		ssize_t n = readlink(link, target, sizeof target - 1);
		if (n <= 0) continue;
		target[n] = '\0';
		const char *name = strrchr(target, '/');
		name = name ? name + 1 : target;
		for (int i = 0; vm[i]; i++)
			if (!strcmp(name, vm[i])) { vm_nodes++; break; }
	}
	closedir(dir);
	return nodes > 0 && vm_nodes == nodes;
}

int main(int argc, char **argv)
{
	int c;
	enum wlr_log_importance level = WLR_INFO;
	if (argc > 1 && !strcmp(argv[1], "--version")) { printf("redstar-comp %s\n", REDSTAR_VERSION); return 0; }
	while ((c = getopt(argc, argv, "dwhv")) != -1) {
		if (c == 'd') level = WLR_DEBUG;
		else if (c == 'v') { printf("redstar-comp %s\n", REDSTAR_VERSION); return 0; }
		else if (c == 'w') want_fullscreen = false;
		else { usage(argv[0]); return c == 'h' ? 0 : 1; }
	}
	wlr_log_init(level, NULL);
	if (!getenv("XDG_RUNTIME_DIR")) {
		wlr_log(WLR_ERROR, "XDG_RUNTIME_DIR is not set");
		return 1;
	}
	const char *sc = getenv("REDSTAR_UI_SCALE");
	if (sc && *sc) { double v = atof(sc); if (v >= 1 && v <= 4) ui_scale = v; }
	title_scale = ui_scale;
	TH = S(38); BW = S(3); SHADOW = S(18); GLASS_BW = S(TITLE_GLASS_SIDE);

	struct server srv = {0};
	struct server *s = &srv;
	wl_list_init(&s->outputs);
	wl_list_init(&s->views);
	wl_list_init(&s->keyboards);
	wl_list_init(&s->touchpads);
	strcpy(s->pad_options, "000");
	wl_list_init(&s->popups);
	wl_list_init(&s->layers);
	wl_list_init(&s->text_inputs);
	wl_list_init(&s->ipc_clients);
	s->ipc_fd = -1;
	s->ndesk = 1;
	s->night[0] = s->night[1] = s->night[2] = 1;

	s->display = wl_display_create();
	s->loop = wl_display_get_event_loop(s->display);
	const char *win = getenv("REDSTAR_COMP_WINDOWED");
	if (win && strcmp(win, "1") == 0) want_fullscreen = false;
	if (getenv("DISPLAY") && !getenv("WAYLAND_DISPLAY")) host_display = strdup(getenv("DISPLAY"));
	/* on a Wayland desktop: our own host window (full screen, host shortcuts passed through); else wlroots picks */
	bool nested_wl = (s->backend = nested_backend_create(s->loop)) != NULL;
	if (!nested_wl) s->backend = wlr_backend_autocreate(s->loop, &s->session);
	if (!s->backend) { wlr_log(WLR_ERROR, "no backend (no display to run on?)"); return 1; }
	const char *force = getenv("REDSTAR_COMP_GPU");
	bool vm_only = !nested_wl && !host_display && !(force && strcmp(force, "1") == 0) && only_software_drm_drivers("/sys/class/drm");
	if (vm_only || (force && strcmp(force, "0") == 0))
		wlr_log(WLR_INFO, "%s: not trying the GPU", vm_only ? "a virtual machine's display adapter (vmwgfx, qxl…)" : "REDSTAR_COMP_GPU=0");
	else
		s->renderer = wlr_renderer_autocreate(s->backend);
	if (!s->renderer) {
		/* no GPU drawing here (a VM without 3D graphics, a driver Mesa can't use): wlroots only falls back to
		 * software by itself when there's no GPU at all, so we do: pixman draws into dumb buffers on the screen */
		wlr_log(WLR_INFO, "no GPU renderer: drawing in software (pixman)");
		s->renderer = wlr_pixman_renderer_create();
		s->software = true;
		/* Xwayland then draws in software too: its GPU buffers (glamor) are ones pixman can't read */
		setenv("XWAYLAND_NO_GLAMOR", "1", 1);
		/* and programs that draw with OpenGL use Mesa's software driver, not the adapter's that can't draw */
		if (vm_only) setenv("LIBGL_ALWAYS_SOFTWARE", "1", 1);
	}
	if (!s->renderer) { wlr_log(WLR_ERROR, "no renderer"); return 1; }
	wlr_renderer_init_wl_display(s->renderer, s->display);
	s->allocator = wlr_allocator_autocreate(s->backend, s->renderer);
	if (!s->allocator) { wlr_log(WLR_ERROR, "no allocator"); return 1; }

	s->compositor = wlr_compositor_create(s->display, 6, s->renderer);
	wlr_subcompositor_create(s->display);
	wlr_data_device_manager_create(s->display);
	wlr_primary_selection_v1_device_manager_create(s->display);
	wlr_viewporter_create(s->display);

	s->layout = wlr_output_layout_create(s->display);
	wl_list_init(&s->lock_views);
	s->layout_change.notify = layout_change;
	wl_signal_add(&s->layout->events.change, &s->layout_change);
	s->new_output.notify = new_output;
	wl_signal_add(&s->backend->events.new_output, &s->new_output);
	wlr_xdg_output_manager_v1_create(s->display, s->layout);
	/* display settings for tools (wlr-randr, kanshi), screenshots and screen sharing (grim, xdg-desktop-portal-wlr,
	 * OBS), clipboard tools (wl-clipboard), and GPU buffers for apps when the renderer can take them */
	s->output_mgr = wlr_output_manager_v1_create(s->display);
	s->output_apply.notify = output_manager_apply;
	wl_signal_add(&s->output_mgr->events.apply, &s->output_apply);
	s->output_test.notify = output_manager_test;
	wl_signal_add(&s->output_mgr->events.test, &s->output_test);
	wl_display_set_global_filter(s->display, privileged_global_filter, s);
	wlr_screencopy_manager_v1_create(s->display);
	wlr_export_dmabuf_manager_v1_create(s->display);
	wlr_ext_image_copy_capture_manager_v1_create(s->display, 1);
	wlr_ext_output_image_capture_source_manager_v1_create(s->display, 1);
	s->share_list = wlr_ext_foreign_toplevel_list_v1_create(s->display, 1);
	struct wlr_ext_foreign_toplevel_image_capture_source_manager_v1 *shares =
		wlr_ext_foreign_toplevel_image_capture_source_manager_v1_create(s->display, 1);
	if (!s->share_list || !shares) return 1;
	s->share_request.notify = share_request;
	wl_signal_add(&shares->events.new_request, &s->share_request);
	wlr_data_control_manager_v1_create(s->display);
	struct wlr_virtual_keyboard_manager_v1 *vkm = wlr_virtual_keyboard_manager_v1_create(s->display);
	s->new_virtual_keyboard.notify = new_virtual_keyboard;
	wl_signal_add(&vkm->events.new_virtual_keyboard, &s->new_virtual_keyboard);
	struct wlr_virtual_pointer_manager_v1 *vpm = wlr_virtual_pointer_manager_v1_create(s->display);
	s->new_virtual_pointer.notify = new_virtual_pointer;
	wl_signal_add(&vpm->events.new_virtual_pointer, &s->new_virtual_pointer);
	struct wlr_xdg_activation_v1 *activation = wlr_xdg_activation_v1_create(s->display);
	s->xdg_activate.notify = xdg_activate;
	wl_signal_add(&activation->events.request_activate, &s->xdg_activate);
	/* GPU buffers from programs: only when drawing on the GPU (in software, a tiled GPU buffer can't be read, and
	 * offering them made Xwayland fail with "importing the supplied dmabufs failed", taking the shell with it) */
	if (!s->software && wlr_renderer_get_texture_formats(s->renderer, WLR_BUFFER_CAP_DMABUF))
		wlr_linux_dmabuf_v1_create_with_renderer(s->display, 5, s->renderer);
	outputs_load();

	s->scene = wlr_scene_create();
	s->scene_layout = wlr_scene_attach_output_layout(s->scene, s->layout);
	s->blur = glass_blur_create(s->scene, s->layout, s->renderer, s->allocator);
	/* Hide the whole desktop during a lock, including newly mapped layers,
	 * drag icons and outputs outside the original layout. */
	s->desktop_scene = wlr_scene_tree_create(&s->scene->tree);
	s->background = wlr_scene_rect_create(s->desktop_scene, 0, 0, C_BG);
	s->l_ls[ZWLR_LAYER_SHELL_V1_LAYER_BACKGROUND] = wlr_scene_tree_create(s->desktop_scene);
	s->l_desktop = wlr_scene_tree_create(s->desktop_scene);
	s->l_ls[ZWLR_LAYER_SHELL_V1_LAYER_BOTTOM] = wlr_scene_tree_create(s->desktop_scene);
	s->l_normal = wlr_scene_tree_create(s->desktop_scene);
	s->l_top = wlr_scene_tree_create(s->desktop_scene);
	s->l_ls[ZWLR_LAYER_SHELL_V1_LAYER_TOP] = wlr_scene_tree_create(s->desktop_scene);
	s->l_full = wlr_scene_tree_create(s->desktop_scene);
	s->l_unmanaged = wlr_scene_tree_create(s->desktop_scene);
	s->l_ls[ZWLR_LAYER_SHELL_V1_LAYER_OVERLAY] = wlr_scene_tree_create(s->desktop_scene);
	s->l_drag = wlr_scene_tree_create(s->desktop_scene);
	s->l_lock = wlr_scene_tree_create(&s->scene->tree);
	s->lock_cover = wlr_scene_rect_create(s->l_lock, 0, 0, (float[4]){ 0.063f, 0.063f, 0.071f, 1.0f });
	wlr_scene_node_set_enabled(&s->l_lock->node, false);
	const char *shadows = getenv("REDSTAR_SHADOWS");
	if (!shadows || strcmp(shadows, "0") != 0) make_shadow_image();   /* Settings → Windows & desktops → shadows */

	struct wlr_session_lock_manager_v1 *locks = wlr_session_lock_manager_v1_create(s->display);
	s->new_lock.notify = new_lock;
	wl_signal_add(&locks->events.new_lock, &s->new_lock);
	s->xdg_shell = wlr_xdg_shell_create(s->display, 5);
	s->new_toplevel.notify = new_toplevel;
	wl_signal_add(&s->xdg_shell->events.new_toplevel, &s->new_toplevel);
	s->new_popup.notify = new_popup;
	wl_signal_add(&s->xdg_shell->events.new_popup, &s->new_popup);
	/* A program's window can belong to another program's (the file chooser, to the app that asked for it), by a name
	 * only the app gives out. wlroots makes it the window's parent, so it's a dialog like the app's own. */
	struct wlr_xdg_foreign_registry *foreign = wlr_xdg_foreign_registry_create(s->display);
	if (foreign) {
		wlr_xdg_foreign_v1_create(s->display, foreign);
		wlr_xdg_foreign_v2_create(s->display, foreign);
	}
	s->deco_mgr = wlr_xdg_decoration_manager_v1_create(s->display);
	s->new_decoration.notify = new_decoration;
	wl_signal_add(&s->deco_mgr->events.new_toplevel_decoration, &s->new_decoration);
	s->kde_deco_mgr = wlr_server_decoration_manager_create(s->display);
	wlr_server_decoration_manager_set_default_mode(s->kde_deco_mgr, WLR_SERVER_DECORATION_MANAGER_MODE_SERVER);
	s->new_kde_decoration.notify = new_kde_decoration;
	wl_signal_add(&s->kde_deco_mgr->events.new_decoration, &s->new_kde_decoration);

	s->cursor = wlr_cursor_create();
	wlr_cursor_attach_output_layout(s->cursor, s->layout);
	const char *csize = getenv("XCURSOR_SIZE");
	s->xcursor = wlr_xcursor_manager_create(getenv("XCURSOR_THEME"), csize && atoi(csize) > 0 ? atoi(csize) : 24);
	wlr_xcursor_manager_load(s->xcursor, 1);
	s->cursor_motion.notify = cursor_motion;
	wl_signal_add(&s->cursor->events.motion, &s->cursor_motion);
	s->cursor_motion_abs.notify = cursor_motion_abs;
	wl_signal_add(&s->cursor->events.motion_absolute, &s->cursor_motion_abs);
	s->cursor_button.notify = cursor_button;
	wl_signal_add(&s->cursor->events.button, &s->cursor_button);
	s->cursor_axis.notify = cursor_axis;
	wl_signal_add(&s->cursor->events.axis, &s->cursor_axis);
	s->cursor_frame.notify = cursor_frame;
	wl_signal_add(&s->cursor->events.frame, &s->cursor_frame);

	s->new_input.notify = new_input;
	wl_signal_add(&s->backend->events.new_input, &s->new_input);
	s->seat = wlr_seat_create(s->display, "seat0");
	s->pentouch = pentouch_create(s->display, s->seat, s->cursor, s->layout, &pentouch_host, s);
	if (!s->pentouch) { wlr_log(WLR_ERROR, "could not set up pen and touch input"); return 1; }
	/* the on-screen keyboard (Squeekboard): a layer-shell surface that types through input-method v2 into the
	 * programs' text boxes (text-input v3), and shows itself when one is chosen */
	s->layer_shell = wlr_layer_shell_v1_create(s->display, 4);
	s->new_layer_surface.notify = new_layer_surface;
	wl_signal_add(&s->layer_shell->events.new_surface, &s->new_layer_surface);
	s->im_manager = wlr_input_method_manager_v2_create(s->display);
	s->new_input_method.notify = new_input_method;
	wl_signal_add(&s->im_manager->events.new_input_method, &s->new_input_method);
	wl_list_init(&s->im_commit.link);
	wl_list_init(&s->im_destroy.link);
	s->ti_manager = wlr_text_input_manager_v3_create(s->display);
	s->new_text_input.notify = new_text_input;
	wl_signal_add(&s->ti_manager->events.new_text_input, &s->new_text_input);
	s->kb_focus_change.notify = kb_focus_change;
	wl_signal_add(&s->seat->keyboard_state.events.focus_change, &s->kb_focus_change);
	s->relative_pointer = wlr_relative_pointer_manager_v1_create(s->display);
	s->constraints = wlr_pointer_constraints_v1_create(s->display);
	s->new_constraint.notify = new_constraint;
	wl_signal_add(&s->constraints->events.new_constraint, &s->new_constraint);
	s->request_cursor.notify = request_cursor;
	wl_signal_add(&s->seat->events.request_set_cursor, &s->request_cursor);
	s->idle_notifier = wlr_idle_notifier_v1_create(s->display);           /* ext-idle-notify-v1, for other programs */
	struct wlr_idle_inhibit_manager_v1 *inhibit = wlr_idle_inhibit_v1_create(s->display);
	s->new_inhibitor.notify = new_inhibitor;
	wl_signal_add(&inhibit->events.new_inhibitor, &s->new_inhibitor);
	s->idle_timer = wl_event_loop_add_timer(s->loop, idle_fire, s);
	s->last_input_ms = mono_ms();
	struct wlr_cursor_shape_manager_v1 *shapes = wlr_cursor_shape_manager_v1_create(s->display, 1);
	s->request_shape.notify = request_shape;
	wl_signal_add(&shapes->events.request_set_shape, &s->request_shape);
	s->request_selection.notify = request_selection;
	wl_signal_add(&s->seat->events.request_set_selection, &s->request_selection);
	s->set_selection.notify = set_selection;
	wl_signal_add(&s->seat->events.set_selection, &s->set_selection);
	s->request_primary.notify = request_primary;
	wl_signal_add(&s->seat->events.request_set_primary_selection, &s->request_primary);
	s->request_drag.notify = request_drag;
	wl_signal_add(&s->seat->events.request_start_drag, &s->request_drag);
	s->start_drag.notify = start_drag;
	wl_signal_add(&s->seat->events.start_drag, &s->start_drag);

	/* Xwayland, started when the first X11 client connects */
	s->xwayland = wlr_xwayland_create(s->display, s->compositor, true);
	if (s->xwayland) {
		s->xwayland_ready.notify = xwayland_ready;
		wl_signal_add(&s->xwayland->events.ready, &s->xwayland_ready);
		s->new_xsurface.notify = new_xsurface;
		wl_signal_add(&s->xwayland->events.new_surface, &s->new_xsurface);
		setenv("DISPLAY", s->xwayland->display_name, true);
	} else {
		wlr_log(WLR_ERROR, "Xwayland could not start: X11 apps (Crimson Banner's own windows) won't work");
	}

	const char *socket = wl_display_add_socket_auto(s->display);
	if (!socket) { wlr_log(WLR_ERROR, "could not open a Wayland socket"); return 1; }
	if (!wlr_backend_start(s->backend)) { wlr_log(WLR_ERROR, "could not start the backend"); return 1; }
	if (nested_wl && !nested_create_output(want_fullscreen, host_closed, s)) {
		wlr_log(WLR_ERROR, "could not open a window on the host desktop");
		return 1;
	}
	setenv("WAYLAND_DISPLAY", socket, true);
	ipc_start(s, socket);
	positions_load();
	const char *rm = getenv("REDSTAR_REDUCE_MOTION");
	reduce_motion = rm && strcmp(rm, "1") == 0;
	const char *tp = getenv("REDSTAR_COMP_TRACE_POINTER");
	trace_pointer = tp && strcmp(tp, "1") == 0;
	s->fade_timer = wl_event_loop_add_timer(s->loop, fade_tick, s);
	setenv("XDG_SESSION_TYPE", "wayland", true);
	setenv("REDSTAR_COMPOSITOR_RUNNING", "redstar-comp", true);
	wlr_log(WLR_INFO, "redstar-comp on WAYLAND_DISPLAY=%s, DISPLAY=%s", socket, s->xwayland ? s->xwayland->display_name : "(none)");

	struct wl_event_source *sigchld = wl_event_loop_add_signal(s->loop, SIGCHLD, child_exited, s);
	struct wl_event_source *sigterm = wl_event_loop_add_signal(s->loop, SIGTERM, terminate, s);
	struct wl_event_source *sigint = wl_event_loop_add_signal(s->loop, SIGINT, terminate, s);
	if (optind < argc) spawn(s, argv + optind);

	wlr_cursor_set_xcursor(s->cursor, s->xcursor, "default");
	struct wlr_box all;
	wlr_output_layout_get_box(s->layout, NULL, &all);
	wlr_cursor_warp(s->cursor, NULL, all.x + all.width / 2.0, all.y + all.height / 2.0);

	wl_display_run(s->display);

	if (s->child > 0) { kill(-s->child, SIGTERM); kill(s->child, SIGTERM); }
	/* wlroots 0.20 checks that nobody still listens when an object is destroyed: let go of everything first */
	ipc_stop(s);
	if (s->fade_timer) wl_event_source_remove(s->fade_timer);
	wl_display_destroy_clients(s->display);
	if (s->xwayland) {
		wl_list_remove(&s->xwayland_ready.link);
		wl_list_remove(&s->new_xsurface.link);
	}
	wl_list_remove(&s->share_request.link);
	wl_list_remove(&s->new_lock.link);
	wl_list_remove(&s->new_toplevel.link);
	wl_list_remove(&s->new_popup.link);
	wl_list_remove(&s->new_decoration.link);
	wl_list_remove(&s->new_kde_decoration.link);
	wl_list_remove(&s->new_constraint.link);
	pentouch_destroy(s->pentouch);
	s->pentouch = NULL;
	wl_list_remove(&s->cursor_motion.link);
	wl_list_remove(&s->cursor_motion_abs.link);
	wl_list_remove(&s->cursor_button.link);
	wl_list_remove(&s->cursor_axis.link);
	wl_list_remove(&s->cursor_frame.link);
	wl_list_remove(&s->request_cursor.link);
	wl_list_remove(&s->request_shape.link);
	wl_list_remove(&s->new_inhibitor.link);
	if (s->idle_timer) wl_event_source_remove(s->idle_timer);
	wl_list_remove(&s->request_selection.link);
	wl_list_remove(&s->set_selection.link);
	clip_read_end(s);
	free(s->clip_in);
	free(s->kb_layout); free(s->kb_variant); free(s->kb_options);
	wl_list_remove(&s->request_primary.link);
	wl_list_remove(&s->request_drag.link);
	wl_list_remove(&s->start_drag.link);
	wl_list_remove(&s->new_input.link);
	wl_list_remove(&s->new_output.link);
	wl_list_remove(&s->layout_change.link);
	wl_list_remove(&s->output_apply.link);
	wl_list_remove(&s->output_test.link);
	wl_list_remove(&s->xdg_activate.link);
	wl_list_remove(&s->new_virtual_keyboard.link);
	wl_list_remove(&s->new_virtual_pointer.link);
	wl_list_remove(&s->new_layer_surface.link);
	wl_list_remove(&s->new_input_method.link);
	wl_list_remove(&s->new_text_input.link);
	wl_list_remove(&s->kb_focus_change.link);
	wl_list_remove(&s->im_commit.link);
	wl_list_remove(&s->im_destroy.link);
	s->output_mgr = NULL;
	type_end(s);
	wl_event_source_remove(sigchld);
	wl_event_source_remove(sigterm);
	wl_event_source_remove(sigint);
	if (s->xcb_source) wl_event_source_remove(s->xcb_source);
	if (s->xcb) xcb_disconnect(s->xcb);
	if (s->xwayland) wlr_xwayland_destroy(s->xwayland);
	glass_blur_destroy(s->blur);
	wlr_scene_node_destroy(&s->scene->tree.node);
	wlr_xcursor_manager_destroy(s->xcursor);
	wlr_cursor_destroy(s->cursor);
	wlr_allocator_destroy(s->allocator);
	wlr_renderer_destroy(s->renderer);
	wlr_backend_destroy(s->backend);
	wl_display_destroy(s->display);
	if (shadow_image) { wlr_buffer_unlock(&shadow_image->base); wlr_buffer_drop(&shadow_image->base); }
	free(host_display);
	return s->exit_code;
}
