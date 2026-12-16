#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""crimson-models-helper: the Local AI plan's helper (LOCAL-AI-PLAN.md, "Proposed application interface").

One request per process: a single JSON object on one line of standard input. Events go to standard output, one
JSON object per line, each with the request's id and an "event" of status, delta, done or error. Every request ends
with exactly one done or error. A client keeps standard input open while it waits: closing it, or SIGTERM, cancels: llama-server is stopped, its socket
removed, and the helper exits. Nothing of a prompt, a fact or an answer is written anywhere but standard output.

Tasks (version 1):
  discover          the protocol, the tasks, whether llama-server is installed, the runtime isolation (none yet),
                    and the installed models. Starts nothing and contacts nobody.
  explain_proposal  explain one product's proposed target from Planner's figures (allowlisted facts, numbers or
                    null). The model is asked to refer to a figure only as {fact}; the client checks those
                    references and puts in its own rounded figures.
  ask               a person's own question, as Models' Ask page sends it.

Error codes: bad_request, unsupported_version, unknown_task, unknown_model, no_runtime, busy, too_large,
load_failed, generation_failed, cancelled and internal.
"""
import json
import math
import os
import shutil
import signal
import sys
import threading

import engine

PROTOCOL = 1
TASKS = ("discover", "explain_proposal", "ask")
MAX_REQUEST = 64 * 1024
MAX_PROMPT = 8000

# What each of Planner's facts is (its trace.vala step IDs), told to the model with the figure. Units, product
# names and periods stay in Planner.
NUMBERS = {
    "produced": "made this period, as the councils reported it",
    "depleted": "used up or handed out this period",
    "stock": "left in stock at the end of the period",
    "lost": "lost, spoilt or broken this period",
    "expected_demand": "what was used up, smoothed with earlier periods: the demand expected next period",
    "expected_losses": "losses smoothed the same way, which have to be made too",
    "target_stock": "the stock it should hold",
    "stock_correction": "part of the gap between the stock it should hold and the stock left, made up next period",
    "final_demand": "expected demand + expected losses + stock correction: what people need next period",
    "intermediate_use": "what other sectors use of it to make their own products",
    "gross_output": "the need: final demand + other sectors' use",
    "capacity": "what the councils can make in a period",
    "labour_scale": "what every product's figure was multiplied by because labour fell short",
    "proposed": "the proposed target: the need, or the most of it that capacity and labour allow",
    "labour_value": "hours of labour in one unit",
    "last_enacted": "the quota last enacted for it",
    "change": "the change from the last enacted quota, as a share (0.1 is 10%)",
}
FLAGS = {
    "at_own_capacity": "the proposal is held at this product's own capacity",
    "plan_short_of_labour": "the whole plan needs more labour than is available",
    "plan_held_by_other_capacity": "another product's capacity held the whole plan back",
}

EXPLAIN_SYSTEM = (
    "You explain one product's figures in a production plan to the council that decides it. Use only the facts "
    "given. Refer to a figure only by writing its name in braces, like {gross_output}; never write a number "
    "yourself. A fact given as unknown is unknown: never treat it as zero. If the facts don't show why something "
    "is so, say that the figures don't show it, and never guess a cause. Answer in two to four short sentences, "
    "without lists or headings.")


class RequestError(Exception):
    def __init__(self, code, message):
        super().__init__(message)
        self.code = code


class Output:
    """Events, one JSON object per line. A client that has gone away is not an error."""

    def __init__(self, request_id):
        self.id = request_id
        self.lock = threading.Lock()
        self.ended = False

    def send(self, event, **fields):
        with self.lock:
            if self.ended:
                return
            if event in ("done", "error"):
                self.ended = True
            line = json.dumps(dict(id=self.id, event=event, **fields), ensure_ascii=False)
            try:
                sys.stdout.write(line + "\n")
                sys.stdout.flush()
            except (BrokenPipeError, ValueError):
                pass


def installed(root):
    """Installed models: regular .gguf files in the library, never links."""
    found = []
    for path in sorted(root.glob("*.gguf")):
        if path.is_file() and not path.is_symlink():
            found.append(path)
    return found


def describe(path):
    """A model as discover lists it: where it came from, and whether a publisher's digest matched."""
    for entry in engine.CATALOG:
        if entry["name"] == path.name and path.stat().st_size == entry["size"]:
            name, quant = path.stem.rsplit("-", 1)
            return dict(id=path.stem, name=name.replace("-", " ") + " " + quant, size=path.stat().st_size,
                        source="qwen", verified=True)
    stem = path.stem[len("Local - "):] if path.stem.startswith("Local - ") else path.stem
    return dict(id=path.stem, name=stem, size=path.stat().st_size, source="your-file", verified=False)


