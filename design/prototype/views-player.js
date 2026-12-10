/* Player: full-screen for anime/film, YouTube-style page for video. All controls are mock. */
window.L = window.L || {};
L.views = L.views || {};

L.player = (i, ep) => {
  const next = i.kind === 'anime' && ep < i.aired;
  return `<div class="player" data-pct="${L.state.progress[i.id]?.pct || 8}">
    <div class="player-stage">${L.art(i, true)}</div>
    <div class="player-ui">
      <div class="player-top"><button class="icon-btn on-dark" aria-label="Kembali" data-back>${L.icon('back')}</button>
        <div class="grow"><b>${L.esc(i.title)}</b><div class="sm" style="opacity:.8">${i.kind === 'anime' ? `Episode ${ep}` : L.source(i.source).name}${L.state.downloaded[i.id]?.[ep] ? ' · offline dari PC' : ' · streaming'}</div></div>
        <button class="icon-btn on-dark" aria-label="Picture in picture" data-p="pip">${L.icon('pip')}</button></div>
      <div class="player-center">
        <button class="icon-btn on-dark big" aria-label="Mundur 10 detik" data-p="rew">${L.icon('forward')}</button>
        <button class="icon-btn on-dark huge" aria-label="Putar atau jeda" data-p="play">${L.icon('pause')}</button>
        <button class="icon-btn on-dark big" aria-label="Maju 10 detik" data-p="fwd">${L.icon('forward', 'flip')}</button></div>
      <p class="gesture-hint sm">Geser kiri: kecerahan · geser kanan: volume · geser horizontal: seek</p>
      <div class="player-bottom">
        <button class="skip-pill" data-p="skip" ${i.kind === 'video' ? 'data-never' : ''}>${L.icon('skip')}Lewati intro +85 dtk</button>
        <div class="next-card" hidden>${next ? `Episode ${ep + 1} diputar dalam <b>5</b> detik <button class="btn" data-go="watch/${i.id}/${ep + 1}">Putar sekarang</button><button class="btn ghost" data-p="cancelnext">Batal</button>` : 'Selesai ditonton'}</div>
        <div style="display:flex;align-items:center;gap:10px"><span class="sm time">04:12</span>
          <input type="range" min="0" max="100" value="${L.state.progress[i.id]?.pct || 8}" class="seek" aria-label="Posisi video"><span class="sm">${i.duration || '24:00'}</span></div>
        <div class="player-tools">
          <button class="icon-btn on-dark" aria-label="Kecepatan" data-p="speed">${L.icon('speed')}</button>
          <button class="icon-btn on-dark" aria-label="Subtitle" data-p="sub">${L.icon('sub')}</button>
          <button class="icon-btn on-dark" aria-label="Kualitas dan server" data-p="quality">${L.icon('quality')}</button>
          <span style="flex:1"></span>
          ${next ? `<button class="icon-btn on-dark" aria-label="Episode berikutnya" data-go="watch/${i.id}/${ep + 1}">${L.icon('next')}</button>` : ''}
        </div></div></div></div>`;
};

L.views.watch = ([id, ep = '1']) => {
  const i = L.item(id); ep = +ep;
  if (i.kind !== 'video') return `<div class="player-full">${L.player(i, ep)}</div>`;
  const related = L.items.filter((x) => x.kind === 'video' && x.id !== id);
  const inLib = !!L.state.library[id];
  return `<div class="watch-layout"><div>
    <div class="player-inline">${L.player(i, ep)}</div>
    <h2 style="margin-top:16px">${L.esc(i.title)}</h2>
    <div class="muted" style="margin:4px 0 12px">${i.channel} · ${i.views} penayangan</div>
    <div style="display:flex;gap:10px;flex-wrap:wrap">
      <button class="btn ghost" data-act="lib">${L.icon(inLib ? 'bookmarked' : 'bookmark')}${inLib ? 'Di Library' : 'Simpan'}</button>
      <button class="btn ghost" data-act="dl">${L.icon(L.state.downloaded[id] ? 'check' : 'download')}${L.state.downloaded[id] ? 'Tersedia offline' : 'Download'}</button></div>
    <p class="muted" style="max-width:65ch;line-height:1.6">${L.synopsis}</p></div>
    <aside><h3 style="margin-bottom:8px">Video terkait</h3><div class="list">${related.map((r) => L.listRow(r, '')).join('')}</div></aside></div>`;
};

