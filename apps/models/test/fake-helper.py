#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A stand-in for crimson-models-helper (../helper.py), for Models' pictures and tests: no model, no network, no
llama.cpp. FAKE_HELPER picks the library it describes: sample (two models, a paused download; the default), empty, or
no-runtime. A download sends progress and waits until it's paused; an ask writes a short answer."""
import json
import os
import sys
import time

mode = os.environ.get("FAKE_HELPER", "sample")
request = json.loads(sys.stdin.readline())
rid = request.get("id")


def send(event, **fields):
    print(json.dumps(dict(id=rid, event=event, **fields)), flush=True)


CATALOG = [
    dict(id="Qwen3-0.6B-Q8_0", name="Qwen3 0.6B", quant="Q8_0", licence="Apache-2.0", size=639446688,
         about="The smallest: 0.6 billion parameters, Q8_0. Quick on most computers, and the best one to try first."),
    dict(id="Qwen3-1.7B-Q8_0", name="Qwen3 1.7B", quant="Q8_0", licence="Apache-2.0", size=1834426016,
         about="1.7 billion parameters, Q8_0. Steadier answers, a little slower."),
    dict(id="Qwen3-4B-Q4_K_M", name="Qwen3 4B", quant="Q4_K_M", licence="Apache-2.0", size=2497280256,
         about="The largest: 4 billion parameters, Q4_K_M. The best answers here, and needs the most memory."),
]
for entry in CATALOG:
    entry.update(sha256="0" * 64, url="https://huggingface.co/Qwen/example/resolve/" + "a" * 40 + "/" + entry["id"] + ".gguf",
                 revision="a" * 40, partial=0, installed=False)

if request["task"] == "discover":
    models = []
    if mode != "empty":
        models = [dict(id="Qwen3-0.6B-Q8_0", name="Qwen3 0.6B", size=639446688, source="qwen", verified=True,
                       sha256="0" * 64, added="2026-12-16"),
                  dict(id="Local - mistral-7b-instruct Q4_K_M", name="mistral-7b-instruct Q4_K_M", size=4108916384,
                       source="your-file", verified=False, added="2026-12-16", original="mistral-7b-instruct Q4_K_M.gguf")]
        CATALOG[0]["installed"] = True
        CATALOG[1]["partial"] = 700000000
    send("done", protocol=1, tasks=["discover", "ask", "download", "import", "remove", "check"],
         runtime=mode != "no-runtime", isolation="bubblewrap", models=models, catalog=CATALOG,
         free=62700000000, memory=15600000000, cores=8)
elif request["task"] == "download":
    total = next((e["size"] for e in CATALOG if e["id"] == request.get("model")), 2497280256)
    send("status", text="Downloading…")
    send("progress", stage="downloading", done=int(total * 0.44), total=total, rate=4200000)
    sys.stdin.read()          # until it's paused
    send("error", code="cancelled", message="Paused. Resume carries on from here.")
elif request["task"] == "ask":
    send("status", text="Loading the model…")
    for word in ("A stock buffer ", "absorbs the difference ", "between what was planned and what people take."):
        time.sleep(0.05)
        send("delta", text=word)
    send("done", words=13)
else:
    send("done")
