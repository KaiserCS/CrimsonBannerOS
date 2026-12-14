// SPDX-License-Identifier: GPL-3.0-or-later
// The compositor launches this process as its session owner.
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

static int connect_ipc(void)
{
	int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
	struct sockaddr_un addr = { .sun_family = AF_UNIX };
	snprintf(addr.sun_path, sizeof addr.sun_path, "%s", getenv("REDSTAR_COMP_SOCKET"));
	assert(connect(fd, (struct sockaddr *)&addr, sizeof addr) == 0);
	return fd;
}

static void expect_lock(int fd, int locked)
{
	char line[4096];
	FILE *stream = fdopen(dup(fd), "r");
	assert(stream);
	setbuf(stream, NULL);
	while (fgets(line, sizeof line, stream)) {
		if (strncmp(line, "locked\t", 7) != 0) continue;
		assert(atoi(line + 7) == locked);
		fclose(stream);
		return;
	}
	abort();
}

#include "ext-session-lock-v1-client-protocol.h"

#include "ext-image-capture-source.h"
#include "ext-image-copy-capture.h"

#include <X11/Xlib.h>
#include "ext-foreign-toplevel-list.h"

static struct ext_foreign_toplevel_handle_v1 *selected;
static int windows;

static void title(void *data, struct ext_foreign_toplevel_handle_v1 *handle, const char *name)
{
	(void)data;
	assert(!strchr(name, '\n'));
	if (!strcmp(name, "Red window")) selected = handle;
}
static void ignore_string(void *data, struct ext_foreign_toplevel_handle_v1 *handle, const char *value)
{
	(void)data; (void)handle; (void)value;
}
static void done(void *data, struct ext_foreign_toplevel_handle_v1 *handle)
{
	(void)data; (void)handle;
}
static void closed(void *data, struct ext_foreign_toplevel_handle_v1 *handle)
{
	(void)data;
	if (selected == handle) selected = NULL;
	ext_foreign_toplevel_handle_v1_destroy(handle);
	windows--;
}
static void listed(void *data, struct ext_foreign_toplevel_list_v1 *list,
		struct ext_foreign_toplevel_handle_v1 *handle)
{
	(void)data; (void)list;
	static const struct ext_foreign_toplevel_handle_v1_listener events = {
		.title = title, .app_id = ignore_string, .identifier = ignore_string, .done = done, .closed = closed,
	};
	ext_foreign_toplevel_handle_v1_add_listener(handle, &events, NULL);
	windows++;
}

static void check_window(struct wl_display *display, struct wl_shm *memory,
		struct ext_foreign_toplevel_image_capture_source_manager_v1 *manager,
		struct ext_image_copy_capture_manager_v1 *copies)
{
	for (int i = 0; i < 100 && (!selected || windows < 2); i++) {
		usleep(20000);
		assert(wl_display_roundtrip(display) >= 0);
	}
	assert(selected && windows == 2);
	struct ext_image_capture_source_v1 *source =
		ext_foreign_toplevel_image_capture_source_manager_v1_create_source(manager, selected);
	struct ext_image_copy_capture_session_v1 *session =
		ext_image_copy_capture_manager_v1_create_session(copies, source, 0);
	assert(wl_display_roundtrip(display) >= 0);
	FILE *file = tmpfile();
	enum { width = 320, height = 240, size = width * height * 4 };
	assert(file && ftruncate(fileno(file), size) == 0);
	struct wl_shm_pool *pool = wl_shm_create_pool(memory, fileno(file), size);
	struct wl_buffer *buffer = wl_shm_pool_create_buffer(pool, 0, width, height, width * 4, WL_SHM_FORMAT_XRGB8888);
	struct ext_image_copy_capture_frame_v1 *frame = ext_image_copy_capture_session_v1_create_frame(session);
	ext_image_copy_capture_frame_v1_attach_buffer(frame, buffer);
	ext_image_copy_capture_frame_v1_damage_buffer(frame, 0, 0, width, height);
	ext_image_copy_capture_frame_v1_capture(frame);
	uint32_t pixel = 0;
	for (int i = 0; i < 100 && !pixel; i++) {
		assert(wl_display_roundtrip(display) >= 0);
		assert(pread(fileno(file), &pixel, 4, size/2 + width*2) == 4);
		if (!pixel) usleep(10000);
	}
	assert((pixel & 0xffffff) == 0xff0000);
	fclose(file);
	puts("ok   sharing the selected red window excludes the covering blue window");
}

struct capture {
	struct wl_shm *memory;
	struct ext_foreign_toplevel_image_capture_source_manager_v1 *window_manager;

	int globals;
	struct ext_output_image_capture_source_manager_v1 *sources;
	struct ext_image_copy_capture_manager_v1 *copies;
	struct wl_output *output;
};

