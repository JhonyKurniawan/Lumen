/* Browse (sources list), source home (native UI from scraped data), global search, detail. */
window.L = window.L || {};
L.views = L.views || {};

const srcMark = (s) => `<span style="display:grid;place-items:center;width:44px;height:44px;border-radius:14px;flex:none;font-weight:800;color:#34495E;background:hsl(${[...s.id].reduce((a, c) => a + c.charCodeAt(0), 0) % 360} 45% 82%)">${s.name[0]}</span>`;
L.srcMark = srcMark;

L.views.browse = ([kind = 'anime']) => {
  const srcs = L.sources.filter((s) => s.installed && s.kind === kind);
  return `<header class="topbar"><h1 class="grow">Browse</h1></header>
  <form class="search" data-search="${kind}">${L.icon('search')}<input name="q" placeholder="Cari di semua website ${L.KINDS.find((k) => k.id === kind).label}" aria-label="Pencarian global"></form>
  <div style="margin-top:14px">${L.kindTabs('browse', kind)}</div>
  <section class="section"><div class="section-head"><h2>Pilih website</h2><a href="#/extensions">Kelola ekstensi</a></div>
    <div class="panel">${srcs.map((s) => `<button class="setting" style="width:100%;text-align:left" data-go="source/${s.id}">${srcMark(s)}
      <span class="grow"><b>${s.name}</b><span class="muted sm">${s.lang} · v${s.version}${s.login ? (L.state.accounts[s.id] ? ' · login aktif' : ' · mendukung login') : ''}</span></span>${L.icon('chevron', 'muted')}</button>`).join('')}</div>
  </section>`;
};

L.views.source = ([id, tab = 'populer']) => {
  const s = L.source(id);
  const items = L.items.filter((i) => i.source === id || (i.kind === s.kind && s.kind !== 'anime'));
  const pool = items.length ? items : L.items.filter((i) => i.kind === s.kind);
  const hero = pool[0];
  const wide = s.kind === 'video';
  const tabs = s.kind === 'anime' ? [['populer', 'Populer'], ['terbaru', 'Episode terbaru'], ['jadwal', 'Jadwal']] : [['populer', 'Populer'], ['terbaru', 'Terbaru']];
  const list = tab === 'terbaru' ? [...pool].reverse() : pool;
  const sched = L.items.filter((i) => i.kind === 'anime' && i.schedule);
  return `<header class="topbar"><button class="icon-btn" aria-label="Kembali" data-go="browse/${s.kind}">${L.icon('back')}</button>
    ${srcMark(s)}<div class="grow"><h2>${s.name}</h2><div class="muted sm">Tampilan Lumen dari data ekstensi</div></div></header>
  <form class="search" data-search="${s.kind}" data-source="${id}">${L.icon('search')}<input name="q" placeholder="Cari di ${s.name}" aria-label="Cari di ${s.name}"></form>
  ${hero && !wide ? `<button data-go="detail/${hero.id}" class="cover wide" style="display:block;width:100%;margin-top:18px;aspect-ratio:21/9;max-height:340px;border-radius:var(--radius-lg);text-align:left">${L.art(hero, true)}
    <div style="position:absolute;inset:auto 0 0 0;padding:22px;background:linear-gradient(transparent,rgba(20,28,40,.72));color:#fff">
      <div class="sm" style="opacity:.85">Sorotan</div><div style="font-size:1.5rem;font-weight:800;letter-spacing:-.02em">${L.esc(hero.title)}</div></div></button>` : ''}
  <div style="margin-top:18px" class="tabs">${tabs.map(([t, l]) => `<button aria-selected="${t === tab}" data-go="source/${id}/${t}">${l}</button>`).join('')}</div>
  <section class="section">${tab === 'jadwal'
    ? `<div class="note sm" style="margin-bottom:12px">${L.icon('info')}<span>Jam di sini adalah <b>perkiraan</b> dari pola rilis beberapa episode terakhir. Notifikasi baru dikirim setelah episode benar-benar terdeteksi.</span></div>
       <div class="list">${sched.map((i) => L.listRow(i, `<span class="muted sm" style="text-align:right">${i.schedule}</span>`)).join('')}</div>`
    : `<div class="grid ${wide ? 'wide' : ''}">${list.map(L.card).join('')}</div>`}</section>`;
};

L.views.search = ([kind = 'anime', q = '']) => {
  q = decodeURIComponent(q);
  const srcs = L.sources.filter((s) => s.installed && s.kind === kind);
  const groups = srcs.map((s) => [s, L.items.filter((i) => i.kind === kind && (i.source === s.id || s.kind !== 'anime') && i.title.toLowerCase().includes(q.toLowerCase()))]);
  return `<header class="topbar"><button class="icon-btn" aria-label="Kembali" data-back>${L.icon('back')}</button>
    <form class="search grow" data-search="${kind}">${L.icon('search')}<input name="q" value="${L.esc(q)}" placeholder="Cari di semua website" autofocus></form></header>
  ${L.kindTabs('search', kind)}
  ${groups.map(([s, list]) => `<section class="section"><div class="section-head"><h2>${s.name}</h2><span class="muted sm">${list.length} hasil</span></div>
    ${list.length ? `<div class="rail" style="${kind === 'video' ? 'grid-auto-columns:240px' : ''}">${list.map(L.card).join('')}</div>` : '<p class="muted sm">Tidak ada hasil.</p>'}</section>`).join('')}`;
};

