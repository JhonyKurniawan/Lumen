# Lumen: Arsitektur Teknis

Baca dulu [PRODUCT.md](PRODUCT.md) (apa yang dibangun) dan [DESIGN.md](DESIGN.md) (tampilan). Pilihan library di bawah adalah **rekomendasi awal**. Kalau ternyata ada yang tidak jalan (misalnya di Android), boleh diganti asalkan alasannya dicatat di §12 *Decision log*.

## 1. Gambaran besar

```mermaid
flowchart TD
    subgraph Flutter["app/ (Flutter, Dart)"]
        UI["UI: Library, Browse, History, Ekstensi, Setting"]
        Player["Player: media_kit (libmpv)"]
        WV["WebView login: flutter_inappwebview"]
        Plat["Platform: tray, notifikasi, PiP, foreground service, secure storage"]
    end
    UI --> FRB["flutter_rust_bridge v2"]
    FRB --> Core
    subgraph Rust["core/ (Cargo workspace)"]
        Core["lumen-core: API facade"]
        Core --> DB["lumen-db: SQLite"]
        Core --> Net["lumen-net: HTTP + cookie per ekstensi"]
        Core --> Host["lumen-ext-host: runtime WASM (wasmi) + QuickJS"]
        Core --> DL["lumen-download: HLS/MP4"]
        Core --> Hub["lumen-hub: server/klien LAN"]
        Core --> Sync["lumen-sync: HLC + change log"]
        Core --> Sched["lumen-schedule: prediksi rilis + smart polling"]
    end
    Host --> Ext["extensions/*.wasm"]
```

Prinsip:
- **Semua logika ada di Rust.** Flutter hanya UI dan integrasi platform (player, WebView, tray, notifikasi, PiP, secure storage, service Android).
- Satu codebase untuk Windows dan Android. Perbedaan platform dibatasi di folder `app/lib/platform/`.
- Core tidak tahu apa pun tentang website tertentu. Semua pengetahuan soal website ada di ekstensi.

## 2. Struktur repo

```
/
├─ docs/                     PRODUCT, DESIGN, ARCHITECTURE, ROADMAP
├─ design/prototype/         prototype HTML (referensi visual, bukan kode produksi)
├─ core/                     Cargo workspace
│  └─ crates/
│     ├─ lumen-core/         API publik untuk Flutter (FRB), orkestrasi
│     ├─ lumen-model/        tipe data bersama (Media, Episode, VideoSource, …) + serde
│     ├─ lumen-db/           rusqlite (bundled) + migrasi
│     ├─ lumen-net/          reqwest (rustls), cookie store per ekstensi, rate limit
│     ├─ lumen-ext-host/     loader & runtime ekstensi, host functions, verifikasi tanda tangan
│     ├─ lumen-ext-sdk/      SDK untuk ekstensi (dipakai saat compile ke wasm)
│     ├─ lumen-download/     antrean & downloader HLS/MP4
│     ├─ lumen-hub/          server HTTPS LAN (PC) + klien (HP), mDNS, pairing
│     ├─ lumen-sync/         hybrid logical clock, change log, merge
│     └─ lumen-schedule/     prediksi jadwal, smart polling, deteksi episode baru
├─ extensions/
│  ├─ otakudesu/             crate ekstensi → otakudesu.wasm
│  ├─ resolvers/             crate resolver host video bersama (dipakai banyak ekstensi)
│  └─ tools/repo-builder/    membuat index.json + tanda tangan
└─ app/                      proyek Flutter (windows + android)
```

## 3. Model data inti (`lumen-model`)

```rust
enum MediaKind { Anime, Film, Video }            // bisa ditambah Manga, Novel nanti

struct MediaRef   { source_id: String, id: String, kind: MediaKind, title: String,
                    cover_url: Option<String>, url: String }
struct MediaDetails { reference: MediaRef, synopsis: Option<String>, genres: Vec<String>,
                    status: Option<String>, year: Option<u16>, rating: Option<f32>,
                    duration: Option<String>, uploader: Option<String>,
                    schedule_hint: Option<ScheduleHint> }   // jadwal resmi kalau website menyediakan
struct Episode    { id: String, number: f32, title: Option<String>, released_at: Option<i64> }
struct VideoSource { url: String, kind: StreamKind /* Hls | Mp4 */, quality: Option<String>,
                    server: String, headers: Vec<(String, String)>, subtitles: Vec<Subtitle> }
struct Subtitle   { url: String, lang: String, label: String, format: String }
struct Page<T>    { items: Vec<T>, has_next: bool }
```

