# Komponen

Semua di `App/Shared/Components/` kecuali dicatat. Kolom "Kapan" adalah aturan pakai.

## Tombol

| Komponen | File | Bentuk | Kapan |
|---|---|---|---|
| `PrimaryButton` | `PrimaryButton.swift` | Kapsul hijau, tinggi 52 (`height` 50 di paywall layar kecil), label 17 semibold; abu saat nonaktif | Satu aksi utama penuh lebar di layar (bukan sheet) |
| **`SmartSheetFooter`** | `SmartSheet.swift` | **Grup tombol standar** (lihat bawah) | Semua sheet dan semua layar dengan dua pilihan |
| `EmptyStateButton` | `QuietUI.swift` | Kapsul, `isSecondary` untuk abu | Aksi di status kosong dan gagal |
| `NoticeButton` | `NoticeCard.swift` | Kapsul kecil | Aksi di dalam notice |
| Tombol bulat | (lokal) | Lingkaran 40, `appFill` | Kembali, tutup |
| Tombol teks | (lokal) | Teks 15 semibold `appPrimary` atau `appTextSecondary` | Aksi tersier ("Lihat semua ikon", "Muat ulang kode") |

### Grup tombol standar (keputusan pemilik)

`SmartSheetFooter(primary:, secondary:)`:
- Satu baris, rasio **1 : 3** (kiri : kanan), jarak 12, tinggi 50 (`RatioRow`).
- **Kiri = batal atau tombol kedua: teks saja, tanpa latar** (16 medium, `appTextSecondary`).
- **Kanan = aksi utama: kapsul berisi** (17 semibold, putih di atas `appPrimary`).
- Variasi aksi utama: `destructive` (merah), `ink` (hitam di terang, putih di gelap, untuk aksi tenang), `dimmed` (tampak mati tapi tetap bisa diketuk untuk menunjukkan apa yang kurang), `isBusy` (spinner).
- Tanpa `secondary`: satu kapsul penuh. Tanpa `primary`: satu tombol teks penuh.
- Tidak ada grup tombol dengan latar abu di kiri, dan tidak ada dua kapsul berisi bersebelahan.
- Satu aksi utama per layar. Aksi tersier berupa teks.

## Isian dan pilihan

| Komponen | File | Catatan |
|---|---|---|
| Kolom isian | (lokal di wizard, `appFill`, radius 14, tinggi 54) | Fokus: garis `appPrimary` 1.5; galat: `appError` plus pesan 13 di bawah |
| `appTextFieldStyle()` | `Core/DesignSystem/TextFieldStyle.swift` | Lama (abu sistem, radius 12): jangan dipakai di layar baru |
| `FilterChip` | `FilterChip.swift` | Chip filter |
| `SegmentBar`, `SegmentTrack` | `QuietUI.swift`, `PocketLogo.swift` | Pilihan beberapa segmen; segmen progres |
| `AmountKeyboard` | `AmountKeyboard.swift` | Papan angka nominal |
| `PaydayDayPicker`, `PaydaySheet` | `PaydayPicker.swift` | Pilih tanggal gajian (kisi 7 kolom) |
| Kartu pilihan | (lokal di wizard: `choiceCard`) | Ikon, judul 16-18, subjudul 14, bulatan centang; tidak dipilih opasitas 0.55 |

## Baris dan kartu

