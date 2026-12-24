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
    dict(id="Qwen3.5-0.8B-Q8_0", name="Qwen3.5 0.8B", quant="Q8_0", licence="Apache-2.0", size=833590240, publisher="ggml-org",
         about="The smallest: 0.8 billion parameters, Q8_0. Quick on most computers, and the best one to try first."),
    dict(id="Qwen3.5-2B-Q8_0", name="Qwen3.5 2B", quant="Q8_0", licence="Apache-2.0", size=2012012800, publisher="unsloth",
         about="2 billion parameters, Q8_0. Steadier answers, a little slower."),
    dict(id="Qwen3.5-4B-Q4_K_M", name="Qwen3.5 4B", quant="Q4_K_M", licence="Apache-2.0", size=3032091584, publisher="ggml-org",
         about="4 billion parameters, Q4_K_M. The best answers of the small ones, and needs more memory."),
    dict(id="gemma-4-E2B_q4_0-it", name="Gemma 4 E2B", quant="Q4_0", licence="Apache-2.0", size=3349516256, maker="Google",
         publisher="google", about="About as good as Qwen3.5 4B at correcting text, and quicker. "
                                   "Q4_0. Used about 5 GB of memory in our test."),
    dict(id="gemma-4-26B_q4_0-it", name="Gemma 4 26B", quant="Q4_0", licence="Apache-2.0", size=14439363584, maker="Google",
         publisher="google", about="The most capable here: 26 billion parameters, 4 billion at work at a time, Q4_0. For a "
                                   "computer with 16 GB of memory and a graphics card with 8 GB."),
    dict(id="Huihui-Qwen3.5-0.8B-abliterated.Q8_0", name="Qwen3.5 0.8B abliterated", quant="Q8_0", licence="Apache-2.0",
         size=811844064, publisher="mradermacher", abliterated_by="huihui-ai", about="0.8 billion parameters, Q8_0."),
    dict(id="Huihui-Qwen3.5-4B-abliterated.Q4_K_M", name="Qwen3.5 4B abliterated", quant="Q4_K_M", licence="Apache-2.0",
         size=2707514688, publisher="mradermacher", abliterated_by="huihui-ai", about="4 billion parameters, Q4_K_M."),
]
for entry in CATALOG:
    entry.update(sha256="0" * 64, url="https://huggingface.co/Qwen/example/resolve/" + "a" * 40 + "/" + entry["id"] + ".gguf",
                 revision="a" * 40, partial=0, installed=False)

if request["task"] == "discover":
    models = []
    if mode != "empty":
        models = [dict(id="Qwen3.5-0.8B-Q8_0", name="Qwen3.5 0.8B", size=833590240, source="qwen", verified=True,
                       sha256="0" * 64, added="2026-12-16"),
                  dict(id="Local - mistral-7b-instruct Q4_K_M", name="mistral-7b-instruct Q4_K_M", size=4108916384,
                       source="your-file", verified=False, added="2026-12-16", original="mistral-7b-instruct Q4_K_M.gguf")]
        CATALOG[0]["installed"] = True
        CATALOG[1]["partial"] = 700000000
    send("done", protocol=1, tasks=["discover", "revise_text", "summarise_passage", "explain_page", "translate_page", "explain_motion", "draft_agenda", "ask", "download", "import", "remove", "check"],
         runtime=mode != "no-runtime", isolation="bubblewrap", models=models, catalog=CATALOG,
         free=62700000000, memory=15600000000, cores=8)
elif request["task"] == "download":
    total = next((e["size"] for e in CATALOG if e["id"] == request.get("model")), 3032091584)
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
elif request["task"] in ("revise_text", "summarise_passage", "explain_page", "translate_page", "explain_motion", "draft_agenda"):
    # Writer's, People's Archive's, Crimson Online's and Council's, whose tests and pictures use this stand-in too. FAKE_HELPER_ANSWER: a
    # file with the answer to give; without one, a revision or translation that changes nothing, a summary that cites the first
    # paragraph, an explanation of the example's motion, or an item for each motion.
    given = request.get("paragraphs")
    if os.environ.get("FAKE_HELPER_ANSWER"):
        with open(os.environ["FAKE_HELPER_ANSWER"], encoding="utf-8") as f:
            answer = f.read()
    elif request["task"] == "explain_motion":
        answer = ("The association would write one letter to the landlord about the heating, and every flat that agrees "
                  "would sign it {R}. Eleven flats have had no heating for a week or more {E}.\n\nThe amendment keeps the "
                  "letter and also asks the council's housing office to inspect {A1}.\n\nThe text doesn't say who writes "
                  "the letter, or by when.")
    elif request["task"] == "draft_agenda":
        answer = json.dumps(dict(items=[dict(title=m["title"], background="The meeting is asked to decide: " + m["resolution"])
                                        for m in request["motions"]]), ensure_ascii=False)
    elif request["task"] in ("revise_text", "translate_page"):
        answer = json.dumps(dict(paragraphs=given), ensure_ascii=False)
    else:
        answer = "The passage opens with its main claim {S1}. It then gives its reasons {S%d}." % len(given)
    send("status", text="Loading the model…")
    send("status", text="Generating locally…")
    for i in range(0, len(answer), 20):
        send("delta", text=answer[i:i + 20])
    send("done", words=len(answer.split()))
else:
    send("done")