Film dan Video memakai `episodes()` yang mengembalikan satu item. Dengan begitu downloader, history, dan progress hanya punya satu jalur.

## 4. Database (`lumen-db`, SQLite)

```sql
-- konten yang pernah dilihat/disimpan (cache metadata dari ekstensi)
media(id INTEGER PK, source_id, remote_id, kind, title, cover_url, url, details_json,
      updated_at, UNIQUE(source_id, remote_id))
episode(id INTEGER PK, media_id FK, remote_id, number REAL, title, released_at,
        UNIQUE(media_id, remote_id))

-- library
library_entry(media_id PK FK, added_at, last_watched_at)
category(id INTEGER PK, kind, name, sort_order, UNIQUE(kind, name))
library_category(media_id FK, category_id FK, PRIMARY KEY(media_id, category_id))

-- tontonan
progress(episode_id PK FK, position_ms, duration_ms, completed INTEGER, updated_at)
history(id INTEGER PK, media_id FK, episode_id FK, position_ms, watched_at, device_id)
skip_mark(media_id PK FK, intro_start_ms, intro_end_ms, outro_start_ms, updated_at)

-- download
download(id INTEGER PK, episode_id FK, location TEXT /* 'pc'|'hp' */, state TEXT
         /* queued|waiting_pc|downloading|paused|done|failed */, quality, server,
         path, bytes_done, bytes_total, error, created_at, finished_at)

-- jadwal
release_observation(media_id FK, episode_number REAL, detected_at)   -- untuk prediksi
schedule_state(media_id PK FK, predicted_weekday, predicted_minute, confidence,
               status /* on_time|late|hiatus */, next_check_at)

-- ekstensi & setting
extension(id PK, name, version, kinds_json, abi_version, enabled, repo_url, sha256,
          settings_json /* termasuk base_url override */)
repo(url PK, name, public_key)
setting(key PK, value_json)

-- sinkron
change_log(seq INTEGER PK, entity, entity_key, payload_json, hlc TEXT, device_id)
peer(device_id PK, name, token_hash, cert_fingerprint, last_sync_hlc)
```

Aturan penting:
- **"Favorit" tidak disimpan.** Ia adalah kategori virtual = `library_entry` per `kind` yang tidak punya baris di `library_category`. UI menampilkan chip "Favorit · sementara" hanya kalau hasil query itu tidak kosong. Dengan begitu aturan "muncul/hilang otomatis" selalu benar tanpa logika tambahan.
- Nama kategori "Favorit" dicadangkan (tidak boleh dibuat pengguna).
- Setiap tulisan ke tabel yang ikut sinkron (`library_entry`, `category`, `library_category`, `progress`, `history`, `skip_mark`) juga menulis `change_log` dalam transaksi yang sama.
- Cookie/token login **tidak** masuk SQLite (lihat §7).

## 5. Sistem ekstensi

### 5.1 Runtime
- Ekstensi = modul WASM `wasm32-unknown-unknown` yang dijalankan **wasmi** (interpreter pure Rust, jalan sama di Windows dan Android).
- Batasan per panggilan: **fuel** (batas instruksi), batas memori (misal 64 MB), dan timeout dinding (misal 20 detik). Ekstensi tidak punya akses file atau jaringan kecuali lewat host functions.
- Pemanggilan dijalankan di thread pool blocking (`tokio::task::spawn_blocking`), jadi UI tidak pernah tertahan.

### 5.2 ABI (versi `1`)
Data lintas batas = **JSON UTF-8** di memori linear.

Ekspor wajib dari guest:
```
lumen_abi_version() -> u32                       // = 1
lumen_alloc(len: u32) -> u32
lumen_dealloc(ptr: u32, len: u32)
lumen_call(method_ptr, method_len, input_ptr, input_len) -> u64   // (ptr << 32) | len, berisi JSON Result
```

