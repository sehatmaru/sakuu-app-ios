import Foundation

/// The 0–100 financial health score: up to five factors, each worth a fixed share, plus a tip for every
/// factor that is holding the score back. A factor that cannot be rated yet (no budget, no income recorded,
/// too little data) or does not apply (no credit card) is left out, and the score is worked out from the rest.
struct FinancialHealth {
    struct Input {
        /// Income and expense per payday cycle, oldest first. The last entry is the running cycle when `cyclesAreRunning`.
        var monthlyIncome: [Double]
        var monthlyExpense: [Double]
        /// Cash, bank and e-wallet balances; credit cards and investments excluded. What pays a card bill off.
        var liquidBalance: Double
        var creditDebt: Double
        /// Sum of the credit cards' limits; 0 when no card has one.
        var creditLimit: Double
        var hasCreditCard: Bool
        var budgetTotal: Double
        var budgetSpent: Double
        /// Share of the current cycle already gone, 0...1.
        var monthProgress: Double
        var topExpenseCategory: String?
        var hasTransactions: Bool
        /// Days between the first real transaction and today. The emergency fund needs `minDays` of it.
        var daysOfData: Int = FinancialHealth.minDays
        /// Card statements still owed past their due date.
        var overdueBills: [OverdueBill] = []
        /// Every wallet's balance, investments included, cards excluded: what the emergency fund counts. Falls back to `liquidBalance`.
        var totalBalance: Double? = nil
        /// What Beranda calls "Batas aman"; nil when it is not known (past periods in reports), which leaves that factor out.
        var safeToSpend: Double? = nil
        /// Days left in the cycle, today counted.
        var daysLeft: Int = 1
        /// True when only the running cycle exists, so its spending is projected to a whole cycle.
        var cyclesAreRunning = false

        /// Spending in one cycle, on average over the cycles shown; the running cycle is projected.
        var averageMonthlyExpense: Double {
            if cyclesAreRunning { return (monthlyExpense.last ?? 0) / max(monthProgress, 0.2) }
            let active = zip(monthlyIncome, monthlyExpense).filter { $0 + $1 > 0 }.map(\.1)
            return active.isEmpty ? 0 : active.reduce(0, +) / Double(active.count)
        }

        var usualPerDay: Double { averageMonthlyExpense / 30 }
    }

    struct OverdueBill: Equatable {
        let cardName: String
        let amount: Double
        let daysLate: Int
    }

    enum Kind: CaseIterable {
        case spendable, cashflow, emergencyFund, debt, budget
    }

    struct Factor: Identifiable {
        let kind: Kind
        let points: Int
        let maxPoints: Int
        /// What was measured, e.g. "Saldo cukup untuk 2,4 bulan pengeluaran."
        let summary: String
        /// What to do about it; nil when the factor is fine.
        let tip: String?
        /// The same finding in the words of the Kesehatan finansial page. `summary` and `tip` belong to the period analysis and the PDF.
        let reason: Reason
        /// Not rated yet: shown with a dash and left out of the score.
        var isPending = false

        var id: Kind { kind }
        var ratio: Double { isPending ? 0 : Double(points) / Double(maxPoints) }
        var missing: Int { isPending ? 0 : maxPoints - points }

        var title: String {
            switch kind {
            case .spendable: L("Batas aman")
            case .cashflow: L("Arus kas")
            case .emergencyFund: L("Dana darurat")
            case .debt: L("Utang kartu kredit")
            case .budget: L("Budget")
            }
        }
    }

    struct Reason {
        let title: String
        /// Never holds an amount, so it can be shown while balances are hidden.
        var detail: String?
        /// Replaces `detail` while amounts may be shown.
        var moneyDetail: String?
        /// What to do about it when this factor costs the most points.
        var step: Step?

        func detail(showsMoney: Bool) -> String? { showsMoney ? moneyDetail ?? detail : detail }
    }