def model_path(root, model_id):
    if not isinstance(model_id, str) or not model_id:
        raise RequestError("bad_request", "Say which model to use.")
    for path in installed(root):
        if path.stem == model_id:
            return path
    raise RequestError("unknown_model", "That model isn't in the library. Choose an installed one.")


def number_in(request, key, low, high, default):
    value = request.get(key, default)
    if not isinstance(value, int) or isinstance(value, bool) or not low <= value <= high:
        raise RequestError("bad_request", f"{key} must be a whole number from {low} to {high}.")
    return value


def explain_prompt(facts):
    if not isinstance(facts, dict) or not facts:
        raise RequestError("bad_request", "Give the figures to explain.")
    lines = []
    for key, value in facts.items():
        if key in NUMBERS:
            if value is None:
                lines.append(f"{key} = unknown ({NUMBERS[key]})")
            elif isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value):
                lines.append(f"{key} = {value:.6g} ({NUMBERS[key]})")
            else:
                raise RequestError("bad_request", f"{key} must be a number or null.")
        elif key in FLAGS:
            if not isinstance(value, bool):
                raise RequestError("bad_request", f"{key} must be true or false.")
            lines.append(f"{key} = {'yes' if value else 'no'} ({FLAGS[key]})")
        else:
            raise RequestError("bad_request", f"{key} isn't a figure this task takes.")
    if "proposed" not in facts:
        raise RequestError("bad_request", "The figures must include proposed.")
    return "Facts:\n" + "\n".join(lines) + "\n\nExplain why the proposed target is what it is."


def run(request, out, stop):
    if request.get("version") != PROTOCOL:
        raise RequestError("unsupported_version", f"This helper speaks version {PROTOCOL} of the protocol.")
    task = request.get("task")
    if task not in TASKS:
        raise RequestError("unknown_task", "This helper doesn't know that task.")
    root = engine.ROOT
    if task == "discover":
        models = [describe(p) for p in installed(root)] if root.is_dir() else []
        out.send("done", protocol=PROTOCOL, tasks=list(TASKS), runtime=bool(shutil.which("llama-server")),
                 isolation="none", models=models)
        return
    path = model_path(root, request.get("model"))
    threads = number_in(request, "threads", 1, max(1, os.cpu_count() or 1), min(2, os.cpu_count() or 1))
    if task == "explain_proposal":
        system, prompt = EXPLAIN_SYSTEM, explain_prompt(request.get("facts"))
        tokens = number_in(request, "max_tokens", 16, 1024, 256)
    else:
        prompt = request.get("prompt")
        if not isinstance(prompt, str) or not prompt.strip():
            raise RequestError("bad_request", "Write a question first.")
        if len(prompt) > MAX_PROMPT:
            raise RequestError("too_large", f"Questions can be up to {MAX_PROMPT} characters.")
        system, tokens = None, number_in(request, "max_tokens", 16, 2048, 512)
    if not shutil.which("llama-server"):
        raise RequestError("no_runtime", "Install llama.cpp (llama-server) to use a model.")
    words = []

    def emit(text):
        words.append(text)
        out.send("delta", text=text)

    out.send("status", text="Loading the model…")
    try:
        engine.answer(path, prompt, stop, emit, lambda text: out.send("status", text=text), threads, tokens, system)
    except engine.Busy as error:
        raise RequestError("busy", str(error)) from None
    except engine.Cancelled:
        raise RequestError("cancelled", "Stopped.") from None
    except ValueError as error:
        code = "load_failed" if not words else "generation_failed"
        raise RequestError(code, str(error)) from None
    out.send("done", words=len("".join(words).split()))


def read_request(stream):
    line = stream.readline(MAX_REQUEST + 1)
    if len(line) > MAX_REQUEST:
        raise RequestError("too_large", "The request is too large.")
    try:
        request = json.loads(line)
    except ValueError:
        raise RequestError("bad_request", "The request isn't a JSON object.") from None
    if not isinstance(request, dict):
        raise RequestError("bad_request", "The request isn't a JSON object.")
    return request


def main():
    stop = threading.Event()
    signal.signal(signal.SIGTERM, lambda *_: stop.set())
    stdin = sys.stdin.buffer
    out = Output(None)
    try:
        request = read_request(stdin)
        rid = request.get("id")
        out.id = rid if isinstance(rid, str) and len(rid) <= 128 else None

        # the client closing its end of standard input is the cancel; read the descriptor itself, so this
        # thread never holds the buffered reader's lock when the interpreter shuts down
        def watch():
            try:
                while os.read(0, 4096):
                    pass
            except OSError:
                pass
            stop.set()
        threading.Thread(target=watch, daemon=True).start()
        run(request, out, stop)
    except RequestError as error:
        out.send("error", code=error.code, message=str(error))
    except Exception:
        # what went wrong is not reported in words that might carry a prompt
        out.send("error", code="internal", message="The helper failed. Try again, or try another model.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
