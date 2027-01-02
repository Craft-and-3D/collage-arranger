// The collage on the homepage, and copy buttons on commands. Loads nothing.
const LAYOUTS = {"columns": {"shape": 0.70707, "boxes": [[3.333, 2.357, 46.071, 13.131], [50.595, 2.357, 46.071, 33.562], [3.333, 16.33, 46.071, 19.697], [50.595, 36.76, 46.071, 12.586], [3.333, 36.869, 46.071, 26.263], [50.595, 50.188, 46.071, 16.781], [50.595, 67.81, 46.071, 29.833], [3.333, 63.973, 46.071, 13.131], [3.333, 77.946, 46.071, 19.697]]}, "rows": {"shape": 1.41429, "boxes": [[2.357, 3.333, 50.0, 30.317], [2.357, 34.841, 15.82, 30.317], [2.357, 66.349, 26.503, 30.317], [19.019, 34.841, 42.187, 30.317], [29.702, 66.349, 19.877, 30.317], [53.199, 3.333, 44.444, 30.317], [50.421, 66.349, 19.877, 30.317], [62.048, 34.841, 35.595, 30.317], [71.14, 66.349, 26.503, 30.317]]}, "shuffled": {"shape": 0.70707, "boxes": [[3.333, 44.8, 30.317, 20.801], [34.841, 18.703, 30.317, 41.346], [3.333, 66.442, 30.317, 31.201], [34.841, 2.357, 30.317, 15.505], [34.841, 60.891, 30.317, 36.752], [66.349, 41.931, 30.317, 29.049], [3.333, 2.357, 30.317, 41.601], [66.349, 71.822, 30.317, 25.821], [66.349, 2.357, 30.317, 38.732]]}};
const sheet = document.querySelector('.sheet');
function show(name) {
  const l = LAYOUTS[name];
  sheet.style.setProperty('--shape', l.shape);
  [...sheet.children].forEach((d, i) => ['left', 'top', 'width', 'height'].forEach((k, j) => { d.style[k] = l.boxes[i][j] + '%'; }));
  document.querySelectorAll('.tries button').forEach((b) => b.setAttribute('aria-pressed', b.dataset.show === name));
}
if (sheet) {
  document.querySelectorAll('.tries button').forEach((b) => b.addEventListener('click', () => show(b.dataset.show)));
  show('columns');
}
const live = Object.assign(document.createElement('p'), { className: 'sr-only' });
live.setAttribute('role', 'status');
document.body.append(live);
document.querySelectorAll('.cmd').forEach((c) => {
  const b = Object.assign(document.createElement('button'), { type: 'button', className: 'copy', textContent: 'Copy' });
  b.addEventListener('click', async () => {
    try { await navigator.clipboard.writeText(c.querySelector('pre').textContent.trim()); b.textContent = live.textContent = 'Copied'; }
    catch { b.textContent = live.textContent = 'Press ⌘C'; }
    setTimeout(() => { b.textContent = 'Copy'; live.textContent = ''; }, 2000);
  });
  c.append(b);
});

// Docs: mark the section being read in the contents list.
const tocLinks = [...document.querySelectorAll('.toc a[href^="#"]')];
if (tocLinks.length) {
  const targets = tocLinks.map((a) => document.getElementById(a.hash.slice(1))).filter(Boolean);
  const mark = () => {
    let current = targets[0];
    for (const t of targets) if (t.getBoundingClientRect().top < 120) current = t;
    if (innerHeight + scrollY >= document.documentElement.scrollHeight - 2) current = targets.at(-1);
    tocLinks.forEach((a) => {
      const on = a.hash === '#' + current.id;
      if (on && !a.classList.contains('active')) { const box = a.closest('.toc'); if (box.scrollHeight > box.clientHeight) box.scrollTop = a.offsetTop - box.clientHeight / 2; }
      a.classList.toggle('active', on);
      if (on) a.setAttribute('aria-current', 'true'); else a.removeAttribute('aria-current');
    });
  };
  addEventListener('scroll', mark, { passive: true });
  mark();
}

// Tabs (the home page's hero): click or arrow keys switch panels.
document.querySelectorAll('[data-tabs]').forEach((box) => {
  const tabs = [...box.querySelectorAll('[role="tab"]')];
  const select = (tab) => {
    tabs.forEach((t) => {
      const on = t === tab;
      t.setAttribute('aria-selected', on);
      t.tabIndex = on ? 0 : -1;
      const panel = document.getElementById(t.getAttribute('aria-controls'));
      panel.hidden = !on;
      panel.classList.remove('shown');
      if (on) { void panel.offsetWidth; panel.classList.add('shown'); }   // replay its entrance
    });
  };
  // A link to #mac or #web opens that tab.
  const fromHash = () => {
    const id = location.hash.slice(1);
    const tab = tabs.find((t) => t.getAttribute('aria-controls') === id);
    if (tab) select(tab);
  };
  addEventListener('hashchange', fromHash);
  fromHash();
  tabs.forEach((tab, i) => {
    tab.addEventListener('click', () => select(tab));
    tab.addEventListener('keydown', (e) => {
      const d = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
      if (!d) return;
      const next = tabs[(i + d + tabs.length) % tabs.length];
      select(next); next.focus(); e.preventDefault();
    });
  });
});

