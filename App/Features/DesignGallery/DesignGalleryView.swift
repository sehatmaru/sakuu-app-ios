import SwiftUI

#if DEBUG

// DEBUG ONLY: Profil > Menu uji > Galeri komponen. The real components, in the tokens of Docs/DesignSystem. Compiled in Debug builds only.

struct DesignGalleryView: View {
    @State private var showsSheet = false
    @State private var showsDialog = false
    @State private var picked = 0
    @State private var chip = true
    @State private var range = TransactionFilter()
    @State private var rangeIsOpen = false

    private let colors: [(String, Color)] = [
        ("appPrimary", .appPrimary), ("appPrimaryText", .appPrimaryText), ("appBrand", .appBrand), ("appSecondary", .appSecondary),
        ("appWarning", .appWarning), ("appError", .appError), ("appText", .appText), ("appBody", .appBody),
        ("appTextSecondary", .appTextSecondary), ("appTextTertiary", .appTextTertiary), ("appFill", .appFill), ("appSheetField", .appSheetField),
        ("appSeparator", .appSeparator), ("appDivider", .appDivider), ("appBorder", .appBorder), ("appInvestment", .appInvestment),
        ("appStitch", .appStitch), ("appPaper", .appPaper), ("appPaperLine", .appPaperLine),
        ("appPocket", .appPocket), ("appPocketStitch", .appPocketStitch), ("appPocketIcon", .appPocketIcon), ("appPocketText", .appPocketText),
        ("appPocketInk", .appPocketInk),
    ]
    private let sizes: [(CGFloat, Font.Weight, String)] = [
        (44, .bold, "Angka hero"), (34, .bold, "Judul layar"), (30, .bold, "Judul langkah"), (22, .bold, "Judul sheet"),
        (17, .semibold, "Tombol dan nilai"), (16, .regular, "Isi utama"), (15, .regular, "Isi"), (14, .regular, "Isi kecil"),
        (13, .regular, "Keterangan"), (12, .regular, "Keterangan kecil"), (11, .regular, "Label kecil"),
    ]
    private let radii: [(CGFloat, String)] = [(24, "24 notice"), (20, "20 kartu"), (16, "16 isian"), (14, "14 kolom"), (12, "12 kotak"), (10, "10 chip")]

