#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
import fcntl
import json
from pathlib import Path
import os
import shutil
import threading

import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
from gi.repository import Gdk, Gio, GLib, Gtk, Pango

import engine


def theme():
    data = Path(__file__).resolve().parent / "theme"
    if not data.is_dir():
        data = data.parent.parent.parent / "crimson-gtk/data"
    settings = Path(GLib.get_user_config_dir()) / "redstaros/settings.json"
    try:
        prefs = json.loads(settings.read_text())
        if not isinstance(prefs, dict):
            prefs = {}
    except (OSError, ValueError):
        prefs = {}
    light = prefs.get("Theme") == "Light"
    color = Gdk.RGBA()
    if not color.parse(str(prefs.get("Accent", ""))):
        color.parse("#C8102E")
    contrast = "mix(@accent, #FFFFFF, 0.45)" if not light else "@accent"
    css = (data / ("light.css" if light else "dark.css")).read_text()
    css += f"""
    @define-color accent {color.to_string()};
    @define-color accent_soft alpha(@accent, 0.23);
    @define-color accent_text {contrast};
    @define-color brand #C8102E;
    @define-color danger #E81123;
    """
    css += """
    textview, textview text { background-color: transparent; color: @fg; }
    textview:focus-within { outline: 1px solid @accent; }
    progressbar > trough > progress { min-width: 2px; }
    """
    provider = Gtk.CssProvider()
    provider.load_from_string(css + (data / "base.css").read_text())
    Gtk.StyleContext.add_provider_for_display(Gdk.Display.get_default(), provider,
                                               Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)


def box(vertical=False, gap=10):
    return Gtk.Box(orientation=Gtk.Orientation.VERTICAL if vertical else Gtk.Orientation.HORIZONTAL,
                   spacing=gap)


def label(text, *styles):
    return Gtk.Label(label=text, xalign=0, wrap=True, css_classes=list(styles))


def button(title, fn, primary=False):
    b = Gtk.Button(label=title, valign=Gtk.Align.CENTER,
                   css_classes=["pill", "accent"] if primary else ["pill"])
    b.connect("clicked", lambda _: fn())
    return b


def size(n):
    return GLib.format_size(n)


def clear(container):
    while child := container.get_first_child():
        container.remove(child)


