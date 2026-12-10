# Catatan rilis Lumen

## v0.1.0 (2026-12-07)

Rilis awal lengkap **Lumen** — media client desktop (Windows x64) dan Android (`arm64-v8a`, `x86_64`) dengan core **Rust**, UI **Flutter**, dan ekstensi scraping **WASM (`wasmi`)**.

### Fitur utama
- **Fondasi & desain (F0):** Workspace Rust (10 crate), basis data SQLite 16 tabel bermigrasi otomatis (`lumen-db`), bridge FRB v2, tema terang pastel & gelap sinematik (*Plus Jakarta Sans*), ikon stroke SVG tanpa emoji, dan shell responsif (sidebar desktop, rail tablet, bottom bar mobile).
- **Runtime ekstensi WASM terisolasi (F1):** Verifikasi tanda tangan Ed25519 + SHA-256 (TOFU per repo), batas fuel/memori/timeout `wasmi`, sandbox JS pure-Rust (`boa_engine` 0.22), SDK ekstensi `lumen-ext-sdk`, tool `repo-builder`, serta ekstensi eksternal `otakudesu.wasm` (aplikasi dirilis **tanpa ekstensi bawaan**).
- **UI inti (F2):** Library terpisah per jenis (*Anime / Film / Video*), kategori buatan pengguna per jenis, multi-kategori, kategori virtual **Favorit · sementara** yang muncul/hilang otomatis, Browse + pencarian global, Detail, Video Page, History, Ekstensi, Setting, dan cache cover di disk.
- **Player (F3):** `media_kit` (`libmpv`) dengan switch kualitas & server, subtitle eksternal (ukuran & gaya), skip intro (+85 dtk & posisi yang diingat per judul + auto-skip), auto-next 5 detik dengan batal, kecepatan putar, gesture mobile (kecerahan/volume/seek/double-tap), mini-player & PiP.
- **Download lokal offline (F4):** Antrean persisten (2 judul × 4 segmen), resume MP4 via HTTP `Range` + subtitle sidecar, HLS dengan dekripsi AES-128-CBC ke playlist lokal, auto-delete setelah ditonton (default mati), syarat wajib Library (batal simpan = batal download), dialog hapus file saat hapus dari Library, serta mode offline di Detail.
- **Android native (F5):** APK split ABI (`arm64-v8a` & `x86_64`), PiP native saat menekan Home, `DownloadForegroundService` + `WakeLock` agar unduhan tetap jalan saat layar mati/background, `AndroidKeyStore` AES-256-GCM, serta `rustls-tls-webpki-roots`.
- **PC Hub & sinkron LAN (F6):** Server HTTPS (`axum` + `tokio-rustls` + sertifikat self-signed `rcgen`), mDNS (`_lumen._tcp`), pairing QR sekali pakai (5 menit) dengan pin SHA-256, relay streaming LAN `HubStreamRelay` (HTTP 206 `Range`, chunk 2 MiB), antrean `waiting_pc` otomatis terkirim saat kembali satu Wi-Fi, sinkron HLC + LWW (history append-only), system tray + tutup ke tray (`tray_manager`), dan opsi start bersama Windows.
- **Jadwal & notifikasi (F7):** `lumen-schedule` dengan prediksi median sirkular (toleran 1 outlier telat & perpindahan Minggu→Senin), smart polling (20m di jendela ±3 jam, 4–5j di luar, 24j saat hiatus), status `on_time` / `late` (+12j) / `hiatus` (≥ 3 siklus), timer desktop, `NotificationManager` + `JobScheduler` Android, layar **Jadwal (perkiraan)**, dan notifikasi hanya setelah episode baru benar-benar terdeteksi.
- **Login & history akun opsional (F8):** Cookie sesi in-memory per ekstensi, enkripsi Windows DPAPI (`CryptProtectData`) & `AndroidKeyStore`, `LoginWebViewActivity` native Android (mendukung captcha/2FA oleh pengguna sendiri), tab terpisah History (*Di aplikasi* vs *Dari akun website*), status `login ulang` otomatis pada `auth_required`. **Password tidak pernah diminta, disimpan, atau dicatat di log.**
- **Polish & rilis (F9):** Backup/restore JSON ke file (tanpa cookie/token/password), pengaturan folder download, halaman **Tentang** + lisensi, peningkatan aksesibilitas (target sentuh ≥ 44×44, `Semantics`, audit kontras WCAG AA), skrip installer Windows (`scripts/lumen_windows.iss`), dan dukungan signing release APK via `app/android/key.properties` (tidak di-commit).

### Artefak build
- Windows x64: `app/build/windows/x64/runner/Release/` + paket arsip portabel `dist/Lumen-0.1.0-windows-x64.zip` (dan skrip Inno Setup `scripts/lumen_windows.iss`).
- Android: `app/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` & `app-x86_64-release.apk`. *(Untuk penandatanganan rilis kustom, buat `app/android/key.properties` di luar Git.)*