Import dari host (modul `"lumen"`), semuanya input/output JSON:

| Fungsi | Guna |
|---|---|
| `http_fetch(req) -> resp` | method, url, headers, body; host menambahkan cookie sesi ekstensi, user-agent, rate limit. Respons: status, headers, body (teks/base64), url akhir |
| `js_eval(code, input) -> string` | Menjalankan JS di **QuickJS** (rquickjs) yang terisolasi (tanpa jaringan/file, batas memori & waktu). Untuk membuka script "packer"/obfuscation di host video |
| `kv_get(key)` / `kv_set(key, value)` | Penyimpanan kecil per ekstensi (cache token, dsb) |
| `setting_get(key)` | Membaca setting ekstensi (misal `base_url`) |
| `log(level, msg)` | Log ke konsol debug Lumen |
| `now_ms()` | Waktu sekarang |

Parsing HTML, regex, base64, dan AES dilakukan **di dalam ekstensi** memakai crate Rust biasa (`scraper`, `regex`, `base64`, `aes`/`cbc`), yang dibungkus `lumen-ext-sdk`.

### 5.3 Method yang dipanggil host (`method` di `lumen_call`)

| Method | Input | Output | Wajib |
|---|---|---|---|
| `manifest` | – | id, name, version, lang, kinds, capabilities, base_url default, setting yang tersedia | ya |
| `home` | page | daftar section (Sorotan, Populer, Terbaru, …) berisi `MediaRef` | ya |
| `popular` / `latest` | page | `Page<MediaRef>` | ya |
| `search` | query, filters, page | `Page<MediaRef>` | ya |
| `filters` | – | definisi filter (genre, status, …) | opsional |
| `details` | media id | `MediaDetails` | ya |
| `episodes` | media id | `Vec<Episode>` | ya |
| `videos` | episode id | `Vec<VideoSource>` | ya |
| `related` | media id | `Vec<MediaRef>` | opsional (Video) |
| `schedule` | – | jadwal rilis dari website | opsional |
| `login_info` | – | URL login, URL/cookie penanda sudah login | kalau `capabilities.login` |
| `account_history` | page | riwayat dari akun website | kalau `capabilities.account_history` |
| `push_progress` | episode id, posisi | ok/err | kalau `capabilities.push_progress` |

Error dikembalikan sebagai `{ "error": { "kind": "network|parse|auth_required|challenge|not_found", "message": … } }`. Kalau `auth_required` atau `challenge`, UI menawarkan membuka WebView agar pengguna login atau menyelesaikan challenge sendiri. Lumen **tidak** mengakali anti-bot.

### 5.4 SDK (`lumen-ext-sdk`)
Menyediakan: macro `lumen_extension!` yang menghasilkan ekspor ABI dan dispatch method ke trait `Extension`, wrapper `http::get/post`, helper `html::select`, `js::eval`, `kv`, `settings`, serta tipe dari `lumen-model`. Target: satu ekstensi baru cukup mengimplementasi trait tanpa menyentuh ABI.

### 5.5 Resolver host video
Situs seperti Otakudesu menaruh video di beberapa host embed. Logika ekstrak per host ditaruh di `extensions/resolvers` (crate library yang ikut dikompilasi ke ekstensi), supaya bisa dipakai ulang oleh ekstensi lain.

### 5.6 Repo, tanda tangan, kesehatan
- `index.json`: daftar `{id, name, version, abi_version, kinds, url_wasm, sha256, signature}` + `public_key` repo.
- Tanda tangan **ed25519** atas sha256 file wasm. Saat repo ditambahkan pertama kali, public key-nya disimpan (trust on first use). Ekstensi yang tanda tangannya tidak cocok **ditolak**.
- `abi_version` yang tidak didukung → ekstensi ditandai "perlu update aplikasi".
- Tiap ekstensi punya **tes fixture**: HTML contoh yang disimpan di `extensions/<id>/fixtures/`, diuji di host native (`cargo test`) tanpa jaringan. Ada juga tes "live" opsional yang bisa dijalankan manual.
- Di aplikasi: kalau panggilan ekstensi gagal parse berulang kali, ekstensi diberi status **"bermasalah"** di menu Ekstensi.

