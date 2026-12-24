import XCTest
@testable import Sakuu

final class PeriodRecapTests: XCTestCase {
    private let calendar = Calendar.current
    private let cycle = PaydayCycle(day: 1)
    private let categories = ["Makan", "Belanja", "Hiburan", "Gaji"].map {
        Category(id: $0, name: $0, icon: nil, color: nil, type: $0 == "Gaji" ? .income : .expense, systemKey: nil)
    }

    private func date(_ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))! }

    private func record(_ month: Int, _ day: Int, _ category: String, _ amount: Double) -> Transaction {
        Transaction(id: UUID().uuidString, accountId: "a", counterpartyAccountId: nil, categoryId: category, amount: amount,
                    type: category == "Gaji" ? .income : .expense, description: nil, note: nil, date: date(month, day), delta: nil)
    }

    private func recap(_ transactions: [Transaction], month: Int = 11, now: Date, history: WealthHistory? = nil) -> PeriodRecap {
        PeriodRecap(transactions: transactions, categories: categories, history: history,
                    interval: cycle.period(containing: date(month, 15), calendar: calendar), cycle: cycle, now: now, calendar: calendar)
    }

    func testSavedNamesTheCategoryThatFellMost() {
        let r = recap([record(10, 2, "Makan", 100), record(10, 3, "Belanja", 900), record(11, 2, "Makan", 200), record(11, 3, "Belanja", 300)], now: date(11, 20))
        XCTAssertEqual(r.verdict, .saved(0.5))
        XCTAssertEqual(r.driver?.name, "Belanja")
        XCTAssertEqual(r.groups.map(\.kind), [.down, .up])
        XCTAssertEqual(r.groups.map(\.change), [-600, 100])
    }

    func testOverspentPutsWhatWentUpFirst() {
        let r = recap([record(10, 2, "Makan", 500), record(10, 2, "Belanja", 500), record(11, 2, "Makan", 900), record(11, 2, "Belanja", 350)], now: date(11, 20))
        XCTAssertEqual(r.verdict, .overspent(0.25))
        XCTAssertEqual(r.driver?.name, "Makan")
        XCTAssertEqual(r.groups.map(\.kind), [.up, .down])
    }

    func testThreePercentIsAlreadyAChange() {
        func verdict(_ amount: Double) -> PeriodRecap.Verdict { recap([record(10, 2, "Makan", 1000), record(11, 2, "Makan", amount)], now: date(11, 20)).verdict }
        XCTAssertEqual(verdict(970), .saved(0.03))
        XCTAssertEqual(verdict(1030), .overspent(0.03))
        XCTAssertEqual(verdict(971), .same(29))
        XCTAssertEqual(verdict(1029), .same(29))
        XCTAssertEqual(verdict(1000), .same(0))
    }

    func testTheFirstThreeDaysAreTooEarly() {
        let rows = [record(10, 1, "Makan", 100), record(11, 1, "Makan", 50)]
        let third = recap(rows, now: date(11, 3)), fourth = recap(rows, now: date(11, 4))
        XCTAssertEqual(third.verdict, .tooEarly(day: 3))
        XCTAssertEqual(third.groups.map(\.kind), [.all])
        XCTAssertNotNil(third.previousLine)
        XCTAssertEqual(fourth.verdict, .saved(0.5))
        // a finished period is never too early
        XCTAssertEqual(recap(rows, now: date(12, 2)).verdict, .saved(0.5))
    }

    func testFirstPeriodComesBeforeTooEarly() {
        let r = recap([record(11, 1, "Makan", 50)], now: date(11, 2))
        XCTAssertEqual(r.verdict, .first)
        XCTAssertNil(r.previousLine)
        XCTAssertNil(r.driver)
    }

    func testNothingSpentInTheDaysCompared() {
        // October's only expense is on the 25th, after the 20 days that count
        let r = recap([record(10, 25, "Makan", 100), record(11, 2, "Makan", 50)], now: date(11, 20))
        XCTAssertEqual(r.verdict, .nothingBefore)
        XCTAssertNil(r.previousLine)
        XCTAssertEqual(r.groups.map(\.kind), [.all])
    }

    func testRunningPeriodIsComparedWithAsManyDays() {
        let rows = [record(10, 5, "Makan", 100), record(10, 25, "Makan", 900), record(11, 5, "Makan", 100)]
        let running = recap(rows, now: date(11, 20))
        XCTAssertEqual(calendar.dateComponents([.day], from: running.compared.start, to: running.compared.end).day, 20)
        XCTAssertEqual(running.verdict, .same(0))
        // the earlier line still runs to the end of its period
        XCTAssertEqual(running.previousLine?.count, 31)
        XCTAssertEqual(running.line.count, 20)
        XCTAssertEqual(recap(rows, now: date(12, 5)).verdict, .saved(0.9))
    }

    func testNewAndDroppedCategoriesKeepTheDifferenceWhole() {
        let r = recap([record(10, 2, "Makan", 1000), record(10, 2, "Belanja", 400), record(11, 2, "Makan", 1010), record(11, 2, "Hiburan", 150)], now: date(11, 20))
        XCTAssertEqual(r.groups.map(\.kind), [.down, .up, .same])
        XCTAssertEqual(r.groups[0].rows, [.init(name: "Belanja", amount: 0, previous: 400)])
        XCTAssertEqual(r.groups[1].rows.map(\.trend), [.new])
        XCTAssertEqual(r.groups.reduce(0) { $0 + $1.change }, r.expense - r.previousExpense)
    }

    func testIncomeIsLeftOutOfTheVerdict() {
        let r = recap([record(10, 1, "Gaji", 100), record(10, 2, "Makan", 100), record(11, 1, "Gaji", 5000), record(11, 2, "Makan", 100)], now: date(11, 20))
        XCTAssertEqual(r.verdict, .same(0))
        XCTAssertEqual(r.incomeRows, [.init(name: "Gaji", amount: 5000, previous: 100)])
    }

    func testCategoryTransactionsAddUpToItsRow() {
        var rows = [record(10, 2, "Makan", 70), record(11, 2, "Makan", 100), record(11, 9, "Makan", 25), record(11, 3, "Belanja", 40)]
        rows.append(record(11, 4, "sudah dihapus", 60))
        let r = recap(rows, now: date(11, 20))
        for row in r.groups.flatMap(\.rows) {
            let found = PeriodRecap.transactions(of: row.name, type: .expense, in: r.interval, from: rows, categories: categories)
            XCTAssertEqual(found.reduce(0) { $0 + $1.amount }, row.amount, row.name)
        }
        XCTAssertEqual(PeriodRecap.transactions(of: "Makan", type: .expense, in: r.interval, from: rows, categories: categories).map(\.amount), [25, 100])
    }

    func testAssetsAgainstTheEndOfThePeriodBefore() {
        let rows = [record(10, 2, "Makan", 100), record(11, 1, "Gaji", 500), record(11, 5, "Makan", 100)]
        let wallet = Account(id: "a", name: "a", type: .bank, icon: nil, isArchived: false, isDefault: false,
                             openingBalance: 0, currentBalance: 1400, creditLimit: nil, dueDate: nil)
        let history = WealthHistory(accounts: [wallet], transactions: rows, now: date(11, 20), calendar: calendar)
        let r = recap(rows, now: date(11, 20), history: history)
        XCTAssertEqual(r.assets?.total, 1400)
        XCTAssertEqual(r.assets?.change, 400)
        XCTAssertEqual(r.assets?.course.first, 1500)
    }
}