    enum Step {
        case payBill(card: String, daysLate: Int)
        case holdBack, holdBackSlightly, postpone, saveIncome, saveForCard, saveMonthly, slowDown
    }

    /// The emergency fund compares against what you spend, so it waits for this many days of history.
    static let minDays = 14
    /// Where each factor earns all its points.
    static let savingsTarget = 0.2
    static let fundTarget = 6.0
    /// The first days carry little signal, so the budget pace never expects less than a fifth.
    static func expectedBudgetShare(_ monthProgress: Double) -> Double { max(monthProgress, 0.2) }
    /// Below this many months the emergency fund still counts as small.
    static let fundMinimum = 3.0

    let factors: [Factor]
    /// False until there is something to score; the UI then explains instead of showing 0.
    let isAvailable: Bool
    /// What this person usually spends per day, over the cycles shown.
    var usualPerDay: Double = 0

    /// Points earned out of the points the rated factors are worth, on a 0–100 scale.
    var score: Int { score(adding: 0) }

    private var possible: Int { factors.filter { !$0.isPending }.reduce(0) { $0 + $1.maxPoints } }

    private func score(adding extra: Int) -> Int {
        guard possible > 0 else { return 0 }
        let earned = factors.filter { !$0.isPending }.reduce(extra) { $0 + $1.points }
        return Int((Double(earned) * 100 / Double(possible)).rounded())
    }

    /// Factors that cost points, the biggest first, with what each takes off the 100. Rounded by largest remainder,
    /// so they always add up to 100 minus the score.
    var drops: [(factor: Factor, points: Int)] {
        let lowering = factors.filter { $0.missing > 0 }.sorted { $0.missing > $1.missing }
        guard !lowering.isEmpty else { return [] }
        var points = lowering.map { $0.missing * 100 / possible }
        let left = 100 - score - points.reduce(0, +)
        let byRemainder = lowering.indices.sorted {
            let a = lowering[$0].missing * 100 % possible, b = lowering[$1].missing * 100 % possible
            return a == b ? $0 < $1 : a > b
        }
        for index in byRemainder.prefix(left) { points[index] += 1 }
        return Array(zip(lowering, points)).map { (factor: $0, points: $1) }
    }

    /// The one thing to do now, its main part apart from the rest. `lastDay` is the last day of the period, "24 Jan".
    func nextStep(until lastDay: String) -> (lead: String, rest: String) {
        let steps = factors.compactMap(\.reason.step)
        if case .payBill(let card, let days)? = steps.first(where: { if case .payBill = $0 { true } else { false } }) {
            return (L("Bayar dulu tagihan %@", card), L(", sudah lewat %@.", Self.days(days)))
        }
        guard let biggest = drops.first?.factor, let step = biggest.reason.step else { return Self.keepGoing }
        let reachable = " " + L("Skormu bisa naik ke %lld.", score(adding: biggest.missing))
        switch step {
        case .payBill: return Self.keepGoing // answered above
        case .holdBack: return (L("Tahan belanja yang tidak wajib sampai %@.", lastDay), reachable)
        case .holdBackSlightly: return (L("Tahan belanja sedikit."), reachable)
        case .postpone: return (L("Tunda belanja sampai tagihan tertutup."), "")
        case .saveIncome: return (L("Sisihkan %lld%% begitu gajian", Int((Self.savingsTarget * 100).rounded())), L(", sebelum dipakai belanja."))
        case .saveForCard: return (L("Sisihkan uang untuk melunasi kartu"), " " + L("sebelum jatuh tempo."))
        case .saveMonthly:
            return isHealthy ? Self.keepGoing : (L("Sisihkan sedikit tiap bulan"), " " + L("untuk dana darurat."))
        case .slowDown: return (L("Pelankan belanja"), " " + L("supaya budget cukup sampai %@.", lastDay))
        }
    }

    private static var keepGoing: (lead: String, rest: String) { (L("Pertahankan."), " " + L("Keuanganmu dalam kondisi baik.")) }

