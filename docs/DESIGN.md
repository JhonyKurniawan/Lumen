# Lumen: Design System

Referensi visual hidup: [`design/prototype/`](../design/prototype/index.html), yang diturunkan dari token di dokumen ini. Kalau implementasi Flutter berbeda dari prototype, dokumen ini yang menang.

## 1. Arah visual

*Soft Cinematic Minimalism, Modern Elegant.* Lembut, lapang, tenang; poster dan thumbnail menjadi "warna" utama layar, dan chrome UI tetap tipis. Mode terang memakai palet pastel; mode gelap memakai versi sinematik.

## 2. Warna

### Palet sumber (dari pengguna)
`#EAF2F8` sky-50 · `#B8D3E8` sky-200 · `#AFA3D6` lavender · `#A8CDB5` mint · `#34495E` ink

### Token semantik

| Token | Terang | Gelap | Pemakaian |
|---|---|---|---|
| `bg` | `#EAF2F8` | `#10161F` | Latar halaman |
| `surface` | `#F7FAFD` | `#172030` | Panel, sidebar, sheet, bottom bar |
| `surface2` | `#DCE8F2` | `#1F2A3C` | Track tab, hover, tombol sekunder |
| `line` | `#CCDCEA` | `#2A3850` | Divider 1px, border chip/input |
| `text` | `#34495E` | `#EAF2F8` | Teks utama |
| `textMuted` | `#55697C` | `#A3B4C6` | Teks sekunder (lolos WCAG AA 4.5:1) |
| `accent` | `#AFA3D6` | `#AFA3D6` | Isian highlight (pill nav aktif, progress) |
| `accentInk` | `#5A4E94` | `#C9C0EC` | Teks/ikon aksen, switch aktif, link |
| `strong` | `#34495E` | `#AFA3D6` | Tombol utama, chip terpilih |
| `onStrong` | `#FFFFFF` | `#1A1530` | Teks di atas `strong` |
| `success` | `#A8CDB5` | `#A8CDB5` | Badge "Di PC/Di HP", download selesai |
| `successInk` | `#2F6B48` | `#A8CDB5` | Teks status sukses |
| `danger` | `#B54848` | `#E08A8A` | Aksi hapus |
| `scrim` | ink 38% | hitam 62% | Di belakang sheet/dialog |

Aturan:
- `accent` (lavender) **tidak boleh** dipakai sebagai warna teks di atas latar terang, karena kontrasnya kurang. Pakai `accentInk`.
- Player selalu gelap (`#0B0F16`) di kedua tema, dengan kontrol putih dan aksen lavender.
- Gunakan warna hanya lewat token, tanpa hex lepas di widget.

## 3. Tipografi

- Satu keluarga: **Plus Jakarta Sans** (400, 600, 700, 800), dibundel sebagai asset (jangan ambil dari Google Fonts saat runtime).
- Skala:

| Token | Ukuran | Berat | Pemakaian |
|---|---|---|---|
| `display` | 28 (mobile) / 28–35 (desktop) | 800 | Judul halaman (Library, Browse…), judul detail |
| `heading` | 22 | 700 | Judul section |
| `body` | 15 | 400–700 | Teks umum; label & tombol dibedakan lewat **berat**, bukan ukuran |
| `small` | 13 | 400–600 | Meta, caption, label nav |

- Tracking judul: −0.02em. Angka memakai tabular figures. Teks tidak pernah lebih kecil dari 13.
- Label UI memakai **sentence case**, tidak ALL CAPS.

## 4. Bentuk, jarak, bayangan

| Token | Nilai |
|---|---|
| `radiusLg` | 20 (panel, hero, kartu "lanjutkan") |
| `radiusMd` | 14 (poster, list item) |
| `radiusSm` | 10 (input kecil, thumbnail list) |
| `radiusPill` | 999 (tab, chip, tombol) |
| Spasi dasar | kelipatan 4; padding halaman 16 (mobile) / 28 (tablet) / 40 (desktop) |
| Bayangan | `0 10 30 -14` ink 35% (terang), hitam 70% (gelap) |

## 5. Breakpoint & layout

| Lebar | Navigasi | Grid poster (min lebar kolom) |
|---|---|---|
| < 768 | Bottom bar 5 item (ikon dalam pill 56×30 + label) | 118 |
| 768–1099 | Rail sidebar 88px (ikon + label kecil) | 150 |
| ≥ 1100 | Sidebar 240px, Library punya sub-menu jenis | 150 |

- Poster 2:3, thumbnail video 16:9 (grid min 220).
- Halaman video: ≥ 1100 dua kolom (player + "Video terkait" 360px).
- Setting: ≥ 1100 dua kolom.

## 6. Komponen

- **Tab (segmented):** track `surface2`, item terpilih `surface` + bayangan. Dipakai untuk jenis konten, sub-tab, dan pilihan setting (pengganti radio button).
- **Chip kategori:** border `line`; terpilih = `strong`/`onStrong`. Chip **Favorit sementara** memakai **border putus-putus** dan label "Favorit · sementara".
- **Kartu poster:** cover dengan badge pojok kiri atas (Di HP/Di PC, warna `success`), progress bar 4px di dasar cover (lavender), judul 2 baris + 1 baris meta muted.
- **Kartu "Lanjutkan menonton":** thumbnail 16:9 + judul + "Episode N · xx%", scroll horizontal.
- **List item:** thumbnail kecil, judul tebal, meta muted, aksi di kanan.
- **Panel setting:** grup dengan divider 1px; baris = ikon muted + judul tebal + deskripsi kecil + kontrol (switch / segmented / select / tombol).
- **Bottom sheet** (mobile) / **dialog tengah** (≥ 768): radius 24, grab handle di mobile.
- **Toast:** pill gelap di atas bottom bar.
- **Player overlay:** gradasi atas & bawah, tombol play bulat 72 dengan blur, seek bar lavender, pill "Lewati intro +85 dtk" di kanan atas seek bar, kartu "Episode berikutnya dalam 5 detik", mini-player PiP di pojok kanan bawah.
- **Ikon:** set stroke SVG 24px, garis 1.8, ujung bulat (Lucide di Flutter cocok). **Tidak boleh emoji.**

## 7. Gerak

- Durasi 140–240ms, easing `cubic-bezier(0.22, 1, 0.36, 1)`.
- Animasikan hanya transform/opacity. Sheet naik dari bawah, toast fade + naik.
- Hormati pengaturan "kurangi animasi" dari OS.

## 8. Logo

Ikon: kotak membulat (radius 18/64) bergradasi sky-200 → lavender → mint, berisi segitiga play putih, cincin putih tipis 55%, dan titik "kilau" kecil di kanan atas. Wordmark "Lumen" 800, tracking −0.03em. SVG sumber ada di `design/prototype/icons.js` (`L.logo`).

## 9. Teks UI (contoh baku)

Tambah ke Library · Simpan & download · Lanjutkan Ep N · Lewati intro +85 dtk · Antrean download · Di aplikasi / Dari akun website · Favorit · sementara · Jadwal (perkiraan) · Saat satu jaringan dengan PC · Antrekan ke PC.
