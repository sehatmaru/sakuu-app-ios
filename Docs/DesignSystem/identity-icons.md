# Identitas dan ikon

## Logo

Tiga kartu di dalam satu saku, empat jahitan, satu chip. File sumber: artifact "Branding Sakuu".

| Aset | File | Pakai untuk |
|---|---|---|
| Logo beranimasi | `PocketLogo.swift` | Pembuka, login, kunci app di atas `appBrand`; menyimpan setup, selesai setup, dan Pro aktif lewat `PocketCelebration` (warna kantong dan kartu depan ikut layarnya) |
| Logo lengkap | `Assets.xcassets/SakuuLogo` | Kepala laporan PDF. Latar putih atau mint muda |
| Tulisan "Sakuu" | `SakuuWordmark` (putih), `SakuuWordmarkGreen` | Pembuka dan login; kaki laporan PDF |
| Ikon app di dalam layar | `SakuMark` | Langganan, status Pro, contoh catat otomatis |
| Ikon app | `AppIcon.appiconset` (terang, tinted) | Layar utama iOS. Mode gelap memakai ikon terang; entri gelapnya jangan dihapus, nanti iOS menggelapkan sendiri |
| Hijau merek | `appBrand` / `BrandGreen.colorset` | Latar pembuka dan login |

Aturan:
- Tulisan "Sakuu" sebagai logo selalu dari file, tidak diketik ulang. Font merek tidak lagi ikut di app.
- Saku putih hanya di atas `appBrand`; saku hijau di atas putih atau mint muda.
- Di latar gelap kartu navy menjadi biru (`appCardNavy` sudah mengurusnya).
- Sisakan jarak selebar satu chip di semua sisi. Terkecil: logo lengkap 32, gambarnya saja 24. Di bawah itu pakai tulisannya saja.
- Tanpa bayangan, gradien, kemiringan, atau warna lain; urutan kartu kuning, ungu, navy.

## Ikon

- **Sistem ikon: SF Symbols** (outline). Jangan mencampur keluarga ikon lain di satu layar. Tidak ada emoji di tampilan.
- Ukuran umum: ikon baris 20, ikon kartu pilihan 21-26, ikon tombol 15-17, chevron 13 semibold.
- Warna: ikon sekunder `appTextSecondary`; ikon aktif/dipilih `appPrimary`; ikon destruktif `appError`; ikon di atas warna isian: putih.
- Ikon baris menu tidak boleh kembar antar baris (contoh: Workspace `building.2`, Ajak teman `person.2`).
- Chevron `chevron.right` (13, semibold, `appTextTertiary`) untuk baris yang membuka halaman.

## Avatar dan badge

| Komponen | File | Bentuk | Catatan |
|---|---|---|---|
| `InitialsAvatar` | `InitialsAvatar.swift` | Lingkaran | Foto profil, atau inisial putih di atas `appPrimary` (default 34) |
| `WalletIconView` / `WalletIconBadgeView` | `WalletIconView.swift`, `Models/WalletIcon.swift` | Lingkaran atau kotak | Logo bank dan e-wallet dari `Assets.xcassets` (bca, gopay, ovo, dan lainnya); dompet kustom: teks pendek di atas warna preset |
| `WalletSwatch` | `TransactionRowView.swift` | Kotak membulat | Warna dompet |
| `CategorySwatch` | `CategorySwatch.swift` | Ikon kategori di ruang 24 | `appTextSecondary` |
| `WorkspaceBadge` | `Features/Workspace/Views/WorkspaceViews.swift` | Lingkaran (daftar), squircle (wizard) | Ikon atau foto di atas warna Workspace; Pribadi abu |

Badge Workspace di wizard memakai squircle (radius 29% sisi, `.continuous`): 76 untuk langkah nama, 84 langkah tampilan, 96 layar sukses. Daftar Workspace masih lingkaran; lihat `findings.md`.

## Warna kategori, dompet, Workspace

Palet preset ada di `WalletIcon.presetColors` dan `WorkspaceStyle.color(...)`. Satu keluarga abu (hangat atau dingin, tidak dicampur). Warna baru harus lolos kontras putih di atasnya.
