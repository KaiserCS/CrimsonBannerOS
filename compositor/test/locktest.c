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
		assert(dprintf(owner, "unlock\n") > 0);
	}
	expect_lock(owner, 0);
	puts(crash ? "ok   disconnected locker leaves the session locked for the built-in prompt"
	           : "ok   two-output session lock, competing locker rejected, clean unlock");
}

int main(void)
{
	alarm(12);
	int owner = connect_ipc();
	assert(dprintf(owner, "lock\n") > 0);
	expect_lock(owner, 1);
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
	close(owner);
	return 0;
}
