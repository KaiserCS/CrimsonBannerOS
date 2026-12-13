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
	close(owner);
	return 0;
}
