#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Wait for a mapped taskbar or a sample app's own window in redstar-comp."""
import os
import socket
import sys
import time


def wait_window(sock, pid, taskbar, timeout=10):
    # hello supplies both existing windows and subsequent mapping events.
    deadline = time.monotonic() + timeout
    sock.settimeout(timeout)
    sock.sendall(b"hello\n")
    pending = b""
    while True:
        os.kill(pid, 0)
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError("no matching window within %g seconds" % timeout)
        sock.settimeout(min(remaining, .2))
        try:
            data = sock.recv(4096)
        except socket.timeout:
            continue
        if not data:
            raise ConnectionError("compositor disconnected")
        pending += data
        while b"\n" in pending:
            line, pending = pending.split(b"\n", 1)
            fields = line.split(b"\t")
            if taskbar:
                if fields[:2] == [b"token", b"crimson-taskbar"] and len(fields) == 3:
                    return
            elif len(fields) == 6 and fields[0] == b"window" and fields[3] == str(pid).encode():
                return


if __name__ == "__main__":
    label, process = sys.argv[1:]
    try:
        with socket.socket(socket.AF_UNIX) as client:
            client.settimeout(2)
            client.connect(os.environ["REDSTAR_COMP_SOCKET"])
            wait_window(client, int(process), label == "taskbar")
    except (OSError, KeyError) as exc:
        sys.exit(f"Waiting for {label} (pid {process}) failed: {exc}")
