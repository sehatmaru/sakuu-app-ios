import SwiftUI

/// Statistik: one payday period against the one before it. Did I spend less or more, and because of which category?
/// Every figure and rule comes from `PeriodRecap`. The full picture is on the web dashboard.
struct StatistikView: View {
    /// The Dompet page, in place of this one.
    var onOpenWallets: () -> Void = {}
    @EnvironmentObject private var authViewModel: AuthViewModel
    @StateObject private var data = ExportViewModel()
    @ObservedObject private var workspace = WorkspaceStore.shared
    @ObservedObject private var plus = PlusStore.shared
    @AppStorage("isBalanceVisible") private var isVisible = true
    /// A day of the period on show; nil = the running one.
    @State private var picked: Date?
    @State private var recorderId: String?
    @State private var bar = BarTitle()
    @State private var showsPeriods = false
    @State private var showsAdd = false
    @State private var showsAddress = false
    @State private var plusReason: PlusReason?
    @State private var opened: Opened?
    @State private var expanded: Set<PeriodRecap.Group.Kind> = []

    private struct Opened: Identifiable {
        let name: String
        let type: Transaction.TransactionType
        var id: String { type.rawValue + name }
    }

    private var cycle: PaydayCycle { .current }
    private var userId: String? { authViewModel.currentUser?.id }
    private var money: StatistikMoney { StatistikMoney(isVisible: isVisible) }
    /// The transactions the page reads: all of them, or only what one member recorded (K17).
    private var scoped: [Transaction] {
        guard let recorderId, workspace.showsAttribution else { return data.transactions }
        return data.transactions.filter { $0.recorderId == recorderId }
    }

    private var recap: PeriodRecap {
        PeriodRecap(transactions: scoped, categories: data.categories,
                    history: PeriodStatistics.assets(accounts: data.accounts, transactions: data.transactions)?.history,
                    interval: cycle.period(containing: picked ?? Date()), cycle: cycle)
    }

