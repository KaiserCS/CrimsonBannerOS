const colour = d => getComputedStyle(d.querySelector('p')).color, root = top.document.documentElement;
if (self === top) {
  const f = document.createElement('iframe');
  f.src = '/page';
  document.body.append(f);
} else {
  document.querySelector('p').style.setProperty('color', 'red', 'important');
  browser.runtime.sendMessage('p { color: rgb(7, 8, 9) !important }').then(id => setTimeout(() => {
    root.dataset.framed = [id > 0, colour(document), colour(top.document) === colour(document)].join('|');
  }, 200));
}
