// SPDX-License-Identifier: GPL-3.0-or-later
// Web pages from the couch: a ring that goes from one thing to the next with the arrows, a pointer for the stick, and
// typing through the on-screen keyboard. It runs in a script world of its own in the page's main frame, so pages can't
// call it or see it; the window calls couch.* and reads the JSON it gives back. A frame from another site can't be
// reached into, so it's one thing, opened by itself when it's pressed.
(() => {
  "use strict";
  if (window.top !== window || window.couch) return;

  const PRESSABLE = 'a[href], button, input:not([type="hidden"]), select, textarea, summary, video, audio[controls], iframe, ' +
    '[contenteditable=""], [contenteditable="true"], [role="button"], [role="link"], [role="menuitem"], [role="tab"], [role="option"], ' +
    '[role="checkbox"], [role="radio"], [role="switch"], [role="slider"], [role="textbox"], [role="combobox"], ' +
    '[tabindex]:not([tabindex="-1"]), [onclick]';
  const TYPED = new Set(["", "text", "search", "email", "url", "tel", "password", "number", "date", "time", "month", "week", "datetime-local"]);
  let at = null;            // what the ring is round
  let accent = "#C8102E";
  let host = null, ring = null, arrow = null;
  let px = 0, py = 0, pointing = false;
  let resting = 0;
  let quiet = false;        // nothing was playing aloud before the last press
  let pressed = 0;          // when something was last pressed: a box the page then puts its focus in is to be typed in

  const say = (o) => JSON.stringify(o);

  // ── drawing ──

  // what fills the screen, when it can hold the cursor: a film by itself can't
  function top() {
    const f = document.fullscreenElement;
    return f && !/^(video|iframe)$/i.test(f.tagName) ? f : document.documentElement;
  }

  function draw() {
    if (host && host.parentNode === top()) return;
    if (!host) {
      host = document.createElement("div");
      const root = host.attachShadow({ mode: "closed" });
      const sheet = new CSSStyleSheet();
      sheet.replaceSync(`:host { all: initial; position: fixed; inset: 0; z-index: 2147483647; pointer-events: none; }
        .ring { position: fixed; box-sizing: border-box; border-radius: 8px; display: none; }
        .arrow { position: fixed; width: 46px; height: 46px; display: none; filter: drop-shadow(0 2px 3px rgba(0, 0, 0, 0.5)); }`);
      root.adoptedStyleSheets = [sheet];
      ring = document.createElement("div");
      ring.className = "ring";
      arrow = document.createElementNS("http://www.w3.org/2000/svg", "svg");
      arrow.setAttribute("class", "arrow");
      arrow.setAttribute("viewBox", "0 0 34 34");
      const shape = document.createElementNS("http://www.w3.org/2000/svg", "path");
      shape.setAttribute("d", "M3 2 L3 26 L9.5 20.5 L13.5 30 L18 28 L14 19 L22.5 18.5 Z");
      shape.setAttribute("fill", "#FFFFFF");
      shape.setAttribute("stroke", "#000000");
      shape.setAttribute("stroke-width", "2");
      shape.setAttribute("stroke-linejoin", "round");
      arrow.append(shape);
      root.append(ring, arrow);
    }
    top().append(host);
  }

  function place() {
    if (!ring) return;
    const e = pointing ? under() : at;
    if (!e || !e.isConnected) { ring.style.display = "none"; return; }
    const r = e.getBoundingClientRect();
    // (round what the cursor would press, but not round a whole page of it)
    if (r.width < 1 || r.height < 1 || (pointing && r.width * r.height > innerWidth * innerHeight * 0.4)) { ring.style.display = "none"; return; }
    Object.assign(ring.style, { display: "block", left: r.left - 6 + "px", top: r.top - 6 + "px", width: r.width + 12 + "px",
      height: r.height + 12 + "px", boxShadow: `0 0 0 2px #000, 0 0 0 6px #FFF, 0 0 0 10px ${accent}` });
  }
  function under() { const e = deepest(px, py); return e ? pressable(e) : null; }
  function pressable(e) {
    for (let n = e; n; n = n.parentNode || n.host) if (n.matches && n.matches(PRESSABLE)) return n;
    return null;
  }

  // the cursor, where it is now; over a film that fills the page it goes after a while, as a film's controls do
  function show() {
    draw();
    Object.assign(arrow.style, { display: "block", left: px - 4 + "px", top: py - 3 + "px" });
    clearTimeout(resting);
    resting = setTimeout(() => { if (couch.film()) { arrow.style.display = ring.style.display = "none"; } }, 3000);
  }
  function start() {
    if (pointing) return;
    const r = at && at.isConnected ? at.getBoundingClientRect() : null;
    if (r && r.bottom > 0 && r.top < innerHeight) { px = r.left + r.width / 2; py = r.top + r.height / 2; }
    else if (!px) { px = innerWidth / 2; py = innerHeight / 2; }
    pointing = true;
  }
  addEventListener("fullscreenchange", () => {
    if (ring && couch.film()) arrow.style.display = ring.style.display = "none";     // until it's moved
    else { if (pointing) show(); place(); }
  });
  // a real mouse has a cursor of its own: ours goes, and starts from there when the arrows are used again
  addEventListener("mousemove", (e) => {
    if (!e.isTrusted || !pointing || (e.movementX === 0 && e.movementY === 0)) return;
    px = e.clientX;
    py = e.clientY;
    if (arrow) arrow.style.display = ring.style.display = "none";
  }, { capture: true, passive: true });

  addEventListener("scroll", place, { capture: true, passive: true });
  addEventListener("resize", place, { passive: true });

  // ── finding ──

  function* everything(root) {
    for (const e of root.querySelectorAll("*")) {
      if (e.matches(PRESSABLE)) yield e;
      if (e.shadowRoot) yield* everything(e.shadowRoot);
    }
  }

  function box(e) {
    const r = e.getBoundingClientRect();
    if (r.width >= 4 && r.height >= 4) return r;
    // a link round a floated picture has no height of its own
    for (const c of e.children) { const k = c.getBoundingClientRect(); if (k.width >= 4 && k.height >= 4) return k; }
    return null;
  }

  function deepest(x, y) {
    let e = document.elementFromPoint(x, y);
    while (e && e.shadowRoot) { const d = e.shadowRoot.elementFromPoint(x, y); if (!d || d === e) break; e = d; }
    return e;
  }

  function within(outer, e) {
    for (let n = e; n; n = n.parentNode || n.host) if (n === outer) return true;
    return false;
  }

  // on screen, not disabled, and not under something else (a menu's shade, a cookie notice)
  function reachable(e) {
    if (e.disabled || e.closest("[inert]") || (e.getAttribute("aria-hidden") === "true" && e.tabIndex < 0)) return null;
    const r = box(e);
    if (!r || r.bottom <= 0 || r.right <= 0 || r.top >= innerHeight || r.left >= innerWidth) return null;
    if (!e.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return null;
    const l = Math.max(r.left, 0), t = Math.max(r.top, 0), w = Math.min(r.right, innerWidth) - l, h = Math.min(r.bottom, innerHeight) - t;
    for (const [fx, fy] of [[0.5, 0.5], [0.15, 0.3], [0.85, 0.7]]) {
      const hit = deepest(l + w * fx, t + h * fy);
      if (hit && (within(e, hit) || (e.labels && [...e.labels].some((k) => within(k, hit))))) return r;
    }
    return null;
  }

  function choices() {
    const found = [];
    for (const e of everything(document)) { const r = reachable(e); if (r) found.push({ e, r }); }
    // a link holding a button, or a card whose whole face is a link: the outer one gives way only to different things
    return found.filter(({ e, r }) => !found.some((o) => o.e !== e && within(o.e, e) && Math.abs(o.r.width - r.width) < 6 && Math.abs(o.r.height - r.height) < 6));
  }

  // how far a thing is from another in a direction; null when it isn't that way
  function distance(from, to, way, film) {
    let along, across, overlap;
    if (way === "left" || way === "right") {
      along = way === "right" ? to.left - from.right : from.left - to.right;
      if ((way === "right" ? to.left + to.right - from.left - from.right : from.left + from.right - to.left - to.right) <= 4) return null;
      overlap = Math.min(from.bottom, to.bottom) - Math.max(from.top, to.top);
      across = Math.abs((from.top + from.bottom - to.top - to.bottom) / 2);
      if (overlap <= 0 && across > Math.max(80, 2 * Math.max(from.height, to.height))) return null;    // another line altogether
    } else {
      along = way === "down" ? to.top - from.bottom : from.top - to.bottom;
      if ((way === "down" ? to.top + to.bottom - from.top - from.bottom : from.top + from.bottom - to.top - to.bottom) <= 4) return null;
      overlap = Math.min(from.right, to.right) - Math.max(from.left, to.left);
      across = Math.max(0, Math.max(from.left, to.left) - Math.min(from.right, to.right)) + 0.1 * Math.abs(from.left - to.left);
    }
    // a film's own buttons lie over it
    if (film && to.left >= from.left - 2 && to.right <= from.right + 2 && to.top >= from.top - 2 && to.bottom <= from.bottom + 2) along = 0;
    if (along < -Math.min(from.height, to.height) * 0.6) return null;
    return Math.max(0, along) + (overlap > 0 ? 0.3 : 2) * across;
  }

  const scroller = () => document.scrollingElement || document.documentElement;
  const calm = () => matchMedia("(prefers-reduced-motion: reduce)").matches;

  // the nearest thing round the ring that scrolls that way, or the page
  function scrollFrom(e, dx, dy) {
    for (let n = e; n && n !== document.documentElement; n = n.parentElement || (n.getRootNode() && n.getRootNode().host)) {
      if (n === document.body) break;
      const s = getComputedStyle(n);
      const room = dy ? (dy > 0 ? n.scrollHeight - n.clientHeight - n.scrollTop > 2 : n.scrollTop > 2)
        : (dx > 0 ? n.scrollWidth - n.clientWidth - n.scrollLeft > 2 : n.scrollLeft > 2);
      if (room && /auto|scroll/.test(dy ? s.overflowY : s.overflowX)) { n.scrollBy(dx, dy); return true; }
    }
    const p = scroller(), top = p.scrollTop, left = p.scrollLeft;
    p.scrollBy({ left: dx, top: dy, behavior: "instant" });
    return p.scrollTop !== top || p.scrollLeft !== left;
  }

  function settle(e) {
    at = e;
    pointing = false;
    draw();
    arrow.style.display = "none";
    const r = box(e) || e.getBoundingClientRect(), room = innerHeight * 0.18;
    if (r.height < innerHeight * 0.7) {
      const dy = r.top < room ? r.top - room : r.bottom > innerHeight - room ? r.bottom - innerHeight + room : 0;
      if (dy) scroller().scrollBy({ top: dy, behavior: calm() ? "instant" : "smooth" });
    }
    // pages open their menus and controls for what the pointer or the focus is on
    e.dispatchEvent(new MouseEvent("mouseover", { bubbles: true, composed: true, view: window }));
    if (!typing(e)) e.focus({ preventScroll: true });
    place();
    return say({ moved: true, name: name(e) });
  }

  function name(e) {
    return (e.getAttribute("aria-label") || e.getAttribute("title") || e.placeholder || e.innerText || e.alt || "").trim().replace(/\s+/g, " ").slice(0, 120);
  }
  function typing(e) {
    return (e.tagName === "INPUT" && TYPED.has((e.getAttribute("type") || "").toLowerCase()) && !e.readOnly) ||
      (e.tagName === "TEXTAREA" && !e.readOnly) || e.isContentEditable;
  }

  // how a page wants these written, as its own value is; other kinds of box say so themselves
  const HINTS = { date: "2026-12-31", time: "20:30", month: "2026-12", week: "2026-W52", "datetime-local": "2026-12-31T20:30" };

  // a box, for the on-screen keyboard: what's in it, and which keys suit it
  function asked(e) {
    at = e;
    pressed = 0;
    const type = (e.getAttribute("type") || "").toLowerCase(), mode = (e.getAttribute("inputmode") || "").toLowerCase();
    const secret = type === "password";
    const keys = /^(numeric|decimal|tel)$/.test(mode) || /^(number|tel|date|time|month)$/.test(type) ? "number"
      : type === "email" || mode === "email" ? "email" : type === "url" || mode === "url" ? "address" : "words";
    return say({ kind: "text", text: secret ? "" : e.isContentEditable ? e.innerText : e.value, secret, name: name(e), keys,
      hint: HINTS[type] || "", many: e.tagName === "TEXTAREA" || e.isContentEditable, lines: e.tagName === "TEXTAREA", next: !!following(e) });
  }
  // the next box of the same form, as a password after a name
  function following(e) {
    if (e.tagName !== "INPUT" || !e.form) return null;
    const all = [...e.form.elements];
    return all.slice(all.indexOf(e) + 1).find((n) => typing(n) && !n.disabled && box(n) && n.checkVisibility({ opacityProperty: true, visibilityProperty: true })) || null;
  }
  function focused() {
    let e = document.activeElement;
    while (e && e.shadowRoot && e.shadowRoot.activeElement) e = e.shadowRoot.activeElement;
    return e;
  }

  // the film being played with its sound on; the silent ones on front pages play by themselves
  function aloud() { const m = couch.media(); return m && m.tagName === "VIDEO" && !m.paused && !m.muted ? m : null; }

  // the film itself or what's spread over it, rather than one of its buttons
  function over(film, e) {
    const f = film.getBoundingClientRect(), r = e.getBoundingClientRect();
    const x = pointing ? px : (r.left + r.right) / 2, y = pointing ? py : (r.top + r.bottom) / 2;
    if (x < f.left || x > f.right || y < f.top || y > f.bottom || f.width < innerWidth * 0.25) return false;
    const k = pressable(e);
    if (!k || k === film) return r.width * r.height <= f.width * f.height * 1.5;
    const b = k.getBoundingClientRect(), size = b.width * b.height / (f.width * f.height);
    return size > 0.5 && size < 1.5;
  }

  // ── what the window calls ──

  const couch = {
    accent(colour) { accent = colour; place(); },

    move(way) {
      const all = choices();
      const here = at && at.isConnected ? all.find((c) => c.e === at) : null;
      if (!here || pointing) {
        // nothing chosen on screen: the first thing from the top that's in the page rather than its bars, or nearest the pointer
        if (!all.length) return say({ moved: false, scrolled: couch.page(way) });
        const near = (r) => pointing ? Math.hypot((r.left + r.right) / 2 - px, (r.top + r.bottom) / 2 - py) : r.top * 4 + r.left;
        return settle(all.reduce((a, b) => (near(b.r) < near(a.r) ? b : a)).e);
      }
      let best = null, least = Infinity;
      for (const c of all) {
        if (c.e === at || within(at, c.e)) continue;
        const d = distance(here.r, c.r, way, at.tagName === "VIDEO");
        if (d !== null && d < least) { least = d; best = c.e; }
      }
      // far off down the page: scroll there rather than leap over what's between
      if (best && !((way === "up" || way === "down") && least > innerHeight * 0.6)) return settle(best);
      if (couch.page(way)) { place(); return say({ moved: false, scrolled: true }); }
      return best ? settle(best) : say({ moved: false, scrolled: false });
    },

    page(way) {
      const dy = way === "down" ? innerHeight * 0.5 : way === "up" ? -innerHeight * 0.5 : 0;
      const dx = way === "right" ? innerWidth * 0.5 : way === "left" ? -innerWidth * 0.5 : 0;
      return scrollFrom(at, dx, dy);
    },

    scroll(dy) { scrollFrom(pointing ? deepest(px, py) : at, 0, dy); place(); },

    // the cursor there from the start, or the ring round what the arrows choose
    cursor(on) {
      if (on) { start(); show(); }
      else if (pointing) { pointing = false; if (arrow) arrow.style.display = "none"; }
      place();
    },

    // the cursor, moved by this many hundredths of a pixel; past the top or the foot it takes the page with it
    point(dx, dy) {
      start();
      const x = px + dx / 100, y = py + dy / 100;
      px = Math.min(innerWidth - 4, Math.max(0, x));
      py = Math.min(innerHeight - 4, Math.max(0, y));
      if (y !== py || x !== px) scrollFrom(deepest(px, py), Math.round(x - px), Math.round(y - py));
      show();
      place();
      const e = deepest(px, py);
      if (e) for (const kind of ["pointermove", "mousemove", "mouseover"])
        e.dispatchEvent(new (kind.startsWith("p") ? PointerEvent : MouseEvent)(kind, { bubbles: true, composed: true, clientX: px, clientY: py, view: window }));
    },

    press() {
      let e = pointing ? deepest(px, py) : at;
      if (!e || !e.isConnected) return couch.move("down");
      if (pointing) e = pressable(e) || e;
      at = e;
      const playing = aloud();
      quiet = !playing;
      if (playing && !couch.film() && over(playing, e)) { couch.fillScreen(true); return say({ kind: "filled" }); }
      if (e.tagName === "LABEL" && e.control) e = e.control;
      if (typing(e)) return asked(e);
      if (e.tagName === "SELECT") return say({ kind: "select", name: name(e), at: e.selectedIndex, options: [...e.options].map((o) => o.label) });
      if (e.tagName === "IFRAME") return say({ kind: "frame", url: e.src });
      const r = e.getBoundingClientRect();
      const where = { bubbles: true, cancelable: true, composed: true, view: window, button: 0, detail: 1,
        clientX: pointing ? px : r.left + r.width / 2, clientY: pointing ? py : r.top + r.height / 2 };
      if (e.tagName === "VIDEO" && e.controls) { e.paused ? e.play() : e.pause(); return say({ kind: "pressed" }); }
      pressed = performance.now();
      e.dispatchEvent(new PointerEvent("pointerdown", { ...where, buttons: 1, pointerId: 1, isPrimary: true }));
      e.dispatchEvent(new MouseEvent("mousedown", { ...where, buttons: 1 }));
      e.dispatchEvent(new PointerEvent("pointerup", { ...where, pointerId: 1, isPrimary: true }));
      e.dispatchEvent(new MouseEvent("mouseup", where));
      e.dispatchEvent(new MouseEvent("click", where));
      return say({ kind: "pressed" });
    },

    // the box to type in: the one the focus is in, or the one just clicked
    box(focus) {
      const e = focus ? focused() : at;
      return e && e.isConnected && typing(e) ? asked(e) : say({ kind: "none" });
    },
    // and the one after it
    after() { const e = at && following(at); return e ? asked(e) : say({ kind: "none" }); },

    // what was typed, put in that box; `go` as Enter would
    fill(text, go) {
      const e = at;
      if (!e || !e.isConnected || !typing(e)) return say({ taken: false });
      pressed = 0;
      e.focus({ preventScroll: true });
      if (e.isContentEditable) e.textContent = text;
      else {
        // the element's own setter, which frameworks that watch the value see
        const proto = e.tagName === "TEXTAREA" ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
        Object.getOwnPropertyDescriptor(proto, "value").set.call(e, text);
      }
      e.dispatchEvent(new InputEvent("input", { bubbles: true, composed: true, data: text, inputType: "insertReplacementText" }));
      e.dispatchEvent(new Event("change", { bubbles: true }));
      // (a box for numbers or dates empties itself of anything else)
      const taken = text === "" || e.isContentEditable || e.value !== "" || !/^(number|date|time|month|week|datetime-local)$/.test(e.type);
      if (!go || !taken || e.tagName === "TEXTAREA" || e.isContentEditable) return say({ taken });
      const key = { key: "Enter", code: "Enter", keyCode: 13, which: 13, bubbles: true, cancelable: true, composed: true };
      const on = e.dispatchEvent(new KeyboardEvent("keydown", key));
      e.dispatchEvent(new KeyboardEvent("keyup", key));
      if (on && e.form) e.form.requestSubmit();
      return say({ taken });
    },

    choose(i) {
      const e = at;
      if (!e || e.tagName !== "SELECT") return;
      e.selectedIndex = i;
      e.dispatchEvent(new Event("input", { bubbles: true }));
      e.dispatchEvent(new Event("change", { bubbles: true }));
    },

    // the film or song on the page: the one playing, else the largest
    media() {
      const all = [];
      (function look(root) {
        for (const e of root.querySelectorAll("*")) { if (e.tagName === "VIDEO" || e.tagName === "AUDIO") all.push(e); if (e.shadowRoot) look(e.shadowRoot); }
      })(document);
      const size = (e) => { const r = e.getBoundingClientRect(); return r.width * r.height; };
      return all.find((e) => !e.paused && !e.muted) || all.find((e) => !e.paused) || all.sort((a, b) => size(b) - size(a))[0] || null;
    },
    playPause() { const m = couch.media(); if (!m) return say({ playing: null }); m.paused ? m.play() : m.pause(); return say({ playing: !m.paused }); },
    // a press that began a film has it fill the screen, as there's no reaching for its small button from a couch; its
    // player goes with it when that's no larger than the film, for its subtitles
    fillScreen(asked) {
      const m = asked ? couch.media() : quiet ? aloud() : null;
      if (!m || m.tagName !== "VIDEO" || document.fullscreenElement) return say({ filled: false });
      const r = m.getBoundingClientRect();
      if (!asked && (r.width < innerWidth * 0.25 || r.height < 120)) return say({ filled: false });
      let whole = m;
      for (let n = m.parentElement; n && n !== document.body; n = n.parentElement) {
        const o = n.getBoundingClientRect();
        if (Math.abs(o.width - r.width) > 8 || Math.abs(o.height - r.height) > 8) break;
        whole = n;
      }
      quiet = false;
      const go = whole.requestFullscreen ? whole.requestFullscreen() : null;
      if (go) go.catch(() => {});
      return say({ filled: true });
    },
    // a film filling the screen: the arrows skip through it rather than hop round the page under it
    film() {
      const m = couch.media();
      if (!m || m.tagName !== "VIDEO") return false;
      const r = m.getBoundingClientRect(), full = document.fullscreenElement;
      return !!(full && (full === m || within(full, m))) || (r.width >= innerWidth * 0.95 && r.height >= innerHeight * 0.9);
    },
    // (waiting: there's a film that could)
    watching() { const m = couch.media(), full = couch.film(); return say({ watching: full, waiting: !!m && m.tagName === "VIDEO" && !full }); },
    // the screen is wanted for something else: films stop, and sound alone goes on unless it's to be quiet too
    hush(all) {
      (function look(root) {
        for (const e of root.querySelectorAll("*")) {
          if (!e.paused && (e.tagName === "VIDEO" || (all && e.tagName === "AUDIO"))) e.pause();
          if (e.shadowRoot) look(e.shadowRoot);
        }
      })(document);
    },
    skip(seconds) { const m = couch.media(); if (m) m.currentTime = Math.max(0, m.currentTime + seconds); },

    // the page's own pictures of itself, for its key on the wall, the best first
    pictures() {
      const found = [];
      for (const l of document.querySelectorAll('link[rel~="apple-touch-icon"], link[rel~="apple-touch-icon-precomposed"], link[rel~="icon"]')) {
        if (!/^https:/.test(l.href)) continue;
        const n = l.sizes.contains("any") ? 512 : parseInt((l.getAttribute("sizes") || "").split("x")[0]) || (/apple/.test(l.rel) ? 180 : 32);
        found.push([n >= 144 ? 10000 - n : n, l.href]);
      }
      return say({ urls: found.sort((a, b) => b[0] - a[0]).slice(0, 4).map((f) => f[1]) });
    },
  };
  window.couch = couch;

  // whether the focus is in a box, for a real keyboard's letters; and "type" when one is to be typed in now: a mouse
  // clicked it, or a press elsewhere (a magnifying glass, say) had the page put its focus there
  const tell = (what) => window.webkit.messageHandlers.couch.postMessage(what);
  const type = (e) => { at = e; pressed = 0; tell("type"); };
  addEventListener("focusin", (e) => {
    const t = e.composedPath()[0], on = !!(t && t.tagName && typing(t));
    tell(on);
    if (on && pressed && performance.now() - pressed < 800) type(t);
  }, true);
  addEventListener("click", (e) => {
    if (!e.isTrusted) return;
    const t = e.composedPath()[0], b = t && t.tagName ? pressable(t) : null;
    // (a date's own calendar opens under a mouse)
    if (b && typing(b)) { if (!HINTS[b.type]) type(b); } else pressed = performance.now();
  }, true);
  addEventListener("focusout", () => tell(false), true);
  tell("ready");
  if (focused() && typing(focused())) tell(true);      // the page put it there before this was listening
})();
