/* Shell, hash router, global event delegation, swipe between kind tabs. */
window.L = window.L || {};

const NAV = [
  ['library', 'Library', 'library'], ['browse', 'Browse', 'browse'], ['history', 'History', 'history'],
  ['extensions', 'Ekstensi', 'ext'], ['settings', 'Setting', 'settings'],
];
const navOf = (name) => ({ downloads: 'library', source: 'browse', search: 'browse', detail: 'browse' }[name] || name);

const shell = (name, args) => {
  const cur = navOf(name);
  const kind = name === 'library' ? args[0] || 'anime' : null;
  const side = NAV.map(([id, label, ic]) => `<a class="side-link ${cur === id ? 'active' : ''}" href="#/${id}">${L.icon(ic)}<span>${label}</span></a>
    ${id === 'library' ? `<div class="side-sub">${L.KINDS.map((k) => `<a href="#/library/${k.id}" class="${kind === k.id ? 'active' : ''}">${k.label}</a>`).join('')}</div>` : ''}`).join('');
  const bottom = NAV.map(([id, label, ic]) => `<a class="${cur === id ? 'active' : ''}" href="#/${id}" aria-label="${label}"><span class="pill">${L.icon(ic)}</span>${label}</a>`).join('');
  return `<nav class="sidebar" aria-label="Navigasi utama"><div class="brand">${L.logo(34)}<span>Lumen</span></div>${side}</nav>
    <main class="main" id="view"></main>
    <nav class="bottom-nav" aria-label="Navigasi utama">${bottom}</nav>`;
};

L.render = () => {
  const [name = 'library', ...args] = (location.hash.replace(/^#\/?/, '') || 'library').split('/');
  const view = L.views[name] || L.views.library;
  const app = document.getElementById('app');
  const fullscreen = name === 'watch' && L.item(args[0])?.kind !== 'video';
  app.classList.toggle('is-fullscreen', fullscreen);
  app.innerHTML = shell(name, args);
  const root = document.getElementById('view');
  root.innerHTML = view(args);
  view.bind?.(root, args);
  document.title = `Lumen · ${name[0].toUpperCase()}${name.slice(1)}`;
};

window.addEventListener('hashchange', () => { L.render(); window.scrollTo(0, 0); });

document.addEventListener('click', (e) => {
  const go = e.target.closest('[data-go]');
  if (go && !e.defaultPrevented) { e.preventDefault(); location.hash = `#/${go.dataset.go}`; return; }
  if (e.target.closest('[data-back]')) { history.length > 1 ? history.back() : (location.hash = '#/library'); }
});

document.addEventListener('submit', (e) => {
  const f = e.target.closest('[data-search]');
  if (!f) return;
  e.preventDefault();
  location.hash = `#/search/${f.dataset.search}/${encodeURIComponent(f.q.value.trim())}`;
});

/* Horizontal swipe on content switches Anime / Film / Video tabs (mobile). */
let touch = null;
document.addEventListener('touchstart', (e) => { touch = { x: e.touches[0].clientX, y: e.touches[0].clientY }; }, { passive: true });
document.addEventListener('touchend', (e) => {
  if (!touch) return;
  const dx = e.changedTouches[0].clientX - touch.x, dy = e.changedTouches[0].clientY - touch.y;
  touch = null;
  if (Math.abs(dx) < 70 || Math.abs(dy) > 50 || e.target.closest('.row, .rail, .chips, .player, input')) return;
  const tabs = document.querySelector('[data-swipe]');
  if (!tabs) return;
  const btns = [...tabs.querySelectorAll('button')];
  const idx = btns.findIndex((b) => b.getAttribute('aria-selected') === 'true');
  btns[idx + (dx < 0 ? 1 : -1)]?.click();
}, { passive: true });

document.documentElement.dataset.theme = L.state.theme;
L.render();