## 6. Player (Flutter)

- **media_kit** (libmpv) di Windows dan Android: HLS, MP4, subtitle eksternal (SRT/VTT/ASS), header HTTP per sumber, kecepatan.
- Sumber putar ditentukan core lewat `resolve_playback(episode)`: file lokal HP → URL streaming Hub PC → `videos()` online.
- Skip: core menyimpan `skip_mark` saat pengguna melompat di 0–3 menit pertama, lalu menawarkannya di episode berikutnya. Tombol "+85 dtk" selalu ada di awal episode.
- Auto-next: hitung mundur 5 detik saat posisi ≥ durasi − 5 detik (atau saat outro dimulai kalau `skip_mark` punya outro).
- Gesture (mobile): geser vertikal kiri = kecerahan, kanan = volume, geser horizontal = seek, ketuk dua kali = ±10 detik.
- **PiP:** Android memakai PiP native (`supportsPictureInPicture` di Activity + plugin/Platform Channel); desktop memakai jendela mini *always-on-top* (window_manager). Di dalam aplikasi ada mini-player saat pindah halaman.
- Progress disimpan ke core setiap ~10 detik dan saat pause/keluar.

## 7. Login & sesi

1. UI membuka `flutter_inappwebview` ke `login_info.url` (halaman asli website).
2. Setelah penanda login terdeteksi (URL/cookie dari `login_info`), cookie domain itu diambil lewat CookieManager.
3. Cookie disimpan di **flutter_secure_storage** (Windows Credential Manager / Android Keystore) dengan key `session:<extension_id>`.
4. Saat startup dan setelah login, Flutter mengirim cookie ke core (`set_session(ext_id, cookies)`), dan core memasukkannya ke cookie store ekstensi itu di memori.
5. Respons `auth_required` → status "login ulang" di Setting dan History akun.

Password tidak pernah melewati Lumen; yang diambil hanya cookie sesi.

## 8. Download (`lumen-download`)

- Antrean persisten di tabel `download`, dengan konkurensi default 2 judul × 4 segmen.
- **MP4:** HTTP range, bisa dilanjutkan (resume).
- **HLS:** parse playlist (`m3u8-rs`), pilih varian sesuai kualitas, unduh segmen paralel, dukung AES-128, simpan sebagai folder berisi `index.m3u8` lokal + segmen. Remux ke MP4 adalah peningkatan nanti.
- Subtitle diunduh ke samping file video.
- Lokasi file: folder yang bisa diatur (default `Videos/Lumen` di PC, penyimpanan aplikasi di Android), dengan struktur `<kind>/<source>/<judul>/<episode>`.
- **Android:** selama download berjalan, aktifkan foreground service (misal `flutter_foreground_task`) dengan notifikasi progress.
- **Hapus otomatis** (kalau diaktifkan): job harian yang menghapus file episode `completed` yang sudah lebih tua dari N hari sejak selesai ditonton.
- Hapus judul dari Library yang punya file → UI bertanya apakah file ikut dihapus.

## 9. PC Hub & sinkron

### 9.1 Peran
- Build desktop menjalankan `lumen-hub` **server** di dalam proses aplikasi. Saat jendela ditutup, aplikasi pindah ke **system tray** (`tray_manager` + `window_manager`) dan hub tetap jalan. Ada opsi "jalankan saat Windows mulai".
- Build Android menjalankan `lumen-hub` **klien**.

### 9.2 Penemuan & pairing
- mDNS (`mdns-sd`) service `_lumen._tcp` di LAN.
- Server HTTPS (`axum` + `rustls`) memakai sertifikat self-signed (`rcgen`) yang dibuat sekali.
- **Pairing:** PC menampilkan QR berisi `{host, port, cert_sha256, pairing_code (sekali pakai, 5 menit)}`. HP memindai, menyambung dengan **pin sertifikat** = `cert_sha256`, lalu mengirim `pairing_code` dan menerima `device_token` (disimpan di secure storage; di PC disimpan hash-nya di `peer`).
- Semua request berikutnya: TLS dengan sertifikat yang di-pin + header `Authorization: Bearer <device_token>`.

