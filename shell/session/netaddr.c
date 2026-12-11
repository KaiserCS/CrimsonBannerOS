// SPDX-License-Identifier: GPL-3.0-or-later
// An interface's IPv4 address (getifaddrs isn't in Vala's posix bindings), for session/net.vala.
#define _DEFAULT_SOURCE
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <netinet/in.h>
#include <string.h>
#include <glib.h>

char *crimson_ipv4 (const char *name) {
	struct ifaddrs *all, *a;
	char buf[INET_ADDRSTRLEN];
	char *out = NULL;
	if (getifaddrs (&all) != 0) return NULL;
	for (a = all; a != NULL; a = a->ifa_next) {
		if (a->ifa_addr == NULL || a->ifa_addr->sa_family != AF_INET || strcmp (a->ifa_name, name) != 0) continue;
		if (inet_ntop (AF_INET, &((struct sockaddr_in *) a->ifa_addr)->sin_addr, buf, sizeof buf) != NULL) out = g_strdup (buf);
		break;
	}
	freeifaddrs (all);
	return out;
}
