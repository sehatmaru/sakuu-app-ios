import Foundation

/// A credit card's billing cycle worked out from its balance and transactions.
///
/// The card's balance is its debt. Charges between two cut-offs are billed on the second
/// cut-off (the statement) and due on the next due day. A 0% installment is billed one
/// equal part per statement. What was billed at the last cut-off, minus payments since, is
/// what the user still owes now; everything else on the card is not billed yet.
struct CreditStatement {
    enum Status {
        /// Nothing was billed at the last cut-off.
        case none
        case unpaid, partial, paid, overdue
    }

    /// The last cut-off, at the start of that day; charges up to its end were billed.
    let statementDate: Date
    let dueDate: Date
    let nextStatementDate: Date
    /// Billed at the last cut-off.
    let statementAmount: Double
    /// Paid into the card since the last cut-off.
    let paid: Double
    /// Still owed on the last statement.
    let remaining: Double
    /// Debt not billed yet: charges since the cut-off and installment parts still to come.
    let unbilled: Double
    /// What the next statement will bill: charges since the last cut-off (payments not netted), with an
    /// installment purchase counting only its first part, plus the next part of each earlier installment.
    let currentPeriod: Double
    /// Installment parts no statement has billed yet, the one due on the next statement included. Paying these
    /// early isn't how a 0% installment works, so "pay all" leaves them out.
    let installmentsToCome: Double
    /// When the statement after the next one falls due: the next reminder to set.
    let nextDueDate: Date
    let status: Status
    /// What's left of the minimum payment after what was already paid.
    let minimumDue: Double
    /// Rough interest next month if only the minimum is paid.
    let interestIfMinimum: Double
    /// Days past the due date while the statement is still owed; 0 otherwise.
    let daysOverdue: Int
    /// Days left until the due date (0 on the day itself) while the statement is still owed and not late; nil otherwise.
    let daysUntilDue: Int?

    /// The first day whose purchases get the longest interest-free period, and when they're due.
    let bestPurchaseDate: Date
    let bestPurchaseDueDate: Date

    /// Typical Indonesian card interest per month, for estimates only.
    static let monthlyInterest = 0.0175
    static let minimumShare = 0.1
    /// Typical late fee: 1% of what is owed, capped at Rp100.000. An estimate; each bank sets its own.
    static let lateFeeShare = 0.01
    static let lateFeeCap = 100_000.0
    var estimatedLateFee: Double { daysOverdue > 0 ? min((remaining * Self.lateFeeShare).rounded(), Self.lateFeeCap) : 0 }
    static let minimumFloor = 50_000.0

    // MARK: Build