L.views.detail = ([id]) => {
  const i = L.item(id), s = L.source(i.source);
  const inLib = !!L.state.library[id];
  const p = L.state.progress[id];
  const dl = L.state.downloaded[id] || {};
  const epRow = (n) => {
    const where = dl[n], watched = p && n < p.ep, current = p && n === p.ep;
    return `<div class="list-item" style="grid-template-columns:44px 1fr auto auto;cursor:default">
      <button class="icon-btn" aria-label="Putar episode ${n}" data-go="watch/${id}/${n}" style="background:var(--surface-2)">${L.icon('play')}</button>
      <button style="text-align:left" data-go="watch/${id}/${n}"><div style="font-weight:700;${watched ? 'opacity:.55' : ''}">Episode ${n}</div>
        <div class="muted sm">${current ? `Lanjutkan · ${p.pct}%` : watched ? 'Sudah ditonton' : '24 menit'}</div></button>
      ${where ? `<span class="sm" style="display:inline-flex;align-items:center;gap:4px;color:var(--success-ink);font-weight:700">${L.icon(where === 'hp' ? 'phone' : 'pc')}${where === 'hp' ? 'Di HP' : 'Di PC'}</span>` : '<span></span>'}
      <button class="icon-btn" aria-label="Download episode ${n}" data-dl="${n}">${L.icon(where ? 'check' : 'download')}</button></div>`;
  };
  const isAnime = i.kind === 'anime';
  return `<div style="position:relative;margin:-20px calc(var(--space) * -1) 0;padding:20px var(--space) 0;overflow:hidden" class="detail-hero">
    <div style="position:absolute;inset:0;opacity:.35;filter:blur(28px);transform:scale(1.2)">${L.art(i, true)}</div>
    <div style="position:relative"><button class="icon-btn" aria-label="Kembali" data-back>${L.icon('back')}</button>
    <div class="detail-head" style="display:grid;grid-template-columns:120px 1fr;gap:18px;align-items:end;margin-top:8px;padding-bottom:20px">
      <div class="cover">${L.art(i)}</div>
      <div style="display:grid;gap:6px"><h1 style="font-size:clamp(1.4rem,3vw,2.2rem)">${L.esc(i.title)}</h1>
        <div class="muted">${s.name} · ${i.year}${isAnime ? ` · ${i.status}` : ` · ${i.duration}`} · ★ ${i.rating}</div>
        <div class="muted sm">${i.genres.join(', ')}${i.schedule ? ` · Perkiraan rilis: ${i.schedule}` : ''}</div></div></div></div></div>
  <div style="display:flex;gap:10px;flex-wrap:wrap;margin-top:6px">
    <button class="btn" data-go="watch/${id}/${p ? p.ep : 1}">${L.icon('play')}${p ? (isAnime ? `Lanjutkan Ep ${p.ep}` : 'Lanjutkan') : (isAnime ? 'Tonton Ep 1' : 'Putar')}</button>
    <button class="btn ghost" data-act="lib">${L.icon(inLib ? 'bookmarked' : 'bookmark')}${inLib ? (L.state.library[id].cats.join(', ') || 'Favorit') : 'Tambah ke Library'}</button>
    ${!isAnime ? `<button class="btn ghost" data-dl="1">${L.icon(dl[1] ? 'check' : 'download')}${dl[1] ? 'Tersimpan di PC' : 'Download'}</button>` : ''}
  </div>
  <p style="max-width:65ch;line-height:1.6;margin-top:18px">${L.synopsis}</p>
  ${!isAnime ? `<div class="setting panel" style="max-width:520px"><span class="grow"><b>Server</b><span class="muted sm">Dipilih otomatis, bisa diganti</span></span>
      <select class="select"><option>Server 1 · 1080p</option><option>Server 2 · 720p</option><option>Mirror · 480p</option></select></div>` : ''}
  ${isAnime ? `<section class="section"><div class="section-head"><h2>${i.aired} episode</h2><button class="link" data-act="dlall">Download semua</button></div>
    <div class="list">${Array.from({ length: i.aired }, (_, k) => epRow(k + 1)).join('')}</div></section>` : ''}`;
};

L.views.detail.bind = (root, [id]) => {
  root.addEventListener('click', (e) => {
    const i = L.item(id);
    if (e.target.closest('[data-act="lib"]')) L.toggleLibrary(i);
    const dl = e.target.closest('[data-dl]');
    if (dl && !(L.state.downloaded[id] || {})[dl.dataset.dl]) L.startDownload(i, +dl.dataset.dl);
    if (e.target.closest('[data-act="dlall"]')) L.startDownload(i, 1);
  });
};
