# Lumen

**Lumen** adalah aplikasi media client (Anime, Film, dan Video) untuk **Windows Desktop (x64)** dan **Android**. Seluruh logika inti, penyimpanan lokal, jaringan, dan runtime ekstensi WASM dibangun dengan **Rust**, sedangkan antarmuka dibangun dengan **Flutter**.

Lumen dirilis tanpa ekstensi bawaan dan tanpa server cloud. Sumber konten dipasang langsung oleh pengguna melalui repositori ekstensi bertanda tangan digital.

## Fitur Utama

- **Library & Kategori Fleksibel** — Pisah otomatis untuk Anime, Film, dan Video; kategori kustom (tambah, ubah nama, urutkan dengan drag, hapus), mode multi-pilih, filter sumber/status unduhan, serta deteksi judul duplikat.
- **Pemutar Video Bawaan (`media_kit`)** — Pemilihan resolusi & server, preferensi kualitas default, dukungan subtitle, tombol ulangi pemutaran, lanjutkan menonton otomatis, auto-next, skip intro/outro, Picture-in-Picture (PiP), rotasi otomatis, dan gestur volume/kecerahan di Android.
- **Ekstensi WASM Terisolasi (`wasmi`)** — Setiap ekstensi berjalan di sandbox WASM dengan verifikasi tanda tangan Ed25519 dan checksum SHA-256, mendukung pencarian global, filter dinamis, dan sesi WebView.
- **Download Offline** — Antrean unduhan dengan jeda/lanjut/batal, folder unduhan kustom, serta pemutaran offline langsung dari Library.
- **PC Hub & Sinkronisasi LAN (Opsional)** — Pasangkan HP Android ke PC Windows lewat scan QR di jaringan lokal untuk sinkronisasi Library, riwayat, progres tonton, dan meneruskan/memantau progres unduhan PC secara langsung. Bisa diaktifkan atau dinonaktifkan kapan saja di pengaturan.
- **Pembaruan Otomatis** — Pengecekan pembaruan otomatis lewat GitHub Releases dengan verifikasi SHA-256 dan peluncuran installer otomatis (Windows `.exe` dan Android `.apk`).
- **Privasi & Cadangan** — Dukungan DNS-over-HTTPS (Cloudflare / Quad9 / kustom), penyimpanan cookie sesi terenkripsi di secure storage perangkat (tanpa menyimpan password), serta ekspor/impor cadangan JSON lengkap.

## Unduh & Pasang

Unduh rilis terbaru dari halaman [GitHub Releases](https://github.com/JhonyKurniawan/Lumen/releases/latest):

| Platform | Berkas | Keterangan |
|---|---|---|
| **Windows x64 (Disarankan)** | `Lumen-Setup-<versi>-x64.exe` | Installer Windows (mendukung auto-update) |
| **Windows x64 (Portabel)** | `Lumen-<versi>-windows-x64.zip` | Ekstrak dan jalankan `lumen_app.exe` |
| **Android (HP 64-bit)** | `Lumen-<versi>-android-arm64-v8a.apk` | Untuk mayoritas ponsel Android modern |
| **Android (Emulator / x86_64)** | `Lumen-<versi>-android-x86_64.apk` | Untuk emulator atau perangkat x86_64 |

### Memasang Ekstensi

Lumen tidak menyertakan ekstensi bawaan. Untuk memasang katalog ekstensi resmi:

1. Buka menu **Ekstensi** di aplikasi Lumen.
2. Pilih **Tambah repo** (atau tab **Tersedia**).
3. Masukkan URL indeks repositori berikut:

```text
https://raw.githubusercontent.com/JhonyKurniawan/Lumen-Extenstion/main/repo/index.json
```

4. Pasang ekstensi yang diinginkan dari daftar **Tersedia**.

### Pembaruan Aplikasi

Lumen memeriksa pembaruan otomatis saat dibuka. Anda juga dapat memeriksa secara manual melalui **Setting → Tentang → Cek pembaruan**.

## Struktur Proyek

```text
├── app/        # Aplikasi UI Flutter (Windows & Android)
├── core/       # Workspace Rust (lumen-core, SQLite, WASM host, downloader, PC Hub)
├── scripts/    # Skrip build Rust Android, installer Inno Setup, dan paket rilis
└── docs/       # Spesifikasi produk, desain, arsitektur, dan roadmap
```

## Build dari Source

### Prasyarat
- **Rust** toolchain (`cargo`, target `aarch64-linux-android` & `x86_64-linux-android` untuk Android)
- **Flutter SDK** (dengan dukungan desktop Windows & Android SDK/NDK)
- **Inno Setup 6** (untuk membuat installer `.exe` Windows)

### Langkah Build
1. Bangun core Rust untuk Windows dan Android:
   ```powershell
   cargo build --release --manifest-path core/Cargo.toml
   powershell -ExecutionPolicy Bypass -File scripts/build_android_rust.ps1
   ```
2. Bangun paket rilis (Windows installer, ZIP portabel, Android APK per ABI, dan `release-manifest.json`):
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts/build_release.ps1 -Mode public
   ```
   Untuk build development dengan dukungan OTA APK lewat PC Hub lokal, gunakan `-Mode dev`.

## Dokumentasi

| Dokumen | Ringkasan |
|---|---|
| [docs/PRODUCT.md](docs/PRODUCT.md) | Spesifikasi fitur & keputusan produk |
| [docs/DESIGN.md](docs/DESIGN.md) | Token warna, tipografi, dan pedoman antarmuka |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Arsitektur Rust/Flutter, skema DB, ABI ekstensi, dan PC Hub |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Tahapan pengembangan dan status capaian |