    /// The verdict behind the score; the face on Beranda and the label read it from here.
    enum Level: CaseIterable {
        case healthy, fair, attention, poor

        init(score: Int) {
            self = switch score {
            case 80...: .healthy
            case 60..<80: .fair
            case 40..<60: .attention
            default: .poor
            }
        }

        var label: String {
            switch self {
            case .healthy: L("Sehat")
            case .fair: L("Cukup sehat")
            case .attention: L("Perlu perhatian")
            case .poor: L("Perlu perbaikan")
            }
        }
    }

    var level: Level { Level(score: score) }
    var label: String { level.label }

    var isHealthy: Bool { score >= 80 }

    /// Factors with a tip, the ones costing the most points first.
    var recommendations: [Factor] {
        factors.filter { $0.tip != nil }.sorted { $0.missing > $1.missing }
    }

    /// One line on Beranda: the factor costing the most points.
    var weakest: Factor? { recommendations.first { $0.missing > 0 } }

    static let empty = FinancialHealth(factors: [], isAvailable: false)

    private init(factors: [Factor], isAvailable: Bool) {
        self.factors = factors
        self.isAvailable = isAvailable
    }

    init(_ input: Input) {
        isAvailable = input.hasTransactions
        usualPerDay = input.usualPerDay
        var list: [Factor] = []
        if let safe = input.safeToSpend { list.append(Self.spendable(input, safe: safe)) }
        list.append(Self.cashflow(input))
        list.append(Self.emergencyFund(input))
        if input.hasCreditCard { list.append(Self.debt(input)) }
        list.append(Self.budget(input))
        factors = list
    }

    // MARK: Factors

    /// A factor that cannot be rated yet: left out of the score, still free to carry a tip.
    private static func pending(_ kind: Kind, _ maxPoints: Int, summary: String, tip: String? = nil, reason: Reason) -> Factor {
        Factor(kind: kind, points: 0, maxPoints: maxPoints, summary: summary, tip: tip, reason: reason, isPending: true)
    }

    private static func days(_ count: Int) -> String { count == 1 ? Lx("1 hari", en: "1 day") : L("%lld hari", count) }

    /// Two amounts to compare, short ("Rp1,1 jt"), or in full when the short ones would read the same.
    private static func pair(_ a: Double, _ b: Double) -> (String, String) {
        let short = (a.abbreviatedRupiahText, b.abbreviatedRupiahText)
        return short.0 == short.1 ? (a.formattedAsCurrency(), b.formattedAsCurrency()) : short
    }

    /// Straight lines between the given (x, points) marks; flat beyond the last one.
    private static func interpolate(_ x: Double, _ marks: [(Double, Double)]) -> Int {
        guard let last = marks.last else { return 0 }
        if x >= last.0 { return Int(last.1.rounded()) }
        for (low, high) in zip(marks, marks.dropFirst()) where x < high.0 {
            let share = (x - low.0) / (high.0 - low.0)
            return Int((low.1 + (high.1 - low.1) * share).rounded())
        }
        return 0
    }