### 9.3 Endpoint (v1)

| Endpoint | Guna |
|---|---|
| `POST /v1/pair` | Tukar pairing code dengan device token |
| `GET /v1/status` | Nama PC, ruang disk, versi |
| `POST /v1/downloads` | HP meminta PC mengunduh (media + episode + kualitas). PC menjalankan `videos()` sendiri |
| `GET /v1/downloads` | Status antrean di PC |
| `GET /v1/library/files` | Daftar episode yang tersedia di PC |
| `GET /v1/files/{download_id}/...` | Streaming file/HLS dengan dukungan Range |
| `GET /v1/sync/changes?since=<hlc>` | Ambil perubahan |
| `POST /v1/sync/changes` | Kirim perubahan |
| `GET /v1/schedule/updates?since=` | Hasil deteksi episode baru dari PC |

### 9.4 Aturan sinkron
- Setiap perubahan entitas yang ikut sinkron diberi **Hybrid Logical Clock** (`physical_ms`, `counter`, `device_id`). Merge = **last-writer-wins per entitas** berdasarkan HLC.
- `history` bersifat append-only (gabungkan, hapus duplikat per `(device_id, id)`).
- Sinkron berjalan saat HP menemukan PC, lalu berkala selama terhubung.
- Download yang diminta saat PC tidak terjangkau disimpan di HP dengan state `waiting_pc`, lalu dikirim ke PC begitu hub terdeteksi (kalau setting = "Antrekan ke PC").

## 10. Jadwal & notifikasi (`lumen-schedule`)

- Setiap kali `episodes()` dipanggil untuk judul di Library, episode baru dicatat di `release_observation`.
- **Prediksi:** jadwal resmi dari `schedule`/`schedule_hint` kalau ada. Kalau tidak, ambil median hari & menit dari 3–5 observasi terakhir; `confidence` naik kalau observasinya konsisten.
- **Smart polling:** `next_check_at` = tiap 15–30 menit di jendela ±3 jam sekitar prediksi, tiap 4–6 jam di luar jendela, dan tiap 24 jam kalau status `hiatus`.
- **Notifikasi** (`flutter_local_notifications`) hanya saat episode baru benar-benar terdeteksi. Notif "terlambat" opsional.
- Status: lewat dari prediksi + 12 jam → `late`; ≥ 3 siklus tanpa rilis → `hiatus`.
- Android: polling lewat WorkManager (minimal ~15 menit, bisa ditunda OS). Desktop: timer di core selama aplikasi/tray hidup. Kalau HP satu jaringan dengan PC, hasil dari PC dipakai lebih dulu.

## 11. API core untuk Flutter (garis besar)

```
init(app_dir, device_name) / shutdown()
// ekstensi
list_repos, add_repo(url), list_extensions(installed|available), install(id), update(id), uninstall(id), set_enabled(id, bool), extension_settings(id), set_extension_setting(id, key, value)
// browse
home(ext), popular(ext, page), latest(ext, page), search(ext, q, filters, page), search_global(kind, q), details(ext, id), episodes(ext, id), related(ext, id), schedule(ext)
// library
library(kind, category|All|Favorit, sort, filter) , categories(kind), create_category(kind, name), rename_category, delete_category, reorder_categories,
add_to_library(media, categories[]), set_categories(media, categories[]), remove_from_library(media, delete_files: bool), continue_watching(kind)
// playback
resolve_playback(episode) -> {source, local|hub|online, headers, subtitles, skip_mark}, save_progress(episode, pos, dur), save_skip(media, ...)
// history
history_local(kind, page), history_account(ext, page)
// download
enqueue_download(episode, quality?, where?), downloads(kind), pause/resume/cancel(download_id)
// sesi
set_session(ext, cookies), clear_session(ext), session_status(ext)
// hub & sync
hub_status(), hub_pairing_qr() [PC], hub_pair(qr_payload) [HP], peers(), forget_peer(id), sync_now()
// setting
get_settings(), set_setting(key, value)
// event stream (Rust → Flutter)
events(): DownloadProgress, ExtensionHealth, NewEpisode, HubConnected/Disconnected, SyncDone, SessionExpired
```