| Komponen | File | Catatan |
|---|---|---|
| `row(icon:title:subtitle:)` | `Features/Profile/Views/ProfileView.swift` | Baris menu: ikon 20, judul 16, nilai di kanan 15 sekunder, chevron |
| `TransactionRowView` | `TransactionRowView.swift` | Baris transaksi. `showsDayOnly` untuk daftar satu kategori: di bawah nama hanya tanggal, avatar hanya untuk catatan orang lain. `isDense` untuk halaman Transaksi: jarak atas bawah 11 (biasa 14), avatar hanya untuk catatan orang lain. Kolom kanan selebar isinya, paling lebar 190 (transfer dan bayar tagihan paling sempit 150); nama transaksi dipotong paling akhir |
| `NoticeCard` | `NoticeCard.swift` | Kartu notice Beranda: lencana bulat, judul, pesan, maksimal dua aksi, tutup. Radius 24, tanpa garis dan bayangan, nada = tint 9% (`critical` merah, `warning` oranye, `neutral` hijau) |
| `SectionHeader` | `QuietUI.swift` | Judul seksi |
| Kolom catat (`SmartTrackerHomeOverlay`) | `SmartTrackerHome.swift` | Kapsul Liquid Glass tinggi 56, margin 16, jarak 8 di atas tab, di semua tab. Diam: +, kolom ketik, gambar, mikrofon, lalu draf kalau ada; begitu ada teks, gambar dan mikrofon diganti tombol kirim. Tombol dan gambar kecil lingkaran 40 (`captureCircle`). Naik ke atas keyboard saat menulis, sembunyi saat kolom lain memakai keyboard dan di halaman yang didorong |
| `glassCapsule()`, `fadesUnderBars()` | `AppTabBar.swift` | Kaca iOS 26 dengan warna abu di mode gelap (`regularMaterial` di iOS 18-25, warna padat dengan garis saat Reduce Transparency); isi halaman tab blur (iOS 26 `safeAreaBar`, sebelumnya `ultraThinMaterial` bermask, padat saat Reduce Transparency) dan memudar di belakang kolom catat dan tab. Ruang bar sudah termasuk di area aman halaman; tambahkan 16 setelah baris terakhir |
| `fillsBehindKeyboard()` | `AppTabBar.swift` | Latar halaman yang punya kolom ketik, sampai ke belakang sudut bulat keyboard. `.background(Color.appBackground)` berhenti di tepi keyboard dan sudutnya jadi hitam di mode gelap |
| `ExpandButton` | `QuietUI.swift` | Kapsul `appFill` tinggi 44: "Lihat semua (N)" / "Tampilkan lebih sedikit", membuka daftar di tempat |
| `SpendingCalendarGrid(home:)` | `SpendingCalendarGrid.swift` | Kalender belanja Beranda (`home`): hari bisa dipilih, seminggu atau seperiode, tinggi sel 50. Bentuk ringkas tanpa `home` (sel 42) tidak dipakai lagi sejak Statistik baru, tanggal 12, nominal 11, radius 10, tanpa legenda |
| `SpendingDayCell(day:amount:shade:isSelected:isCompact:)` | `SpendingCalendarGrid.swift` | Satu hari di kalender belanja, dipakai Beranda dan Transaksi. `shade`: `.level(0...4)`, `.income` (`appPrimary` 20%), `.future`, `.loading` |
| `WeekCalendar(days:focus:flow:isVisible:onPick:onSwipe:)` | `Features/Transactions/Views/TransactionHero.swift` | Kalender Transaksi: satu minggu per halaman, digeser mendatar sampai minggu transaksi pertama, menempel di atas saat digulir. Tidak pernah mengubah daftar sendiri; ketukan dan geseran diteruskan ke halaman. `DayFocus.selected` satu-satunya sumber hari terpilih |
| `TransactionHero` | `Features/Transactions/Views/TransactionHero.swift` | Periode, lalu Keluar dan Masuk (`HeroAmount` medium, `isShort`) yang juga menjadi filter: yang tidak dipilih 32%. Selisih dan Cicilan di bawahnya |
| `TransactionDayHeader`, `TransactionListRow` | `Features/Transactions/Views/TransactionListView.swift` | Kepala hari 13 sekunder dengan total, dan baris yang bisa digeser untuk hapus. Dipakai daftar dan hasil cari |
| `RangeCalendar(from:to:onTap:)` | `Features/Transactions/Views/TransactionFilterSheet.swift` | Satu bulan untuk memilih rentang: ketuk awal, lalu akhir. Ujung `appText`, di antaranya `appSheetField` |
| `HomeHero`, `WalletsPocket` | `Features/Dashboard/Views/HomeHero.swift` | Total Beranda dengan kantong samping mengintip 36 pt di tepi kanan (tinggi 54, area ketuk 44x60). Ketuk saldo atau kantong, atau tarik kantong ke kiri 84 pt, membuka Dompet. Petunjuk sekali per peluncuran sampai tarikan pertama berhasil, mati saat Reduce Motion |
| `PocketFace(level:size:wakesEveryTime:)` | `PocketFace.swift` | Wajah kantong yang mengikuti `FinancialHealth.Level`: 80 ke atas tertawa (hijau), 60 senyum (oranye), 40 datar, di bawahnya cemberut (merah), nil terpejam (abu). 36 di Beranda, 60 di sheet batas aman, 84 di Kesehatan finansial. Bangun sekali per peluncuran (0,5 dtk), atau setiap kali muncul dengan `wakesEveryTime`; langsung diam dengan Reduce Motion |
| `PocketDrawing(level:stage:size:color:stitch:)` | `PocketFace.swift` | Gambar kantong saja, tanpa aturan skor. Dipakai `PocketFace` dan `DraftsDoneView` |
| `ReleaseCards(cards:inSheet:)` | `ReleaseCards.swift` | Hal baru satu versi, satu kartu per hal: `appFill`, radius 20, tinggi minimum 152, semua sama tinggi. Digeser mendatar, lebar 208 (sheet 224, `appSheetField`); satu kartu saja selebar ruang. Ikon ikut modul (`ReleaseModule`: Dompet, Transaksi, Budget, dan seterusnya), sama dengan ikon modul itu di app. Teks ikut ukuran teks HP |
| `ReleasePocket(paper:width:)` | `ReleaseCards.swift` | Kantong dengan secarik kertas untuk "Yang baru": 44 di halaman, 60 di sheet. `paper` 0 = kertas tersembunyi. Tanpa wajah, wajah hanya `PocketFace` |
| `BudgetPocket(icon:left:color:width:)` | `BudgetPocket.swift` | Satu budget sebagai kantong, lebar 66: isi = sisa. Hijau di bawah 80% terpakai, `appWarning` 80% sampai habis, `appError` kosong saat lewat (`BudgetFigures`). Bagian kosong 13% warna. Isi bergerak ke nilai baru 0,5 dtk, diam saat Reduce Motion. `PocketOutline` putus-putus = belum diatur. Tanpa wajah. Tanpa `icon` untuk kantong kecil (lebar 36 di deret periode, 52 di Budget baru dan Ubah budget, 72 di samping nominal). `left: nil` = garis putus-putus, belum ada nominal. `isPlain` = kantong abu: belum dipilih, atau kategori tanpa budget. `usedFrom` = sisa sebelum satu transaksi: bagian yang dipakainya terlihat sebagai pita 30% di atas isi. |
| `TransactionForm` | `Features/Transactions/Views/TransactionForm.swift` | Kerangka Tambah dan Detail transaksi: tombol bulat 44 dan pilihan jenis (16, jahitan hijau 2,5), nominal ultraLight 54/46/41/36 dengan kantong 72, satu kalimat 15, kategori (kantong 50) atau dua kartu dompet, dompet dan tanggal, catatan. Tepi 24. Isi di bawah catatan milik halaman masing-masing. `glance` hanya untuk sheet di Detail budget: pendek (judul, nominal, kantong, kalimat, dompet, tanggal) dan penuh, bagian lain melipat dengan `.folded` |
| `FormAmount`, `CategoryPockets` | `Features/Transactions/Views/TransactionForm.swift` | Nominal ultraLight 54/46/41/36 dengan "Rp" 21 dan kursor, serta empat kantong kategori 50 dan "Lainnya". Yang terpilih naik 4 dan namanya bergaris jahitan 30 (`stitched`); tanpa budget kantongnya hijau penuh. Dipakai `TransactionForm` dan form tagihan berulang; kartu draf hanya memakai `FormAmount` dengan `fixedSize` |
| `TransactionTypeTabs`, `TransferWallets`, `IncomePocket` | `Features/Transactions/Views/TransactionForm.swift` | Pilihan jenis dengan jahitan hijau 2,5; dua kartu dompet transfer 122; kantong pemasukan. Dipakai Tambah, Detail, dan halaman Kategori (`name` untuk Pengeluaran / Pemasukan) |
| `DraftCard`, `DraftCardShell`, `DraftSource` | `Features/SmartTracker/Views/DraftCard.swift` | Kartu di halaman Draf: tinggi paling besar 438, radius 32, margin dalam 26. Nominal 58, satu baris masalah 14 (`Draft.issues`), lalu baris 46 (42 di layar kecil) dengan ikon di kolom 24: judul, jenis, kategori, dompet, tanggal. Yang wajib dan kosong berwarna `appWarning` dengan ikon putus-putus. Keterangan di kanan baris: "Lewat Rp…" `appError` atau "Default". Ulangi dan Cicil hanya tampil kalau sudah terpasang. Sumber 66 di bawah jahitan. Dompet kosong dibaca lewat `Draft.resolved(with:)`, tidak pernah disimpan |
| `DraftActions` | `Features/SmartTracker/Views/DraftCard.swift` | Dua tombol bulat 66 (56 di layar kecil) di bawah tumpukan draf, milik kartu di depan. Kanan abu-abu selama ada yang kurang tapi tetap bisa diketuk, lalu hijau dan memantul sekali saat lengkap |
| `DraftTypeSheet`, `DraftKindIcon` | `Features/SmartTracker/Views/DraftTypeSheet.swift` | Sheet Jenis transaksi dengan gambar kantong yang bergerak sekali, dan versi kecil 30 x 33 yang diam untuk baris jenis |
| `DraftCardSurface(depth:)` | `Features/SmartTracker/Views/DraftCard.swift` | Latar kartu tumpukan: putih di depan, `appCardBehind` lalu `appCardFarBehind` ke belakang. Garis tepi 1 dan satu-satunya bayangan kartu (hitam 7%, radius 30, turun 10) |
| `TransactionPlanButtons` | `Features/Transactions/Views/TransactionForm.swift` | Tombol teks Ulangi dan Cicil. Salah satu aktif = yang lain redup dan ketukannya memberi toast |
| `TransactionOutlook` | `App/Models/TransactionOutlook.swift` | Aturan kalimat di bawah nominal: kategori belum dipilih, limit, saldo minus, sisa budget, saldo, transfer dan aset. Satu kalimat, satu nada |
| `AmountCursor(color:height:)` | `QuietUI.swift` | Kursor berkedip di samping nominal, diam saat Reduce Motion. Bawaan hijau 44; di atas kartu dompet memakai warna tulisan kartu |
| `BudgetAmountPage`, `BudgetPeriodTile` | `Features/Budgets/Views/BudgetAmountPage.swift` | Halaman mengetik nominal budget, dipakai Budget baru dan Ubah budget: label 15, nominal ultraLight 54 (46/40/34 untuk 7/8/9 digit), kantong 72, satu kalimat dua baris, lalu deret periode (ubin 112, kantong 52) dari layarnya masing-masing, dan `AmountPad`. |
| `BudgetPeriodStrip(items:picked:isLoading:isVisible:onPick:onReachEnd:)` | `BudgetPeriodStrip.swift` | Baris kantong 36 untuk memilih periode, terbaru di kiri. Kartu 112, yang terpilih berlatar `appFill` radius 18. Dipakai Detail budget dan Riwayat budget |
| `BudgetTile`, `BudgetCardView`, `BudgetLayoutSwitch` | `BudgetListView.swift` | Satu budget sebagai kantong atau baris, dan tombol penggantinya. Dipakai Budget dan Riwayat budget, pilihannya sama (`budgetShowsList`) |
| `BudgetCourseChart(course:isEstimate:isVisible:picked:)` | `BudgetCourseChart.swift` | Total belanja satu budget yang tumbuh selama periode, dengan garis batas titik-titik. `appText` di bawah batas, `appError` di atasnya. Bentuk garis dihaluskan (`BudgetCourse.line`), semua angka tetap data asli. Geser ke samping memilih hari lewat `picked`. Label batas pindah ke bawah kanan saat garis lewat batas lebih awal. Garis tergambar dari kiri ke kanan 0,7 dtk saat muncul, diam saat Reduce Motion. Satu elemen VoiceOver dengan ringkasan dan grafik suara |
| `WalletCourseChart(series:)`, `WalletCourseChart(course:account:)` | `Features/Accounts/Views/WalletCourseChart.swift` | Satu dompet sepanjang waktu, gaya sama dengan `BudgetCourseChart`, tinggi 116. Investasi: nilai sejak awal terhadap modal (titik-titik), minimal dua titik. Dompet lain: saldo 30 hari terakhir (`WalletCourse`), kartu kredit utangnya terhadap limit. Skala selalu memuat nol, bayangan mengisi antara garis dan nol. Garis harian dihaluskan, angka di gelembung selalu data asli |
| `RecapChart(recap:isVisible:)` | `Features/Dashboard/Views/RecapViews.swift` | Statistik: pengeluaran kumulatif satu periode, tinggi 206. Garis 3 dengan isi 20% ke 0, `appPrimary` atau `appWarning` kalau boros; periode sebelumnya putus-putus 2 `appTextTertiary` sampai akhir periodenya. Tanpa sumbu. Geser ke samping memilih hari. Tergambar 0,75 dtk sekali per periode |
| `RecapRow`, `RecapPocket`, `FillingPocket` | `Features/Dashboard/Views/RecapViews.swift` | Baris 66 di Statistik: gambar 42, nama 16, keterangan 13, satu angka 15 di kanan. Kantong turun = nominal sekarang dibagi pembanding (hijau), naik atau baru = penuh `appWarning`, hampir sama = abu. Aturannya di `PeriodRecap` |
| `CategoryRecapSheet` | `Features/Dashboard/Views/RecapViews.swift` | Satu kategori dalam satu periode: nominal 46 ultraLight (`HeroAmount` ukuran `.category`), selisihnya, lalu transaksinya per hari |
| `PlusPaywallView` | `Features/Plus/Views/PlusPaywallView.swift` | Paywall satu layar, sama dari semua pintu: X, "Sakuu Pro", tanda ∞, empat gambar, lalu tab paket berjahit, harga ultraLight 50, info tagihan, dan tombol yang menempel di bawah. Di bawah tinggi 700 semuanya mengecil. Kalimat masa coba dan persen hemat dari `PlusOffer`; kata gratis hanya setelah App Store memastikan |
| `InfinitySign(width:)`, `ProFeatureRow` | `Features/Plus/Views/PaywallDrawings.swift` | Tanda ∞ yang tergambar sekali (1,5 dtk) dan empat gambar 56 (44 di layar kecil): garis luar `appText`, isi `appBorder`, satu bagian hijau yang bergerak bergantian. Diam saat Reduce Motion |
| `LaptopDrawing(width:)`, `WebAddressSheet` | `Features/Dashboard/Views/RecapViews.swift` | Laptop hijau berjahit dan sheet alamat dashboard web untuk disalin. Alamatnya di `LegalLinks.dashboard`; tidak pernah dibuka di iPhone |
| `BalanceCourseChart(course:isVisible:)` | `BalanceCourseChart.swift` | Saldo kas selama periode (garis utuh `appText`) dan perkiraannya sampai akhir periode (putus-putus, `appPrimary` kalau cukup, `appWarning` kalau habis lebih dulu). Sumbu mulai dari 0. Satu garis halus yang dipotong di hari ini, jadi tidak ada patahan (`BalanceCourse.line`); semua angka tetap data asli. Geser ke samping memilih hari. Garis tergambar 0,7 dtk, lalu titik, bayangan, dan perkiraan memudar masuk; diam saat Reduce Motion. Dipakai di `SafeLimitSheet` |
| `ChartBubble(title:detail:x:)` | `ChartBubble.swift` | Label gelap di atas grafik yang mengikuti jari dan tidak keluar dari tepi grafik. Dipakai grafik budget dan grafik saldo |
| `WalletStack`, `WalletStrip` | `Features/Accounts/Views/WalletStack.swift` | Dompet satu jenis sebagai kartu yang keluar dari kantong. Baris kartu terlihat 54 (logo 42x26, nama 16, nominal 15, satu keterangan 12), kantong 62 `appPocket` dengan jahitan, berisi jenis, jumlah, dan total. Ketuk kantong untuk menutup: paling banyak tiga kartu mengintip 8 pt. Dompet default di urutan pertama dengan label kain 30x26. Letak kartu dihitung `StackPlace`. Di mode gelap semua kartu dompet diredupkan hitam 10% di bawah logo dan tulisan (`CardSurface.dim`). |
| `WalletDetailView`, `WalletFace` | `Features/Accounts/Views/WalletDetailView.swift` | Halaman dompet sekaligus tempat mengubahnya. Kartu 150 dengan nominal 48, satu kalimat, lalu baris 62 tanpa garis (ikon 20 di kolom 32, judul 16, keterangan 13). Semua perubahan ditampung `WalletDraft` sampai Simpan. Perbarui nilai investasi diketik di kartu yang sama (`ValueEdit`): judul berganti, kalimat menyebut selisihnya, lalu tanggal, catatan, dan `AmountPad`; langsung disimpan, di luar `WalletDraft` |
| `CardFiguresSheet`, `FittedSheet` | `Features/Accounts/Views/WalletDetailSheets.swift` | Limit, dua tanggal, dan dua tagihan kartu dalam satu sheet. Baris yang diketuk mengganti isi sheet, tanpa sheet kedua: `chevron.left` 17 polos di sebelah judul 22, lalu nominal 48 dengan `AmountPad`, atau `DayGrid`. Kalimatnya dari `WalletEdit.line` |
| `DayGrid(day:busy:)` | `Features/Accounts/Views/WalletDetailSheets.swift` | Tanggal 1 sampai 31, terpilih lingkaran `appPrimary` 38. `busy` memberi titik hijau pada tanggal yang sudah berisi |
| `Binding.wobble()` | `QuietUI.swift` | Menggoyang offset untuk menunjuk isian yang kurang atau berlebih, diam saat Reduce Motion |
| `FieldRow(icon:)` | `Features/Accounts/Views/WalletDetailView.swift` | Satu isian tanpa garis: ikon 20 di kolom 32, isian atau nilai 16 medium, tinggi 52. Dipakai nama dompet, tanggal, dan catatan |
| `AddWalletView`, `WalletFormFace`, `WalletFormPanel` | `Features/Accounts/Views/AddWalletView.swift`, `WalletFormPanel.swift` | Tambah dompet di atas daftar: satu pertanyaan 28 per langkah, satu kartu (150 sampai 216) dan satu kantong `appPocket` yang menempel 26 dari bawah layar dan berisi jawabannya. Pilihan di kantong: ubin logo 74x46, pil putih 13%, angka 25 tanpa kotak, tombol kapsul putih 52. Isinya di `WalletForm`. Setelah disimpan kartunya masuk ke tumpukan dengan jam `WalletPull` terbalik |
| `WalletFigurePad`, `QuickAmounts`, `PocketPill`, `PocketButton`, `.pocketCloth()` | `Features/Accounts/Views/WalletFormPanel.swift`, `AddWalletView.swift` | Isi kantong `appPocket` yang dipakai bersama Tambah dompet dan Setup akun: papan angka dengan satu baris pilihan di atas dan kapsul putih 52 di bawah, pil putih 13%, serta kain kantongnya (radius 18/32, jahitan, celah 1,5) |
| `SetupOpener`, `SetupGreetingCard`, `SetupWalletScene` | `Features/Authentication/Views/SetupOpener.swift`, `SetupWalletScene.swift` | Pembuka, dompet, dan saldo di setup akun. Semua gerakan pembuka dihitung dari satu jam, jadi ketukan bisa mengakhirinya kapan saja. Kartu bank berdiri di kantong (62 terlihat, 56 di layar pendek), lalu maju satu per satu saat kantongnya membesar menjadi papan angka |
| `SetupCodeSheet`, `SetupPeriodCard` | `Features/Authentication/Views/SetupSteps.swift` | Sheet kode ajak enam huruf di atas garis jahitan, dikirim sendiri di huruf keenam; memakai `filterSheet(isSnug:staysSmall:)` supaya tetap kecil saat keyboard terbuka. Kartu periode gajian dengan "Aman dipakai per hari" bila ada saldo |
| `ProfileIntroAvatar`, `intro…` | `Features/Profile/Views/ProfileIntro.swift` | Pembuka Profil, sekali per peluncuran: logo berputar jadi foto atau inisial, lalu menu masuk per baris. Reduce Motion: memudar 0,2 | Hanya Profil |
| `PocketCelebration`, `CelebrationLook`, `CelebrationButtons`, `ProLine` | `Shared/Components/PocketCelebration.swift` | Layar sesudah setup (hijau, atau hitam dan kuning kalau Pro) dan sesudah membeli Pro: lingkaran warna membuka layar, kantong naik, kartu keluar, lalu teks dan tombol. Letaknya dari `PocketStage`, dipakai juga oleh layar menyimpan supaya kantongnya tidak loncat. Isi teks dan tombolnya di `SetupWelcome` dan `ProCelebration` (`App/Models`). Reduce Motion: langsung keadaan akhir |
| `ProBurst` | `PocketCelebration.swift` | Konfeti, kartu kecil, dan cincin dalam satu `Canvas`; `free`, `calm` (pemulihan), atau `full` |
| `SetupSavingView` | `Features/Authentication/Views/SetupSavingView.swift` | Kartu dompet jatuh ke kantong satu per satu selama setup disimpan; setelah 6 detik memberi tahu koneksi lambat, dan kalau gagal kartu terakhir berhenti di atas kantong |
| `ArchivedWalletsView` | `Features/Accounts/Views/ArchivedWalletsView.swift` | Diarsipkan: `WalletStack` dengan `restore`, jadi nominal pindah ke bawah nama, kanan berisi kapsul Pulihkan (32, putih 20% atau hitam 10% di kartu terang), dan kantong (`WalletPocket` tanpa `action`) tidak bisa ditutup. Kartu yang dipulihkan naik 56 lalu keluar layar di depan judul (`RestoreFlight`, 0,7 detik). Kosong: kantong Arsip dengan tiga kartu putus-putus |
| `WalletSubscriptionsView` | `Features/Accounts/Views/WalletSubscriptionsView.swift` | Tagihan berulang satu dompet. Kalender: tanggal 46 sudut 12, ikon tagihan di atas angka (`appPrimary` 14% yang akan datang, `appFill` yang lewat, oranye jatuh tempo kartu), garis tepi 2 untuk tanggal yang dipilih. Di bawahnya tagihan sebulan, atau tanggal yang dipilih saja. Hitungannya di `BillCalendar` |
| `AddSubscriptionView` | `Features/Accounts/Views/AddSubscriptionView.swift` | Tagihan baru dan mengubahnya, susunan `TransactionForm`: `FormAmount` dengan kantong 72, satu kalimat, `CategoryPockets`, lalu `FieldRow` nama dan tanggal. Tagihan baru langsung dengan `AmountPad`. Tagihan tersimpan tanpa papan angka: teks Jeda dan Hapus tagihan, diganti Batal dan Simpan begitu ada perubahan |
| `WalletPull` | `Features/Accounts/Views/WalletPull.swift` | Gerak "Ditarik" 0,6 detik saat kartu keluar dari tumpukan menjadi halaman. Satu jam 0 sampai 1 untuk kartu, tumpukan, dan isi halaman; menutup memutar jam yang sama ke belakang |
| `scrollShift(_:total:)` | `ScrollShift.swift` | Menggeser halaman bersama animasi tata letak, supaya yang di bawah jari tetap di tempat saat isi di atasnya menutup |
| `IconSwitch(options:selection:icon:)` | `QuietUI.swift` | Kapsul `appFill` berisi dua ikon untuk ganti tampilan: grafik atau kalender di Beranda, kantong atau daftar di Budget. Area ketuk 44 |
| `scaledFont(_:weight:)` | `ReleaseCards.swift` | `Font.app` yang ikut ukuran teks HP (Dynamic Type). `Font.app` sendiri tetap |
| `SpentBar(total:spent:)` | `QuietUI.swift` | Arus kas Beranda dan ringkasan Budget, tinggi 6: lebar penuh = pemasukan atau total budget, `appExpense` terpakai, `appPrimary` sisa. |
| `SearchField` | `SearchField.swift` | Kolom cari abu: kaca pembesar, teks 16, tombol hapus saat ada isi. Tinggi 38, radius 10, isian `appFill` (di sheet gelap pakai 363636). Dipakai sheet pilih Dompet/Kategori dan halaman Kategori |
| Kantong kategori | `CategoriesView.tile` | `BudgetPocket` 64, tiga per baris, jarak baris 24. Hijau penuh = punya budget, abu-abu = belum. Nama 14 medium maksimal 2 baris, "Budget 1,5 jt" 13 sekunder. Yang disembunyikan: baris 60 dengan kantong putus-putus 40 |
| `CategoryChoice` | `Shared/Components/CategorySwatch.swift` | Kategori yang bisa dipilih: kantong abu-abu dengan nama, hijau naik 4 dan bergaris jahitan bila terpilih. Lebar 54, di `CategoryPickerSheet` dan filter transaksi. Abu-abu di sheet memakai `appSheetField` (`plainFill`), karena `appFill` gelap sama dengan latar sheet |
| `CategoryPickerSheet` | `Features/Transactions/Views/SelectionSheets.swift` | Kantong abu-abu 54, empat per baris, tiap kantong setinggi 90. Yang dipilih hijau, naik 4, bergaris jahitan; pilihan langsung berlaku lalu `onDone` 0,34 dtk kemudian. Tinggi sheet dihitung dari jumlah baris (`height(frequent:rest:)`), jangan pernah diukur dari grid |
| `CategoryFormView` | `Features/Categories/Views/CategoryFormView.swift` | Kategori baru / Ubah kategori: kantong 112, nama 28 bold, satu baris keterangan, baris Budget dan Sembunyikan 60. Tanpa pilihan warna: warna lama dikirim apa adanya, kategori baru memakai yang paling jarang dipakai |
| `SectionDivider`, `rowSeparator()` | `QuietUI.swift` | Pemisah; pakai hemat |
| Kartu isian | (pola) | `appFill`, radius 16-20, tanpa garis tepi |

