// SPDX-License-Identifier: GPL-3.0-or-later
/*
 * fixed-clock: the wall clock of a program, and of what it starts, begins at CRIMSON_FIXED_TIME (seconds since 1970)
 * and runs on from there, so the pictures CI draws show the same time and date on every run (the taskbar's clock,
 * the sidebar's calendar, "Today 09:12" and "2:15 PM" in the apps' samples, which count back from now). Only the wall
 * clock moves: CLOCK_MONOTONIC and the rest, which timeouts and animations use, are left alone.
 *
 *   cc -shared -fPIC -O2 -o fixed-clock.so tools/visual/fixed-clock.c -ldl
 *   LD_PRELOAD=$PWD/fixed-clock.so CRIMSON_FIXED_TIME=1797689700 PROGRAM...
 *
 * tools/ci-part.sh builds it and draws every picture with it (tools/visual-diff.py compares them).
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdlib.h>
#include <sys/time.h>
#include <time.h>

static int (*real_clock_gettime)(clockid_t, struct timespec *);
static long long shift_ns;   /* fixed start minus the real time this program started, in nanoseconds */
static int ready;

static void setup(void) {
	if (ready) return;
	real_clock_gettime = (int (*)(clockid_t, struct timespec *))dlsym(RTLD_NEXT, "clock_gettime");
	const char *fixed = getenv("CRIMSON_FIXED_TIME");
	struct timespec now;
	if (fixed && *fixed && real_clock_gettime && real_clock_gettime(CLOCK_REALTIME, &now) == 0)
		shift_ns = atoll(fixed) * 1000000000LL - (now.tv_sec * 1000000000LL + now.tv_nsec);
	ready = 1;
}

int clock_gettime(clockid_t id, struct timespec *ts) {
	setup();
	int r = real_clock_gettime(id, ts);
	if (r == 0 && (id == CLOCK_REALTIME || id == CLOCK_REALTIME_COARSE) && shift_ns) {
		long long t = ts->tv_sec * 1000000000LL + ts->tv_nsec + shift_ns;
		ts->tv_sec = t / 1000000000LL;
		ts->tv_nsec = t % 1000000000LL;
	}
	return r;
}

int gettimeofday(struct timeval *restrict tv, void *restrict tz) {
	struct timespec ts;
	(void)tz;
	if (clock_gettime(CLOCK_REALTIME, &ts) != 0) return -1;
	tv->tv_sec = ts.tv_sec;
	tv->tv_usec = ts.tv_nsec / 1000;
	return 0;
}

time_t time(time_t *out) {
	struct timespec ts;
	clock_gettime(CLOCK_REALTIME, &ts);
	if (out) *out = ts.tv_sec;
	return ts.tv_sec;
}