    var body: some View {
        Group {
            if data.isReady {
                let recap = recap
                ScrollView {
                    page(recap).padding(.bottom, 48)
                }
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { [bar] _, y in bar.scrolled(to: y) }
                .sheet(item: $opened) { item in
                    CategoryRecapSheet(name: item.name, type: item.type, recap: recap, transactions: scoped, categories: data.categories,
                                       accounts: data.accounts, money: money)
                }
            } else if data.loadFailed {
                ErrorStateView(message: L("Statistik belum bisa dimuat. Periksa koneksi lalu coba lagi.")) {
                    Task { await data.load(userId: userId) }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.appBackground)
        .navigationTitle(L("Statistik"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                BarTitleView(bar: bar, period: cycle.label(for: picked ?? Date())) { showsPeriods = true }
            }
        }
        .task { await data.load(userId: userId) }
        // a transaction deleted or put back is seen here at once, not when the server has it
        .onReceive(TransactionStore.shared.$transactions.dropFirst()) { rows in
            let store = TransactionStore.shared
            if data.isReady, store.isComplete, store.userId != nil { data.show(rows) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .dataDidChange)) { _ in
            Task { await data.reload(userId: userId) }
        }
        .sheet(isPresented: $showsPeriods) {
            let days = TransactionDays(scoped, loadedSince: .distantPast, cycle: cycle)
            PeriodPickerSheet(days: days, selected: days.period(containing: picked ?? Date()).id, isVisible: isVisible, onLoad: { _ in }) { period in
                showsPeriods = false
                picked = period.id == days.periods[0].id ? nil : period.interval.start
                expanded = []
            }
        }
        .sheet(isPresented: $showsAdd) {
            if let userId {
                AddTransactionView(categories: data.categories, accounts: data.accounts, userId: userId, onSave: {})
            }
        }
        .sheet(isPresented: $showsAddress) { WebAddressSheet() }
        .plusOffer($plusReason)
        .trackScreen("reports")
    }

    // MARK: Page

    @ViewBuilder
    private func page(_ recap: PeriodRecap) -> some View {
        if data.transactions.isEmpty {
            emptyState
        } else {
            VStack(alignment: .leading, spacing: 0) {
                if workspace.showsAttribution {
                    MemberFilterMenu(members: workspace.activeMembers, selection: $recorderId).padding(.top, 8).padding(.bottom, 6)
                }
                periodRow(recap)
                if recap.isEmpty {
                    Text("Belum ada transaksi di periode ini.").scaledFont(15).foregroundStyle(Color.appTextSecondary).padding(.vertical, 24)
                } else {
                    Group {
                        verdict(recap)
                        RecapChart(recap: recap, isVisible: isVisible).padding(.top, 16)
                        flow(recap)
                        ForEach(recap.groups) { group($0, recap) }
                        incomes(recap)
                        glance(recap)
                    }
                    // a new period is a new page: the line draws and the pockets fill once more
                    .id(recap.interval.start)
                }
                web
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .coordinateSpace(.named(BarTitle.page))
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Text("Belum ada transaksi").font(.app(20, weight: .semibold))
            Text("Pemasukan dan pengeluaran yang kamu catat akan muncul di sini.")
                .font(.app(15)).foregroundStyle(Color.appTextSecondary).multilineTextAlignment(.center)
            Button { showsAdd = true } label: {
                Text("Catat transaksi").font(.app(16, weight: .semibold)).foregroundStyle(Color.appBackground)
                    .padding(.horizontal, 24).frame(height: 48).background(Color.appText, in: Capsule())
            }
        }
        .frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.top, 60)
    }

    // MARK: Period

    private func periodRow(_ recap: PeriodRecap) -> some View {
        Button { showsPeriods = true } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 7) {
                    Text(cycle.label(for: recap.interval.start)).scaledFont(22, weight: .semibold).tracking(-0.4).foregroundStyle(Color.appText)
                    Image(systemName: "chevron.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appText)
                }
                if !recap.isEmpty { Text(comparedWith(recap)).scaledFont(14).foregroundStyle(Color.appTextSecondary) }
            }
            .monospacedDigit()
            .padding(.top, 4).padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
        .accessibilityHint(L("Pilih periode"))
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(BarTitle.page)).maxY } action: { [bar] in bar.rowBottom = $0 }
    }

    private func comparedWith(_ recap: PeriodRecap) -> String {
        switch recap.verdict {
        case .tooEarly(let day): L("Baru berjalan %lld hari", day)
        case .first, .nothingBefore: L("Belum ada pembanding")
        case .saved, .overspent, .same: L("Dibanding %@", StatistikBlocks.rangeTitle(recap.compared))
        }
    }

    // MARK: Verdict

    private func verdict(_ recap: PeriodRecap) -> some View {
        let isRunning = recap.isRunning
        let (line, tone): (String, Color) = switch recap.verdict {
        case .saved(let part):
            (isRunning ? L("Kamu **%@ lebih hemat** dari periode lalu.", StatistikMoney.percent(part))
                : L("Kamu **%@ lebih hemat** dari periode sebelumnya.", StatistikMoney.percent(part)), .appPrimaryText)
        case .overspent(let part):
            (isRunning ? L("Kamu **%@ lebih boros** dari periode lalu.", StatistikMoney.percent(part))
                : L("Kamu **%@ lebih boros** dari periode sebelumnya.", StatistikMoney.percent(part)), .appWarning)
        case .same:
            (isRunning ? L("Pengeluaranmu **hampir sama** dengan periode lalu.") : L("Pengeluaranmu **hampir sama** dengan periode sebelumnya."), .appText)
        case .tooEarly: (L("Masih **terlalu awal**."), .appText)
        case .nothingBefore: (L("Belum ada yang **bisa dibandingkan**."), .appText)
        case .first: (L("Ini periode **pertamamu**."), .appText)
        }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 16) {
                Self.sentence(line, tone: tone)
                    .scaledFont(29, weight: .light).tracking(-0.7).foregroundStyle(Color.appText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                RecapFace(verdict: recap.verdict).padding(.top, 3)
            }
            if let reason = reason(recap) {
                reason.scaledFont(15).foregroundStyle(Color.appTextSecondary).lineSpacing(3).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 4)
    }

    /// The part between ** stands out: one key per whole sentence, so a translation can put it anywhere.
    private static func sentence(_ markdown: String, tone: Color) -> Text {
        markdown.components(separatedBy: "**").enumerated().reduce(Text(verbatim: "")) { text, part in
            text + (part.offset.isMultiple(of: 2) ? Text(verbatim: part.element) : .strong(part.element, tone))
        }
    }

    private func reason(_ recap: PeriodRecap) -> Text? {
        switch recap.verdict {
        case .saved, .overspent:
            guard let driver = recap.driver else { return nil }
            let amount = (text: money.tight(abs(driver.change)), isStrong: false), name = (text: driver.name, isStrong: true)
            return switch driver.trend {
            case .new: .filling(L("Paling terasa di %1$@, baru muncul, %2$@."), name, amount)
            default: .filling(driver.change < 0 ? L("Paling terasa di %1$@, turun %2$@.") : L("Paling terasa di %1$@, naik %2$@."), name, amount)
            }
        case .same(let apart): return apart < 1 || !isVisible ? nil : Text(L("Bedanya hanya %@.", money.tight(apart)))
        case .tooEarly: return Text(L("Perbandingannya muncul setelah beberapa hari."))
        case .nothingBefore: return Text(L("Tidak ada pengeluaran di periode itu."))
        case .first: return Text(L("Keluar %@. Perbandingannya muncul di periode berikutnya.", money.full(recap.expense)))
        }
    }

    // MARK: Out and in

    private func flow(_ recap: PeriodRecap) -> some View {
        HStack(alignment: .top, spacing: 12) {
            flowColumn(Lx("Keluar", en: "Out"), recap.expense, recap.compares ? recap.previousExpense : nil)
            flowColumn(Lx("Masuk", en: "In"), recap.income, recap.compares ? recap.previousIncome : nil)
        }
        .padding(.top, 14)
    }

    private func flowColumn(_ title: String, _ amount: Double, _ previous: Double?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).scaledFont(15).foregroundStyle(Color.appTextSecondary)
            HeroAmount(value: amount, size: .medium, isVisible: isVisible, weight: .ultraLight, isShort: true)
            if let previous {
                Text(money.move(amount - previous)).scaledFont(13).foregroundStyle(Color.appTextSecondary).monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Categories

    private func group(_ group: PeriodRecap.Group, _ recap: PeriodRecap) -> some View {
        let (title, tone): (String, Color) = switch group.kind {
        case .down: (L("Pengeluaran turun"), .appPrimaryText)
        case .up: (L("Pengeluaran naik"), .appWarning)
        case .same: (L("Hampir sama"), .appText)
        case .all: (L("Uangmu ke mana"), .appText)
        }
        let isOpen = expanded.contains(group.kind)
        return VStack(alignment: .leading, spacing: 0) {
            heading(title, trailing: isVisible && (group.kind == .down || group.kind == .up) ? money.signed(group.change) : nil, tone: tone)
            ForEach(Array(group.rows.prefix(isOpen ? group.rows.count : 5).enumerated()), id: \.element.id) { index, row in
                expenseRow(row, index: index, tone: tone, comparing: recap.compares, total: recap.expense)
            }
            if group.rows.count > 5 {
                Button {
                    withAnimation(.smooth) { if isOpen { expanded.remove(group.kind) } else { expanded.insert(group.kind) } }
                } label: {
                    Text(isOpen ? L("Lihat lebih sedikit") : L("Lihat semua")).font(.app(15, weight: .semibold)).foregroundStyle(Color.appPrimaryText)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
            }
        }
    }

    private func heading(_ title: String, trailing: String? = nil, tone: Color = .appText) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.app(20, weight: .semibold)).tracking(-0.3).foregroundStyle(Color.appText)
            Spacer(minLength: 12)
            if let trailing { Text(trailing).font(.app(16, weight: .semibold)).foregroundStyle(tone).monospacedDigit() }
        }
        .padding(.top, 34).padding(.bottom, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func expenseRow(_ row: PeriodRecap.Row, index: Int, tone: Color, comparing: Bool, total: Double) -> some View {
        let trend = comparing ? row.trend : .same
        let isFlat = trend == .same
        let detail = switch trend {
        case .new: L("Baru di periode ini")
        case .down where row.amount == 0: L("Tidak ada di periode ini")
        case .down, .up: money.full(row.amount)
        case .same: L("%@ dari total", StatistikMoney.percent(total > 0 ? row.amount / total : 0))
        }
        let content = RecapRow(title: row.name, detail: detail,
                               value: isFlat ? money.full(row.amount) : isVisible ? money.signed(row.change) : row.change < 0 ? L("Turun") : L("Naik"),
                               tone: isFlat ? .appText : tone, isStrong: !isFlat) {
            FillingPocket(pocket: RecapPocket(row: row, icon: icon(row.name, .expense), isPlain: isFlat), index: index)
        }
        if row.amount > 0 {
            Button { opened = Opened(name: row.name, type: .expense) } label: { content }.buttonStyle(RowPressStyle())
        } else {
            content
        }
    }

    private func icon(_ name: String, _ type: CategoryType) -> String {
        data.categories.first { $0.name == name && $0.type == type }?.icon ?? "tag"
    }

    // MARK: Income

    @ViewBuilder
    private func incomes(_ recap: PeriodRecap) -> some View {
        if !recap.incomeRows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                heading(L("Uang masuk"))
                ForEach(Array(recap.incomeRows.enumerated()), id: \.element.id) { index, row in
                    Button { opened = Opened(name: row.name, type: .income) } label: {
                        RecapRow(title: row.name, detail: !recap.compares ? nil : row.trend == .new ? L("Baru di periode ini") : money.move(row.change),
                                 value: money.full(row.amount), tone: .appText, isStrong: false) {
                            FillingPocket(pocket: RecapPocket(row: row, icon: icon(row.name, .income), isIncome: true), index: index)
                        }
                    }
                    .buttonStyle(RowPressStyle())
                }
            }
        }
    }

    // MARK: At a glance

    @ViewBuilder
    private func glance(_ recap: PeriodRecap) -> some View {
        let isEarly = if case .tooEarly = recap.verdict { true } else { false }
        if !isEarly, recap.assets != nil || recap.weekday != nil {
            VStack(alignment: .leading, spacing: 0) {
                heading(L("Sekilas"))
                if let assets = recap.assets {
                    Button(action: onOpenWallets) {
                        RecapRow(title: L("Total aset %@", money.tight(assets.total)), detail: assetsDetail(assets.change)) { AssetSpark(values: assets.course) }
                    }
                    .buttonStyle(RowPressStyle())
                }
                if let weekday = recap.weekday {
                    RecapRow(title: L("Paling banyak keluar hari %@", StatistikMoney.weekdays[weekday.peak].full),
                             detail: L("Rata-rata %@", money.tight(weekday.averages[weekday.peak]))) { WeekdayBars(weekday: weekday) }
                }
            }
        }
    }

    private func assetsDetail(_ change: Double?) -> String {
        guard let change, abs(change) >= 1 else { return L("Semua uang di dompetmu") }
        return change > 0 ? L("Naik %@ dalam satu periode", money.tight(change)) : L("Turun %@ dalam satu periode", money.tight(-change))
    }

    // MARK: Web

    private var web: some View {
        Button { if plus.isPlus { showsAddress = true } else { plusReason = .general } } label: {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Lebih lengkap di web").scaledFont(20, weight: .semibold).tracking(-0.3).foregroundStyle(Color.appText)
                    Text("Bandingkan sampai 4 periode, lihat semua kategori dan dompet.").scaledFont(14).foregroundStyle(Color.appTextSecondary)
                        .padding(.top, 3).padding(.bottom, 9)
                    Text(plus.isPlus ? L("Buka di laptop") : L("Lihat Sakuu Pro")).scaledFont(15, weight: .semibold).foregroundStyle(Color.appPrimaryText)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                LaptopDrawing(width: 96)
            }
            .padding(.top, 22).padding(.bottom, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
        .overlay(alignment: .top) { Rectangle().fill(Color.appDivider).frame(height: 1) }
        .padding(.top, 26)
    }
}

