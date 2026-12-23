// what it finds out goes on the page, where the self-test reads it
window.secret = 'kept from the page';
const root = document.documentElement;
root.dataset.shared = shared;
root.dataset.house = browser.runtime.getURL('');
browser.storage.onChanged.addListener((c, area) => { if (c.color) root.dataset.changed = area + ':' + c.color.newValue; });
browser.runtime.onMessage.addListener((m, sender, answer) => {
  if (m.later) { setTimeout(() => answer({ heard: m.later, from: sender.id }), 50); return true; }
});
browser.runtime.sendMessage({ visit: location.pathname }).then(r => {
  root.dataset.count = r.count;
  root.dataset.sender = r.sender;
  root.dataset.words = browser.i18n.getMessage('count', [location.pathname, String(r.count)]);
});
chrome.runtime.sendMessage({ fail: true }, r => { root.dataset.failed = String(r) + ':' + chrome.runtime.lastError.message; });
addEventListener('again', () => browser.runtime.sendMessage({ visit: '/again' }).then(r => { root.dataset.again = r.count; }, e => { root.dataset.again = e.message; }));