    /// "Batas aman" per day against what you usually spend per day.
    private static func spendable(_ input: Input, safe: Double) -> Factor {
        guard safe > 0 else {
            return Factor(kind: .spendable, points: 0, maxPoints: 30,
                          summary: safe < 0 ? L("Saldo belum cukup menutup tagihan, kurang %@.", abs(safe).formattedAsCurrency())
                                            : L("Seluruh saldo sudah terpakai untuk tagihan."),
                          tip: L("Tunda pengeluaran yang tidak mendesak sampai saldo menutup tagihan."),
                          reason: safe < 0
                            ? Reason(title: L("Saldo belum cukup untuk tagihan"), moneyDetail: L("Kurang %@.", abs(safe).abbreviatedRupiahText), step: .postpone)
                            : Reason(title: L("Saldo pas untuk tagihan"), detail: L("Tidak ada sisa untuk belanja."), step: .postpone))
        }
        let perDay = safe / Double(max(input.daysLeft, 1))
        let daily = input.usualPerDay
        let fine = Reason(title: L("Belanja harianmu aman"))
        guard daily > 0 else {
            return Factor(kind: .spendable, points: 30, maxPoints: 30,
                          summary: L("Batas aman %@ per hari.", perDay.formattedAsCurrency()), tip: nil, reason: fine)
        }
        let ratio = perDay / daily
        let points = switch ratio {
        case 1...: 30
        case 0.75..<1: 25
        case 0.5..<0.75: 18
        case 0.25..<0.5: 10
        default: 5
        }
        let amounts = pair(daily, perDay)
        let isClose = ratio >= 0.75
        let reason = points == 30 ? fine : Reason(
            title: isClose ? L("Belanjamu agak besar") : L("Belanjamu terlalu besar"),
            detail: isClose ? L("Sedikit lebih besar dari yang aman per hari.") : L("Lebih besar dari yang aman per hari."),
            moneyDetail: L("Biasanya %1$@ per hari, sebaiknya %2$@.", amounts.0, amounts.1),
            step: isClose ? .holdBackSlightly : .holdBack)
        return Factor(kind: .spendable, points: points, maxPoints: 30,
                      summary: L("Batas aman %@ per hari, rata-rata belanjamu %@ per hari.", perDay.formattedAsCurrency(), daily.formattedAsCurrency()),
                      tip: points == 30 ? nil : L("Uang yang bisa dipakai per hari lebih kecil dari kebiasaan belanjamu. Tahan pengeluaran yang tidak wajib sampai akhir periode."),
                      reason: reason)
    }

    /// Share of income left after spending, over the cycles shown.
    private static func cashflow(_ input: Input) -> Factor {
        let income = input.monthlyIncome.reduce(0, +)
        let expense = input.monthlyExpense.reduce(0, +)
        let months = input.monthlyIncome.count
        guard income > 0 else {
            return pending(.cashflow, 20,
                           summary: expense > 0 ? L("Belum ada pemasukan tercatat, tapi ada pengeluaran.") : L("Belum ada pemasukan tercatat."),
                           tip: L("Catat gaji dan pemasukan lain supaya kelihatan berapa yang bisa disisihkan."),
                           reason: Reason(title: L("Arus kas"), detail: L("Catat gaji atau pemasukan lain dulu.")))
        }
        let rate = (income - expense) / income
        let points = switch rate {
        case savingsTarget...: 20
        case 0.1..<savingsTarget: 16
        case 0..<0.1: 10
        case -0.1..<0: 4
        default: 0
        }
        let percent = Int((abs(rate) * 100).rounded())
        let summary = rate >= 0
            ? L("Kamu menyisihkan %lld%% dari pemasukan %lld bulan terakhir.", percent, months)
            : L("Pengeluaranmu %lld%% lebih besar dari pemasukan %lld bulan terakhir.", percent, months)
        let tip: String? = switch rate {
        case savingsTarget...: nil
        case 0..<savingsTarget: L("Targetkan menyisihkan 20% pemasukan. Pindahkan ke tabungan begitu gajian, sebelum dipakai belanja.")
        default: input.topExpenseCategory.map { L("Pengeluaran melebihi pemasukan. Kurangi pos terbesarmu, %@, dan tunda belanja yang tidak mendesak.", $0) }
            ?? L("Pengeluaran melebihi pemasukan. Kurangi pos terbesarmu dan tunda belanja yang tidak mendesak.")
        }
        let target = Int((savingsTarget * 100).rounded())
        let reason: Reason
        if rate >= savingsTarget {
            reason = Reason(title: L("Pemasukan masih tersisa %lld%%", percent))
        } else if rate >= 0 {
            // rounding must not show the target itself as too little
            reason = Reason(title: L("Pemasukanmu hampir habis"),
                            detail: L("Tersisa %1$lld%%, sebaiknya %2$lld%%.", min(percent, target - 1), target), step: .saveIncome)
        } else {
            let over = L("Lebih besar %lld%%.", max(percent, 1))
            reason = Reason(title: L("Belanja melebihi pemasukan"),
                            detail: input.topExpenseCategory.map { over + " " + L("Paling banyak di %@.", $0) } ?? over, step: .saveIncome)
        }
        return Factor(kind: .cashflow, points: points, maxPoints: 20, summary: summary, tip: tip, reason: reason)
    }