    /// Twenty days of a thirty-day period, with one expense of `amount` every other day, against Rp1 jt.
    private static func course(_ amount: Double) -> BudgetCourse {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -19, to: calendar.startOfDay(for: Date())) ?? Date()
        let end = calendar.date(byAdding: .day, value: 30, to: start) ?? Date()
        let transactions = amount == 0 ? [] : stride(from: 0, to: 20, by: 2).map { day in
            Transaction(id: "\(day)", accountId: "", counterpartyAccountId: nil, categoryId: nil, amount: amount, type: .expense,
                        description: nil, note: nil, date: calendar.date(byAdding: .day, value: day, to: start) ?? start, delta: nil)
        }
        return BudgetCourse(transactions: transactions, limit: 1_000_000, interval: DateInterval(start: start, end: end))
    }

    /// The same twenty days with Rp400 rb spent a day and one bill still to come: enough, or not.
    private static let wallets = [("BCA", "bca", 1_951_111.0), ("BNI", "bni", 32_134), ("Mandiri", "mandiri", -399_389)].map { name, icon, amount in
        Account(id: name, name: name, type: .bank, icon: icon, isArchived: false, isDefault: false, openingBalance: amount, creditLimit: nil, dueDate: nil)
    }

    private static func balance(_ now: Double) -> BalanceCourse {
        let period = course(0).interval
        let days = (0..<20).map { BalanceCourse.Entry(date: period.start.addingTimeInterval(Double($0) * 86_400), amount: -400_000) }
        return BalanceCourse(balance: now, records: days, bills: [.init(date: Date().addingTimeInterval(4 * 86_400), amount: 1_500_000)],
                             usualPerDay: 400_000, isEnough: now > 6_000_000, interval: period)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                section("Warna") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 12) {
                        ForEach(colors, id: \.0) { name, color in
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(color).frame(height: 44)
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.appDivider))
                                Text(name).font(.app(10)).foregroundStyle(Color.appTextSecondary).lineLimit(1).minimumScaleFactor(0.7)
                            }
                        }
                    }
                }
                section("Tipografi") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(sizes, id: \.0) { size, weight, role in
                            HStack(alignment: .firstTextBaseline) {
                                Text("Sakuu").font(.app(size, weight: weight)).foregroundStyle(Color.appText)
                                Spacer()
                                Text(verbatim: "\(Int(size)) · \(role)").font(.app(12)).foregroundStyle(Color.appTextSecondary)
                            }
                        }
                    }
                }
                section("Jarak dan radius") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .bottom, spacing: 8) {
                            ForEach([4, 8, 12, 16, 24, 32, 40, 48], id: \.self) { value in
                                VStack(spacing: 4) {
                                    Rectangle().fill(Color.appPrimary).frame(width: CGFloat(value), height: CGFloat(value))
                                    Text(verbatim: "\(value)").font(.app(10)).foregroundStyle(Color.appTextSecondary)
                                }
                            }
                        }
                        HStack(spacing: 10) {
                            ForEach(radii, id: \.0) { radius, label in
                                Text(label).font(.app(10)).foregroundStyle(Color.appTextSecondary).multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity).frame(height: 52)
                                    .background(Color.appFill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                            }
                        }
                    }
                }
                section("Logo, avatar, badge") {
                    HStack(spacing: 16) {
                        Image("SakuMark").resizable().scaledToFit().frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        Image("SakuuLogo").resizable().scaledToFit().frame(height: 48)
                        InitialsAvatar(initials: "SS", size: 44, fontSize: 16)
                        WorkspaceBadge(icon: "house", color: nil, size: 44)
                        RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.appPrimary).frame(width: 44, height: 44)
                            .overlay(Image(systemName: "building.2").foregroundStyle(.white))
                    }
                }
                section("Ikon tab") {
                    VStack(spacing: 16) {
                        ForEach([false, true], id: \.self) { isActive in
                            HStack(spacing: 24) {
                                ForEach(TabIcon.Kind.allCases, id: \.self) { TabIcon(kind: $0, isActive: isActive, size: 34) }
                            }
                            .foregroundStyle(isActive ? Color.appPrimaryText : Color.appTextSecondary)
                        }
                    }
                }
                section("Wajah kantong") {
                    HStack(spacing: 16) {
                        ForEach(FinancialHealth.Level.allCases, id: \.self) { PocketFace(level: $0) }
                        PocketFace(level: nil)
                    }
                }
                section("Yang baru") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top, spacing: 16) {
                            ReleasePocket()
                            ReleasePocket(paper: 0)
                            ReleasePocket(width: 60)
                        }
                        ReleaseCards(cards: [ReleaseCard(module: "home", title: "Satu kartu", detail: "Selebar ruang yang ada.")])
                        ReleaseCards(cards: [ReleaseCard(module: "smart_tracker", title: "Kolom catat", detail: "Tulis, foto, atau ucapkan. Selalu ada di bawah."),
                                             ReleaseCard(title: "Modul dari teks: Budget"), ReleaseCard(module: "subscription", title: "Kartu ketiga", detail: "Penjelasan.")])
                    }
                }
                section("Kantong budget") {
                    HStack(spacing: 16) {
                        BudgetPocket(icon: "heart", left: 0.9, color: .appPrimary)
                        BudgetPocket(icon: "book", left: 0.45, color: .appPrimary)
                        BudgetPocket(icon: "car", left: 0.12, color: .appWarning)
                        BudgetPocket(icon: "bag", left: 0, color: .appError)
                        BudgetPocket(icon: "bag", left: 0.3, color: .appPrimary, usedFrom: 0.55)
                        BudgetPocket(left: 0.6, color: .appPrimary, width: 36)
                        BudgetPocket(left: nil, color: .appPrimary, width: 52)
                        BudgetPocket(icon: "tag", left: 0, color: .appPrimary, width: 50, isPlain: true)
                    }
                }
                section("Grafik budget") {
                    VStack(spacing: 24) {
                        ForEach([200_000.0, 90_000, 0], id: \.self) { amount in
                            BudgetCourseChart(course: Self.course(amount), isEstimate: amount == 0, isVisible: true, picked: .constant(nil))
                        }
                    }
                }
                section("Grafik saldo") {
                    VStack(spacing: 24) {
                        ForEach([12_000_000.0, 4_000_000], id: \.self) { BalanceCourseChart(course: Self.balance($0), isVisible: true) }
                    }
                }
                section("Kantong dompet") {
                    VStack(spacing: 18) {
                        ForEach([true, false], id: \.self) { isOpen in
                            WalletStack(type: .bank, accounts: Self.wallets, mainID: "BCA", isOpen: isOpen, isBalanceVisible: true,
                                        statement: { _ in nil }, onToggle: {}, onOpen: { _ in })
                                .padding(.top, 14)
                        }
                    }
                }
                section("Arus kas") {
                    VStack(spacing: 12) {
                        SpentBar(total: 88, spent: 50)
                        SpentBar(total: 10, spent: 12)
                        SpentBar(total: 0, spent: 0)
                    }
                }
                section("Kalender dan rentang") {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 4) {
                            SpendingDayCell(day: 7, amount: " ", shade: .level(0))
                            SpendingDayCell(day: 8, amount: "161k", shade: .level(1))
                            SpendingDayCell(day: 9, amount: "250k", shade: .level(2))
                            SpendingDayCell(day: 10, amount: "630k", shade: .level(3), isSelected: true)
                            SpendingDayCell(day: 11, amount: "4,9jt", shade: .level(4))
                            SpendingDayCell(day: 12, amount: "4,4jt", shade: .income)
                            SpendingDayCell(day: 13, amount: nil, shade: .future(outlined: true))
                        }
                        RangeCalendar(from: range.dateFrom, to: range.dateTo) { rangeIsOpen = range.tapRange($0, isOpen: rangeIsOpen) }
                    }
                }
                section("Tombol") {
                    VStack(spacing: 16) {
                        PrimaryButton(title: "Tombol utama") {}
                        SmartSheetFooter(primary: "Aksi utama", secondary: "Batal")
                        SmartSheetFooter(primary: "Hapus", destructive: true, secondary: "Batal")
                        SmartSheetFooter(primary: "Aksi tenang", ink: true, secondary: "Nanti")
                        SmartSheetFooter(primary: "Sedang menyimpan", isBusy: true, secondary: "Batal")
                    }
                }
                section("Pilihan dan isian") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            FilterChip(title: "Semua", isSelected: chip) { chip = true }
                            FilterChip(title: "Bulan ini", isSelected: !chip) { chip = false }
                        }
                        ForEach(0..<2, id: \.self) { index in
                            Button { picked = index } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: index == 0 ? "plus.circle" : "doc.on.doc").font(.system(size: 22)).foregroundStyle(Color.appTextSecondary).frame(width: 30)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(verbatim: index == 0 ? "Kartu pilihan" : "Pilihan lain").font(.app(16, weight: .semibold)).foregroundStyle(Color.appText)
                                        Text(verbatim: "Subjudul 14, jarak antar kartu 12.").font(.app(14)).foregroundStyle(Color.appTextSecondary)
                                    }
                                    Spacer(minLength: 8)
                                    Image(systemName: picked == index ? "checkmark.circle.fill" : "circle").foregroundStyle(picked == index ? Color.appPrimary : Color.appBorder)
                                }
                                .padding(16)
                                .background(Color.appFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .opacity(picked == index ? 1 : 0.55)
                            }
                            .buttonStyle(PressScaleStyle())
                        }
                    }
                }
                section("Notice, kosong, pemuatan") {
                    VStack(spacing: 12) {
                        NoticeCard(icon: "exclamationmark", tone: .critical, title: "Nada kritis", message: "Merah, tint 9%.")
                        NoticeCard(icon: "bell", tone: .warning, title: "Nada peringatan", message: "Oranye.")
                        NoticeCard(icon: "checkmark", tone: .neutral, title: "Nada netral", message: "Hijau.")
                        EmptyMessage(icon: "tray", title: "Mulai dompet pertama", message: "Satu kalimat yang menjelaskan ruang ini.")
                        HStack(spacing: 10) { SkeletonBlock(width: 44, height: 44, radius: 22); SkeletonBlock(height: 14) }
                    }
                }
                section("Sheet, dialog, toast") {
                    VStack(spacing: 10) {
                        galleryButton("Buka sheet (filterSheet)") { showsSheet = true }
                        galleryButton("Buka dialog konfirmasi") { showsDialog = true }
                        galleryButton("Tampilkan toast") { ToastCenter.shared.show("Tersimpan") }
                        galleryButton("Draf selesai, 3 tersimpan 1 diabaikan") { DraftsDone.shared.start(saved: 3, ignored: 1, toast: { ToastCenter.shared.show("Tersimpan") }, close: {}) }
                        galleryButton("Draf selesai, 1 tersimpan") { DraftsDone.shared.start(saved: 1, ignored: 0, toast: nil, close: {}) }
                        galleryButton("Draf selesai, semua diabaikan") { DraftsDone.shared.start(saved: 0, ignored: 2, toast: nil, close: {}) }
                        galleryButton("Draf sudah habis dari notifikasi") { DraftsDone.shared.start(saved: 0, ignored: 0, toast: nil, close: {}) }
                    }
                }
            }
            .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 96)
        }
        .background(Color.appBackground)
        .navigationTitle("Galeri komponen")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsSheet) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Judul sheet").font(.app(22, weight: .bold)).tracking(-0.3)
                Text("Sheet memakai filterSheet dan SmartSheetFooter. Tinggi mengikuti isi.").font(.app(15)).foregroundStyle(Color.appTextSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.top, 20)
            .filterSheet { SmartSheetFooter(primary: "Simpan", secondary: "Batal", onPrimary: { showsSheet = false }, onSecondary: { showsSheet = false }) }
        }
        .confirmDialog(isPresented: $showsDialog, icon: "trash", destructive: true, title: "Hapus contoh?",
                       message: "Dialog konfirmasi: judul, satu kalimat, dua tombol.", confirmTitle: "Hapus") { showsDialog = false }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: title).font(.app(13, weight: .semibold)).foregroundStyle(Color.appTextSecondary)
            content()
        }
    }

    private func galleryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title).font(.app(15, weight: .semibold)).foregroundStyle(Color.appText)
                .frame(maxWidth: .infinity).frame(height: 48)
                .background(Color.appFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
    }
}

#endif
