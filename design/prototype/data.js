/* Mock data: what extensions would return after scraping, plus local app state. */
window.L = window.L || {};

L.KINDS = [
  { id: 'anime', label: 'Anime' },
  { id: 'film', label: 'Film' },
  { id: 'video', label: 'Video' },
];

L.sources = [
  { id: 'otakudesu', name: 'Otakudesu', kind: 'anime', lang: 'ID', version: '1.0.0', login: false, installed: true },
  { id: 'nimeku', name: 'Nimeku', kind: 'anime', lang: 'ID', version: '0.3.1', login: true, installed: true },
  { id: 'layarkita', name: 'LayarKita', kind: 'film', lang: 'ID', version: '0.2.0', login: true, installed: true },
  { id: 'kliphub', name: 'KlipHub', kind: 'video', lang: 'EN', version: '0.1.4', login: true, installed: true },
  { id: 'sinemaplus', name: 'SinemaPlus', kind: 'film', lang: 'EN', version: '1.1.0', login: false, installed: false },
  { id: 'animeria', name: 'Animeria', kind: 'anime', lang: 'EN', version: '0.9.0', login: true, installed: false, update: false },
];

const T = (id, kind, source, title, hues, extra = {}) => ({ id, kind, source, title, hues, ...extra });

L.items = [
  T('a1', 'anime', 'otakudesu', 'Arunika di Ujung Senja', [210, 260], { eps: 12, aired: 7, status: 'Sedang tayang', year: 2026, genres: ['Drama', 'Slice of life'], schedule: 'Sabtu, sekitar 01.00', rating: 8.6 }),
  T('a2', 'anime', 'otakudesu', 'Penjaga Menara Angin', [160, 205], { eps: 24, aired: 24, status: 'Tamat', year: 2025, genres: ['Fantasi', 'Petualangan'], rating: 8.9 }),
  T('a3', 'anime', 'otakudesu', 'Klub Astronomi Sore', [250, 300], { eps: 12, aired: 5, status: 'Sedang tayang', year: 2026, genres: ['Komedi', 'Sekolah'], schedule: 'Rabu, sekitar 22.30', rating: 7.9 }),
  T('a4', 'anime', 'nimeku', 'Kota Seribu Lentera', [190, 140], { eps: 13, aired: 13, status: 'Tamat', year: 2024, genres: ['Misteri'], rating: 8.2 }),
  T('a5', 'anime', 'otakudesu', 'Rinai Musim Panas', [200, 330], { eps: 12, aired: 9, status: 'Sedang tayang', year: 2026, genres: ['Romansa'], schedule: 'Jumat, sekitar 23.00', rating: 8.1 }),
  T('a6', 'anime', 'nimeku', 'Pedang Bulan Perak', [230, 180], { eps: 25, aired: 25, status: 'Tamat', year: 2023, genres: ['Aksi', 'Fantasi'], rating: 8.4 }),
  T('a7', 'anime', 'otakudesu', 'Kafe di Lantai Tujuh', [280, 220], { eps: 10, aired: 3, status: 'Sedang tayang', year: 2026, genres: ['Slice of life'], schedule: 'Senin, sekitar 20.00', rating: 7.6 }),
  T('a8', 'anime', 'otakudesu', 'Ekspedisi Lautan Kabut', [175, 240], { eps: 24, aired: 11, status: 'Sedang tayang', year: 2026, genres: ['Petualangan'], schedule: 'Minggu, sekitar 18.00', rating: 8.3 }),

  T('f1', 'film', 'layarkita', 'Teduh', [205, 150], { year: 2025, duration: '1j 52m', genres: ['Drama'], rating: 8.0 }),
  T('f2', 'film', 'layarkita', 'Jalan Pulang', [260, 210], { year: 2024, duration: '2j 05m', genres: ['Keluarga'], rating: 7.7 }),
  T('f3', 'film', 'layarkita', 'Sinyal Terakhir', [220, 280], { year: 2026, duration: '1j 47m', genres: ['Fiksi ilmiah'], rating: 8.3 }),
  T('f4', 'film', 'layarkita', 'Rumah di Atas Awan', [150, 200], { year: 2023, duration: '1j 38m', genres: ['Fantasi'], rating: 7.5 }),
  T('f5', 'film', 'layarkita', 'Embun Pagi', [190, 250], { year: 2026, duration: '1j 59m', genres: ['Romansa'], rating: 7.9 }),

  T('v1', 'video', 'kliphub', 'Membuat ramen dari nol dalam 20 menit', [30, 200], { duration: '19:42', channel: 'Dapur Lembut', views: '1,2 jt' }),
  T('v2', 'video', 'kliphub', 'Lofi untuk belajar: hujan di kota tua', [240, 290], { duration: '1:02:10', channel: 'Senyap Studio', views: '890 rb' }),
  T('v3', 'video', 'kliphub', 'Review kamera mirrorless murah 2026', [200, 170], { duration: '14:05', channel: 'Lensa Harian', views: '312 rb' }),
  T('v4', 'video', 'kliphub', 'Jalan kaki sore di Kyoto, tanpa musik', [160, 220], { duration: '48:30', channel: 'Langkah Pelan', views: '2,4 jt' }),
  T('v5', 'video', 'kliphub', 'Cara kerja kompresi video, dijelaskan santai', [210, 260], { duration: '11:18', channel: 'Kode Pelan', views: '156 rb' }),
];

