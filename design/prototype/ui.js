/* Shared UI pieces: generated covers, cards, sheets, toasts, library/download flows. */
window.L = window.L || {};

L.esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

/* Placeholder art: soft gradient + layered hills + sun, unique per item. */
L.art = (item, wide = false) => {
  const [h1, h2] = item.hues;
  const w = wide ? 160 : 100, h = wide ? 90 : 150;
  const seed = [...item.id].reduce((a, c) => a + c.charCodeAt(0), 0);
  const sunX = 20 + (seed * 13) % (w - 40), sunY = h * 0.32;
  const g = `g${item.id}${wide ? 'w' : ''}`;
  return `<svg viewBox="0 0 ${w} ${h}" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
    <defs><linearGradient id="${g}" x1="0" y1="0" x2="0.4" y2="1">
      <stop offset="0" stop-color="hsl(${h1} 55% 82%)"/><stop offset="1" stop-color="hsl(${h2} 45% 62%)"/>
    </linearGradient></defs>
    <rect width="${w}" height="${h}" fill="url(#${g})"/>
    <circle cx="${sunX}" cy="${sunY}" r="${h * 0.13}" fill="hsl(${h1} 80% 96%)" opacity=".85"/>
    <path d="M0 ${h * 0.72} Q ${w * 0.3} ${h * 0.55} ${w * 0.55} ${h * 0.68} T ${w} ${h * 0.6} V ${h} H 0z" fill="hsl(${h2} 35% 48%)" opacity=".55"/>
    <path d="M0 ${h * 0.85} Q ${w * 0.4} ${h * 0.7} ${w} ${h * 0.82} V ${h} H 0z" fill="hsl(${h2} 35% 32%)" opacity=".6"/>
  </svg>`;
};

L.isDownloaded = (id) => Object.keys(L.state.downloaded[id] || {}).length > 0;

L.dlBadge = (id) => {
  const d = L.state.downloaded[id];
  if (!d) return '';
  const where = Object.values(d);
  const onPhone = where.includes('hp');
  return `<span class="badge ok">${L.icon(onPhone ? 'phone' : 'pc')}${onPhone ? 'Di HP' : 'Di PC'}</span>`;
};

L.card = (item) => {
  const p = L.state.progress[item.id];
  const wide = item.kind === 'video';
  const meta = item.kind === 'anime' ? `${item.aired}/${item.eps} episode`
    : item.kind === 'film' ? `${item.year} · ${item.duration}` : `${item.channel} · ${item.duration}`;
  return `<button class="card" data-go="${wide ? 'watch' : 'detail'}/${item.id}">
    <div class="cover ${wide ? 'wide' : ''}">${L.art(item, wide)}${L.dlBadge(item.id)}
      ${p ? `<div class="progress"><i style="width:${p.pct}%"></i></div>` : ''}</div>
    <div><div class="title">${L.esc(item.title)}</div><div class="muted sm">${meta}</div></div>
  </button>`;
};

L.listRow = (item, right = '') => {
  const wide = item.kind === 'video';
  const src = L.source(item.source);
  return `<button class="list-item ${wide ? 'wide' : ''}" data-go="${wide ? 'watch' : 'detail'}/${item.id}">
    <div class="cover ${wide ? 'wide' : ''}">${L.art(item, wide)}</div>
    <div><div class="title" style="font-weight:700">${L.esc(item.title)}</div>
      <div class="muted sm">${src.name}${L.isDownloaded(item.id) ? ' · tersedia offline' : ''}</div></div>
    ${right}
  </button>`;
};

/* ---------- Toast & sheet ---------- */
L.toast = (msg) => {
  document.querySelector('.toast')?.remove();
  const el = document.createElement('div');
  el.className = 'toast'; el.setAttribute('role', 'status'); el.textContent = msg;
  document.body.appendChild(el);
  setTimeout(() => el.remove(), 2600);
};

L.sheet = (html, onMount) => {
  L.closeSheet();
  const scrim = document.createElement('div');
  scrim.className = 'scrim';
  scrim.innerHTML = `<div class="sheet" role="dialog" aria-modal="true"><div class="grab"></div>${html}</div>`;
  scrim.addEventListener('click', (e) => { if (e.target === scrim) scrim.dispatchEvent(new Event('dismiss')); });
  document.body.appendChild(scrim);
  onMount?.(scrim.querySelector('.sheet'), scrim);
  return scrim;
};
L.closeSheet = () => document.querySelectorAll('.scrim').forEach((s) => s.remove());

