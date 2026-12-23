# SPDX-License-Identifier: GPL-3.0-or-later
"""User-owned GGUF storage and a single, offline llama.cpp request."""
import fcntl
import glob
import hashlib
import http.client
import json
import os
from pathlib import Path
import re
import shutil
import socket
import struct
import subprocess
import tempfile
import time
import threading
import datetime
from urllib.request import HTTPRedirectHandler, Request, build_opener


CATALOG = json.loads(Path(__file__).with_name("catalog.json").read_text())
ROOT = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "crimson-models"
BLOCK = 1024 * 1024


class Cancelled(Exception):
    pass


class Busy(Exception):
    """Another answer is being written, by this window, another one or a planning app: one at a time."""


def check(stop):
    if stop.is_set():
        raise Cancelled()


def header(stream):
    data = stream.read(24)
    if len(data) == 24:
        magic, version, tensors, fields = struct.unpack("<4sIQQ", data)
        if magic == b"GGUF" and version in (2, 3) and tensors and fields:
            return
    raise ValueError("Expected a single little-endian GGUF v2 or v3 model.")


class SecureRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, url):
        if not url.startswith("https://"):
            raise ValueError("Refused a download redirect outside HTTPS.")
        return super().redirect_request(req, fp, code, msg, headers, url)


def fetch(url, offset):
    if not url.startswith("https://"):
        raise ValueError("Downloads require HTTPS.")
    headers = {"Range": f"bytes={offset}-"} if offset else {}
    return build_opener(SecureRedirect).open(Request(url, headers=headers), timeout=25)


def space(root, needed):
    if shutil.disk_usage(root).free < needed + 64 * BLOCK:
        raise ValueError("Free space for the model plus at least 64 MiB, then retry.")


def copy(source, dest, size, offset, stop, progress, digest=None):
    with dest.open("ab" if offset else "wb") as output:
        while offset < size:
            check(stop)
            chunk = source.read(min(BLOCK, size - offset))
            if not chunk:
                raise ValueError("Transfer interrupted. Retry to continue the download.")
            check(stop)
            if digest is not None:
                digest.update(chunk)
            output.write(chunk)
            offset += len(chunk)
            progress(offset / size)
        if source.read(1):
            raise ValueError("More data than expected. Check the source.")
        output.flush()
        os.fsync(output.fileno())


def verify(path, entry, stop, progress):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        while chunk := stream.read(BLOCK):
            check(stop)
            digest.update(chunk)
            progress(stream.tell() / entry["size"])
        if stream.tell() != entry["size"] or digest.hexdigest() != entry["sha256"]:
            raise ValueError("SHA-256 mismatch. Discard this file and download again.")
        stream.seek(0)
        header(stream)


def download(root, entry, stop, progress):
    with library_lock(root, entry["name"]):
        target = _download(root, entry, stop, progress)
        record(root, target.name, source="qwen", sha256=entry["sha256"], matched=True)
        return target


def _download(root, entry, stop, progress):
    target = root / entry["name"]
    part = target.with_suffix(".part")
    if part.is_symlink():
        raise ValueError("Remove the unexpected partial file link before downloading.")
    if target.exists():
        raise FileExistsError("This model is already installed.")
    size = entry["size"]
    offset = part.stat().st_size if part.exists() else 0
    if offset > size:
        part.unlink()
        offset = 0
    if offset < size:
        space(root, size - offset)
        with fetch(entry["url"], offset) as response:
            if response.status == 206:
                if response.headers.get("Content-Range") != f"bytes {offset}-{size-1}/{size}":
                    raise ValueError("The server returned an unexpected range. Retry later.")
            elif response.status == 200:
                offset = 0
                space(root, size)
            else:
                raise ValueError(f"Unexpected download status {response.status}.")
            copy(response, part, size, offset, stop, lambda f: progress("Downloading", f))
    try:
        verify(part, entry, stop, lambda f: progress("Checking SHA-256", f))
    except ValueError:
        part.unlink()
        raise
    check(stop)
    part.replace(target)
    return target


