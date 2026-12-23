const root = document.documentElement;
root.dataset.home = browser.runtime.getURL('');
if (self === top) {
  const port = browser.runtime.connect({ name: 'page' });
  port.onMessage.addListener(m => {
    if (m.heard) { root.dataset.port = m.heard + '|' + m.from; port.postMessage('cookies'); }
    else { root.dataset.cookies = JSON.stringify(m); port.postMessage('bye'); }
  });
  port.onDisconnect.addListener(() => { root.dataset.closed = 'yes'; });
  port.postMessage('hello');
  const f = document.createElement('iframe');
  f.src = browser.runtime.getURL('panel.html');
  document.body.append(f);
  addEventListener('message', e => { if (e.source === f.contentWindow) root.dataset.panel = e.data; });
}