class Models(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Models", default_width=820, default_height=720)
        theme()
        self.root = engine.ROOT.absolute()
        self.root.mkdir(mode=0o700, parents=True, exist_ok=True)
        self.lock = (self.root / ".lock").open("a")
        fcntl.flock(self.lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        self.stop = None
        self.closing = False
        self.connect("close-request", self.close_request)
        content = box(True, 14)
        for side in ("top", "start", "end", "bottom"):
            getattr(content, "set_margin_" + side)(22)
        self.set_child(content)
        self.stack = Gtk.Stack(vexpand=True)
        self.tabs = Gtk.StackSwitcher(stack=self.stack)
        header = Gtk.HeaderBar()
        header.set_title_widget(self.tabs)
        self.set_titlebar(header)
        self.library = box(True, 14)
        self.chat = box(True)
        scroll = Gtk.ScrolledWindow(child=self.library, hscrollbar_policy=Gtk.PolicyType.NEVER)
        self.stack.add_titled(scroll, "library", "Models")
        self.stack.add_titled(self.chat, "chat", "Ask locally")
        content.append(self.stack)
        footer = box()
        self.message = label("Downloads start only when you choose a model.", "muted")
        self.message.set_hexpand(True)
        self.cancel = button("Stop", self.cancel_task)
        self.cancel.set_visible(False)
        footer.append(self.message)
        footer.append(self.cancel)
        self.progress = Gtk.ProgressBar(visible=False)
        content.append(self.progress)
        content.append(footer)
        self.setup_chat()
        self.refresh()

    def refresh(self, selected=None):
        clear(self.library)
        row = box()
        title = label("Model library", "h1")
        title.set_hexpand(True)
        row.append(title)
        row.append(button("Import GGUF…", self.choose))
        self.library.append(row)
        free = size(shutil.disk_usage(self.root).free)
        self.library.append(label(f"{free} free on this drive  ·  Files stay in your user account", "muted"))
        self.files = sorted(p for p in self.root.glob("*.gguf") if p.is_file() and not p.is_symlink())
        self.library.append(label("ON THIS COMPUTER", "kicker", "accent"))
        if not self.files:
            self.library.append(label("Download a model below or import a trusted local file."))
        for path in self.files:
            row = self.card(path.stem, size(path.stat().st_size))
            row.append(button("Remove…", lambda p=path: self.remove(p)))
            row.append(button("Use", lambda p=path: self.select(p), True))
        self.library.append(label("AVAILABLE FROM QWEN", "kicker", "accent"))
        self.library.append(label("Hosted on Hugging Face  ·  Apache 2.0  ·  SHA-256 checked after download", "muted"))
        descriptions = ("Smallest download", "Mid-size model", "Largest model")
        for entry, desc in zip(engine.CATALOG, descriptions):
            target = self.root / entry["name"]
            part = target.with_suffix(".part")
            name, quant = target.stem.rsplit("-", 1)
            info = f"{desc}  ·  {quant}  ·  {size(entry['size'])}"
            if part.exists():
                info += "  ·  " + size(part.stat().st_size) + " saved"
            row = self.card(name.replace("-", " "), info)
            row.set_tooltip_text(entry["url"] + "\nSHA-256 " + entry["sha256"])
            if target.exists():
                row.append(label("Installed", "muted"))
            else:
                if part.exists():
                    row.append(button("Discard…", lambda p=part: self.remove(p)))
                row.append(button("Resume" if part.exists() else "Download",
                                  lambda e=entry: self.start("Connecting…", engine.download, e)))
        self.library.append(label("Choose a smaller model if memory is limited. File size is not a RAM estimate.", "caption", "muted"))
        old = self.picker.get_selected_item()
        wanted = selected.stem if selected else old.get_string() if old else ""
        names = [p.stem for p in self.files]
        self.picker.set_model(Gtk.StringList.new(names))
        if wanted in names:
            self.picker.set_selected(names.index(wanted))
        runtime = bool(shutil.which("llama-server"))
        self.run_button.set_sensitive(bool(self.files) and runtime)
        self.hint.set_text("Install llama.cpp with llama-server to ask locally." if not runtime
                           else "Download or import a model first." if not self.files
                           else "One prompt at a time. No cloud fallback or saved history.")

    def card(self, title, details):
        row = box()
        row.add_css_class("card")
        text = box(True, 4)
        text.set_hexpand(True)
        name = label(title, "h2")
        name.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
        text.append(name)
        text.append(label(details, "muted"))
        row.append(text)
        self.library.append(row)
        return row

    def select(self, path):
        self.picker.set_selected(self.files.index(path))
        self.stack.set_visible_child_name("chat")
        self.prompt.grab_focus()

    def setup_chat(self):
        self.chat.append(label("Ask locally", "h1"))
        self.hint = label("", "muted")
        self.chat.append(self.hint)
        self.picker = Gtk.DropDown()
        self.picker.set_tooltip_text("Installed model")
        self.picker.set_enable_search(True)
        self.chat.append(self.picker)
        controls = box()
        self.threads = Gtk.SpinButton.new_with_range(1, min(16, os.cpu_count() or 1), 1)
        self.threads.set_value(2)
        self.tokens = Gtk.SpinButton.new_with_range(64, 2048, 64)
        self.tokens.set_value(512)
        for name, field in (("CPU threads", self.threads), ("Output tokens", self.tokens)):
            controls.append(label(name))
            field.set_tooltip_text(name)
            controls.append(field)
        self.chat.append(controls)
        self.prompt = Gtk.TextView(wrap_mode=Gtk.WrapMode.WORD_CHAR, accepts_tab=False)
        self.output = Gtk.TextView(editable=False, wrap_mode=Gtk.WrapMode.WORD_CHAR, accepts_tab=False)
        for title, view in (("Your prompt", self.prompt), ("AI response · Check important facts", self.output)):
            caption = label(title, "h2")
            caption.set_mnemonic_widget(view)
            self.chat.append(caption)
            self.chat.append(Gtk.ScrolledWindow(child=view, min_content_height=100,
                                                  vexpand=view == self.output, css_classes=["panel"]))
        actions = box()
        actions.append(button("Clear", self.reset))
        self.run_button = button("Generate", self.generate, True)
        actions.append(self.run_button)
        self.chat.append(actions)
        self.inputs = [self.picker, controls, actions]

    def reset(self):
        for view in (self.prompt, self.output):
            view.get_buffer().set_text("")

    def generate(self):
        buf = self.prompt.get_buffer()
        prompt = buf.get_text(*buf.get_bounds(), False).strip()
        if not prompt:
            self.message.set_text("Enter a prompt first.")
            return
        model = self.files[self.picker.get_selected()]
        self.output.get_buffer().set_text("")
        self.start("Loading model…", self.infer, (model, prompt, self.threads.get_value_as_int(),
                                                  self.tokens.get_value_as_int()))

    def infer(self, root, args, stop, progress):
        path, text, threads, tokens = args
        engine.answer(path, text, stop, lambda t: GLib.idle_add(self.append_token, t),
                      lambda s: progress(s, None), threads, tokens)

    def append_token(self, token):
        buf = self.output.get_buffer()
        buf.insert(buf.get_end_iter(), token)
        self.output.scroll_to_iter(buf.get_end_iter(), 0, False, 0, 0)

    def confirm(self, question, action, fn):
        dialog = Gtk.AlertDialog(message=question, buttons=["Cancel", action],
                                 cancel_button=0, default_button=0)
        def done(obj, result):
            if obj.choose_finish(result) == 1:
                fn()
        dialog.choose(self, None, done)

    def remove(self, path):
        def unlink():
            try:
                path.unlink()
                self.refresh()
                self.message.set_text("File removed from the library.")
            except OSError as error:
                self.message.set_text(str(error))
        self.confirm(f"Delete {path.name} from this library?", "Delete", unlink)

    def choose(self):
        def chosen(dialog, result):
            try:
                name = dialog.open_finish(result).get_path()
            except GLib.Error:
                return
            if name:
                self.confirm("Copy this file? Only import trusted models. Local imports have no verified publisher hash.",
                             "Import", lambda: self.start("Importing…", engine.import_file, Path(name)))
        filt = Gtk.FileFilter()
        filt.add_suffix("gguf")
        dialog = Gtk.FileDialog(title="Select a GGUF model")
        filters = Gio.ListStore.new(Gtk.FileFilter)
        filters.append(filt)
        dialog.set_filters(filters)
        dialog.set_default_filter(filt)
        dialog.open(self, None, chosen)

    def start(self, stage, fn, arg):
        if self.stop:
            return
        self.stop = threading.Event()
        self.prompt.set_editable(False)
        self.library.set_sensitive(False)
        for widget in self.inputs:
            widget.set_sensitive(False)
        self.tabs.set_sensitive(False)
        self.cancel.set_visible(True)
        self.cancel.set_label("Pause" if fn == engine.download else "Stop")
        self.message.set_text(stage)

        def worker():
            path = None
            try:
                path = fn(self.root, arg, self.stop,
                          lambda s, f: GLib.idle_add(self.update_progress, s, f))
                message = "Ready to use." if path else "Generation finished."
            except engine.Cancelled:
                message = "Download paused." if fn == engine.download else "Stopped."
            except Exception as error:
                message = str(error)[:220]
            GLib.idle_add(self.done, path, message)
        threading.Thread(target=worker).start()

    def update_progress(self, stage, fraction):
        self.message.set_text(stage if fraction is None else f"{stage}  {fraction:.0%}")
        if fraction is not None:
            self.progress.set_visible(True)
            self.progress.set_fraction(fraction)

    def done(self, path, message):
        self.stop = None
        if self.closing:
            self.destroy()
            return
        self.prompt.set_editable(True)
        self.library.set_sensitive(True)
        for widget in self.inputs:
            widget.set_sensitive(True)
        self.tabs.set_sensitive(True)
        self.cancel.set_visible(False)
        self.progress.set_visible(False)
        self.message.set_text(message)
        self.refresh(path)

    def cancel_task(self):
        if self.stop:
            self.stop.set()
            self.message.set_text("Stopping…")

    def close_request(self, *_):
        if self.stop:
            self.closing = True
            self.cancel_task()
            return True
        return False


def activate(app):
    window = app.get_active_window() or Models(app)
    window.present()


if __name__ == "__main__":
    GLib.set_prgname("org.crimsonbanner.Models")
    GLib.set_application_name("Models")
    application = Gtk.Application(application_id="org.crimsonbanner.Models")
    application.connect("activate", activate)
    raise SystemExit(application.run())
