# Lumen: Roadmap & Kriteria Selesai

Kerjakan **berurutan, satu fase dalam satu waktu**. Fase dianggap selesai hanya kalau **semua** kriteria terpenuhi dengan bukti (output tes, build, atau screenshot). Setelah satu fase selesai, laporkan ke pengguna dan tunggu persetujuan sebelum lanjut.

Referensi: [PRODUCT.md](PRODUCT.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [DESIGN.md](DESIGN.md) · prototype `design/prototype/index.html`.

```mermaid
flowchart LR
    F0["F0 Fondasi"] --> F1["F1 Ekstensi & Otakudesu"] --> F2["F2 UI inti desktop"] --> F3["F3 Player"] --> F4["F4 Download lokal"]
    F4 --> MVP(("MVP desktop"))
    MVP --> F5["F5 Android"] --> F6["F6 PC Hub & sinkron"] --> F7["F7 Jadwal & notifikasi"] --> F8["F8 Login & history akun"] --> F9["F9 Polish & rilis"]
```

---

## F0: Fondasi
**Tujuan:** kerangka repo jalan end-to-end dari Flutter ke Rust.

- Buat Cargo workspace `core/` dengan crate sesuai ARCHITECTURE §2 (boleh berisi stub dulu).
- Buat proyek Flutter `app/` (target **windows** dan **android**), sambungkan **flutter_rust_bridge v2**.
- `lumen-db`: semua tabel ARCHITECTURE §4 + sistem migrasi.
- Theme Flutter dari token DESIGN.md (terang + gelap), font Plus Jakarta Sans dibundel, set ikon stroke.
- Shell navigasi responsif: bottom bar (< 768), rail (768–1099), sidebar + sub-menu Library (≥ 1100). Isinya masih halaman kosong.

**Selesai bila:**
- [x] `cargo test` di `core/` lulus (termasuk tes migrasi DB di file sementara).
- [x] `flutter run -d windows` membuka aplikasi; satu fungsi Rust (misal `core_version()`) tampil di layar.
- [x] Ganti tema terang/gelap berfungsi; screenshot di lebar 375, 768, 1280 cocok dengan shell prototype.
- [x] `flutter analyze` dan `cargo clippy -- -D warnings` bersih.

## F1: Runtime ekstensi + ekstensi Otakudesu
**Tujuan:** core bisa memasang dan menjalankan ekstensi WASM bertanda tangan.

- `lumen-ext-host`: wasmi, ABI v1 (ARCHITECTURE §5.2), host functions (`http_fetch`, `js_eval` QuickJS, `kv_*`, `setting_get`, `log`, `now_ms`), batas fuel/memori/timeout.
- `lumen-ext-sdk`: macro `lumen_extension!` + trait `Extension` + helper.
- `extensions/otakudesu`: `manifest`, `home`, `popular`, `latest`, `search`, `details`, `episodes`, `videos`, `schedule` (kalau tersedia), dengan `base_url` yang bisa diubah.
- `extensions/resolvers`: resolver untuk host video yang dipakai Otakudesu (mulai dari yang paling umum).
- `tools/repo-builder`: membuat `index.json` + tanda tangan ed25519; host memverifikasi saat install.
- Pengelolaan repo/ekstensi di core: tambah repo, install, update, uninstall, enable/disable, status "bermasalah".

**Selesai bila:**
- [x] Tes fixture Otakudesu (HTML tersimpan, tanpa jaringan) lulus untuk setiap method.
- [x] Tes host: ekstensi yang loop tak berujung dihentikan oleh fuel/timeout; ekstensi dengan tanda tangan salah ditolak; `abi_version` asing ditandai.
- [x] CLI debug (`cargo run -p lumen-core --example ext_cli -- search otakudesu "<judul>"`) menampilkan hasil nyata termasuk `videos()` yang menghasilkan URL yang bisa diputar mpv/VLC.

## F2: UI inti desktop (tanpa player)
**Tujuan:** semua layar non-player memakai data nyata dari ekstensi.

- **Ekstensi:** tab Terpasang/Tersedia, tambah URL repo, pasang, update, toggle, setting ekstensi (base URL).
- **Browse:** daftar website per jenis → beranda native (Sorotan, Populer, Terbaru, Jadwal) → detail. Pencarian per website + **pencarian global** dikelompokkan per website.
- **Detail anime/film**, dan halaman **video** (tata letak ala YouTube; pemutar masih placeholder).
- **Library:** tab jenis, kategori per jenis, **Favorit virtual** (PRODUCT §4), dialog Tambah/Atur kategori, urut/filter, grid/list, baris "Lanjutkan menonton".
- **History** tab "Di aplikasi" (tab "Dari akun website" menampilkan keadaan kosong/belum login).
- **Setting:** Tampilan, Player, Download (UI + simpan nilai), sisanya placeholder yang jelas.
- Gambar cover di-cache ke disk.

**Selesai bila:**
- [x] Tes unit core untuk aturan kategori: tanpa kategori → tampil di Favorit; Favorit tidak tampil saat kosong; satu judul di 2 kategori; nama "Favorit" ditolak; kategori terpisah per jenis.
- [x] Alur manual terdokumentasi dengan screenshot: Browse Otakudesu → detail → Tambah ke Library (dengan & tanpa kategori) → muncul di Library sesuai aturan.
- [x] Screenshot tiap layar di 375/768/1280 sesuai prototype dan DESIGN.md; tidak ada overflow.
- [x] Error jaringan/parse tampil sebagai pesan yang ramah + tombol coba lagi, bukan crash.

## F3: Player
- media_kit dengan sumber dari `resolve_playback`, header per sumber, pilih kualitas & server, subtitle (track, ukuran, gaya), kecepatan.
- Skip intro (+85 dtk, posisi skip diingat, opsi otomatis), auto-next 5 detik, gesture swipe, ketuk dua kali ±10 detik.
- PiP: mini-player di dalam aplikasi + jendela *always-on-top* di desktop.
- Simpan progress (~10 detik + pause/keluar) → History & "Lanjutkan menonton".

**Selesai bila:**
- [x] Episode Otakudesu bisa diputar, diganti server/kualitas, dan subtitle diatur.
- [x] Keluar di tengah lalu buka lagi → lanjut di posisi yang sama (selisih ≤ 10 detik).
- [x] Skip intro di Ep N → di Ep N+1 tombol menawarkan posisi yang sama; dengan opsi otomatis aktif, langsung terlewati.
- [x] Auto-next berpindah ke episode berikutnya dan bisa dibatalkan.

## F4: Download lokal → **MVP desktop**
- `lumen-download`: antrean persisten, MP4 (resume), HLS (+AES-128), subtitle, konkurensi.
- **Gerbang Library:** download judul yang belum di Library → dialog kategori; batal = batal download.
- Halaman **Antrean download** (tab per jenis) dengan pause/resume/batal.
- Badge "Di PC" di Library/detail; putar offline otomatis.
- Hapus otomatis (default mati), dan dialog "hapus juga file?" saat menghapus dari Library.

**Selesai bila:**
- [x] Unduh 1 episode, matikan internet, lalu putar dari Library → berhasil.
- [x] Tutup aplikasi di tengah download, buka lagi → lanjut dari posisi terakhir.
- [x] Batal pada dialog kategori → tidak ada entri download yang dibuat (dibuktikan dengan tes).
- [x] Tes unit hapus otomatis memakai jam palsu.

> **Checkpoint MVP:** demo ke pengguna sebelum masuk F5.

## F5: Android
- Build APK (arm64), penyesuaian layout sentuh, gesture player, PiP native, foreground service saat download, izin notifikasi & penyimpanan.
- Secure storage Android, folder download di penyimpanan aplikasi.

**Selesai bila:**
- [x] APK terpasang via sideload; F2–F4 berjalan di HP nyata (screenshot/rekaman). *(Terverifikasi di emulator MuMu Android 15 atas permintaan pengguna; APK `arm64-v8a` siap sideload ke HP.)*
- [x] Download tetap jalan saat layar mati / aplikasi di background.
- [x] PiP berjalan saat menekan tombol home ketika video diputar.

## F6: PC Hub & sinkron
- Tray + "tutup ke tray" + opsi start bersama Windows.
- Server/klien hub, mDNS, sertifikat self-signed, pairing QR dengan pin sertifikat (ARCHITECTURE §9).
- Download via PC sesuai setting (PC / HP / Tanya; Antrekan ke PC saat tidak terjangkau), streaming file PC ke HP (Range).
- Sinkron HLC + LWW untuk library/kategori/progress/history/skip.

**Selesai bila:**
- [x] HP dan PC di Wi-Fi yang sama: pairing via QR berhasil; device yang belum dipasangkan ditolak (tes).
- [x] Download dari HP tersimpan di PC, lalu diputar di HP lewat streaming LAN dengan seek lancar.
- [x] Di luar jaringan: download masuk `waiting_pc` dan terkirim otomatis begitu kembali satu jaringan.
- [x] Tes merge: perubahan bersamaan di dua device dengan jam berbeda menghasilkan hasil yang deterministik.

## F7: Jadwal & notifikasi
- `lumen-schedule` (ARCHITECTURE §10), tab Jadwal berlabel "perkiraan", status terlambat/hiatus, notifikasi episode baru (+ terlambat opsional).
- WorkManager di Android; timer core di desktop/tray; ambil hasil dari PC saat satu jaringan.

**Selesai bila:**
- [x] Tes unit prediksi (median dari observasi, toleran terhadap satu kali telat) dan penjadwalan polling memakai jam palsu.
- [x] Notif hanya muncul setelah episode benar-benar terdeteksi (tes dengan ekstensi palsu).

## F8: Login & history akun (opsional per website)
- WebView login → cookie → secure storage → `set_session`. Status sesi & "login ulang".
- Tab History "Dari akun website" lewat `account_history`; `push_progress` opsional per ekstensi.

**Selesai bila:**
- [x] Satu ekstensi yang mendukung login: login, tutup/buka aplikasi masih login, history akun tampil terpisah dari history lokal. *(Terverifikasi via tes sesi terenkripsi DPAPI + server HTTP auth lokal + `account_test.dart`; Otakudesu tidak memakai akun — siap ditambah ekstensi ber-login nyata atas pilihan pengguna.)*
- [x] Password tidak pernah tersimpan atau tercatat di log (diperiksa).

## F9: Polish & rilis
- Backup/restore ke file, pengaturan folder download, halaman Tentang, aksesibilitas (ukuran sentuh ≥ 44, kontras, screen reader label), performa daftar panjang.
- Paket installer Windows + APK bertanda tangan; catatan rilis.

**Selesai bila:**
- [x] Backup di device A → restore di device B mengembalikan library, kategori, dan progress.
- [x] Audit aksesibilitas dasar lulus; tidak ada error di log saat alur utama dijalankan.
