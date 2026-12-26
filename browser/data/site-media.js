// SPDX-License-Identifier: GPL-3.0-or-later
// Sound and video in a signed site (src/sites.vala), and in Site Builder (apps/sitebuilder/src/canvas.vala). WebKit's player takes a file
// from the web, the disk or the page itself, never from a scheme of ours. So each one gets another address as it comes near the window,
// where the program hands it out piece by piece (src/media-door.vala). Should that not play, a short one is put in the page itself. This
// runs beside the page, which has no scripts, and touches nothing from anywhere else.
(() => {
  const seen = new WeakSet();
  const own = (url) => { try { const u = new URL(url); return u.protocol === location.protocol && u.host === location.host; } catch { return false; } };
  const written = (blob) => new Promise((good, bad) => {
    const f = new FileReader();
    f.onload = () => good(f.result);
    f.onerror = () => bad(f.error);
    f.readAsDataURL(blob);
  });
  // (a blob: address would do for these too, but its films stood still now and then)
  const SHORT = 64 << 20;
  const inside = async (url) => {
    const r = await fetch(url, { headers: { Range: 'bytes=0-' + (SHORT - 1) } });
    const all = await r.blob();
    if (!r.ok || all.size >= SHORT) throw new Error('it is too long');
    return written(all);
  };
  let door;
  const outside = async (url) => {
    door ??= fetch('/.player').then((r) => r.ok ? r.text() : '');
    const at = await door;
    if (!at) throw new Error('there is no door');
    const u = new URL(url);
    return at + u.host + u.pathname;
  };
  const plays = (m, to) => new Promise((good, bad) => {
    // (it's on this computer; told to wait, WebKit's keys would never say how long it is)
    m.preload = 'auto';
    m.addEventListener('loadedmetadata', good, { once: true });
    m.addEventListener('error', () => { if (m.src === to) bad(m.error); }, { once: true });
    m.src = to;
  });
  const bring = async (m) => {
    // the files it names, the ones this computer can't play left out
    const from = m.hasAttribute('src') ? [m.src] : [...m.querySelectorAll('source')].filter((s) => !s.type || m.canPlayType(s.type)).map((s) => s.src);
    for (const url of from.filter(own)) {
      for (const way of [outside, inside]) {
        try {
          await plays(m, await way(url));
          // captions the page asks for show from the start: many who need them can't tell they're there
          for (const t of m.querySelectorAll('track[default]')) t.track.mode = 'showing';
          return;
        } catch { /* the other way, the next one, or the player says it can't */ }
      }
    }
  };
  const near = new IntersectionObserver((all) => {
    for (const one of all) if (one.isIntersecting) { near.unobserve(one.target); bring(one.target); }
  }, { rootMargin: '600px' });
  const look = () => { for (const m of document.querySelectorAll('video, audio')) if (!seen.has(m)) { seen.add(m); near.observe(m); } };
  look();
  new MutationObserver(look).observe(document.documentElement, { childList: true, subtree: true });
})();
