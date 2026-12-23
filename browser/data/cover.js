// SPDX-License-Identifier: GPL-3.0-or-later
// What a page says of itself in its head, for its cover on the home page (covers.vala). Runs in a world of its own.
(() => {
  'use strict';
  const meta = (...names) => {
    for (const n of names) {
      const e = document.querySelector(`meta[property="${n}" i], meta[name="${n}" i]`), v = e && (e.getAttribute('content') || '').replace(/\s+/g, ' ').trim();
      if (v) return v;
    }
    return '';
  };
  const web = u => { try { const a = new URL(u, document.baseURI); return u && /^https?:$/.test(a.protocol) && a.href.length < 2000 ? a.href : ''; } catch (e) { return ''; } };
  // the colour as #rrggbb, however it's written: the one for the light or the dark that the page is in
  const colour = () => {
    const fits = [...document.querySelectorAll('meta[name="theme-color" i]')].find(m => !m.media || matchMedia(m.media).matches);
    const said = fits && fits.content || meta('msapplication-TileColor');
    if (!said || !CSS.supports('color', said)) return '';
    const pen = document.createElement('canvas').getContext('2d');
    pen.fillStyle = said;
    return /^#[0-9a-f]{6}$/.test(pen.fillStyle) ? pen.fillStyle : '';
  };
  const size = l => l.type === 'image/svg+xml' ? 512 : Math.max(0, ...[...l.sizes].map(s => parseInt(s) || 0));
  const icons = [...document.querySelectorAll('link[rel~="apple-touch-icon" i], link[rel="apple-touch-icon-precomposed" i], link[rel~="icon" i]')]
    .map(l => [web(l.getAttribute('href')), size(l) || (/apple/i.test(l.rel) ? 180 : 16)]).filter(i => i[0] && i[1] >= 48).sort((a, b) => Math.abs(a[1] - 180) - Math.abs(b[1] - 180));
  return JSON.stringify({
    site: meta('og:site_name', 'application-name', 'apple-mobile-web-app-title').slice(0, 60),
    about: meta('og:description', 'description', 'twitter:description').slice(0, 200),
    colour: colour(),
    icon: icons.length ? icons[0][0] : '',
    picture: web(meta('og:image:secure_url', 'og:image', 'og:image:url', 'twitter:image', 'twitter:image:src')),
  });
})()
