# Lumen: Keputusan Produk

Dokumen ini adalah sumber kebenaran untuk **apa** yang dibangun. Teknisnya ada di [ARCHITECTURE.md](ARCHITECTURE.md), tampilan di [DESIGN.md](DESIGN.md), dan urutan kerja di [ROADMAP.md](ROADMAP.md). Referensi visual: [`design/prototype/index.html`](../design/prototype/index.html).

## 1. Ringkasan

Lumen adalah media client untuk desktop (Windows) dan Android. Aplikasinya **tidak punya konten sendiri**. Semua konten datang dari **ekstensi** yang dipasang pengguna; satu ekstensi mewakili satu website. Ekstensi melakukan scraping penuh, dan Lumen menampilkan hasilnya dengan **UI native milik Lumen**. Lumen bukan browser yang membuka halaman website.

## 2. Jenis konten

| Jenis | Klik item | Struktur |
|---|---|---|
| Anime | Detail → daftar episode → player | Series → Episode |
| Film | Detail (sinopsis, pilih server/kualitas) → player | Single (bisa beberapa server/part) |
| Video | Langsung ke halaman player ala YouTube + video terkait | Single, ada uploader/channel |

- Jenis ditentukan ekstensi; tiap item yang dikembalikan ekstensi membawa `kind`.
- Manga/novel **tidak** termasuk sekarang, tetapi model data harus generik supaya bisa ditambah nanti.
- Video: cukup simpan video; **tidak ada** fitur ikuti channel.

## 3. Navigasi

- 5 menu: **Library, Browse, History, Ekstensi, Setting**.
- Mobile: bottom navigation. Desktop/tablet: sidebar; di desktop lebar, Library punya sub-menu Anime / Film / Video.
- Di dalam Library, Browse, History, dan pencarian ada **tab jenis** (Anime | Film | Video) yang bisa digeser di mobile. Tab jenis yang tidak punya ekstensi terpasang disembunyikan, dan tab terakhir diingat.
- Bahasa UI: **Bahasa Indonesia**.

## 4. Library

- Dipisah per jenis. **Kategori buatan pengguna juga per jenis** (kategori Anime tidak muncul di Film).
- Satu judul boleh berada di **beberapa kategori**.
- **Kategori "Favorit" sementara (per jenis):**
  1. Saat "Tambah ke Library", kalau jenis itu punya kategori, muncul pilihan kategori (boleh pilih lebih dari satu atau tidak sama sekali), plus input "buat kategori baru".
  2. Judul yang disimpan **tanpa kategori** otomatis tampil di "Favorit".
  3. "Favorit" **hilang sendiri** saat tidak ada judul tanpa kategori, dan muncul lagi saat dibutuhkan.
  4. "Favorit" tidak bisa di-rename. Kalau mau permanen, pengguna membuat kategori sendiri.
- Baris **"Lanjutkan menonton"** di atas Library, mengikuti tab jenis yang aktif.
- **Urutkan:** nama, tanggal ditambahkan, terakhir ditonton. **Filter:** semua / sudah diunduh / belum diunduh, per ekstensi.
- Tampilan **grid/list** bisa diganti (di Library dan Setting).
- Menghapus judul yang punya file unduhan → **tanya dulu** apakah file ikut dihapus.

## 5. Browse & pencarian

- Browse menampilkan daftar website (ekstensi terpasang) per jenis → pilih → **beranda native Lumen** dari data ekstensi: Sorotan, Populer, Terbaru, Jadwal (anime), dan pencarian di website itu.
- **Pencarian global**: satu kolom yang mencari di semua ekstensi jenis aktif; hasil dikelompokkan per website.

## 6. Download & PC Hub

- Halaman **Downloads = antrean proses saja** (tab per jenis). Judul yang sudah selesai diputar dari Library jenisnya, dan otomatis memutar file lokal tanpa internet.
- **Syarat download:** judul harus ada di Library. Kalau belum, muncul dialog pilih kategori dulu; **batal simpan = batal download**.
- **PC Hub:** aplikasi desktop bisa jalan di **system tray** walau jendela ditutup, dan menyediakan antrean download, streaming file ke HP lewat LAN, serta sinkron.
  - Setting "Saat satu jaringan dengan PC": **PC** (default) / **HP** / **Tanya tiap kali**.
  - Setting "Saat PC tidak terjangkau": **Antrekan ke PC** (default, dikirim saat satu jaringan lagi) / **Langsung di HP**.
  - Badge episode: **Di HP** / **Di PC** / online. Urutan putar: file di HP → file di PC (kalau terjangkau) → stream online.
  - Pairing HP ↔ PC sekali lewat **scan QR**.
