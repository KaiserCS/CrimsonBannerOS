# SPDX-License-Identifier: GPL-3.0-or-later
"""User-owned GGUF storage and a single, offline llama.cpp request."""
import fcntl
import hashlib
import http.client
import json
import os
from pathlib import Path
import shutil
import socket
import struct
import subprocess
import tempfile
import time
import threading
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


def copy(source, dest, size, offset, stop, progress):
    with dest.open("ab" if offset else "wb") as output:
        while offset < size:
            check(stop)
            chunk = source.read(min(BLOCK, size - offset))
            if not chunk:
                raise ValueError("Transfer interrupted. Retry to continue the download.")
            check(stop)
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
    if target.exists():
        raise FileExistsError("That name is already in your library.")
    with tempfile.TemporaryDirectory(dir=root) as folder, source.open("rb") as stream:
        header(stream)
        stream.seek(0)
        temp = Path(folder) / "import"
        copy(stream, temp, size, 0, stop, lambda f: progress("Importing", f))
        check(stop)
        temp.replace(target)
    return target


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


def answer(model, prompt, stop, emit, status, threads=2, tokens=512, system=None):
    binary = shutil.which("llama-server")
    if not binary:
        raise ValueError("Install llama.cpp with llama-server to run a model.")
    with model.open("rb") as stream:
        header(stream)
    with generation_lock():
        _answer(binary, model, prompt, stop, emit, status, threads, tokens, system)


def _answer(binary, model, prompt, stop, emit, status, threads, tokens, system):
    # A private socket, never an open TCP port. Ignore inherited server options.
    env = {k: v for k, v in os.environ.items() if not k.startswith(("LLAMA_", "HF_"))}
    with tempfile.TemporaryDirectory(prefix="models-", dir="/tmp") as folder:
        path = folder + "/local.sock"
        cmd = [binary, "-m", str(model.absolute()), "--host", path, "--offline",
               "-t", str(threads), "-c", "4096", "-np", "1", "-ngl", "0"]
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
                deadline = time.monotonic() + 180
                while True:
                    check(stop)
                    if proc.poll() is not None:
                        raise ValueError("Model failed to load. Check memory, GGUF compatibility and llama.cpp version.")
                    if time.monotonic() > deadline:
                        raise ValueError("Model loading timed out.")
                    try:
                        client.request("GET", "/health")
                        response = client.getresponse()
                        response.read()
                        if response.status == 200:
                            break
                    except (FileNotFoundError, ConnectionRefusedError, http.client.RemoteDisconnected):
                        pass
                    finally:
                        client.close()
                    stop.wait(.2)
                status("Generating locally…")
                messages = [{"role": "system", "content": system}] if system else []
                messages.append({"role": "user", "content": prompt})
                body = {"messages": messages,
                        "max_tokens": tokens, "stream": True,
                        "chat_template_kwargs": {"enable_thinking": False}}
                client.request("POST", "/v1/chat/completions", json.dumps(body),
                               {"Content-Type": "application/json"})
                with client.getresponse() as response:
                    if response.status != 200:
                        raise ValueError("Request failed. Try a shorter prompt or a compatible chat model.")
                    received = False
                    for line in response:
                        check(stop)
                        if not line.startswith(b"data:"):
                            continue
                        data = line[5:].strip()
                        if data == b"[DONE]":
                            if not received:
                                raise ValueError("No answer returned. Try another model or a longer output limit.")
                            return
                        token = json.loads(data)["choices"][0]["delta"].get("content")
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
