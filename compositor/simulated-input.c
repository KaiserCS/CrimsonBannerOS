/*
 * simulated-input — a touchscreen and a pen tablet that exist only for the tests.
 *
 * Wayland has virtual keyboards and pointers but no virtual pens or fingers, so the tests ask redstar-comp itself
 * ("test-input\t<command>", only with REDSTAR_TEST_HOTPLUG and only on wlroots' virtual screen). The events go in where
 * libinput's would, so everything after the driver is what real devices go through. Places run from 0 to 1.
 *
 *   touch plug | touch unplug | touch down ID X Y | touch motion ID X Y | touch up ID | touch cancel ID
 *   pen plug | pen unplug | pen in X Y | pen eraser X Y | pen out
 *   pen move X Y PRESSURE TILTX TILTY | pen tip 0|1 | pen button CODE 0|1 | pen pad BUTTON 0|1
 *   fold plug | fold unplug | fold 0|1          a computer's switch that says it's folded into a tablet
 *
 * Licence: GPL-3.0-or-later.
 */
#define _GNU_SOURCE
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <wayland-server-core.h>
#include <wlr/backend.h>
#include <wlr/backend/headless.h>
#include <wlr/backend/multi.h>
#include <wlr/interfaces/wlr_switch.h>
#include <wlr/interfaces/wlr_tablet_pad.h>
#include <wlr/interfaces/wlr_tablet_tool.h>
#include <wlr/interfaces/wlr_touch.h>
#include "simulated-input.h"

static const struct wlr_touch_impl touch_impl = { .name = "simulated-touch" };
static const struct wlr_switch_impl switch_impl = { .name = "simulated-switch" };
static const struct wlr_tablet_impl tablet_impl = { .name = "simulated-tablet" };
static const struct wlr_tablet_pad_impl pad_impl = { .name = "simulated-pad" };
static struct wlr_touch touch;
static struct wlr_tablet tablet;
static struct wlr_tablet_pad pad;
static struct wlr_tablet_pad_group pad_group;
static unsigned int pad_buttons[] = { 0, 1 };
static struct wlr_tablet_tool pen, eraser, *near;
static struct wlr_switch fold;
static bool have_touch, have_tablet, have_fold;

static uint32_t now(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return (uint32_t)(t.tv_sec * 1000 + t.tv_nsec / 1000000);
}

static void other_backend(struct wlr_backend *b, void *data)
{
	if (!wlr_backend_is_headless(b)) *(bool *)data = true;
}

static bool only_headless(struct wlr_backend *b)
{
	if (!wlr_backend_is_multi(b)) return wlr_backend_is_headless(b);
	bool other = false;
	wlr_multi_for_each_backend(b, other_backend, &other);
	return !other;
}

static bool touch_command(struct wlr_backend *backend, const char *c)
{
	int id;
	double x, y;
	if (strcmp(c, "plug") == 0 && !have_touch) {
		wlr_touch_init(&touch, &touch_impl, "Simulated touchscreen");
		have_touch = true;
		wl_signal_emit_mutable(&backend->events.new_input, &touch.base);
		return true;
	}
	if (!have_touch) return false;
	if (strcmp(c, "unplug") == 0) {
		have_touch = false;
		wlr_touch_finish(&touch);
		return true;
	}
	if (sscanf(c, "down %d %lf %lf", &id, &x, &y) == 3) {
		struct wlr_touch_down_event e = { .touch = &touch, .time_msec = now(), .touch_id = id, .x = x, .y = y };
		wl_signal_emit_mutable(&touch.events.down, &e);
	} else if (sscanf(c, "motion %d %lf %lf", &id, &x, &y) == 3) {
		struct wlr_touch_motion_event e = { .touch = &touch, .time_msec = now(), .touch_id = id, .x = x, .y = y };
		wl_signal_emit_mutable(&touch.events.motion, &e);
	} else if (sscanf(c, "up %d", &id) == 1) {
		struct wlr_touch_up_event e = { .touch = &touch, .time_msec = now(), .touch_id = id };
		wl_signal_emit_mutable(&touch.events.up, &e);
	} else if (sscanf(c, "cancel %d", &id) == 1) {
		struct wlr_touch_cancel_event e = { .touch = &touch, .time_msec = now(), .touch_id = id };
		wl_signal_emit_mutable(&touch.events.cancel, &e);
	} else return false;
	wl_signal_emit_mutable(&touch.events.frame, NULL);
	return true;
}

static void tool_init(struct wlr_tablet_tool *t, enum wlr_tablet_tool_type type, uint64_t serial)
{
	*t = (struct wlr_tablet_tool){ .type = type, .hardware_serial = serial, .pressure = true, .tilt = true };
	wl_signal_init(&t->events.destroy);
}

static void pen_axis(uint32_t axes, double x, double y, double pressure, double tilt_x, double tilt_y)
{
	struct wlr_tablet_tool_axis_event e = { .tablet = &tablet, .tool = near, .time_msec = now(), .updated_axes = axes,
		.x = x, .y = y, .pressure = pressure, .tilt_x = tilt_x, .tilt_y = tilt_y };
	wl_signal_emit_mutable(&tablet.events.axis, &e);
}