- **Hapus otomatis setelah ditonton:** ada di Setting, **mati secara default** (opsi 1/3/7/14/30 hari), supaya bisa ditonton ulang.

## 7. Sinkron antar device

- Library, kategori, progress, dan history lokal disinkronkan antara HP dan PC saat satu jaringan. PC menjadi pusat.
- Tanpa server cloud. Akses dari luar rumah (misal lewat Tailscale) adalah opsi nanti.

## 8. Login website & history akun

- Setting → Akun website → daftar ekstensi yang mendukung login → **WebView login** halaman asli; pengguna mengisi sendiri (termasuk captcha/2FA).
- Lumen hanya menyimpan **cookie/token sesi** secara terenkripsi (Windows Credential Manager / Android Keystore). Password tidak pernah disimpan.
- History punya **dua tab terpisah**: "Di aplikasi" (lokal) dan "Dari akun website" (diambil lewat ekstensi).
- Mengirim progress ke akun website bersifat **opsional per ekstensi** dan dikerjakan paling akhir. Kalau rumit untuk website tertentu, lewati.
- Lumen **tidak** mengakali anti-bot (Cloudflare dsb). Kalau ada challenge, pengguna menyelesaikannya sendiri di WebView.

## 9. Player

Wajib: skip intro/outro, auto-play episode berikutnya (hitung mundur 5 detik), pilih kualitas & server, subtitle (pilih track, ukuran, gaya), gesture swipe (kecerahan kiri, volume kanan, seek horizontal), kecepatan putar, **picture-in-picture**.

- **Skip intro:** tombol "+85 detik" ditambah Lumen mengingat posisi skip pengguna per judul dan menawarkannya di episode berikutnya. Setting "Lewati intro otomatis" memakai posisi yang diingat. Data komunitas (AniSkip) opsional nanti.

## 10. Notifikasi episode baru

1. **Prediksi jadwal** (tidak memicu notif "sudah rilis"): jadwal resmi dari ekstensi kalau ada; kalau tidak ada, median hari+jam dari 3–5 deteksi rilis terakhir. Ditampilkan berlabel **"perkiraan"**.
2. **Notif "Episode X sudah rilis"** hanya dikirim setelah episode **benar-benar terdeteksi** di daftar episode ekstensi.
3. **Smart polling:** cek lebih sering di sekitar jam perkiraan, jarang di luar itu. Kalau lewat perkiraan dan belum ada, status jadi "Terlambat" (notif terlambat opsional, default mati). Setelah beberapa minggu tanpa rilis, dianggap hiatus.
4. Kalau PC Hub menyala, PC yang rajin mengecek, dan HP mengambil hasilnya saat satu jaringan.

## 11. Ekstensi

- Ditulis dalam **Rust → WASM** per website yang didukung.
- Didistribusikan lewat **repo** (`index.json` di URL, misal GitHub). Di menu Ekstensi pengguna menambah URL repo, lalu memasang, memperbarui, menghapus, atau menonaktifkan ekstensi.
- Ekstensi pertama: **Otakudesu** (`https://otakudesu.blog/`). Base URL bisa diubah dari setting ekstensi karena domainnya sering pindah.
- Aplikasi dirilis **tanpa ekstensi bawaan**.

## 12. Identitas

- Nama: **Lumen**. Tema: *Soft Cinematic Minimalism, Modern Elegant*. Mode terang (pastel) + mode gelap sinematik. Detail di [DESIGN.md](DESIGN.md).
- Distribusi Android: **APK sideload** (bukan Play Store).

## 13. Catatan risiko

- Scraping bisa melanggar ToS website, dan konten tanpa lisensi menjadi tanggung jawab pengguna. Karena itu ekstensi dipisah dari aplikasi.
- Struktur website dan host video berubah sewaktu-waktu, sehingga ekstensi perlu tes dan update rutin (lihat ARCHITECTURE §5.6).