L.synopsis = 'Data ini adalah contoh hasil scraping dari ekstensi. Sinopsis, genre, jadwal, dan daftar episode ditampilkan memakai UI Lumen sendiri, bukan halaman asli website.';

/* App state (would live in SQLite in the real app). */
L.state = {
  route: '',
  theme: 'light',
  view: 'grid',
  sort: 'added',
  filter: 'all',
  filterSource: 'all',
  categories: { anime: ['Lagi ditonton', 'Nanti'], film: [], video: ['Masak'] },
  activeCat: { anime: 'Semua', film: 'Semua', video: 'Semua' },
  library: {
    a1: { cats: ['Lagi ditonton'], added: 5, watched: 9 },
    a2: { cats: [], added: 3, watched: 4 },
    a3: { cats: ['Nanti'], added: 6, watched: 0 },
    a5: { cats: ['Lagi ditonton'], added: 2, watched: 8 },
    a4: { cats: [], added: 1, watched: 2 },
    f3: { cats: [], added: 4, watched: 7 },
    v1: { cats: ['Masak'], added: 2, watched: 6 },
  },
  progress: { a1: { ep: 6, pct: 62 }, a5: { ep: 8, pct: 30 }, f3: { ep: 1, pct: 45 }, v2: { ep: 1, pct: 70 } },
  downloaded: { a1: { 1: 'pc', 2: 'pc', 3: 'pc', 4: 'hp' }, a2: { 1: 'pc' }, f3: { 1: 'pc' } },
  queue: [
    { id: 'a1', ep: 7, pct: 64, where: 'pc' },
    { id: 'a5', ep: 9, pct: 12, where: 'pc' },
    { id: 'f3', ep: 1, pct: 100, where: 'pc', done: true },
    { id: 'v1', ep: 1, pct: 0, where: 'pending' },
  ],
  settings: {
    autoNext: true, autoSkip: false, speed: '1x',
    dlWhereLan: 'pc', dlWhereAway: 'queue', autoDelete: false, autoDeleteDays: 7,
    notifNew: true, notifLate: false, hub: true,
  },
  accounts: { nimeku: false, layarkita: true, kliphub: false },
  historyTab: 'lokal',
  extTab: 'installed',
};

L.item = (id) => L.items.find((i) => i.id === id);
L.source = (id) => L.sources.find((s) => s.id === id);
