/* Library, Downloads queue, History. */
window.L = window.L || {};
L.views = L.views || {};

const kindTabs = (base, active) => `<div class="tabs" role="tablist" data-swipe="${base}">${L.KINDS.filter((k) => L.sources.some((s) => s.installed && s.kind === k.id))
  .map((k) => `<button role="tab" aria-selected="${k.id === active}" data-go="${base}/${k.id}">${k.label}</button>`).join('')}</div>`;
L.kindTabs = kindTabs;

L.views.library = ([kind = 'anime']) => {
  const st = L.state;
  const entries = Object.entries(st.library).map(([id, e]) => ({ item: L.item(id), ...e })).filter((x) => x.item.kind === kind);
  const hasFav = entries.some((x) => x.cats.length === 0);
  const cats = ['Semua', ...st.categories[kind], ...(hasFav ? ['Favorit'] : [])];
  let active = st.activeCat[kind];
  if (!cats.includes(active)) active = st.activeCat[kind] = 'Semua';

  let shown = entries.filter((x) => active === 'Semua' || (active === 'Favorit' ? x.cats.length === 0 : x.cats.includes(active)));
  if (st.filter === 'dl') shown = shown.filter((x) => L.isDownloaded(x.item.id));
  if (st.filter === 'notdl') shown = shown.filter((x) => !L.isDownloaded(x.item.id));
  if (st.filterSource !== 'all') shown = shown.filter((x) => x.item.source === st.filterSource);
  const sorters = { name: (a, b) => a.item.title.localeCompare(b.item.title), added: (a, b) => b.added - a.added, watched: (a, b) => b.watched - a.watched };
  shown.sort(sorters[st.sort]);

  const cont = Object.keys(st.progress).map(L.item).filter((i) => i.kind === kind);
  const qCount = st.queue.filter((q) => !q.done).length;
  const filtered = st.filter !== 'all' || st.filterSource !== 'all';

  return `
  <header class="topbar">
    <h1 class="grow">Library</h1>
    <button class="icon-btn" aria-label="Cari" data-go="search/${kind}/">${L.icon('search')}</button>
    <button class="icon-btn" aria-label="Antrean download" data-go="downloads/${kind}" style="position:relative">${L.icon('download')}
      ${qCount ? `<span style="position:absolute;top:4px;right:4px;min-width:16px;height:16px;border-radius:9px;background:var(--accent-ink);color:var(--bg);font-size:11px;font-weight:700;display:grid;place-items:center">${qCount}</span>` : ''}</button>
    <button class="icon-btn" aria-label="Urutkan dan filter" data-act="sort" style="${filtered ? 'color:var(--accent-ink)' : ''}">${L.icon('sort')}</button>
    <button class="icon-btn" aria-label="Ganti tampilan" data-act="view">${L.icon(st.view === 'grid' ? 'list' : 'grid')}</button>
  </header>
  ${kindTabs('library', kind)}
  ${cont.length ? `<section class="section"><div class="section-head"><h2>Lanjutkan menonton</h2></div>
    <div class="row">${cont.map((i) => {
      const p = st.progress[i.id];
      return `<button class="card" data-go="watch/${i.id}/${p.ep}" style="grid-template-columns:120px 1fr;align-items:center;gap:12px;background:var(--surface);padding:8px;border-radius:var(--radius-lg)">
        <div class="cover wide">${L.art(i, true)}<div class="progress"><i style="width:${p.pct}%"></i></div></div>
        <div><div class="title">${L.esc(i.title)}</div><div class="muted sm">${i.kind === 'anime' ? `Episode ${p.ep} · ` : ''}${p.pct}%</div></div></button>`;
    }).join('')}</div></section>` : ''}
  <section class="section">
    <div class="chips" role="toolbar" aria-label="Kategori">${cats.map((c) => `<button class="chip ${c === 'Favorit' ? 'temp' : ''}" aria-pressed="${c === active}" data-cat="${L.esc(c)}">${L.esc(c)}${c === 'Favorit' ? ' · sementara' : ''}</button>`).join('')}</div>
    <div style="margin-top:14px">${shown.length
      ? (st.view === 'grid' ? `<div class="grid ${kind === 'video' ? 'wide' : ''}">${shown.map((x) => L.card(x.item)).join('')}</div>`
        : `<div class="list">${shown.map((x) => L.listRow(x.item, L.icon('chevron', 'muted'))).join('')}</div>`)
      : `<div style="text-align:center;padding:48px 16px" class="muted"><p>Belum ada judul di sini.</p><button class="btn" data-go="browse/${kind}" style="margin-top:8px">Cari di Browse</button></div>`}
    </div>
  </section>`;
};

L.views.library.bind = (root, [kind = 'anime']) => {
  root.addEventListener('click', (e) => {
    const cat = e.target.closest('[data-cat]');
    if (cat) { L.state.activeCat[kind] = cat.dataset.cat; L.render(); }
    const act = e.target.closest('[data-act]')?.dataset.act;
    if (act === 'view') { L.state.view = L.state.view === 'grid' ? 'list' : 'grid'; L.render(); }
    if (act === 'sort') L.sortSheet(kind);
  });
};