static void capture_global(void *data, struct wl_registry *registry, uint32_t name, const char *iface, uint32_t version)
{
	(void)version;
	struct capture *c = data;
	if (!strcmp(iface, "wl_output")) {
		c->output = wl_registry_bind(registry, name, &wl_output_interface, 1);
		return;
	}
	if (!strcmp(iface, "wl_shm")) {
		c->memory = wl_registry_bind(registry, name, &wl_shm_interface, 1);
		return;
	}
	if (!strcmp(iface, "ext_foreign_toplevel_list_v1")) {
		struct ext_foreign_toplevel_list_v1 *list = wl_registry_bind(registry, name, &ext_foreign_toplevel_list_v1_interface, 1);
		static const struct ext_foreign_toplevel_list_v1_listener events = { .toplevel = listed };
		ext_foreign_toplevel_list_v1_add_listener(list, &events, NULL);
	} else if (!strcmp(iface, "ext_foreign_toplevel_image_capture_source_manager_v1"))
		c->window_manager = wl_registry_bind(registry, name, &ext_foreign_toplevel_image_capture_source_manager_v1_interface, 1);
	else if (!strcmp(iface, "ext_output_image_capture_source_manager_v1"))
		c->sources = wl_registry_bind(registry, name, &ext_output_image_capture_source_manager_v1_interface, 1);
	else if (!strcmp(iface, "ext_image_copy_capture_manager_v1"))
		c->copies = wl_registry_bind(registry, name, &ext_image_copy_capture_manager_v1_interface, 1);
	else if (strcmp(iface, "zwlr_screencopy_manager_v1") && strcmp(iface, "zwlr_export_dmabuf_manager_v1")) return;
	c->globals++;
}

static struct wl_display *start_capture(int allowed)
{
	struct wl_display *display = wl_display_connect(NULL);
	assert(display);
	struct capture c = {0};
	selected = NULL;
	windows = 0;
	struct wl_registry *registry = wl_display_get_registry(display);
	static const struct wl_registry_listener listener = { .global = capture_global };
	wl_registry_add_listener(registry, &listener, &c);
	assert(wl_display_roundtrip(display) >= 0 && c.output);
	assert(c.globals == (allowed ? 6 : 0));
	wl_registry_destroy(registry);
	if (!allowed) {
		wl_display_disconnect(display);
		return NULL;
	}
	check_window(display, c.memory, c.window_manager, c.copies);
	struct ext_image_capture_source_v1 *source =
		ext_output_image_capture_source_manager_v1_create_source(c.sources, c.output);
	struct ext_image_copy_capture_session_v1 *session =
		ext_image_copy_capture_manager_v1_create_session(c.copies, source, 0);
	/* A live session must be revoked even after dropping both managers and the source. */
	ext_image_copy_capture_session_v1_create_frame(session);
	ext_image_capture_source_v1_destroy(source);
	ext_output_image_capture_source_manager_v1_destroy(c.sources);
	ext_image_copy_capture_manager_v1_destroy(c.copies);
	assert(wl_display_roundtrip(display) >= 0);
	return display;
}

static void check_revoked(struct wl_display *capture)
{
	assert(wl_display_roundtrip(capture) < 0);
	wl_display_disconnect(capture);
	start_capture(0);
	puts("ok   lock revokes an existing capture session and hides all six capture globals");
}

static struct ext_session_lock_manager_v1 *manager;
static struct wl_compositor *compositor;
static struct wl_shm *shm;
static struct wl_output *outputs[2];
static int count, configured;

static void global(void *data, struct wl_registry *registry, uint32_t name, const char *iface, uint32_t version)
{
	(void)data;
	(void)version;
	if (!strcmp(iface, ext_session_lock_manager_v1_interface.name))
		manager = wl_registry_bind(registry, name, &ext_session_lock_manager_v1_interface, 1);
	else if (!strcmp(iface, "wl_compositor")) compositor = wl_registry_bind(registry, name, &wl_compositor_interface, 1);
	else if (!strcmp(iface, "wl_shm")) shm = wl_registry_bind(registry, name, &wl_shm_interface, 1);
	else if (!strcmp(iface, "wl_output") && count < 2)
		outputs[count++] = wl_registry_bind(registry, name, &wl_output_interface, 1);
}

static void locked(void *data, struct ext_session_lock_v1 *lock)
{
	(void)lock;
	*(int *)data = 1;
}

static void finished(void *data, struct ext_session_lock_v1 *lock)
{
	(void)lock;
	*(int *)data = -1;
}

static void configure(void *data, struct ext_session_lock_surface_v1 *ls, uint32_t serial, uint32_t w, uint32_t h)
{
	assert(w && h);
	ext_session_lock_surface_v1_ack_configure(ls, serial);
	FILE *file = tmpfile();
	assert(file && ftruncate(fileno(file), w*h*4) == 0);
	struct wl_shm_pool *pool = wl_shm_create_pool(shm, fileno(file), w*h*4);
	struct wl_buffer *buffer = wl_shm_pool_create_buffer(pool, 0, w, h, w*4, WL_SHM_FORMAT_XRGB8888);
	wl_surface_attach(data, buffer, 0, 0);
	wl_surface_damage(data, 0, 0, w, h);
	wl_surface_commit(data);
	wl_shm_pool_destroy(pool);
	fclose(file);
	configured++;
}

