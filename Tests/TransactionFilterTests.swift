import XCTest
@testable import Sakuu

final class TransactionFilterTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)

    private func txn(_ type: Transaction.TransactionType, category: String? = nil, at date: Date = Date()) -> Transaction {
        Transaction(id: UUID().uuidString, accountId: "a", counterpartyAccountId: nil, categoryId: category, amount: 10_000,
                    type: type, description: nil, note: nil, date: date, delta: nil)
    }

    private func day(_ d: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour))!
    }

    func testCategoryFilterKeepsOnlyThePickedCategories() {
        var filter = TransactionFilter()
        filter.expenseCategoryIds = ["food"]
        XCTAssertTrue(filter.matches(txn(.expense, category: "food")))
        XCTAssertFalse(filter.matches(txn(.expense, category: "bills")))
        XCTAssertFalse(filter.matches(txn(.expense, category: nil)), "uncategorized does not pass a category filter")
        XCTAssertFalse(filter.matches(txn(.income, category: "salary")))
        XCTAssertFalse(filter.matches(txn(.transfer)))
        XCTAssertFalse(filter.matches(txn(.adjustment)))
    }

    func testExpenseAndIncomeCategoriesCombine() {
        var filter = TransactionFilter()
        filter.expenseCategoryIds = ["food"]
        filter.incomeCategoryIds = ["salary"]
        XCTAssertTrue(filter.matches(txn(.expense, category: "food")))
        XCTAssertTrue(filter.matches(txn(.income, category: "salary")))
        XCTAssertFalse(filter.matches(txn(.income, category: "gift")))
    }

    func testWalletFilterKeepsBothSidesOfATransfer() {
        func move(_ from: String, _ to: String?) -> Transaction {
            Transaction(id: UUID().uuidString, accountId: from, counterpartyAccountId: to, categoryId: nil, amount: 1, type: to == nil ? .expense : .transfer,
                        description: nil, note: nil, date: Date(), delta: nil)
        }
        var filter = TransactionFilter()
        filter.accountId = "b"
        XCTAssertTrue(filter.matches(move("b", nil)))
        XCTAssertTrue(filter.matches(move("a", "b")))
        XCTAssertTrue(filter.matches(move("b", "a")))
        XCTAssertFalse(filter.matches(move("a", "c")))
        XCTAssertEqual(filter.activeFilterCount, 1)
        XCTAssertEqual(filter.label(category: { _ in nil }, recorder: { $0 }, wallet: { _ in "BCA" }), "BCA")
        filter.reset()
        XCTAssertNil(filter.accountId)
    }

    func testDateRangeCountsWholeDays() {
        var filter = TransactionFilter()
        filter.dateFrom = day(14, hour: 11)   // "Hari Ini" sets now, not midnight
        filter.dateTo = day(14, hour: 11)
        XCTAssertTrue(filter.matches(txn(.expense, at: day(14, hour: 8))), "earlier the same day is in")
        XCTAssertTrue(filter.matches(txn(.expense, at: day(14, hour: 23))), "later the same day is in")
        XCTAssertFalse(filter.matches(txn(.expense, at: day(13, hour: 23))))
        XCTAssertFalse(filter.matches(txn(.expense, at: day(15, hour: 1))))
    }

    func testTypesRecurringAndRecorderStillApply() {
        var filter = TransactionFilter()
        filter.transactionTypes = [.income, .expense]
        XCTAssertTrue(filter.matches(txn(.income)))
        XCTAssertFalse(filter.matches(txn(.transfer)))
        filter.reset()
        filter.recorderId = "someone"
        XCTAssertFalse(filter.matches(txn(.expense)))
    }

    // MARK: Dates and label

    func testLastSevenAndThirtyDaysCountToday() {
        var filter = TransactionFilter()
        filter.setDates(.sevenDays, now: day(22), calendar: calendar)
        XCTAssertEqual(filter.dateFrom, day(16, hour: 0))
        XCTAssertTrue(filter.matches(txn(.expense, at: day(16, hour: 1)), calendar: calendar))
        XCTAssertFalse(filter.matches(txn(.expense, at: day(15, hour: 23)), calendar: calendar))
        filter.setDates(.thirtyDays, now: day(30), calendar: calendar)
        XCTAssertEqual(filter.dateFrom, day(1, hour: 0))
        filter.setDates(.period, cycle: PaydayCycle(day: 25), now: day(26), calendar: calendar)
        XCTAssertEqual(filter.dateFrom, day(25, hour: 0))
        filter.setDates(nil)
        XCTAssertFalse(filter.hasActiveFilters)
    }

    func testRangeTaps() {
        var filter = TransactionFilter()
        var open = filter.tapRange(day(8, hour: 0), isOpen: false)
        XCTAssertTrue(open)
        open = filter.tapRange(day(5, hour: 0), isOpen: open)
        XCTAssertTrue(open, "a day before the start starts again")
        open = filter.tapRange(day(16, hour: 0), isOpen: open)
        XCTAssertFalse(open)
        XCTAssertEqual(filter.dateFrom, day(5, hour: 0))
        XCTAssertEqual(filter.dateTo, day(16, hour: 0))
        XCTAssertEqual(filter.rangeLabel(calendar: calendar), "5 – 16 Des")
        open = filter.tapRange(day(20, hour: 0), isOpen: open)
        XCTAssertEqual(filter.rangeLabel(calendar: calendar), "20 Des")
    }

    func testLabelNamesOneFilterAndCountsMore() {
        func label(_ filter: TransactionFilter) -> String? {
            filter.label(category: { ["food": "Jajan & Kopi"][$0] }, recorder: { _ in "Dicatat Sinta" }, calendar: calendar)
        }
        var filter = TransactionFilter()
        XCTAssertNil(label(filter))
        filter.expenseCategoryIds = ["food"]
        XCTAssertEqual(label(filter), "Jajan & Kopi")
        filter.incomeCategoryIds = ["salary"]
        XCTAssertEqual(label(filter), "2 kategori")
        filter.transactionTypes = [.expense]
        XCTAssertEqual(label(filter), "2 filter")
        filter.reset()
        filter.recorderId = "x"
        XCTAssertEqual(label(filter), "Dicatat Sinta")
        filter.reset()
        filter.setDates(.sevenDays)
        XCTAssertEqual(label(filter), "7 hari terakhir")
    }
}
