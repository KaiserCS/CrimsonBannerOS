#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Opt-in local Kokoro voices. Only --install may contact the network."""
import asyncio
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from urllib.request import urlopen

ROOT = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "crimson-models/voice"
SPEAKERS = {"Echo": "am_echo", "Michael": "am_michael", "Heart": "af_heart"}
DEFAULT_VOICE = "Echo"
REQUIREMENTS = "voice-requirements.txt"
MODEL = "kokoro-v1.0.onnx"
VOICES = "voices-v1.0.bin"
BASE = "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/"
FILES = {
    MODEL: (325532387, "7d5df8ecf7d4b1878015a32686053fd0eebe2bc377234608764cc0ef3636a6c5"),
    VOICES: (28214398, "bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d"),
}


def fetch(name, size, digest):
    target = ROOT / name
    if target.is_file() and target.stat().st_size == size:
        with target.open("rb") as existing:
            if hashlib.file_digest(existing, "sha256").hexdigest() == digest:
                return
    print(f"Downloading {name} from GitHub…", flush=True)
    with tempfile.TemporaryDirectory(dir=ROOT) as folder:
        copy = Path(folder) / name
        check = hashlib.sha256()
        with urlopen(BASE + name, timeout=60) as stream, copy.open("wb") as out:
            while block := stream.read(1024 * 1024):
                if out.tell() + len(block) > size:
                    raise ValueError("Unexpected voice file size")
                check.update(block)
                out.write(block)
        if copy.stat().st_size != size or check.hexdigest() != digest:
            raise ValueError("Voice file failed verification")
        copy.replace(target)


def compatible(python, modules):
    # kokoro-onnx 0.6.1 excludes 3.14 and file_digest needs 3.11.
    probe = f"import sys, {modules}; sys.exit(not (3, 11) <= sys.version_info[:2] < (3, 14))"
    try:
        return subprocess.run([python, "-I", "-c", probe], stderr=subprocess.DEVNULL).returncode == 0
    except OSError:
        return False


def installer_python():
    for python in (sys.executable, "python3.13", "python3.12", "python3.11"):
        if compatible(python, "venv, ensurepip"):
            return python
    raise SystemExit("Kokoro needs Python 3.11–3.13 with venv and ensurepip. "
                     "Install Python 3.12 alongside your system Python, make sure python3.12 "
                     "is on PATH and run --install again.")


def requirements():
    """Every package Kokoro needs, pinned by version and SHA-256: beside this file, or where Models installs it."""
    here = Path(__file__).resolve()
    for path in (here.with_name(REQUIREMENTS), here.parents[1] / "lib/crimson-models" / REQUIREMENTS):
        if path.is_file():
            return path
    raise SystemExit(f"{REQUIREMENTS} is missing. Reinstall Models and retry.")


def run_step(step, command, **options):
    try:
        subprocess.run(command, check=True, **options)
    except subprocess.CalledProcessError:
        raise SystemExit(f"Kokoro {step} failed. Check the messages above and retry --install.") from None


def install():
    if os.geteuid() == 0:
        raise SystemExit("Run this as your desktop user, without sudo.")
    env = ROOT / "env"
    python = env / "bin/python"
    builder = None if compatible(python, "pip") else installer_python()
    ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
    print("Installing Kokoro in a private Python environment for Models.", flush=True)
    # venv can retain an old bin/python symlink. Build at the final path and
    # keep the previous environment until the new one has produced speech.
    with tempfile.TemporaryDirectory(dir=ROOT) as folder:
        previous = Path(folder) / "previous"
        if builder and env.exists():
            if not (env / "pyvenv.cfg").is_file():
                raise SystemExit(f"Cannot identify {env} as a Python environment. Move it aside and retry.")
            env.rename(previous)
        try:
            if builder:
                run_step("environment setup", [builder, "-I", "-m", "venv", env])
            run_step("package installation", [python, "-I", "-m", "pip", "install",
                                               "--only-binary=:all:", "--require-hashes", "-r", requirements()])
            for name, (size, digest) in FILES.items():
                fetch(name, size, digest)
            run_step("voice test", [python, "-I", __file__, "--synthesise"],
                     input=b"Hello.", stdout=subprocess.DEVNULL)
            (ROOT / "kokoro-ready").write_text("1\n")
        except BaseException:
            if builder and env.exists():
                env.rename(Path(folder) / "failed")
            if previous.exists():
                previous.rename(env)
            raise
    print("Echo, Michael and Heart are ready. Open Voice setup in Models to preview them.")


async def synthesise(text, speaker):
    # The session is CPU-only, with no downloader. Stream mono, signed 16-bit PCM.
    import onnxruntime as ort
    from kokoro_onnx import Kokoro

    options = ort.SessionOptions()
    options.intra_op_num_threads = 2
    session = ort.InferenceSession(str(ROOT / MODEL), options, providers=["CPUExecutionProvider"])
    engine = Kokoro.from_session(session, str(ROOT / VOICES))
    async for audio, rate in engine.create_stream(text, voice=speaker, lang="en-us", speed=0.94):
        if rate != 24000:
            raise ValueError("Unexpected sample rate")
        sys.stdout.buffer.write((audio.clip(-1, 1) * 32767).astype("<i2").tobytes())
        sys.stdout.buffer.flush()


if __name__ == "__main__":
    if sys.argv[1:] == ["--install"]:
        try:
            install()
        except (OSError, ValueError) as error:
            sys.exit(f"Kokoro installation failed: {error}")
    elif sys.argv[1:2] == ["--synthesise"] and len(sys.argv) in (2, 3):
        try:
            speaker = SPEAKERS[sys.argv[2] if len(sys.argv) == 3 else DEFAULT_VOICE]
            words = sys.stdin.buffer.read(32769)
            if not words.strip() or len(words) > 32768:
                raise ValueError()
            asyncio.run(synthesise(words.decode("utf-8").strip(), speaker))
        except Exception:
            # Never let a tokenizer or runtime diagnostic disclose a reply.
            sys.exit(1)
    else:
        sys.exit("Usage: crimson-models-voice --install")