    /// Months of spending all the wallets (investments included) cover: 1 month is 6 points, 3 are 14, 6 or more are 20.
    private static func emergencyFund(_ input: Input) -> Factor {
        guard input.daysOfData >= minDays else {
            return pending(.emergencyFund, 20, summary: L("Butuh %lld hari data supaya bisa dinilai. Tinggal %lld hari lagi.", minDays, max(0, minDays - input.daysOfData)),
                           reason: Reason(title: L("Dana darurat"), detail: L("Bisa dinilai %@ lagi.", days(minDays - input.daysOfData))))
        }
        let none = Reason(title: L("Belum ada dana darurat"), detail: L("Mulai sisihkan sedikit demi sedikit."), step: .saveMonthly)
        let funds = max(input.totalBalance ?? input.liquidBalance, 0)
        let averageExpense = input.averageMonthlyExpense
        guard averageExpense > 0 else {
            let hasBalance = funds > 0
            return Factor(kind: .emergencyFund, points: hasBalance ? 20 : 0, maxPoints: 20,
                          summary: hasBalance ? L("Belum ada pengeluaran untuk dibandingkan.") : L("Belum ada saldo tersimpan."),
                          tip: hasBalance ? nil : L("Mulai sisihkan saldo untuk dana darurat, sekecil apa pun."),
                          reason: hasBalance ? Reason(title: L("Saldo sudah tersimpan")) : none)
        }
        let months = funds / averageExpense
        let points = interpolate(months, [(0, 0), (1, 6), (fundMinimum, 14), (fundTarget, 20)])
        let covered = months.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.locale))
        let reason: Reason = if points == 20 {
            Reason(title: L("Dana darurat cukup untuk %lld bulan", Int(months)))
        } else if months < 0.05 { // also what would read as "0,0 bulan"
            none
        } else {
            Reason(title: months >= fundMinimum ? L("Dana darurat belum penuh") : L("Dana darurat masih sedikit"),
                   detail: L("Cukup untuk %1$@ bulan, sebaiknya %2$lld bulan.", covered, Int(fundTarget)), step: .saveMonthly)
        }
        let summary = funds <= 0
            ? L("Saldomu minus, belum ada dana darurat.")
            : L("Saldo cukup untuk %@ bulan pengeluaran.", covered)
        let target = averageExpense * fundMinimum
        let gap = target - funds
        let tip: String? = months >= fundMinimum ? nil
            : L("Kumpulkan dana darurat minimal 3 bulan pengeluaran, sekitar %@. Sisihkan %@ per bulan untuk mencapainya dalam setahun.",
                target.abbreviatedRupiahText, (gap / 12).abbreviatedRupiahText)
        return Factor(kind: .emergencyFund, points: points, maxPoints: 20, summary: summary, tip: tip, reason: reason)
    }

    /// Credit card use, capped while a bill is overdue: a week late still earns 8 of 20, later earns none.
    private static func debt(_ input: Input) -> Factor {
        let usage = debtUsage(input)
        guard let worst = input.overdueBills.max(by: { $0.daysLate < $1.daysLate }) else { return usage }
        let points = min(usage.points, worst.daysLate > 7 ? 0 : 8)
        let summary = input.overdueBills.count == 1
            ? L("Tagihan %@ %@ lewat jatuh tempo %lld hari.", worst.cardName, worst.amount.formattedAsCurrency(), worst.daysLate)
            : L("%lld tagihan kartu kredit lewat jatuh tempo, total %@.", input.overdueBills.count, input.overdueBills.reduce(0) { $0 + $1.amount }.formattedAsCurrency())
        let late = days(worst.daysLate)
        let step = Step.payBill(card: worst.cardName, daysLate: worst.daysLate)
        let reason = input.overdueBills.count == 1
            ? Reason(title: L("Tagihan kartu terlambat"), detail: L("%1$@, lewat %2$@.", worst.cardName, late),
                     moneyDetail: L("%1$@, lewat %2$@.", worst.cardName + " " + worst.amount.abbreviatedRupiahText, late), step: step)
            : Reason(title: L("Tagihan kartu terlambat"), detail: L("%1$lld tagihan, lewat sampai %2$@.", input.overdueBills.count, late), step: step)
        return Factor(kind: .debt, points: points, maxPoints: 20, summary: summary,
                      tip: L("Bayar tagihannya, atau catat pembayarannya kalau sudah kamu bayar, supaya skor pulih dan tidak kena bunga."),
                      reason: reason)
    }

    /// Debt risk, not card use: can the cash on hand pay the card off? Heavy use alone costs nothing
    /// (someone who pays in full every month is fine); it only earns a gentle tip.
    private static func debtUsage(_ input: Input) -> Factor {
        guard input.hasCreditCard, input.creditDebt > 0 else {
            return Factor(kind: .debt, points: 20, maxPoints: 20,
                          summary: input.hasCreditCard ? L("Tagihan kartu kreditmu sudah lunas.") : L("Tidak ada utang kartu kredit."),
                          tip: nil, reason: Reason(title: L("Tidak ada utang kartu kredit")))
        }
        let coverage = max(input.liquidBalance, 0) / input.creditDebt
        let points = coverage >= 1 ? 20 : coverage >= 0.5 ? 15 : 8
        let status = coverage >= 1 ? L("kas cukup untuk melunasi")
            : coverage >= 0.5 ? L("kas baru cukup melunasi sebagian")
            : L("kas belum cukup untuk melunasi")

        let incomes = input.monthlyIncome.filter { $0 > 0 }
        let averageIncome = incomes.isEmpty ? 0 : incomes.reduce(0, +) / Double(incomes.count)
        let base = input.creditLimit > 0 ? input.creditLimit : averageIncome
        let use = base > 0 ? input.creditDebt / base : 1
        let percent = Int((use * 100).rounded())
        let summary = input.creditLimit > 0
            ? L("Terpakai %lld%% dari limit, %@.", percent, status)
            : L("Utang kartu kredit setara %lld%% pemasukan bulanan, %@.", percent, status)
        let tip: String? = use >= 0.8
            ? L("Pemakaian kartu tinggi. Pastikan kas cukup untuk melunasi sebelum jatuh tempo.")
            : nil
        let amounts = pair(input.creditDebt, max(input.liquidBalance, 0))
        let reason = points == 20 ? Reason(title: L("Utang kartu kredit bisa dilunasi"))
            : Reason(title: L("Kas belum cukup melunasi kartu"), moneyDetail: L("Utang %1$@, kas %2$@.", amounts.0, amounts.1), step: .saveForCard)
        return Factor(kind: .debt, points: points, maxPoints: 20, summary: summary, tip: tip, reason: reason)
    }

    /// Spending pace against the budget for the part of the cycle gone. Left out when there is no budget.
    private static func budget(_ input: Input) -> Factor {
        guard input.budgetTotal > 0 else {
            return pending(.budget, 10, summary: L("Belum ada budget bulan ini."),
                           tip: input.topExpenseCategory.map { L("Buat budget, mulai dari %@ yang paling besar pengeluarannya.", $0) }
                            ?? L("Buat budget untuk kategori pengeluaran terbesarmu."),
                           reason: Reason(title: L("Budget"), detail: L("Buat budget pertamamu dulu.")))
        }
        let used = input.budgetSpent / input.budgetTotal
        let expected = expectedBudgetShare(input.monthProgress)
        let pace = input.budgetSpent / (input.budgetTotal * expected)
        let points = switch (used > 1, pace) {
        case (true, _): 0
        case (false, ..<1.0001): 10
        case (false, ..<1.1): 7
        case (false, ..<1.25): 3
        default: 0
        }
        let summary = L("Terpakai %lld%% budget, %lld%% bulan sudah lewat.",
                        Int((used * 100).rounded()), Int((input.monthProgress * 100).rounded()))
        let tip: String? = points == 10 ? nil
            : used > 1 ? L("Budget bulan ini sudah terlewati. Tahan pengeluaran yang tidak wajib sampai bulan depan.")
            : L("Belanjamu lebih cepat dari jadwal. Batasi ke %@ per hari supaya cukup sampai akhir bulan.", ((input.budgetTotal - input.budgetSpent) / max(1, (1 - input.monthProgress) * 30)).abbreviatedRupiahText)
        let usedPercent = Int((used * 100).rounded()), expectedPercent = Int((expected * 100).rounded())
        // rounding must not show the limit itself as too much
        let reason: Reason = if points == 10 {
            Reason(title: L("Budget masih sesuai jadwal"))
        } else if used > 1 {
            Reason(title: L("Budget sudah terlewati"), detail: L("Terpakai %lld%%.", max(usedPercent, 101)), step: .slowDown)
        } else {
            Reason(title: L("Budget agak cepat habis"),
                   detail: L("Sudah %1$lld%%, sebaiknya %2$lld%%.", max(usedPercent, expectedPercent + 1), expectedPercent), step: .slowDown)
        }
        return Factor(kind: .budget, points: points, maxPoints: 10, summary: summary, tip: tip, reason: reason)
    }
}

