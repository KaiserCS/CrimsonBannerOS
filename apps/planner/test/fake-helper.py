#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A stand-in for crimson-models-helper (apps/models/helper.py), for Planner's tests and pictures: no model, no
llama.cpp. FAKE_HELPER, or the file FAKE_HELPER_FILE names, picks how it answers; FAKE_HELPER_LOG, if set, gets each request."""
import json
import os
import sys
import time

mode = os.environ.get("FAKE_HELPER", "ok")
if os.environ.get("FAKE_HELPER_FILE"):
    with open(os.environ["FAKE_HELPER_FILE"]) as f:
        mode = f.read().strip()
line = sys.stdin.readline()
log = os.environ.get("FAKE_HELPER_LOG")
if log:
    with open(log, "a") as f:
        f.write(line)
request = json.loads(line)
rid = request.get("id")


def send(event, **fields):
    print(json.dumps(dict(id=rid, event=event, **fields)), flush=True)


if request["task"] == "discover":
    if mode == "exit-discover":
        sys.exit(1)
    models = [] if mode == "no-models" else [
        dict(id="Qwen3-0.6B-Q8_0", name="Qwen3 0.6B Q8_0", size=639446688, source="qwen", verified=True)]
    send("done", protocol=2 if mode == "new-protocol" else 1, tasks=["discover", "explain_proposal", "ask"],
         runtime=mode != "no-runtime", isolation="sandbox" if mode == "isolated" else "none", models=models)
    sys.exit(0)

words = {
    "numbers": ["It needs {gross_output}, ", "about 5 times more ", "than last year."],
    "unknown": ["It needs {gross_output} because of {weather}."],
}.get(mode, ["It needs {gross_output}, more than the councils can make, {capacity}. ",
             "So Planner proposes {proposed}, at its capacity. ",
             "The figures don't show why the need is above capacity."])
if mode == "busy":
    send("error", code="busy", message="Another answer is being written. Wait for it to finish, or stop it.")
    sys.exit(0)
send("status", text="Loading the model…")
send("status", text="Generating locally…")
for i, word in enumerate(words):
    if mode == "bad" and i == 1:
        print("not json", flush=True)
    if mode == "exit" and i == 1:
        sys.exit(1)
    if mode == "slow" and i == 1:
        # a cancel closes standard input
        if sys.stdin.read() == "":
            send("error", code="cancelled", message="Stopped.")
            sys.exit(0)
    if mode == "deaf" and i == 1:
        time.sleep(60)
    send("delta", text=word)
send("done", words=len(" ".join(words).split()))
