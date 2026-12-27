# Fondasi

Sumber kode: `App/Core/DesignSystem/AppColor.swift`, `Spacing.swift`, `App/Shared/Extensions/Font+App.swift`, `App/Shared/Components/PocketLogo.swift` (gerak), `App/Shared/Components/AppTabBar.swift` (haptik).

## Warna

Semua lewat `Color.app...`. Pasangan (terang / gelap), kecuali dicatat lain.

| Token | Terang | Gelap | Pakai untuk |
|---|---|---|---|
| `appPrimary` | #16875A | #2FB57C | Tombol utama, aksi, pemasukan, centang pilihan |
| `appPrimaryText` | #0F6B47 | #2FB57C | Teks hijau kecil di atas chip hijau (kontras 4.5:1) |
| `appBrand` | #16875A | #16875A | Latar splash, login, logo (tetap, tidak berubah di gelap) |
| `appBrandInk` | #0F6B47 | #0F6B47 | Teks di tombol putih di atas `appBrand` |
| `appNight` | #111111 | #111111 | Halaman Pro aktif, aksennya `appCardYellow` |
| `appNightRaised` | #2C2C2E | #2C2C2E | Kartu notifikasi di halaman itu |
| `appNightQuiet` | #B9B9BE | #B9B9BE | Baris kecil di halaman itu |
| `appStitch` | #9CCBB6 | #9CCBB6 | Jahitan kantong dan benang di "Yang baru" |
| `appCardYellow` | #E9AE2B | #E9AE2B | Kartu di gambar jenis Pengeluaran dan Transfer; kartu belakang di logo |
| `appCardPurple` | #472B91 | #472B91 | Kartu tengah di logo, kantong Beranda, dan draf selesai |
| `appCardNavy` | #1A1F71 | #2A5DB0 | Kartu depan di gambar yang sama; navy jadi biru di gelap |
| `appCardBlue` | #2A5DB0 | #2A5DB0 | Kartu di gambar jenis Pemasukan dan Transfer |
| `appCardBehind` | #E7F2ED | #24392F | Kartu kedua di tumpukan draf |
| `appCardFarBehind` | #CFE5DA | #1F4635 | Kartu ketiga di tumpukan draf |
| `appPocket` | #16875A | #2A2A2A | Kantong di halaman dompet dan label dompet default |
| `appPocketStitch` | #9CCBB6 | #2FB57C | Jahitan kantong dompet |
| `appPocketIcon` | #FFFFFF | #2FB57C | Ikon jenis di kantong dan bintang di label default |
| `appPocketText` | #FFFFFF | #EFEFEF | Tulisan di kantong dompet |
| `appPocketInk` | #0F6B47 | #111111 | Tulisan di atas tombol putih di dalam kantong |
| `appPaper` | #F3D48A | #F3D48A | Secarik kertas di kantong |
| `appPaperLine` | #A9781B | #A9781B | Garis tulisan di kertas |
| `appSecondary` | #1FA06B | #3FC98C | Hijau pendukung |
| `appSuccess` | = `appPrimary` | | Status berhasil |
| `appWarning` | #C4610A | #F0913A | Peringatan |
| `appError` | #D93636 | #FF5C5C | Galat, tindakan merusak, hitungan hapus |
| `appText` | #111111 | #EFEFEF | Teks utama |
| `appBody` | #3A3A3C | #D1D1D6 | Teks isi panjang |
| `appTextSecondary` | #6E6E73 | #A3A3A3 | Keterangan, subjudul |
| `appQuietAction` | #55555A | #D0D0D0 | Teks di tombol bergaris jahitan |
| `appTextTertiary` | #A1A1A6 | #787878 | Placeholder, chevron, penunjuk lemah |
| `appBackground` | #FFFFFF | #191919, di sheet #2A2A2A | Latar halaman dan sheet |
| `appCardBackground` | #FFFFFF | #2A2A2A, di sheet #363636 | Latar kartu berkelompok |
| `appFill` | #F2F2F4 | #2A2A2A | Isian abu: kartu pilihan, kolom cari, tombol bulat |
| `appSheetField` | #F2F2F4 | #363636 | Kotak di dalam sheet (kode undangan, info) |
| `appSeparator` | #F2F2F4 | #363636 | Pemisah baris di daftar |
| `appDivider` | #EDEDF0 | #404040 | Pemisah seksi, jalur progres |
| `appBorder` | #D2D2D7 | #505050 | Garis tepi tipis (dipakai hemat) |
| `appInvestment` | #946200 | #E0A93B | Dompet investasi |
| `appInvestmentTint` | #FBF3E2 | #2A2415 | Latar lembut investasi |
| `appIncome` | = `appPrimary` | | Nominal pemasukan |
| `appExpense` | = `appText` | | Nominal pengeluaran (netral, bukan merah) |