/* ---------- Category picker (used by "Tambah ke Library" and by download gate) ---------- */
L.pickCategories = (item, { title, note, confirmLabel }, onSave, onCancel) => {
  const cats = L.state.categories[item.kind];
  const entry = L.state.library[item.id];
  const chosen = new Set(entry ? entry.cats : []);
  const kindLabel = L.KINDS.find((k) => k.id === item.kind).label;
  const render = () => `
    <h2>${title}</h2>
    <p class="muted" style="margin:6px 0 14px">${L.esc(item.title)} · Library ${kindLabel}</p>
    ${note ? `<div class="note sm" style="margin-bottom:12px">${L.icon('info')}<span>${note}</span></div>` : ''}
    <div class="cat-list">${cats.map((c) => `
      <button class="check" role="checkbox" aria-checked="${chosen.has(c)}" data-cat="${L.esc(c)}">
        <span class="box">${chosen.has(c) ? L.icon('check') : ''}</span><span>${L.esc(c)}</span></button>`).join('')}
    </div>
    <div class="note sm" style="margin:12px 0">${L.icon('info')}<span>${cats.length
      ? 'Tanpa memilih kategori, judul ini masuk ke <b>Favorit</b> (sementara). Favorit hilang sendiri saat kosong.'
      : 'Belum ada kategori. Judul ini akan masuk ke <b>Favorit</b> (sementara), atau buat kategori baru di bawah.'}</span></div>
    <div class="search" style="height:42px;margin-bottom:16px">${L.icon('plus')}<input id="newCat" placeholder="Buat kategori baru"></div>
    <div style="display:grid;grid-template-columns:1fr 1fr;gap:10px">
      <button class="btn ghost" data-act="cancel">Batal</button>
      <button class="btn" data-act="save">${confirmLabel}</button></div>
    ${entry ? `<button class="btn ghost block" style="margin-top:10px;color:#B54848" data-act="remove">${L.icon('trash')}Hapus dari Library</button>` : ''}`;

  const scrim = L.sheet(render(), (sheet) => {
    sheet.addEventListener('click', (e) => {
      const c = e.target.closest('[data-cat]');
      if (c) { const n = c.dataset.cat; chosen.has(n) ? chosen.delete(n) : chosen.add(n); sheet.innerHTML = '<div class="grab"></div>' + render(); return; }
      const act = e.target.closest('[data-act]')?.dataset.act;
      if (act === 'cancel') { L.closeSheet(); onCancel?.(); }
      if (act === 'remove') { delete L.state.library[item.id]; L.closeSheet(); L.toast('Dihapus dari Library'); L.render(); }
      if (act === 'save') {
        const nc = sheet.querySelector('#newCat').value.trim();
        if (nc && nc !== 'Favorit' && !cats.includes(nc)) { cats.push(nc); chosen.add(nc); }
        L.state.library[item.id] = { ...(entry || { added: Date.now(), watched: 0 }), cats: [...chosen] };
        L.closeSheet(); onSave?.([...chosen]);
      }
    });
    sheet.addEventListener('keydown', (e) => { if (e.key === 'Enter' && e.target.id === 'newCat') sheet.querySelector('[data-act="save"]').click(); });
  });
  scrim.addEventListener('dismiss', () => { L.closeSheet(); onCancel?.(); });
};

L.toggleLibrary = (item) => {
  const inLib = !!L.state.library[item.id];
  L.pickCategories(item, { title: inLib ? 'Atur kategori' : 'Tambah ke Library', confirmLabel: 'Simpan' }, (cats) => {
    L.toast(cats.length ? `Disimpan ke ${cats.join(', ')}` : 'Disimpan ke Favorit');
    L.render();
  });
};

/* ---------- Download flow: must be in Library first; cancel = cancel download ---------- */
L.startDownload = (item, ep = 1) => {
  const enqueue = (where) => {
    L.state.queue.unshift({ id: item.id, ep, pct: 0, where });
    L.toast(where === 'pc' ? 'Masuk antrean download di PC' : where === 'hp' ? 'Download dimulai di HP' : 'PC tidak terjangkau. Disimpan di antrean, dikirim saat satu jaringan');
    L.render();
  };
  const chooseWhere = () => {
    const s = L.state.settings;
    if (s.dlWhereLan !== 'ask') return enqueue(s.dlWhereLan);
    L.sheet(`<h2>Download ke mana?</h2><p class="muted" style="margin:6px 0 16px">PC "Rumah" terdeteksi di Wi-Fi yang sama.</p>
      <div style="display:grid;gap:10px"><button class="btn" data-w="pc">${L.icon('pc')}Simpan di PC</button>
      <button class="btn ghost" data-w="hp">${L.icon('phone')}Simpan di HP ini</button></div>`, (sheet) => {
      sheet.addEventListener('click', (e) => { const w = e.target.closest('[data-w]')?.dataset.w; if (w) { L.closeSheet(); enqueue(w); } });
    });
  };
  if (L.state.library[item.id]) return chooseWhere();
  L.pickCategories(item, {
    title: 'Simpan ke Library dulu',
    note: 'Download hanya untuk judul yang ada di Library. Kalau dibatalkan, download juga batal.',
    confirmLabel: 'Simpan & download',
  }, () => chooseWhere(), () => L.toast('Download dibatalkan'));
};