L.sortSheet = (kind) => {
  const st = L.state;
  const opt = (group, val, label, cur) => `<button class="check" role="radio" aria-checked="${cur === val}" data-${group}="${val}"><span class="box" style="border-radius:50%">${cur === val ? L.icon('check') : ''}</span>${label}</button>`;
  const srcs = L.sources.filter((s) => s.installed && s.kind === kind);
  const render = () => `<h2>Urutkan & filter</h2>
    <h3 style="margin:16px 0 4px">Urutkan</h3>${opt('sort', 'name', 'Nama', st.sort)}${opt('sort', 'added', 'Tanggal ditambahkan', st.sort)}${opt('sort', 'watched', 'Terakhir ditonton', st.sort)}
    <h3 style="margin:16px 0 4px">Unduhan</h3>${opt('filter', 'all', 'Semua', st.filter)}${opt('filter', 'dl', 'Sudah diunduh', st.filter)}${opt('filter', 'notdl', 'Belum diunduh', st.filter)}
    <h3 style="margin:16px 0 8px">Ekstensi</h3>
    <select class="select" id="srcSel" style="width:100%"><option value="all">Semua ekstensi</option>${srcs.map((s) => `<option value="${s.id}" ${st.filterSource === s.id ? 'selected' : ''}>${s.name}</option>`).join('')}</select>
    <button class="btn block" style="margin-top:18px" data-done>Terapkan</button>`;
  L.sheet(render(), (sheet) => {
    sheet.addEventListener('click', (e) => {
      const t = e.target.closest('[data-sort],[data-filter]');
      if (t) { if (t.dataset.sort) st.sort = t.dataset.sort; if (t.dataset.filter) st.filter = t.dataset.filter; const v = sheet.querySelector('#srcSel').value; sheet.innerHTML = '<div class="grab"></div>' + render(); sheet.querySelector('#srcSel').value = v; }
      if (e.target.closest('[data-done]')) { st.filterSource = sheet.querySelector('#srcSel').value; L.closeSheet(); L.render(); }
    });
  }).addEventListener('dismiss', L.closeSheet);
};

L.views.downloads = ([kind = 'anime']) => {
  const q = L.state.queue.filter((x) => L.item(x.id).kind === kind);
  const where = { pc: [L.icon('pc'), 'Mengunduh di PC'], hp: [L.icon('phone'), 'Mengunduh di HP'], pending: [L.icon('clock'), 'Menunggu satu jaringan dengan PC'] };
  return `<header class="topbar"><button class="icon-btn" aria-label="Kembali" data-back>${L.icon('back')}</button><h1 class="grow">Antrean download</h1></header>
  ${kindTabs('downloads', kind)}
  <p class="muted sm" style="margin:14px 0">Yang sudah selesai bisa diputar langsung dari Library ${L.KINDS.find((k) => k.id === kind).label}, tanpa internet.</p>
  <div class="list">${q.length ? q.map((x) => {
    const i = L.item(x.id), [ic, label] = x.done ? [L.icon('check'), 'Selesai, tersedia offline'] : where[x.where];
    return `<div class="list-item ${i.kind === 'video' ? 'wide' : ''}" style="cursor:default"><div class="cover ${i.kind === 'video' ? 'wide' : ''}">${L.art(i, i.kind === 'video')}</div>
      <div style="display:grid;gap:6px"><div style="font-weight:700">${L.esc(i.title)}${i.kind === 'anime' ? ` · Ep ${x.ep}` : ''}</div>
        <div class="muted sm" style="display:flex;align-items:center;gap:6px">${ic}${label}${!x.done && x.where !== 'pending' ? ` · ${x.pct}%` : ''}</div>
        <div style="height:6px;border-radius:9px;background:var(--surface-2);overflow:hidden"><i style="display:block;height:100%;width:${x.pct}%;background:${x.done ? 'var(--mint)' : 'var(--lavender)'}"></i></div></div>
      <button class="icon-btn" aria-label="Batalkan">${L.icon('close')}</button></div>`;
  }).join('') : '<p class="muted" style="text-align:center;padding:40px">Tidak ada download yang berjalan.</p>'}</div>`;
};

L.views.history = ([tab = 'lokal', kind = 'anime']) => {
  const local = [
    ['Hari ini', ['a1', 'a5', 'f3', 'v2']], ['Kemarin', ['a2', 'v1']], ['Minggu ini', ['a4', 'a3']],
  ].map(([d, ids]) => [d, ids.map(L.item).filter((i) => i.kind === kind)]).filter(([, l]) => l.length);
  const accSrc = L.sources.filter((s) => s.installed && s.login && s.kind === kind);
  const body = tab === 'lokal'
    ? local.map(([d, list]) => `<section class="section"><h3 class="muted" style="margin-bottom:6px">${d}</h3><div class="list">${list.map((i) => L.listRow(i, `<span class="muted sm">${i.kind === 'anime' ? `Ep ${L.state.progress[i.id]?.ep || 1}` : ''}</span>`)).join('')}</div></section>`).join('') || '<p class="muted" style="padding:32px;text-align:center">Belum ada riwayat.</p>'
    : accSrc.length ? accSrc.map((s) => `<section class="section"><div class="section-head"><h2>${s.name}</h2><span class="muted sm">${L.state.accounts[s.id] ? 'Diambil dari akun website' : ''}</span></div>
      ${L.state.accounts[s.id] ? `<div class="list">${L.items.filter((i) => i.source === s.id).slice(0, 3).map((i) => L.listRow(i)).join('')}</div>`
        : `<div class="panel" style="padding:18px;display:flex;gap:14px;align-items:center">${L.icon('user')}<div class="grow" style="flex:1">Belum login ke ${s.name}.</div><button class="btn" data-go="settings">Login</button></div>`}</section>`).join('')
      : '<p class="muted" style="padding:32px;text-align:center">Belum ada ekstensi jenis ini yang mendukung login akun.</p>';
  return `<header class="topbar"><h1 class="grow">History</h1></header>
    <div style="display:grid;gap:12px"><div class="tabs">${[['lokal', 'Di aplikasi'], ['akun', 'Dari akun website']].map(([t, l]) => `<button aria-selected="${t === tab}" data-go="history/${t}/${kind}">${l}</button>`).join('')}</div>
    ${kindTabs(`history/${tab}`, kind)}</div>${body}`;
};