static void pen_proximity(struct wlr_tablet_tool *t, double x, double y, bool in)
{
	struct wlr_tablet_tool_proximity_event e = { .tablet = &tablet, .tool = t, .time_msec = now(), .x = x, .y = y,
		.state = in ? WLR_TABLET_TOOL_PROXIMITY_IN : WLR_TABLET_TOOL_PROXIMITY_OUT };
	wl_signal_emit_mutable(&tablet.events.proximity, &e);
	near = in ? t : NULL;
	if (in) pen_axis(WLR_TABLET_TOOL_AXIS_X | WLR_TABLET_TOOL_AXIS_Y, x, y, 0, 0, 0);
}

static bool pen_command(struct wlr_backend *backend, const char *c)
{
	double x, y, pressure, tx, ty;
	int code, down;
	if (strcmp(c, "plug") == 0 && !have_tablet) {
		wlr_tablet_init(&tablet, &tablet_impl, "Simulated tablet Pen");
		wlr_tablet_pad_init(&pad, &pad_impl, "Simulated tablet Pad");
		pad.button_count = 2;
		pad_group = (struct wlr_tablet_pad_group){ .button_count = 2, .buttons = pad_buttons, .mode_count = 1 };
		wl_list_insert(&pad.groups, &pad_group.link);
		tool_init(&pen, WLR_TABLET_TOOL_TYPE_PEN, 1);
		tool_init(&eraser, WLR_TABLET_TOOL_TYPE_ERASER, 2);
		have_tablet = true;
		/* the pad first, as may happen with real ones */
		wl_signal_emit_mutable(&backend->events.new_input, &pad.base);
		wl_signal_emit_mutable(&backend->events.new_input, &tablet.base);
		return true;
	}
	if (!have_tablet) return false;
	if (strcmp(c, "unplug") == 0) {
		have_tablet = false;
		near = NULL;
		wlr_tablet_finish(&tablet);
		wl_signal_emit_mutable(&pen.events.destroy, &pen);
		wl_signal_emit_mutable(&eraser.events.destroy, &eraser);
		wl_list_remove(&pad_group.link);
		wlr_tablet_pad_finish(&pad);
		return true;
	}
	if (sscanf(c, "pad %d %d", &code, &down) == 2) {
		struct wlr_tablet_pad_button_event e = { .time_msec = now(), .button = (uint32_t)code,
			.state = down ? WLR_BUTTON_PRESSED : WLR_BUTTON_RELEASED };
		wl_signal_emit_mutable(&pad.events.button, &e);
		return true;
	}
	if (sscanf(c, "in %lf %lf", &x, &y) == 2) { pen_proximity(&pen, x, y, true); return true; }
	if (sscanf(c, "eraser %lf %lf", &x, &y) == 2) { pen_proximity(&eraser, x, y, true); return true; }
	if (!near) return false;
	if (strcmp(c, "out") == 0) pen_proximity(near, 0, 0, false);
	else if (sscanf(c, "move %lf %lf %lf %lf %lf", &x, &y, &pressure, &tx, &ty) == 5)
		pen_axis(WLR_TABLET_TOOL_AXIS_X | WLR_TABLET_TOOL_AXIS_Y | WLR_TABLET_TOOL_AXIS_PRESSURE |
			WLR_TABLET_TOOL_AXIS_TILT_X | WLR_TABLET_TOOL_AXIS_TILT_Y, x, y, pressure, tx, ty);
	else if (sscanf(c, "tip %d", &down) == 1) {
		struct wlr_tablet_tool_tip_event e = { .tablet = &tablet, .tool = near, .time_msec = now(),
			.state = down ? WLR_TABLET_TOOL_TIP_DOWN : WLR_TABLET_TOOL_TIP_UP };
		wl_signal_emit_mutable(&tablet.events.tip, &e);
	} else if (sscanf(c, "button %d %d", &code, &down) == 2) {
		struct wlr_tablet_tool_button_event e = { .tablet = &tablet, .tool = near, .time_msec = now(),
			.button = (uint32_t)code, .state = down ? WLR_BUTTON_PRESSED : WLR_BUTTON_RELEASED };
		wl_signal_emit_mutable(&tablet.events.button, &e);
	} else return false;
	return true;
}

static bool fold_command(struct wlr_backend *backend, const char *c)
{
	if (strcmp(c, "plug") == 0 && !have_fold) {
		wlr_switch_init(&fold, &switch_impl, "Simulated tablet switch");
		have_fold = true;
		wl_signal_emit_mutable(&backend->events.new_input, &fold.base);
		return true;
	}
	if (!have_fold) return false;
	if (strcmp(c, "unplug") == 0) {
		have_fold = false;
		wlr_switch_finish(&fold);
		return true;
	}
	if (strcmp(c, "0") != 0 && strcmp(c, "1") != 0) return false;
	struct wlr_switch_toggle_event e = { .time_msec = now(), .switch_type = WLR_SWITCH_TYPE_TABLET_MODE,
		.switch_state = *c == '1' ? WLR_SWITCH_STATE_ON : WLR_SWITCH_STATE_OFF };
	wl_signal_emit_mutable(&fold.events.toggle, &e);
	return true;
}

bool simulated_input(struct wlr_backend *backend, const char *command)
{
	if (!only_headless(backend)) return false;
	if (strncmp(command, "touch ", 6) == 0) return touch_command(backend, command + 6);
	if (strncmp(command, "pen ", 4) == 0) return pen_command(backend, command + 4);
	if (strncmp(command, "fold ", 5) == 0) return fold_command(backend, command + 5);
	return false;
}