## Umpan balik

| Komponen | File | Catatan |
|---|---|---|
| `ToastCenter.shared.show(_, icon:, undo:)` | `ToastCenter.swift` | 1.9 dtk, 3.8 dtk bila ada "Urungkan"; pegas `duration 0.48 bounce 0.35` |
| `confirmDialog(...)` | `ConfirmDialog.swift` | Konfirmasi judul + satu pesan (rata kiri, tanpa badge) + tombol; `destructive`, `inkButton` |
| `ErrorStateView`, `ErrorBanner` | `ErrorStateView.swift` | Galat layar penuh dan banner |
| `EmptyMessage` | `QuietUI.swift` | Status kosong: ikon, judul, pesan |
| `SkeletonBlock`, `ShimmerModifier` | `QuietUI.swift`, `ShimmerModifier.swift` | Pemuatan dengan bentuk yang sama dengan hasil |
| `SwipeToConfirm` | `SwipeToConfirm.swift` | Geser untuk konfirmasi |
| Tahan untuk konfirmasi | (lokal wizard) | 1.2 dtk, `rigid` haptik; lepas lebih awal mengosongkan |

## Data

`HeroAmount` (`isShort` untuk "50 jt", ukuran `fitted` mengecil 54, 47, 43 menurut jumlah digit), `CountingText`, `OdometerText` (angka bergerak) di `QuietUI.swift`. Angka memakai digit lebar tetap.