private extension Double {
    /// "Rp1,5 jt" for tips; reuses the app's short format.
    var abbreviatedRupiahText: String { "Rp" + abbreviatedRupiah() }
}

// MARK: - Payday-cycle inputs

extension FinancialHealth {
    /// Share of the payday cycle gone today (today counted), so the budget pace follows the
    /// cycle budgets run on instead of the calendar month.
    static func cycleProgress(_ cycle: PaydayCycle, on date: Date = Date(), calendar: Calendar = .current) -> Double {
        let days = cycle.days(on: date, calendar: calendar)
        return Double(days.total - days.left) / Double(max(days.total, 1))
    }

    /// Income and expense of the last three finished payday cycles, oldest first. A cycle before the
    /// first transaction is left out; with no finished cycle yet it falls back to the running one.
    static func cashflowCycles(_ transactions: [Transaction], cycle: PaydayCycle, now: Date = Date(),
                               calendar: Calendar = .current) -> (income: [Double], expense: [Double], isRunning: Bool) {
        let counted = transactions.filter { $0.type == .income || $0.type == .expense }
        let first = counted.map(\.date).min()
        var periods = [3, 2, 1].map { cycle.period(offset: -$0, from: now, calendar: calendar) }
            .filter { period in first.map { $0 < period.end } ?? false }
        // someone who started halfway through a cycle has it only partly recorded, which would pull every average down:
        // the oldest one is left out while it has fewer than half the recorded days of the cycle after it
        func recordedDays(in period: DateInterval) -> Int {
            Set(counted.filter { $0.date >= period.start && $0.date < period.end }.map { calendar.startOfDay(for: $0.date) }).count
        }
        while let oldest = periods.first {
            let next = periods.count > 1 ? periods[1] : cycle.period(containing: now, calendar: calendar)
            guard recordedDays(in: oldest) * 2 < recordedDays(in: next) else { break }
            periods.removeFirst()
        }
        let isRunning = periods.isEmpty
        if isRunning { periods = [cycle.period(containing: now, calendar: calendar)] }
        func total(_ type: Transaction.TransactionType, in period: DateInterval) -> Double {
            counted.filter { $0.type == type && $0.date >= period.start && $0.date < period.end }.reduce(0) { $0 + $1.amount }
        }
        return (periods.map { total(.income, in: $0) }, periods.map { total(.expense, in: $0) }, isRunning)
    }
}

