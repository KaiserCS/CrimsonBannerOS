(async () => {
  const [tab] = await browser.tabs.query({ active: true, currentWindow: true });
  const [{ result }] = await browser.scripting.executeScript({ target: { tabId: tab.id }, func: x => document.title + x, args: ['!'] });
  const reply = await browser.tabs.sendMessage(tab.id, { later: 'hello' }).catch(e => ({ heard: e.message }));
  const { installed } = await browser.storage.session.get('installed');
  document.getElementById('out').textContent = [result, reply.heard, installed].join(' · ');
  document.body.dataset.done = 'yes';
})().catch(e => { document.getElementById('out').textContent = e.message; document.body.dataset.done = 'no'; });
