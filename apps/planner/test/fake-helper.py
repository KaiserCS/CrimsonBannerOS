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
    tasks = ["discover", "explain_proposal", "ask"]
    if mode != "pilot-only":
        tasks[2:2] = ["advise_plan", "suggest_changes", "draft_briefing"]
    send("done", protocol=2 if mode == "new-protocol" else 1, tasks=tasks,
         runtime=mode != "no-runtime", isolation="bubblewrap" if mode == "isolated" else "none", models=models)
    sys.exit(0)

# the copilot's: an answer about the example economy, and drafts for it (two that check out, one that doesn't)
if request["task"] == "advise_plan":
    words = ["{P5} is the one to watch: its proposal is held at {P5.capacity}, ",
             "below the need of {P5.gross_output}. ",
             "{P3} sells out quickly (turnover {P3.turnover} against {P3.target_turnover}), so check its stock cover."]
elif request["task"] == "draft_briefing":
    words = ["Most quotas stay close to the last ones. {P3} changes most, by {P3.change}, to {P3.proposed}.\n\n",
             "{P5} is held at what the councils can make, {P5.capacity}, below the need of {P5.gross_output}. ",
             "The figures don't show why the need is that high.\n\n",
             "Councils that haven't reported: {plan.councils_missing}. Please check the capacity you stated for {P5}."]
elif request["task"] == "suggest_changes":
    words = [json.dumps({"suggestions": [
        {"product": "P3", "setting": "stock_cover", "to": 0.8,
         "why": "{P3} turns over at {P3.turnover}, above its target of {P3.target_turnover}: shops run short."},
        {"product": "", "setting": "correction_periods", "to": 3,
         "why": "Making up gaps over {plan.correction_periods} swings the proposals hard; a longer spell is gentler."},
        {"product": "P5", "setting": "capacity", "to": 900, "why": "More capacity would meet the need."}]})]
    words = [words[0][i:i + 40] for i in range(0, len(words[0]), 40)]
else:
    words = None
if words is not None and mode not in ("busy", "slow", "exit"):
    send("status", text="Loading the model…")
    send("status", text="Generating locally…")
    for word in words:
        send("delta", text=word)
    send("done", words=len(" ".join(words).split()))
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