L.views.watch.bind = (root, [id, ep = '1']) => {
  const i = L.item(id);
  const seek = root.querySelector('.seek');
  const nextCard = root.querySelector('.next-card');
  const skip = root.querySelector('.skip-pill');
  const update = () => {
    const v = +seek.value;
    skip.hidden = v > 12 || skip.hasAttribute('data-never');
    nextCard.hidden = v < 95;
    root.querySelector('.time').textContent = `${String(Math.floor(v * 0.24)).padStart(2, '0')}:${String(Math.floor(v * 14.4) % 60).padStart(2, '0')}`;
  };
  seek?.addEventListener('input', update);
  update();
  const pick = (title, opts, cur, onPick) => L.sheet(`<h2>${title}</h2><div style="margin-top:10px">${opts.map((o) => `<button class="check" role="radio" aria-checked="${o === cur}" data-o="${o}"><span class="box" style="border-radius:50%">${o === cur ? L.icon('check') : ''}</span>${o}</button>`).join('')}</div>`,
    (sheet) => sheet.addEventListener('click', (e) => { const o = e.target.closest('[data-o]')?.dataset.o; if (o) { L.closeSheet(); onPick(o); } })).addEventListener('dismiss', L.closeSheet);

  root.addEventListener('click', (e) => {
    const p = e.target.closest('[data-p]')?.dataset.p;
    if (p === 'play') { const b = e.target.closest('[data-p]'); const paused = b.dataset.paused === '1'; b.dataset.paused = paused ? '0' : '1'; b.innerHTML = L.icon(paused ? 'pause' : 'play'); }
    if (p === 'skip') { seek.value = 14; update(); L.toast('Intro dilewati. Lumen akan menawarkan ini lagi di episode berikutnya'); }
    if (p === 'rew' || p === 'fwd') { seek.value = +seek.value + (p === 'fwd' ? 3 : -3); update(); }
    if (p === 'cancelnext') nextCard.hidden = true;
    if (p === 'speed') pick('Kecepatan putar', ['0.5x', '0.75x', '1x', '1.25x', '1.5x', '2x'], L.state.settings.speed, (o) => { L.state.settings.speed = o; L.toast(`Kecepatan ${o}`); });
    if (p === 'sub') pick('Subtitle', ['Mati', 'Indonesia', 'English', 'Gaya: besar, latar gelap'], 'Indonesia', (o) => L.toast(`Subtitle: ${o}`));
    if (p === 'quality') pick('Kualitas & server', ['Otomatis', 'Server 1 · 1080p', 'Server 1 · 720p', 'Server 2 · 720p', 'Mirror · 480p'], 'Otomatis', (o) => L.toast(o));
    if (p === 'pip') { L.pip(i, +ep); history.back(); }
    if (e.target.closest('[data-act="lib"]')) L.toggleLibrary(i);
    if (e.target.closest('[data-act="dl"]') && !L.state.downloaded[id]) L.startDownload(i, 1);
  });
};

/* Mini player that persists across navigation. */
L.pip = (i, ep) => {
  document.querySelector('.pip')?.remove();
  const el = document.createElement('div');
  el.className = 'pip';
  el.innerHTML = `<button class="pip-body" data-go="watch/${i.id}/${ep}" aria-label="Buka player">${L.art(i, true)}</button>
    <div class="pip-bar"><span class="sm">${L.esc(i.title)}</span><button class="icon-btn on-dark" aria-label="Tutup mini player">${L.icon('close')}</button></div>`;
  el.querySelector('.pip-bar button').onclick = () => el.remove();
  el.querySelector('.pip-body').onclick = () => { el.remove(); location.hash = `#/watch/${i.id}/${ep}`; };
  document.body.appendChild(el);
};