static void protocol_test(int owner, int crash)
{
	struct wl_display *display = wl_display_connect(NULL);
	assert(display);
	struct wl_registry *registry = wl_display_get_registry(display);
	static const struct wl_registry_listener globals = { .global = global };
	static const struct ext_session_lock_v1_listener events = { .locked = locked, .finished = finished };
	static const struct ext_session_lock_surface_v1_listener surface_events = { .configure = configure };
	count = configured = 0;
	manager = NULL;
	wl_registry_add_listener(registry, &globals, NULL);
	assert(wl_display_roundtrip(display) >= 0 && manager && count == 2);
	struct wl_display *capture = start_capture(1);
	int state = 0, second = 0;
	struct ext_session_lock_v1 *lock = ext_session_lock_manager_v1_lock(manager);
	ext_session_lock_v1_add_listener(lock, &events, &state);
	struct ext_session_lock_surface_v1 *ls[2];
	for (int i = 0; i < count; ++i) {
		struct wl_surface *surface = wl_compositor_create_surface(compositor);
		ls[i] = ext_session_lock_v1_get_lock_surface(lock, surface, outputs[i]);
		ext_session_lock_surface_v1_add_listener(ls[i], &surface_events, surface);
	}
	while (!state || configured < count) {
		assert(wl_display_dispatch(display) >= 0);
		assert(state >= 0);
	}
	assert(state == 1);
	check_revoked(capture);
	assert(wl_display_roundtrip(display) >= 0);
	struct ext_session_lock_v1 *other = ext_session_lock_manager_v1_lock(manager);
	ext_session_lock_v1_add_listener(other, &events, &second);
	assert(wl_display_roundtrip(display) >= 0 && second == -1);
	ext_session_lock_v1_destroy(other);
	if (!crash) {
		for (int i = 0; i < count; ++i) ext_session_lock_surface_v1_destroy(ls[i]);
		ext_session_lock_v1_unlock_and_destroy(lock);
		assert(wl_display_roundtrip(display) >= 0);
	}
	wl_display_disconnect(display);
	if (crash) {
		expect_lock(owner, 1);
		start_capture(0);
		assert(dprintf(owner, "unlock\n") > 0);
	}
	expect_lock(owner, 0);
	puts(crash ? "ok   disconnected locker leaves the session locked for the built-in prompt"
	           : "ok   two-output session lock, competing locker rejected, clean unlock");
}

int main(void)
{
	alarm(18);
	Display *d = NULL;
	for (int i = 0; i < 60 && !d; i++) { d = XOpenDisplay(NULL); if (!d) usleep(100000); }
	assert(d);
	Atom wm = XInternAtom(d, "WM_S0", False);
	for (int i = 0; i < 100 && XGetSelectionOwner(d, wm) == None; i++) usleep(20000);
	assert(XGetSelectionOwner(d, wm) != None);
	usleep(300000); /* As in comptest, let Xwayland finish associating its surfaces. */
	Window pair[2];
	for (int i = 0; i < 2; i++) {
		Window w = pair[i] = XCreateSimpleWindow(d, DefaultRootWindow(d), 100, 100, 320, 240, 0, 0, i ? 0xff : 0xff0000);
		XStoreName(d, w, i ? "Blue" : "Red\nwindow");
		XMapRaised(d, w);
		XSync(d, False);
		usleep(250000);
		XMoveWindow(d, w, 100, 100);
		XSync(d, False);
	}
	Window child_window;
	int x, y;
	assert(XTranslateCoordinates(d, pair[0], pair[1], 160, 120, &x, &y, &child_window));
	assert(x >= 0 && x < 320 && y >= 0 && y < 240);
	int owner = connect_ipc();
	struct wl_display *capture = start_capture(1);
	assert(dprintf(owner, "lock\n") > 0);
	expect_lock(owner, 1);
	check_revoked(capture);
	pid_t child = fork();
	assert(child >= 0);
	if (!child) {
		close(owner);
		int app = connect_ipc();
		assert(dprintf(app, "unlock\nhello\n") > 0);
		expect_lock(app, 1);
		_exit(0);
	}
	int status;
	assert(waitpid(child, &status, 0) == child && WIFEXITED(status) && WEXITSTATUS(status) == 0);
	assert(dprintf(owner, "unlock\n") > 0);
	expect_lock(owner, 0);
	puts("ok   only the session owner can unlock over IPC");
	protocol_test(owner, 0);
	protocol_test(owner, 1);
	capture = start_capture(1);
	XDestroyWindow(d, pair[0]);
	XSync(d, False);
	for (int i = 0; i < 100 && selected; i++) {
		usleep(20000);
		assert(wl_display_roundtrip(capture) >= 0);
	}
	assert(!selected && windows == 1);
	wl_display_disconnect(capture);
	puts("ok   closing the selected window retires its handle");
	XCloseDisplay(d);
	close(owner);
	return 0;
}
