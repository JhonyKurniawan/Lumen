/* Extensions manager and Settings. */
window.L = window.L || {};
L.views = L.views || {};

L.views.extensions = ([tab = 'installed']) => {
  const list = L.sources.filter((s) => (tab === 'installed' ? s.installed : !s.installed));
  const kindLabel = (k) => L.KINDS.find((x) => x.id === k).label;
  return `<header class="topbar"><h1 class="grow">Ekstensi</h1></header>
  <div class="tabs">${[['installed', 'Terpasang'], ['available', 'Tersedia']].map(([t, l]) => `<button aria-selected="${t === tab}" data-go="extensions/${t}">${l}</button>`).join('')}</div>
  ${tab === 'available' ? `<section class="section"><h3 style="margin-bottom:8px">Repo ekstensi</h3>
    <div class="search">${L.icon('repo')}<input value="https://github.com/kamu/lumen-extensions/index.json" aria-label="URL repo"><button class="link">Tambah</button></div></section>` : ''}
  <section class="section">${L.KINDS.map((k) => {
    const g = list.filter((s) => s.kind === k.id);
    return g.length ? `<h3 class="muted" style="margin:18px 0 8px">${k.label}</h3><div class="panel">${g.map((s) => `
      <div class="setting">${L.srcMark(s)}<span class="grow"><b>${s.name}</b><span class="muted sm">${kindLabel(s.kind)} · ${s.lang} · v${s.version}${s.login ? ' · mendukung login' : ''}</span></span>
      ${tab === 'installed' ? `<button class="switch" role="switch" aria-checked="true" aria-label="Aktifkan ${s.name}" data-sw></button>` : `<button class="btn" data-install="${s.id}">${L.icon('download')}Pasang</button>`}</div>`).join('')}</div>` : '';
  }).join('') || '<p class="muted">Tidak ada ekstensi.</p>'}</section>`;
};

L.views.extensions.bind = (root) => {
  root.addEventListener('click', (e) => {
    const sw = e.target.closest('[data-sw]');
    if (sw) sw.setAttribute('aria-checked', sw.getAttribute('aria-checked') !== 'true');
    const ins = e.target.closest('[data-install]');
    if (ins) { L.source(ins.dataset.install).installed = true; L.toast('Ekstensi terpasang'); L.render(); }
  });
};

const sw = (key, on) => `<button class="switch" role="switch" aria-checked="${on}" data-set="${key}"></button>`;
const seg = (key, opts, cur) => `<div class="tabs">${opts.map(([v, l]) => `<button aria-selected="${v === cur}" data-seg="${key}" data-v="${v}">${l}</button>`).join('')}</div>`;
const row = (icon, title, desc, control) => `<div class="setting setting-wrap">${icon ? `<span class="muted">${L.icon(icon)}</span>` : ''}<span class="grow"><b>${title}</b>${desc ? `<span class="muted sm">${desc}</span>` : ''}</span>${control}</div>`;