// MARK: - Bar title

/// Whether the period row has left the screen. Read only by the bar, so scrolling never builds the page again.
@MainActor @Observable
private final class BarTitle {
    static let page = "statistik"
    private(set) var showsPeriod = false
    @ObservationIgnored var rowBottom: CGFloat = .infinity

    func scrolled(to y: CGFloat) {
        let isPast = y > rowBottom - 14
        if isPast != showsPeriod { showsPeriod = isPast }
    }
}

private struct BarTitleView: View {
    let bar: BarTitle
    let period: String
    let onTap: () -> Void

    var body: some View {
        ZStack {
            Text(L("Statistik")).opacity(bar.showsPeriod ? 0 : 1).accessibilityHidden(bar.showsPeriod).accessibilityAddTraits(.isHeader)
            Button(action: onTap) {
                HStack(spacing: 5) {
                    Text(period).monospacedDigit()
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(bar.showsPeriod ? 1 : 0)
            .allowsHitTesting(bar.showsPeriod)
            .accessibilityHidden(!bar.showsPeriod)
            .accessibilityHint(L("Pilih periode"))
        }
        .font(.app(17, weight: .semibold))
        .foregroundStyle(Color.appText)
        .lineLimit(1)
        .animation(.easeInOut(duration: 0.2), value: bar.showsPeriod)
    }
}

// MARK: - Formatting

struct StatistikMoney {
    let isVisible: Bool

    func full(_ value: Double) -> String {
        isVisible ? (value < 0 ? "−Rp" : "Rp") + value.formattedAsDigits() : "Rp" + hiddenAmount
    }

    /// "12 jt", "45 rb".
    func short(_ value: Double) -> String { isVisible ? value.abbreviatedRupiah() : "Rp••••" }

    /// `short` on one line whatever the width, with a minus below zero.
    func tight(_ value: Double) -> String {
        (value < 0 && isVisible ? "−Rp" : "Rp") + (isVisible ? value.abbreviatedRupiah().replacingOccurrences(of: " ", with: "\u{00A0}") : hiddenAmount)
    }

    /// "+Rp210 rb", "−Rp640 rb".
    func signed(_ value: Double) -> String { (value < 0 ? "−" : "+") + tight(abs(value)) }

    /// "Naik Rp250 rb", "Turun Rp766 rb" or "Sama"; only the direction while amounts are hidden.
    func move(_ change: Double) -> String {
        if abs(change) < 1 { return L("Sama") }
        guard isVisible else { return change > 0 ? L("Naik") : L("Turun") }
        return change > 0 ? L("Naik %@", tight(change)) : L("Turun %@", tight(-change))
    }

    /// A calendar cell: "1,5jt" or "120k"; nothing while amounts are hidden (the cell then shows its heat only).
    func cell(_ value: Double) -> String {
        guard isVisible else { return "" }
        let isEnglish = AppLanguage.code == "en"
        guard value >= 1_000_000 else { return "\(Int((value / 1000).rounded()))" + (isEnglish ? "K" : "k") }
        let millions = String(format: "%.1f", value / 1_000_000)
        return isEnglish ? millions + "M" : millions.replacingOccurrences(of: ".", with: ",") + "jt"
    }

    static func percent(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))%" }

    static func signedPercent(_ fraction: Double?) -> String {
        guard let fraction else { return "—" }
        let value = Int((fraction * 100).rounded())
        return (value > 0 ? "+" : value < 0 ? "−" : "") + "\(abs(value))%"
    }

    /// Monday first, like the calendar.
    /// Computed, not stored: a stored list would keep the language the app started in.
    static var weekdays: [(short: String, full: String)] {[
        (Lx("Sen", en: "Mon"), Lx("Senin", en: "Monday")), (Lx("Sel", en: "Tue"), Lx("Selasa", en: "Tuesday")),
        (Lx("Rab", en: "Wed"), Lx("Rabu", en: "Wednesday")), (Lx("Kam", en: "Thu"), Lx("Kamis", en: "Thursday")),
        (Lx("Jum", en: "Fri"), Lx("Jumat", en: "Friday")), (Lx("Sab", en: "Sat"), Lx("Sabtu", en: "Saturday")),
        (Lx("Min", en: "Sun"), Lx("Minggu", en: "Sunday")),
    ]}

    /// "Jum, 2 Okt".
    static func dayLabel(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = AppLanguage.locale
        format.dateFormat = "EEE, d MMM"
        return format.string(from: date)
    }
}
