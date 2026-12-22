// SPDX-License-Identifier: GPL-3.0-or-later
// pad.h
#include "pad.h"
#include <errno.h>
#include <fcntl.h>
#include <linux/joystick.h>
#include <sys/ioctl.h>
#include <unistd.h>

TheaterPadFile *theater_pad_open(const char *path)
{
	int fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
	if (fd < 0) return NULL;
	guint8 buttons = 0, axes = 0;
	TheaterPadFile *p = g_new0(TheaterPadFile, 1);
	p->fd = fd;
	/* the kernel fills a whole map of its own size, whatever room it's offered */
	guint16 button_map[KEY_MAX - BTN_MISC + 1] = { 0 };
	guint8 axis_map[ABS_CNT] = { 0 };
	if (ioctl(fd, JSIOCGBUTTONS, &buttons) < 0 || ioctl(fd, JSIOCGAXES, &axes) < 0 ||
	    ioctl(fd, JSIOCGBTNMAP, button_map) < 0 || ioctl(fd, JSIOCGAXMAP, axis_map) < 0) {
		theater_pad_close(p);
		return NULL;
	}
	p->n_buttons = MIN((int)buttons, (int)MIN(G_N_ELEMENTS(p->buttons), G_N_ELEMENTS(button_map)));
	p->n_axes = MIN((int)axes, (int)MIN(G_N_ELEMENTS(p->axes), G_N_ELEMENTS(axis_map)));
	for (int i = 0; i < p->n_buttons; i++) p->buttons[i] = button_map[i];
	for (int i = 0; i < p->n_axes; i++) p->axes[i] = axis_map[i];
	return p;
}

void theater_pad_close(TheaterPadFile *p)
{
	if (!p) return;
	close(p->fd);
	g_free(p);
}

int theater_pad_fd(TheaterPadFile *p) { return p->fd; }

int theater_pad_read(TheaterPadFile *p, guint8 *type, int *code, gint16 *value)
{
	struct js_event e;
	ssize_t n;
	do n = read(p->fd, &e, sizeof e); while (n < 0 && errno == EINTR);
	if (n < 0) return errno == EAGAIN ? 0 : -1;
	if (n != sizeof e) return -1;
	*type = e.type;
	*value = e.value;
	*code = -1;
	if ((e.type & ~JS_EVENT_INIT) == JS_EVENT_BUTTON && e.number < p->n_buttons) *code = p->buttons[e.number];
	else if ((e.type & ~JS_EVENT_INIT) == JS_EVENT_AXIS && e.number < p->n_axes) *code = p->axes[e.number];
	return 1;
}