## Navigasi dan kerangka

| Komponen | File | Catatan |
|---|---|---|
| `TabRow`, `BottomBarGated` | `AppTabBar.swift` | Empat tab bernama tanpa wadah, tinggi 52, jarak antar tab 78 di tengah layar, 22 dari tepi bawah (6 tanpa home indicator). Aktif: ikon terisi `appPrimaryText` dengan lonjong tinggi 52, lebar minimal 74 atau nama + 24, yang bergeser 0,32 dtk; halaman tidak bergeser. Tab dan kolom catat sembunyi dan kembali bersama |
| `TabIcon`, `TabPhoto` | `TabIcon.swift` | Ikon tab 25 di kotak 24, garis 1,7, tiga jahitan; aktif = terisi dengan jahitan berlubang. Foto profil dipotong bentuk kantong Budget |
| `detailPage(addLabel:onAdd:)` | `AppTabBar.swift` | Halaman detail dengan tombol tambah mengambang |
| `ScreenHeader` | `QuietUI.swift` | Judul besar 34, kembali hijau opsional |
| `ToastHost` / `toastHost()` | `ToastCenter.swift` | Pasang sekali di akar |
| `DraftsDone.shared.start(...)` / `draftsDoneHost()` | `DraftsDone.swift` | Akhir antrean draf: kantong menerima kartu, tersenyum, turun, lalu Beranda. Pasang sekali di akar, di bawah toast. Toast tindakan terakhir ditahan sampai Beranda terlihat |

## Aturan membuat komponen baru

1. Cari dulu di daftar ini dan di `App/Shared/Components/`.
2. Dipakai di dua layar atau lebih: komponen bersama; satu layar: lokal, tetap ikuti token.
3. Tambahkan ke dokumen ini dan galeri DEBUG di perubahan yang sama.