L.views.settings = () => {
  const s = L.state.settings;
  const loginSrc = L.sources.filter((x) => x.installed && x.login);
  return `<header class="topbar"><h1 class="grow">Setting</h1></header>
  <div class="settings-grid">
  <section><h2 style="margin:8px 0 10px">Tampilan</h2><div class="panel">
    ${row('palette', 'Tema', 'Terang pastel atau gelap sinematik', seg('theme', [['light', 'Terang'], ['dark', 'Gelap']], L.state.theme))}
    ${row('grid', 'Tampilan Library', '', seg('view', [['grid', 'Grid'], ['list', 'List']], L.state.view))}
  </div></section>

  <section><h2 style="margin:8px 0 10px">Player</h2><div class="panel">
    ${row('next', 'Putar episode berikutnya otomatis', 'Hitung mundur 5 detik di akhir episode', sw('autoNext', s.autoNext))}
    ${row('skip', 'Lewati intro otomatis', 'Pakai posisi skip yang kamu lakukan sebelumnya', sw('autoSkip', s.autoSkip))}
    ${row('speed', 'Kecepatan default', '', `<select class="select">${['0.75x', '1x', '1.25x', '1.5x'].map((v) => `<option ${v === s.speed ? 'selected' : ''}>${v}</option>`).join('')}</select>`)}
  </div></section>

  <section><h2 style="margin:8px 0 10px">Download</h2><div class="panel">
    ${row('wifi', 'Saat satu jaringan dengan PC', 'Download disimpan di mana', seg('dlWhereLan', [['pc', 'PC'], ['hp', 'HP'], ['ask', 'Tanya']], s.dlWhereLan))}
    ${row('cloud', 'Saat PC tidak terjangkau', '', seg('dlWhereAway', [['queue', 'Antrekan ke PC'], ['hp', 'Langsung di HP']], s.dlWhereAway))}
    ${row('trash', 'Hapus otomatis setelah ditonton', s.autoDelete ? `File dihapus ${s.autoDeleteDays} hari setelah selesai ditonton` : 'Mati. File tetap disimpan untuk ditonton ulang', sw('autoDelete', s.autoDelete))}
    ${s.autoDelete ? row('', 'Hapus setelah', '', `<select class="select" data-days>${[1, 3, 7, 14, 30].map((d) => `<option value="${d}" ${d === s.autoDeleteDays ? 'selected' : ''}>${d} hari</option>`).join('')}</select>`) : ''}
  </div></section>

  <section><h2 style="margin:8px 0 10px">PC Hub</h2><div class="panel">
    ${row('pc', 'PC "Rumah"', s.hub ? 'Terhubung lewat Wi-Fi · 2,1 TB kosong' : 'Tidak terhubung', `<span class="sm" style="font-weight:700;color:${s.hub ? 'var(--success-ink)' : 'var(--text-muted)'}">${s.hub ? 'Online' : 'Offline'}</span>`)}
    ${row('qr', 'Pasangkan perangkat baru', 'Scan QR dari aplikasi Lumen di PC', '<button class="btn ghost" data-act="pair">Scan QR</button>')}
    ${row('history', 'Sinkron library & history', 'Otomatis saat satu jaringan', sw('hub', s.hub))}
  </div></section>

  <section><h2 style="margin:8px 0 10px">Akun website</h2><div class="panel">
    ${loginSrc.map((x) => row('', `${x.name}`, L.state.accounts[x.id] ? 'Login aktif · history akun ditampilkan terpisah' : 'Belum login',
      L.state.accounts[x.id] ? `<button class="btn ghost" data-logout="${x.id}">Logout</button>` : `<button class="btn" data-login="${x.id}">Login</button>`)).join('')}
  </div></section>

  <section><h2 style="margin:8px 0 10px">Notifikasi</h2><div class="panel">
    ${row('bell', 'Episode baru', 'Dikirim hanya setelah episode benar-benar terdeteksi', sw('notifNew', s.notifNew))}
    ${row('clock', 'Kabar episode terlambat', 'Saat sudah lewat dari jadwal perkiraan', sw('notifLate', s.notifLate))}
  </div></section>
  </div>
  <p class="muted sm" style="text-align:center;margin-top:28px">Lumen · prototype desain v0</p>`;
};

L.views.settings.bind = (root) => {
  root.addEventListener('click', (e) => {
    const s = L.state.settings;
    const t = e.target.closest('[data-set]');
    if (t) { s[t.dataset.set] = !s[t.dataset.set]; L.render(); }
    const g = e.target.closest('[data-seg]');
    if (g) {
      const k = g.dataset.seg, v = g.dataset.v;
      if (k === 'theme') { L.state.theme = v; document.documentElement.dataset.theme = v; } else if (k === 'view') L.state.view = v; else s[k] = v;
      L.render();
    }
    const lo = e.target.closest('[data-logout]');
    if (lo) { L.state.accounts[lo.dataset.logout] = false; L.render(); }
    const li = e.target.closest('[data-login]');
    if (li) L.loginSheet(L.source(li.dataset.login));
    if (e.target.closest('[data-act="pair"]')) L.toast('Membuka kamera untuk scan QR dari PC');
  });
  root.addEventListener('change', (e) => { if (e.target.matches('[data-days]')) { L.state.settings.autoDeleteDays = +e.target.value; L.render(); } });
};

/* Mock of the in-app WebView login: the user types credentials on the real site themselves. */
L.loginSheet = (src) => {
  L.sheet(`<div style="display:flex;align-items:center;gap:10px;margin-bottom:12px">${L.srcMark(src)}<div><h2>Login ${src.name}</h2><div class="muted sm">Halaman login asli website dibuka di WebView</div></div></div>
    <div style="border:1px solid var(--line);border-radius:var(--radius-md);overflow:hidden">
      <div class="sm muted" style="padding:8px 12px;background:var(--surface-2)">https://${src.id}.example/login</div>
      <div style="padding:18px;display:grid;gap:10px;background:#fff;color:#333">
        <div style="height:38px;border:1px solid #ddd;border-radius:8px"></div><div style="height:38px;border:1px solid #ddd;border-radius:8px"></div>
        <div style="height:38px;border-radius:8px;background:#ccc"></div><div class="sm" style="color:#777;text-align:center">Kamu mengisi sendiri, termasuk captcha atau 2FA</div></div></div>
    <div class="note sm" style="margin:14px 0">${L.icon('info')}<span>Setelah login, Lumen hanya menyimpan cookie sesi secara terenkripsi. Password tidak pernah disimpan.</span></div>
    <button class="btn block" data-ok>Simulasikan login berhasil</button>`, (sheet) => {
    sheet.querySelector('[data-ok]').onclick = () => { L.state.accounts[src.id] = true; L.closeSheet(); L.toast(`Login ${src.name} berhasil`); L.render(); };
  }).addEventListener('dismiss', L.closeSheet);
};