def import_file(root, source, stop, progress):
    if not source.is_file() or source.suffix.lower() != ".gguf":
        raise ValueError("Select a local GGUF file.")
    size = source.stat().st_size
    space(root, size)
    target = root / ("Local - " + source.stem + ".gguf")
    with library_lock(root, target.name):
        if target.exists():
            raise FileExistsError("That name is already in your library.")
        digest = hashlib.sha256()
        with tempfile.TemporaryDirectory(dir=root) as folder, source.open("rb") as stream:
            header(stream)
            stream.seek(0)
            temp = Path(folder) / "import"
            copy(stream, temp, size, 0, stop, lambda f: progress("Importing", f), digest)
            check(stop)
            temp.replace(target)
        # the original file's base name, never its folder (PLAN.md, "Provenance index")
        record(root, target.name, source="your-file", sha256=digest.hexdigest(), matched=False, original=source.name)
    return target


# ── the library: one lock per file, and where each model came from (PLAN.md, "Provenance index") ──
INDEX = "library.json"


class library_lock:
    """Held while a file in the library is written: a second download, import or removal of the same file gets Busy
    at once. The lock files are kept in .locks, hidden."""

    def __init__(self, root, name):
        folder = Path(root) / ".locks"
        folder.mkdir(mode=0o700, parents=True, exist_ok=True)
        self.path = folder / name
        self.name = name

    def __enter__(self):
        self.file = self.path.open("a")
        try:
            fcntl.flock(self.file, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            self.file.close()
            raise Busy("That model is being downloaded or changed already. Wait for it to finish.") from None
        return self

    def __exit__(self, *_):
        self.file.close()


def catalogue_entry(model_id):
    """The catalogue's entry for a model ID (a file name without .gguf), or None."""
    for entry in CATALOG:
        if entry["name"] == f"{model_id}.gguf":
            return entry
    return None


def abliterated(path):
    """Whether an installed model is one the catalogue lists as changed so that it seldom refuses."""
    return "abliterated_by" in (catalogue_entry(path.stem) or {})


def load_index(root):
    try:
        data = json.loads((Path(root) / INDEX).read_text())
        models = data.get("models") if isinstance(data, dict) else None
        return {k: v for k, v in models.items() if isinstance(v, dict)} if isinstance(models, dict) else {}
    except (OSError, ValueError):
        return {}


def _save_index(root, models):
    path = Path(root) / INDEX
    temp = path.with_name(INDEX + ".tmp")
    with temp.open("w") as stream:
        json.dump({"format": 1, "models": models}, stream, indent=2, ensure_ascii=False)
        stream.write("\n")
        stream.flush()
        os.fsync(stream.fileno())
    temp.replace(path)


def _change_index(root, change):
    with (Path(root) / ".library.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        models = load_index(root)
        change(models)
        _save_index(root, models)


def record(root, name, source, sha256, matched, original=None, added=None):
    entry = dict(source=source, sha256=sha256, matched=matched, added=added or datetime.date.today().isoformat())
    if original:
        entry["original"] = Path(original).name
    _change_index(root, lambda models: models.__setitem__(name, entry))


def forget(root, name):
    _change_index(root, lambda models: models.pop(name, None))


def provenance(root, path, index=None):
    """Where an installed file came from: the index's entry, or for a library from before the index, a file with a
    catalogue name and the catalogue's size is a verified download (downloads were checked before being renamed) and
    anything else is your own file, unchecked."""
    index = load_index(root) if index is None else index
    known = index.get(path.name)
    size = path.stat().st_size
    entry = catalogue_entry(path.stem)
    if known and known.get("source") in ("qwen", "your-file"):
        result = dict(source=known["source"], matched=bool(known.get("matched")), sha256=known.get("sha256") or "",
                      added=known.get("added") or "", original=known.get("original") or "")
        if result["source"] == "qwen" and (entry is None or size != entry["size"]):
            result["matched"] = False
        return result
    if entry is not None and size == entry["size"]:
        return dict(source="qwen", matched=True, sha256=entry["sha256"], added="", original="")
    return dict(source="your-file", matched=False, sha256="", added="", original="")


def check_again(root, path, stop, progress):
    """Hash an installed file again and keep the result in the index. A catalogue file matches when its digest is the
    publisher's; your own file has nothing to match, so the new digest is only recorded."""
    with library_lock(root, path.name):
        digest = hashlib.sha256()
        size = path.stat().st_size
        with path.open("rb") as stream:
            header(stream)
            stream.seek(0)
            while chunk := stream.read(BLOCK):
                check(stop)
                digest.update(chunk)
                progress("Checking SHA-256", stream.tell() / max(1, size))
        old = provenance(root, path)
        entry = catalogue_entry(path.stem)
        matched = old["source"] == "qwen" and entry is not None and digest.hexdigest() == entry["sha256"]
        record(root, path.name, source=old["source"], sha256=digest.hexdigest(), matched=matched,
               original=old["original"] or None, added=old["added"] or None)
        return matched


def remove(root, path):
    """Delete an installed model, or a download's partial file, and its line in the index."""
    with library_lock(root, path.name if path.suffix == ".gguf" else path.with_suffix(".gguf").name):
        path.unlink()
        if path.suffix == ".gguf":
            forget(root, path.name)


# ── keeping a model away from the network and the user's files (LOCAL-AI-PLAN.md step 2) ──
# llama-server runs inside bubblewrap: no network (not even loopback), no other process, no environment, and of the
# filesystem only the system's programs and libraries (read-only), the one model file (read-only) and a private
# folder for its socket. CRIMSON_MODELS_SANDBOX=off turns this off, for diagnosis and the protocol tests; discover
# then says so.
SANDBOX_MODEL = "/run/model/model.gguf"
SANDBOX_FOLDER = "/run/llama"
_isolation = None


def _system_binds():
    args = ["--ro-bind", "/usr", "/usr"]
    for name in ("bin", "sbin", "lib", "lib64", "lib32"):
        path = "/" + name
        if os.path.islink(path):
            args += ["--symlink", os.readlink(path), path]
        elif os.path.isdir(path):
            args += ["--ro-bind", path, path]
    for path in ("/etc/ld.so.cache", "/etc/ld.so.conf", "/etc/ld.so.conf.d"):
        args += ["--ro-bind-try", path, path]
    return args


def memory():
    """The computer's memory in bytes, 0 when the kernel doesn't say."""
    try:
        with open("/proc/meminfo") as stream:
            for line in stream:
                if line.startswith("MemTotal:"):
                    return int(line.split()[1]) * 1024
    except (OSError, ValueError, IndexError):
        pass
    return 0


def graphics_nodes():
    """The device files a graphics driver needs: the render nodes (never a screen's own), and NVIDIA's."""
    return sorted(glob.glob("/dev/dri/renderD*")) + sorted(p for p in glob.glob("/dev/nvidia*") if not os.path.isdir(p))


def _graphics_binds():
    """The graphics cards, for the sandbox: their device files and what the kernel says of each card, and nothing else
    of /sys, which also names the network cards and drives."""
    args = []
    for node in graphics_nodes():
        args += ["--dev-bind-try", node, node]
        if "/renderD" not in node:
            continue
        number = os.stat(node).st_rdev
        link = f"/sys/dev/char/{os.major(number)}:{os.minor(number)}"
        card = os.path.realpath(link + "/device")
        if card.startswith("/sys/devices/"):
            args += ["--ro-bind-try", card, card, "--symlink", os.path.realpath(link), link]
    return args + ["--ro-bind-try", "/etc/vulkan", "/etc/vulkan"]


def sandbox(binary, folder, model=None, graphics=False):
    """The command that runs binary in the sandbox, with folder as its working folder at SANDBOX_FOLDER and model,
    if given, at SANDBOX_MODEL. A program outside /usr has its own folder too, read-only. graphics: with the graphics
    cards too."""
    args = [shutil.which("bwrap"), "--unshare-all", "--die-with-parent", "--new-session", "--clearenv",
            "--setenv", "PATH", "/usr/bin", *_system_binds(), "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp",
            "--bind", str(folder), SANDBOX_FOLDER, "--chdir", SANDBOX_FOLDER]
    if model is not None:
        args += ["--ro-bind", str(Path(model).absolute()), SANDBOX_MODEL]
    if graphics:
        args += _graphics_binds()
    real = os.path.realpath(binary)
    if not real.startswith("/usr/"):
        args += ["--ro-bind", os.path.dirname(real), os.path.dirname(real)]
    return args + ["--", real]


def isolation():
    """"bubblewrap" when llama-server will run in the sandbox (bwrap is installed and a trial run in it worked),
    otherwise "none". Tried once per process; the trial runs `true`, never a model."""
    global _isolation
    if os.environ.get("CRIMSON_MODELS_SANDBOX") == "off":
        return "none"
    if _isolation is None:
        _isolation = "none"
        true = shutil.which("true")
        if shutil.which("bwrap") and true:
            with tempfile.TemporaryDirectory(prefix="models-", dir="/tmp") as folder:
                try:
                    trial = subprocess.run(sandbox(true, folder), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                           stderr=subprocess.DEVNULL, timeout=10)
                    if trial.returncode == 0:
                        _isolation = "bubblewrap"
                except (OSError, subprocess.TimeoutExpired):
                    pass
    return _isolation


def has_graphics(binary, env):
    """Whether llama-server finds a graphics card it can use, run as it will be for an answer. It needs a backend for
    one (Arch's ggml-vulkan) and the card's driver. CRIMSON_MODELS_GRAPHICS=off keeps to the processor."""
    if os.environ.get("CRIMSON_MODELS_GRAPHICS") == "off" or not graphics_nodes():
        return False
    with tempfile.TemporaryDirectory(prefix="models-", dir="/tmp") as folder:
        cmd = sandbox(binary, folder, graphics=True) if isolation() == "bubblewrap" else [binary]
        try:
            found = subprocess.run(cmd + ["--list-devices"], env=env, cwd=folder, stdin=subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=10)
        except (OSError, subprocess.TimeoutExpired):
            return False
    # "  Vulkan0: Radeon RX 7600 (8192 MiB, 7900 MiB free)"
    return found.returncode == 0 and re.search(rb"^\s+\w+\d+: .+\(\d+ MiB", found.stdout, re.M) is not None


class LoadFailed(ValueError):
    pass


class LocalConnection(http.client.HTTPConnection):
    def __init__(self, path):
        super().__init__("localhost", timeout=300)
        self.path = path

    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(self.timeout)
        self.sock.connect(self.path)


def generation_lock(root=None):
    """One answer at a time for this user, across Models and the helper. Raises Busy rather than waiting."""
    root = Path(root or ROOT)
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    lock = (root / ".generate.lock").open("a")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        lock.close()
        raise Busy("Another answer is being written. Wait for it to finish, or stop it.") from None
    return lock


def answer(model, prompt, stop, emit, status, threads=2, tokens=512, system=None, schema=None, context=4096,
           history=()):
    """Stream one answer. history: the messages before the prompt. schema: a JSON schema the answer must follow
    (llama.cpp's grammar keeps it to it).
    True when the answer reached tokens and was cut off there."""
    binary = shutil.which("llama-server")
    if not binary:
        raise ValueError("Install llama.cpp with llama-server to run a model.")
    with model.open("rb") as stream:
        header(stream)
    # Ignore inherited server options.
    env = {k: v for k, v in os.environ.items() if not k.startswith(("LLAMA_", "HF_"))}
    with generation_lock():
        for graphics in ((True, False) if has_graphics(binary, env) else (False,)):
            check(stop)
            try:
                return _answer(binary, env, model, prompt, stop, emit, status, threads, tokens, system, schema, context,
                               history, graphics)
            except LoadFailed:
                # a driver that fails, or a card with no room left: the processor can still answer
                if not graphics:
                    raise


def _answer(binary, env, model, prompt, stop, emit, status, threads, tokens, system, schema, context, history,
            graphics):
    # A private socket, never an open TCP port.
    with tempfile.TemporaryDirectory(prefix="models-", dir="/tmp") as folder:
        path = folder + "/local.sock"
        if isolation() == "bubblewrap":
            cmd = sandbox(binary, folder, model, graphics) + ["-m", SANDBOX_MODEL, "--host", SANDBOX_FOLDER + "/local.sock"]
        else:
            cmd = [binary, "-m", str(model.absolute()), "--host", path]
        cmd += ["--offline", "-t", str(threads), "-c", str(context), "-np", "1"]
        # with a graphics card, llama-server puts there what fits, leaving 1 GB free, and keeps the rest in memory
        if not graphics:
            cmd += ["-ngl", "0"]
        # llama.cpp keeps a second copy of a model's weights, arranged to be quicker; a large one has no room for it
        if model.stat().st_size * 2 > memory():
            cmd += ["--no-repack"]
        with subprocess.Popen(cmd, env=env, cwd=folder, stdin=subprocess.DEVNULL,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as proc:
            # Stop even when blocked waiting for the first token.
            finished = threading.Event()

            def watch():
                while not finished.wait(.1):
                    if stop.is_set():
                        proc.kill()
                        return

            threading.Thread(target=watch, daemon=True).start()
            client = LocalConnection(path)
            try:
                # a large model has to be read from the drive first: 180 seconds, or longer at 50 MB a second
                deadline = time.monotonic() + max(180, model.stat().st_size / 50e6)
                while True:
                    check(stop)
                    if proc.poll() is not None:
                        raise LoadFailed("Model failed to load. Check memory, GGUF compatibility and llama.cpp version.")
                    if time.monotonic() > deadline:
                        raise LoadFailed("Model loading timed out.")
                    try:
                        client.request("GET", "/health")
                        response = client.getresponse()
                        response.read()
                        if response.status == 200:
                            break
                    except (FileNotFoundError, ConnectionError):
                        pass
                    finally:
                        client.close()
                    stop.wait(.2)
                status("Generating locally…")
                messages = [{"role": "system", "content": system}] if system else []
                messages += [*history, {"role": "user", "content": prompt}]
                body = {"messages": messages,
                        "max_tokens": tokens, "stream": True,
                        "chat_template_kwargs": {"enable_thinking": False},
                        # held to a schema, some models think out of sight all the same, for a minute or more
                        "thinking_budget_tokens": 0}
                if schema is not None:
                    body["response_format"] = {"type": "json_object", "schema": schema}
                client.request("POST", "/v1/chat/completions", json.dumps(body),
                               {"Content-Type": "application/json"})
                with client.getresponse() as response:
                    if response.status != 200:
                        raise ValueError("Request failed. Try a shorter prompt or a compatible chat model.")
                    received = cut = False
                    for line in response:
                        check(stop)
                        if not line.startswith(b"data:"):
                            continue
                        data = line[5:].strip()
                        if data == b"[DONE]":
                            if not received:
                                raise ValueError("No answer returned. Try another model or a longer output limit.")
                            return cut
                        choice = json.loads(data)["choices"][0]
                        cut = cut or choice.get("finish_reason") == "length"
                        token = choice["delta"].get("content")
                        if token:
                            emit(token)
                            received = True
                    raise ValueError("Generation ended unexpectedly. The answer may be incomplete.")
            finally:
                finished.set()
                client.close()
                if proc.poll() is None:
                    proc.kill()
                proc.wait()
                check(stop)
