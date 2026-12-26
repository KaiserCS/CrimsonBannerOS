// SPDX-License-Identifier: GPL-3.0-or-later
// Sound and video in a signed site (src/sites.vala), and in Site Builder (apps/sitebuilder/src/canvas.vala). WebKit's player takes a file
// from the web, the disk or the page itself, never from a scheme of ours. So each one is brought into the page from the site's own file as
// it comes near the window, as a data: address. (A blob: one stood still now and then, and with a long film always.) This runs beside the
// page, which has no scripts, and touches nothing from anywhere else.
(() => {
  const seen = new WeakSet();
  const own = (url) => { try { const u = new URL(url); return u.protocol === location.protocol && u.host === location.host; } catch { return false; } };
  const written = (blob) => new Promise((good, bad) => {
    const f = new FileReader();
    f.onload = () => good(f.result);
    f.onerror = () => bad(f.error);
    f.readAsDataURL(blob);
  });
  const bring = async (m) => {
    // the files it names, the ones this computer can't play left out
    const from = m.hasAttribute('src') ? [m.src] : [...m.querySelectorAll('source')].filter((s) => !s.type || m.canPlayType(s.type)).map((s) => s.src);
    for (const url of from.filter(own)) {
      try {
        const r = await fetch(url);
        if (!r.ok) continue;
        const film = await written(await r.blob());
        // (it's all here already; told to wait, WebKit's keys would never say how long it is)
        m.preload = 'auto';
        // captions the page asks for show from the start: many who need them can't tell they're there
        m.addEventListener('loadedmetadata', () => { for (const t of m.querySelectorAll('track[default]')) t.track.mode = 'showing'; }, { once: true });
        m.src = film;
        return;
      } catch { /* the next one, or the player says it can't */ }
    }
  };
  const near = new IntersectionObserver((all) => {
    for (const one of all) if (one.isIntersecting) { near.unobserve(one.target); bring(one.target); }
  }, { rootMargin: '600px' });
  const look = () => { for (const m of document.querySelectorAll('video, audio')) if (!seen.has(m)) { seen.add(m); near.observe(m); } };
  look();
  new MutationObserver(look).observe(document.documentElement, { childList: true, subtree: true });
})();