    init?(card: Account, transactions: [Transaction], installments: [CardInstallment],
          today: Date = Date(), calendar: Calendar = .current) {
        guard card.isCreditCard, !card.needsCardDetails else { return nil }
        let cycle = Cycle(card: card, calendar: calendar)
        let todayStart = calendar.startOfDay(for: today)

        let last = cycle.lastCutoff(before: todayStart)
        let boundary = cycle.dayAfter(last)
        statementDate = last
        nextStatementDate = cycle.cutoff(monthAfter: last)
        dueDate = cycle.dueDate(after: last)
        nextDueDate = cycle.dueDate(after: cycle.cutoff(monthAfter: last))

        // Everything that moved the debt after the cut-off, so we can rewind to it.
        var changeSince = 0.0
        var paidSince = 0.0
        // A wallet-to-card transfer that paid an installment off early is not a payment of the last bill.
        let payoffTransfers = Set(installments.compactMap(\.settleTransferId))
        for txn in transactions where txn.date >= boundary {
            let effect = Self.debtEffect(of: txn, on: card.id)
            changeSince += effect
            // A balance adjustment made after the cut-off is debt the next statement bills; one dated
            // on the cut-off day or before (see `lastCutoffNoon`) is part of the statement itself.
            if txn.type == .adjustment, txn.accountId == card.id { changeSince += txn.delta ?? 0 }
            if payoffTransfers.contains(txn.id) { continue }
            if txn.type == .transfer, txn.counterpartyAccountId == card.id { paidSince += txn.amount }
            if txn.type == .cardPayment, txn.accountId == card.id { paidSince += txn.amount }
        }
        let balanceAtCutoff = card.balance - changeSince

        // Installment parts the statement hasn't reached yet stay out of what was billed.
        let purchases = Dictionary(transactions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var unbilledParts = 0.0
        // Debt an early payoff from a wallet already settled: unbilled at the cut-off, but no longer owed.
        var paidOffUnbilled = 0.0
        // This period's installment purchases sit in `changeSince` in full; only their first part is billed next.
        var deferredNow = 0.0
        var nextParts = 0.0
        for installment in installments where installment.accountId == card.id && installment.months > 0 {
            guard let purchase = purchases[installment.transactionId], purchase.type == .expense, purchase.accountId == card.id else { continue }
            let n = installment.months
            let reference = installment.reference(purchaseDate: purchase.date)
            let billed = cycle.cutoffsReached(from: reference, through: last, cap: n)
            let left = CardInstallment.remaining(of: purchase.amount, months: n, billed: billed)
            let inThisPeriod = purchase.date >= boundary

            if let settle = installment.settlement {
                // Everything left is billed on the first cut-off on or after the payoff day; a payoff paid from a
                // wallet takes it off the bill instead.
                let firstCutoff = cycle.cutoff(monthAfter: cycle.lastCutoff(before: calendar.startOfDay(for: settle.day)))
                if firstCutoff <= last || left == 0 { continue }
                if inThisPeriod { continue }
                switch settle.mode {
                case .nextStatement: unbilledParts += left; nextParts += left
                case .paid: paidOffUnbilled += left
                }
                continue
            }
            if inThisPeriod {
                deferredNow += purchase.amount - CardInstallment.part(1, of: purchase.amount, months: n)
                continue
            }
            unbilledParts += left
            if billed < n { nextParts += CardInstallment.part(billed + 1, of: purchase.amount, months: n) }
        }
        installmentsToCome = unbilledParts + deferredNow

        // A starting bill entered as "not printed yet" joins the statement at the cut-off it waited for.
        var unbilledOpening = 0.0
        if let until = card.openingUnbilledUntil.flatMap(Self.dateOnly.date(from:)), last < until {
            unbilledOpening = card.openingBalance
        }

        let billedAmount = max(0, balanceAtCutoff - unbilledParts - paidOffUnbilled - unbilledOpening)
        statementAmount = billedAmount
        paid = paidSince
        remaining = max(0, billedAmount - paidSince)
        unbilled = max(0, card.balance - remaining)
        currentPeriod = max(0, changeSince + paidSince - deferredNow + nextParts)

        let minimum = billedAmount > 0 ? min(billedAmount, max(billedAmount * Self.minimumShare, Self.minimumFloor)) : 0
        minimumDue = max(0, minimum - paidSince)
        interestIfMinimum = max(0, remaining - minimumDue) * Self.monthlyInterest

        status = switch (billedAmount < 1, remaining < 1, todayStart > dueDate, paidSince > 0) {
        case (true, _, _, _): .none
        case (_, true, _, _): .paid
        case (_, _, true, _): .overdue
        case (_, _, _, true): .partial
        default: .unpaid
        }

        daysOverdue = status == .overdue
            ? max(calendar.dateComponents([.day], from: dueDate, to: todayStart).day ?? 0, 0)
            : 0
        daysUntilDue = status == .unpaid || status == .partial
            ? max(calendar.dateComponents([.day], from: todayStart, to: dueDate).day ?? 0, 0)
            : nil

        // Buying the day after a cut-off pushes the bill out a full cycle.
        bestPurchaseDate = boundary == todayStart ? todayStart : cycle.dayAfter(nextStatementDate)
        let bestStatement = cycle.cutoff(monthAfter: boundary == todayStart ? last : nextStatementDate)
        bestPurchaseDueDate = cycle.dueDate(after: bestStatement)
    }

    /// How a transaction changes this card's debt: spending and cash out raise it, refunds and
    /// payments into the card lower it. Adjustments are left out: they're set against the
    /// balance directly, not billed.
    static func debtEffect(of txn: Transaction, on cardId: String) -> Double {
        switch txn.type {
        case .expense where txn.accountId == cardId: txn.amount
        case .income where txn.accountId == cardId: -txn.amount
        case .transfer where txn.accountId == cardId: txn.amount
        case .transfer where txn.counterpartyAccountId == cardId: -txn.amount
        case .cardPayment where txn.accountId == cardId: -txn.amount
        default: 0
        }
    }

    private static let dateOnly: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// The next cut-off after today for a card cutting off on `statementDay`, as "yyyy-MM-dd".
    static func nextCutoffString(statementDay: Int, today: Date = Date(), calendar: Calendar = .current) -> String {
        let cycle = Cycle(statementDay: statementDay, dueDay: statementDay, calendar: calendar)
        return dateOnly.string(from: cycle.cutoff(monthAfter: cycle.lastCutoff(before: calendar.startOfDay(for: today))))
    }

    /// Noon on the last cut-off day: a balance adjustment dated here lands in the printed statement.
    static func lastCutoffNoon(statementDay: Int, today: Date = Date(), calendar: Calendar = .current) -> Date {
        let cycle = Cycle(statementDay: statementDay, dueDay: statementDay, calendar: calendar)
        let day = cycle.lastCutoff(before: calendar.startOfDay(for: today))
        return calendar.date(byAdding: .hour, value: 12, to: day) ?? day
    }

    /// The last cut-off before today: what the card has already billed runs up to it.
    static func lastCutoff(card: Account, today: Date = Date(), calendar: Calendar = .current) -> Date {
        let cycle = Cycle(card: card, calendar: calendar)
        return cycle.lastCutoff(before: calendar.startOfDay(for: today))
    }

    /// The statement a purchase made on `date` lands on, and when that's due.
    static func billing(forPurchaseOn date: Date, card: Account, calendar: Calendar = .current) -> (statement: Date, due: Date) {
        let cycle = Cycle(card: card, calendar: calendar)
        let day = calendar.startOfDay(for: date)
        let statement = cycle.cutoff(monthAfter: cycle.lastCutoff(before: day))
        return (statement, cycle.dueDate(after: statement))
    }

    /// The cut-off the last part of an installment bought on `purchase` is billed on.
    static func finalBillingDate(purchaseOn purchase: Date, months: Int, card: Account, calendar: Calendar = .current) -> Date {
        let cycle = Cycle(card: card, calendar: calendar)
        var cutoff = cycle.cutoff(monthAfter: cycle.lastCutoff(before: calendar.startOfDay(for: purchase)))
        for _ in 1..<max(months, 1) { cutoff = cycle.cutoff(monthAfter: cutoff) }
        return cutoff
    }

    /// The cut-offs every part of an installment bills on, in order (one per month). Used to match
    /// a bank notification against the part it belongs to (Enhancement 3).
    static func partBillings(of installment: CardInstallment, purchaseDate: Date, card: Account,
                             calendar: Calendar = .current) -> [Date] {
        let cycle = Cycle(card: card, calendar: calendar)
        var cutoff = cycle.cutoff(monthAfter: cycle.lastCutoff(before: calendar.startOfDay(for: installment.reference(purchaseDate: purchaseDate))))
        var dates: [Date] = []
        for _ in 0..<max(installment.months, 1) {
            dates.append(cutoff)
            cutoff = cycle.cutoff(monthAfter: cutoff)
        }
        return dates
    }

    /// Parts of an installment billed so far (0...months).
    static func billedParts(of installment: CardInstallment, purchaseDate: Date, card: Account,
                            today: Date = Date(), calendar: Calendar = .current) -> Int {
        let cycle = Cycle(card: card, calendar: calendar)
        let last = cycle.lastCutoff(before: calendar.startOfDay(for: today))
        return cycle.cutoffsReached(from: installment.reference(purchaseDate: purchaseDate), through: last, cap: installment.months)
    }

    // MARK: Cycle dates

    /// Cut-off and due days of one card, clamped to each month's length.
    private struct Cycle {
        let statementDay: Int
        let dueDay: Int
        let calendar: Calendar

        init(statementDay: Int, dueDay: Int, calendar: Calendar) {
            self.statementDay = statementDay
            self.dueDay = dueDay
            self.calendar = calendar
        }

        init(card: Account, calendar: Calendar) {
            // Cards saved before cut-off existed: assume the statement prints 15 days before the due day.
            let due = card.dueDay ?? ((card.statementDay ?? 25) + 14) % 31 + 1
            statementDay = card.statementDay ?? (due + 15) % 31 + 1
            dueDay = due
            self.calendar = calendar
        }

        func day(_ day: Int, inMonthOf date: Date) -> Date {
            let comps = calendar.dateComponents([.year, .month], from: date)
            let first = calendar.date(from: comps) ?? date
            let length = calendar.range(of: .day, in: .month, for: first)?.count ?? 28
            return calendar.date(byAdding: .day, value: min(day, length) - 1, to: first) ?? first
        }

        func dayAfter(_ date: Date) -> Date {
            calendar.date(byAdding: .day, value: 1, to: date) ?? date
        }

        /// The latest cut-off strictly before `day`; a cut-off day itself is still open.
        func lastCutoff(before day: Date) -> Date {
            let thisMonth = self.day(statementDay, inMonthOf: day)
            if thisMonth < day { return thisMonth }
            let previous = calendar.date(byAdding: .month, value: -1, to: day) ?? day
            return self.day(statementDay, inMonthOf: previous)
        }

        func cutoff(monthAfter date: Date) -> Date {
            let next = calendar.date(byAdding: .month, value: 1, to: date) ?? date
            return day(statementDay, inMonthOf: next)
        }

        /// The first due day after a cut-off.
        func dueDate(after cutoff: Date) -> Date {
            let sameMonth = day(dueDay, inMonthOf: cutoff)
            if sameMonth > cutoff { return sameMonth }
            let next = calendar.date(byAdding: .month, value: 1, to: cutoff) ?? cutoff
            return day(dueDay, inMonthOf: next)
        }

        /// Cut-offs from the one that bills `purchase` through `last`, capped.
        func cutoffsReached(from purchase: Date, through last: Date, cap: Int) -> Int {
            var cutoff = cutoff(monthAfter: lastCutoff(before: calendar.startOfDay(for: purchase)))
            var count = 0
            while cutoff <= last, count < cap {
                count += 1
                cutoff = self.cutoff(monthAfter: cutoff)
            }
            return count
        }
    }
}