Aturan:
- Tangga abu gelap: halaman #191919, isian dan sheet #2A2A2A, kotak di dalam sheet #363636, pemisah #404040, garis tepi #505050. Jangan hitam pekat, jangan `systemBackground`.
- Hanya pemasukan yang diwarnai. Pengeluaran tetap warna teks.
- Teks di atas warna isian memakai warna teks, bukan hijau, kecuali chip hijau (`appPrimaryText`).
- Tint status (notice, sheet): warna nada pada sekitar 9% opasitas; lihat `components.md` (NoticeCard, SmartSheetTone).
- Tidak ada gradien dan bayangan sebagai hiasan. Pengecualian: tumpukan kartu draf (`DraftCardSurface`).

## Tipografi

Satu fungsi: `Font.app(size, weight:)` (system font, SF). Tulisan "Sakuu" di logo selalu gambar (`SakuuWordmark`), bukan teks.

Ukuran yang terpakai di kode, dan perannya:

| Ukuran | Bobot umum | Peran | Catatan pemakaian |
|---|---|---|---|
| 44 | bold | Angka hero (saldo) | `HeroAmount`, 11 pemakaian |
| 34 | bold | Kode undangan, angka besar | mono bila kode |
| 28 | bold | Judul layar hasil (sukses) | |
| 30 | bold | Judul langkah wizard | `header(...)` di wizard |
| 22 | bold | Judul sheet | 59 pemakaian, `tracking(-0.3)` |
| 20 | semibold | Judul seksi besar, ikon baris | |
| 17 | semibold | Tombol utama, nilai baris | |
| 16 | regular / semibold | Isi utama, judul baris | |
| 15 | regular / semibold | Isi, subjudul halaman, tombol kedua | |
| 14 | regular | Isi kecil, subjudul baris | |
| 13 | regular / semibold | Keterangan, caption seksi | ukuran paling sering |
| 12 | regular | Keterangan kecil, lencana | |
| 11 | regular | Label sangat kecil | gunakan hemat |

Aturan: satu ukuran tampilan per layar; angka yang berubah memakai `monospacedDigit`/`CountingText`; judul besar memakai `tracking(-0.3)`; Dynamic Type harus tetap terbaca (lihat `findings.md`, ukuran tetap).

## Jarak

`Spacing`: xs 4, sm 8, md 12, lg 16, xl 24, xxl 32, xxxl 40, huge 48.

Pola berulang:
- Gutter layar kiri-kanan: **24** (`xl`).
- Jarak antar kartu atau pilihan: **12** (`md`).
- Isi dalam kartu: horizontal **16**, vertikal 12-20.
- Tinggi baris daftar: 48-68 (baris Profil minimal 48, baris Workspace 68).
- Tinggi tombol: **52** (utama), area ketuk minimal **44**.
- Ruang bawah di atas tombol bawah layar: 8 atas, 12 bawah; ruang bawah halaman tab 16 setelah baris terakhir (ruang bar sudah di area aman).

## Radius

| Radius | Untuk |
|---|---|
| Kapsul (setengah tinggi) | Tombol, chip, lencana |
| 24 | `NoticeCard` |
| 20 | Kartu pilihan besar, tiket kode |
| 16 | Kartu isian abu, baris pilihan (paling sering, 71 pemakaian) |
| 14 | Kolom isian, kartu info |
| 12 | Kisi ikon, kotak kecil |
| 10 | Chip kecil |
| 29% sisi, `.continuous` | Badge Workspace (squircle) |

Aturan: selalu `style: .continuous` untuk sudut membulat. Jangan memakai radius di luar skala ini tanpa mengubah dokumen.

## Gerak

- Kurva bersama: `Animation.settle(d)` = cubic-bezier(.2,.9,.25,1). Durasi umum 0.3 (paling sering), 0.4, 0.42, 0.5.
- `easeOut(0.2)` untuk perubahan kecil (status, warna).
- Pegas hanya untuk benda yang digerakkan jari atau muncul (`spring(duration: 0.48, bounce: 0.35)` di toast).
- Muncul: `rise(...)` dan `stEnter(index)` (naik dan memudar, berurutan).
- Tekan: `PressScaleStyle` (tombol, kartu) dan `RowPressStyle` (baris daftar: sorotan latar, tidak mengecil).
- Goyang untuk galat isian: `ShakeEffect` (`SetupSteps.swift`).
- Hormati Reduce Motion: gerak ruang berubah menjadi pudar.
- Pintu frekuensi: tab, keyboard, scroll memakai bawaan sistem; jangan dianimasikan ulang.

## Haptik

- `Haptics.add()` impact medium (buka form tambah), `welcome()` success, `logout()` warning (`AppTabBar.swift`).
- Pilihan: `UISelectionFeedbackGenerator` (kartu pilihan, tile ikon).
- Hasil: `UINotificationFeedbackGenerator` success/error (simpan, galat validasi).
- Konfirmasi tahan: `UIImpactFeedbackGenerator(.rigid)`.
- Satu haptik per aksi, bersamaan dengan visual, tidak pernah satu-satunya umpan balik.