## 12. Decision log

| Tanggal | Keputusan | Alasan |
|---|---|---|
| 2026-12-07 | Core Rust + UI Flutter (FRB v2) | Pengguna ingin Rust; Flutter memberi UI mobile & player (media_kit) paling matang |
| 2026-12-07 | Ekstensi Rust → WASM, runtime wasmi | Aman (sandbox), satu binary untuk semua platform, pure Rust di Android |
| 2026-12-07 | ABI JSON + host functions minimal (+QuickJS) | Sederhana; parsing di sisi ekstensi; QuickJS untuk host video ber-obfuscation |
| 2026-12-07 | "Favorit" = kategori virtual | Aturan muncul/hilang otomatis selalu konsisten |
| 2026-12-07 | Sinkron LAN, PC sebagai pusat, HLC + LWW | Tanpa server cloud; tahan selisih jam antar-device |
| 2026-12-07 | Build `lumen_core.dll` Windows lewat CMake custom target di `app/windows/CMakeLists.txt` + `flutter_svg` untuk ikon stroke & logo | Lebih ringkas & deterministik di Windows (tanpa boilerplate plugin tambahan); ikon SVG 1:1 dengan `design/prototype/icons.js` |
| 2026-12-07 | Integrasi Android (PiP native, `DownloadForegroundService` + WakeLock, `AndroidKeyStore` AES-256-GCM) via Kotlin `MethodChannel` + `rustls-tls-webpki-roots` di `lumen-net` | Menghindari konflik plugin deprecated (`security-crypto`/AGP 8/SDK 36), menjaga ukuran APK kecil, dan memastikan sertifikat TLS bekerja di Android 14/15 (APEX CA store) |
| 2026-12-07 | Ganti `rquickjs` → `boa_engine` 0.22 (`default-features = false`) untuk host function `js_eval` | Pure Rust tanpa `libclang`/C `bindgen`, karena `rquickjs-sys` tidak menyediakan binding prebuilt untuk target `aarch64-linux-android` & `x86_64-linux-android`; mendukung batas iterasi loop, rekursi, stack, dan timeout identik di Windows + Android |
| 2026-12-07 | Tambah `HubStreamRelay` loopback HTTP (`127.0.0.1:0`, chunk 2 MiB Range) di `lumen-hub` | `media_kit`/`libmpv` tidak mendukung custom SHA-256 certificate pinning `rustls` secara langsung; relay lokal meneruskan request `Range`/`HEAD` lewat TLS ter-pin + Bearer token sehingga semua lalu lintas LAN tetap terenkripsi & hemat RAM saat seek file besar |
| 2026-12-07 | Notifikasi episode baru & polling periodik Android lewat `NotificationManager` + `JobScheduler` di Kotlin `MethodChannel` (`EpisodeNotifications.kt`) | Konsisten dengan integrasi Android F5 tanpa dependensi plugin tambahan; nol risiko konflik AGP/SDK sambil tetap mendukung channel terpisah `lumen_episodes` dan interval minimum OS ≥ 15 menit |
| 2026-12-07 | Penyimpanan aman lintas-platform: `AndroidKeyStore` AES-256-GCM (Android) + Windows DPAPI `CryptProtectData` (Rust `lumen-core/src/session.rs`), dan WebView login native Android (`LoginWebViewActivity.kt`) | Menggantikan `flutter_secure_storage` / `flutter_inappwebview` yang rawan konflik CMake/AGP; password tidak pernah melewati atau disimpan Lumen — hanya cookie sesi terenkripsi per-pengguna OS |
| 2026-12-10 | Vendor lokal `media_kit_video` 1.3.1 di `app/third_party/media_kit_video` via `dependency_overrides` | `AndroidVideoController.widListener()` bawaan `media_kit_video` 1.3.1 memanggil `player.seek(Duration.zero)` setiap kali surface Android terpasang/resize sehingga membatalkan resume durasi di HP dan menimpa progress menjadi 0%; patch lokal mempertahankan `player.state.position` dan menghormati properti `start` yang sedang berjalan |

*(Tambahkan baris di sini setiap kali mengganti library/pendekatan.)*
