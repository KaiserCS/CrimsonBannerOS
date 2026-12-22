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
  let filling = false;      // the focus is on a box because fill () put it there

  const say = (o) => JSON.stringify(o);

  // ── drawing ──

  function draw() {
    if (host && host.isConnected) return;
    if (!host) {
      host = document.createElement("div");
      const root = host.attachShadow({ mode: "closed" });
      const sheet = new CSSStyleSheet();
      sheet.replaceSync(`:host { all: initial; position: fixed; inset: 0; z-index: 2147483647; pointer-events: none; }
        .ring { position: fixed; box-sizing: border-box; border-radius: 8px; display: none; }
        .arrow { position: fixed; width: 34px; height: 34px; display: none; }`);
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
    (document.fullscreenElement && !/^(video|iframe)$/i.test(document.fullscreenElement.tagName) ? document.fullscreenElement
      : document.documentElement).append(host);
  }

  function place() {
    if (!ring) return;
    if (!at || !at.isConnected || pointing) { ring.style.display = "none"; return; }
    const r = at.getBoundingClientRect();
    if (r.width < 1 || r.height < 1) { ring.style.display = "none"; return; }
    Object.assign(ring.style, { display: "block", left: r.left - 6 + "px", top: r.top - 6 + "px", width: r.width + 12 + "px",
      height: r.height + 12 + "px", boxShadow: `0 0 0 2px #000, 0 0 0 6px #FFF, 0 0 0 10px ${accent}` });
  }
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
  function distance(from, to, way) {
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
    return (e.tagName === "INPUT" && TYPED.has((e.getAttribute("type") || "").toLowerCase())) || e.tagName === "TEXTAREA" || e.isContentEditable;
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
        const d = distance(here.r, c.r, way);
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

    // the stick's pointer, moved by this much
    point(dx, dy) {
      if (!pointing) {
        const r = at && at.isConnected ? at.getBoundingClientRect() : null;
        if (r && r.bottom > 0 && r.top < innerHeight) { px = r.left + r.width / 2; py = r.top + r.height / 2; }
        else if (!px) { px = innerWidth / 2; py = innerHeight / 2; }
        pointing = true;
      }
      px = Math.min(innerWidth - 4, Math.max(0, px + dx));
      py = Math.min(innerHeight - 4, Math.max(0, py + dy));
      draw();
      place();
      Object.assign(arrow.style, { display: "block", left: px - 3 + "px", top: py - 2 + "px" });
      const e = deepest(px, py);
      if (e) for (const kind of ["pointermove", "mousemove", "mouseover"])
        e.dispatchEvent(new (kind.startsWith("p") ? PointerEvent : MouseEvent)(kind, { bubbles: true, composed: true, clientX: px, clientY: py, view: window }));
    },

    press() {
      let e = pointing ? deepest(px, py) : at;
      if (!e || !e.isConnected) return couch.move("down");
      if (pointing) e = e.closest(PRESSABLE) || e;
      at = e;
      if (e.tagName === "LABEL" && e.control) e = e.control;
      if (typing(e)) {
        const secret = e.type === "password";
        return say({ kind: "text", text: secret ? "" : e.isContentEditable ? e.innerText : e.value, secret, name: name(e),
          many: e.tagName === "TEXTAREA" || e.isContentEditable });
      }
      if (e.tagName === "SELECT") return say({ kind: "select", name: name(e), at: e.selectedIndex, options: [...e.options].map((o) => o.label) });
      if (e.tagName === "IFRAME") return say({ kind: "frame", url: e.src });
      const r = e.getBoundingClientRect();
      const where = { bubbles: true, cancelable: true, composed: true, view: window, button: 0, detail: 1,
        clientX: pointing ? px : r.left + r.width / 2, clientY: pointing ? py : r.top + r.height / 2 };
      if (e.tagName === "VIDEO" && e.controls) { e.paused ? e.play() : e.pause(); return say({ kind: "pressed" }); }
      e.dispatchEvent(new PointerEvent("pointerdown", { ...where, buttons: 1, pointerId: 1, isPrimary: true }));
      e.dispatchEvent(new MouseEvent("mousedown", { ...where, buttons: 1 }));
      e.dispatchEvent(new PointerEvent("pointerup", { ...where, pointerId: 1, isPrimary: true }));
      e.dispatchEvent(new MouseEvent("mouseup", where));
      e.dispatchEvent(new MouseEvent("click", where));
      return say({ kind: "pressed" });
    },

    // what was typed, put where the ring is; `go` as Enter would
    fill(text, go) {
      const e = at;
      if (!e || !e.isConnected || !typing(e)) return;
      filling = true;
      e.focus({ preventScroll: true });
      filling = false;
      if (e.isContentEditable) e.textContent = text;
      else {
        // the element's own setter, which frameworks that watch the value see
        const proto = e.tagName === "TEXTAREA" ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
        Object.getOwnPropertyDescriptor(proto, "value").set.call(e, text);
      }
      e.dispatchEvent(new InputEvent("input", { bubbles: true, composed: true, data: text, inputType: "insertReplacementText" }));
      e.dispatchEvent(new Event("change", { bubbles: true }));
      if (!go || e.tagName === "TEXTAREA" || e.isContentEditable) return;
      const key = { key: "Enter", code: "Enter", keyCode: 13, which: 13, bubbles: true, cancelable: true, composed: true };
      const on = e.dispatchEvent(new KeyboardEvent("keydown", key));
      e.dispatchEvent(new KeyboardEvent("keyup", key));
      if (on && e.form) e.form.requestSubmit();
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
    // a film filling the screen: the arrows skip through it rather than hop round the page under it
    watching() {
      const m = couch.media();
      if (!m || m.tagName !== "VIDEO") return say({ watching: false });
      const r = m.getBoundingClientRect(), full = document.fullscreenElement;
      return say({ watching: !!(full && (full === m || within(full, m))) || (r.width >= innerWidth * 0.95 && r.height >= innerHeight * 0.9) });
    },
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

    // the page's own picture of itself, for its key on the wall
    picture() {
      let best = null, size = 0;
      for (const l of document.querySelectorAll('link[rel~="apple-touch-icon"], link[rel~="apple-touch-icon-precomposed"], link[rel~="icon"]')) {
        if (!/^https:/.test(l.href) || /\.(svg|ico)(\?|$)/i.test(l.href)) continue;
        const n = parseInt((l.getAttribute("sizes") || "").split("x")[0]) || (/apple/.test(l.rel) ? 180 : 32);
        if (n > size && n <= 512) { size = n; best = l.href; }
      }
      return say({ url: size >= 96 ? best : null });
    },
  };
  window.couch = couch;

  // a person typing on a real keyboard into a box they clicked: the window leaves the keys alone meanwhile
  const tell = (on) => window.webkit.messageHandlers.couch.postMessage(on);
  addEventListener("focusin", (e) => { const t = e.composedPath()[0]; tell(!filling && !!(t && t.tagName && typing(t))); }, true);
  addEventListener("focusout", () => tell(false), true);
})();
