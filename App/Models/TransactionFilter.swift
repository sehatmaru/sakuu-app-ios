import Foundation

struct TransactionFilter: Equatable {
    var transactionTypes: Set<Transaction.TransactionType> = []
    var expenseCategoryIds: Set<String> = []
    var incomeCategoryIds: Set<String> = []
    var dateFrom: Date?
    var dateTo: Date?
    /// Only transactions posted from recurring bills.
    var recurringOnly = false
    /// Only what this member recorded (K17); a profile id.
    var recorderId: String?
    /// Only what touched this wallet, on either side of a transfer.
    var accountId: String?

    /// The quick choice behind `dateFrom` and `dateTo`; nil for a range picked by hand.
    private(set) var datePreset: DatePreset?

    enum DatePreset: CaseIterable {
        case today, sevenDays, thirtyDays, period

        var title: String {
            switch self {
            case .today: L("Hari ini")
            case .sevenDays: L("7 hari terakhir")
            case .thirtyDays: L("30 hari terakhir")
            case .period: L("Periode ini")
            }
        }
    }

    var hasActiveFilters: Bool { activeFilterCount > 0 }

    var categoryCount: Int { expenseCategoryIds.count + incomeCategoryIds.count }
    var hasDates: Bool { dateFrom != nil || dateTo != nil }

    /// Kinds of filter in use, so any number of categories counts once.
    var activeFilterCount: Int {
        [!transactionTypes.isEmpty, categoryCount > 0, recorderId != nil, accountId != nil, hasDates, recurringOnly].count { $0 }
    }

    // MARK: Dates

    /// "7 hari terakhir" is today and the six days before it.
    mutating func setDates(_ preset: DatePreset?, cycle: PaydayCycle = .current, now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        datePreset = preset
        dateTo = preset == nil ? nil : today
        dateFrom = switch preset {
        case nil: nil
        case .today: today
        case .sevenDays: calendar.date(byAdding: .day, value: -6, to: today)
        case .thirtyDays: calendar.date(byAdding: .day, value: -29, to: today)
        case .period: cycle.period(containing: today, calendar: calendar).start
        }
    }

    /// A tap in the range calendar. The first one starts a range of one day, the second ends it; one before the start, or
    /// after a finished range (`isOpen` false), starts again. Returns whether the range still waits for its end.
    mutating func tapRange(_ day: Date, isOpen: Bool) -> Bool {
        datePreset = nil
        if isOpen, let dateFrom, day >= dateFrom {
            dateTo = day
            return false
        }
        dateFrom = day
        dateTo = day
        return true
    }

    // MARK: Words

    /// "8 – 16 Des", or "28 Nov – 3 Des" across months; nil without dates.
    func rangeLabel(calendar: Calendar = .current) -> String? {
        guard let from = dateFrom, let to = dateTo else { return nil }
        let end = Self.formatter("d MMM", calendar).string(from: to)
        if calendar.isDate(from, inSameDayAs: to) { return end }
        let sameMonth = calendar.isDate(from, equalTo: to, toGranularity: .month)
        return Self.formatter(sameMonth ? "d" : "d MMM", calendar).string(from: from) + " – " + end
    }

    /// The word for the dates: the quick choice, or the range itself.
    func dateLabel(calendar: Calendar = .current) -> String? { datePreset?.title ?? rangeLabel(calendar: calendar) }

    static func typeLabel(_ type: Transaction.TransactionType) -> String {
        switch type {
        case .income: L("Pemasukan")
        case .expense: L("Pengeluaran")
        case .transfer: L("Transfer")
        case .adjustment: L("Penyesuaian saldo")
        case .cardPayment: L("Bayar tagihan")
        }
    }

    /// "Jajan & Kopi", or "2 kategori"; nil without any.
    func categoryLabel(name: (String) -> String?) -> String? {
        guard categoryCount > 0 else { return nil }
        if categoryCount == 1, let id = expenseCategoryIds.first ?? incomeCategoryIds.first, let name = name(id) { return name }
        return L("%lld kategori", categoryCount)
    }

    /// What the search field shows for the filters in use: the one filter's name, "2 filter", or nil without any.
    /// `recorder` turns a profile id into "Dicatat Sinta".
    func label(category: (String) -> String?, recorder: (String) -> String, wallet: (String) -> String? = { _ in nil }, calendar: Calendar = .current) -> String? {
        guard activeFilterCount < 2 else { return L("%lld filter", activeFilterCount) }
        if let type = transactionTypes.first { return Self.typeLabel(type) }
        if let recorderId { return recorder(recorderId) }
        if let accountId { return wallet(accountId) ?? L("Dompet") }
        if recurringOnly { return L("Berulang") }
        return categoryLabel(name: category) ?? dateLabel(calendar: calendar)
    }

    private static func formatter(_ format: String, _ calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter
    }

    /// Whether a transaction passes every filter here (the text search is separate).
    /// A category filter keeps only expenses in the chosen expense categories and income in the chosen income categories;
    /// an uncategorized entry or another type does not pass it. Dates count whole days.
    func matches(_ tx: Transaction, calendar: Calendar = .current) -> Bool {
        if !transactionTypes.isEmpty, !transactionTypes.contains(tx.type) { return false }
        if recurringOnly, !tx.isRecurring { return false }
        if let recorderId, tx.recorderId != recorderId { return false }
        if let accountId, tx.accountId != accountId, tx.counterpartyAccountId != accountId { return false }
        if !expenseCategoryIds.isEmpty || !incomeCategoryIds.isEmpty {
            guard let id = tx.categoryId else { return false }
            switch tx.type {
            case .expense: if !expenseCategoryIds.contains(id) { return false }
            case .income: if !incomeCategoryIds.contains(id) { return false }
            default: return false
            }
        }
        // a date picked with a time of day (the presets use "now") must not cut off the same day's earlier entries
        if let dateFrom, tx.date < calendar.startOfDay(for: dateFrom) { return false }
        if let dateTo, let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: dateTo)), tx.date >= end { return false }
        return true
    }

    mutating func reset() { self = TransactionFilter() }
}
