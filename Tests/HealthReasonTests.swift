import XCTest
@testable import Sakuu

/// The words and numbers of the Kesehatan finansial page.
@MainActor
final class HealthReasonTests: XCTestCase {
    override func setUp() {
        UserDefaults.standard.set("id", forKey: "appLanguage")
    }

    /// Everything full: 3,000,000 a month is 100,000 a day.
    private func input(_ change: (inout FinancialHealth.Input) -> Void = { _ in }) -> FinancialHealth.Input {
        var input = FinancialHealth.Input(
            monthlyIncome: [10_000_000], monthlyExpense: [3_000_000], liquidBalance: 30_000_000,
            creditDebt: 0, creditLimit: 10_000_000, hasCreditCard: true, budgetTotal: 1_000_000, budgetSpent: 400_000,
            monthProgress: 0.45, topExpenseCategory: "Makan", hasTransactions: true, safeToSpend: 3_000_000, daysLeft: 10)
        change(&input)
        return input
    }

    private func reason(_ kind: FinancialHealth.Kind, _ change: (inout FinancialHealth.Input) -> Void) -> [String?] {
        let reason = FinancialHealth(input(change)).factors.first { $0.kind == kind }!.reason
        return [reason.title, reason.detail(showsMoney: true), reason.detail(showsMoney: false)]
    }

    private func step(_ change: (inout FinancialHealth.Input) -> Void) -> String {
        let step = FinancialHealth(input(change)).nextStep(until: "24 Jan")
        return "**\(step.lead)**\(step.rest)"
    }

    // MARK: Section 2

    func testDropsAlwaysAddUpToWhatIsMissing() {
        var checked = 0
        for safe in [nil, -1, 0, 200_000, 400_000, 600_000, 900_000, 2_000_000] as [Double?] {
            for income in [0, 2_800_000, 3_200_000, 3_500_000, 10_000_000.0] {
                for liquid in [0, 2_000_000, 9_000_000, 14_000_000, 30_000_000.0] {
                    for days in [5, 40] {
                        for debt in [nil, 0, 12_000_000] as [Double?] {
                            for spent in [nil, 400_000, 480_000, 550_000, 1_200_000] as [Double?] {
                                let health = FinancialHealth(input {
                                    $0.safeToSpend = safe
                                    $0.monthlyIncome = [income]
                                    $0.liquidBalance = liquid
                                    $0.daysOfData = days
                                    $0.hasCreditCard = debt != nil
                                    $0.creditDebt = debt ?? 0
                                    $0.budgetTotal = spent == nil ? 0 : 1_000_000
                                    $0.budgetSpent = spent ?? 0
                                })
                                guard health.factors.contains(where: { !$0.isPending }) else { continue }
                                let drops = health.drops
                                XCTAssertEqual(drops.reduce(0) { $0 + $1.points }, 100 - health.score)
                                XCTAssertEqual(drops.map(\.points), drops.map(\.points).sorted(by: >))
                                XCTAssertEqual(drops.count, health.factors.filter { $0.missing > 0 }.count)
                                checked += 1
                            }
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(checked, 5_000)
    }

    /// Only the spendable factor is rated: 5 of its 30 points are 17 of 100.
    func testDropsUseTheHundredScale() {
        let health = FinancialHealth(input {
            $0.monthlyIncome = [0]; $0.daysOfData = 5; $0.hasCreditCard = false; $0.budgetTotal = 0; $0.safeToSpend = 800_000
        })
        XCTAssertEqual(health.score, 83)
        XCTAssertEqual(health.drops.map(\.points), [17])
        XCTAssertTrue(FinancialHealth(input()).drops.isEmpty)
        XCTAssertEqual(FinancialHealth(input()).score, 100)
    }

    // MARK: Section 3

    func testSpendable() {
        XCTAssertEqual(reason(.spendable) { $0.safeToSpend = 423_000 },
                       ["Belanjamu terlalu besar", "Biasanya Rp100 rb per hari, sebaiknya Rp42 rb.", "Lebih besar dari yang aman per hari."])
        XCTAssertEqual(reason(.spendable) { $0.safeToSpend = 749_000 }[0], "Belanjamu terlalu besar")
        XCTAssertEqual(reason(.spendable) { $0.safeToSpend = 750_000 },
                       ["Belanjamu agak besar", "Biasanya Rp100 rb per hari, sebaiknya Rp75 rb.", "Sedikit lebih besar dari yang aman per hari."])
        XCTAssertEqual(reason(.spendable) { $0.safeToSpend = -2_400_000 }, ["Saldo belum cukup untuk tagihan", "Kurang Rp2,4 jt.", nil])
        XCTAssertEqual(reason(.spendable) { $0.safeToSpend = 0 },
                       ["Saldo pas untuk tagihan", "Tidak ada sisa untuk belanja.", "Tidak ada sisa untuk belanja."])
        XCTAssertEqual(reason(.spendable) { _ in }, ["Belanja harianmu aman", nil, nil])
    }

    /// 100,000 and 99,900 both shorten to "Rp100 rb".
    func testAmountsThatShortenAlikeAreWrittenInFull() {
        let detail = reason(.spendable) { $0.safeToSpend = 999_000 }[1]!
        XCTAssertTrue(detail.contains("100.000") && detail.contains("99.900"), detail)
    }

    func testCashflow() {
        XCTAssertEqual(reason(.cashflow) { $0.monthlyIncome = [3_260_000] },
                       ["Pemasukanmu hampir habis", "Tersisa 8%, sebaiknya 20%.", "Tersisa 8%, sebaiknya 20%."])
        XCTAssertEqual(reason(.cashflow) { $0.monthlyIncome = [3_745_000] }[1], "Tersisa 19%, sebaiknya 20%.") // 19.9%
        XCTAssertEqual(reason(.cashflow) { $0.monthlyIncome = [2_830_000] }[0], "Belanja melebihi pemasukan")
        XCTAssertEqual(reason(.cashflow) { $0.monthlyIncome = [2_830_000] }[1], "Lebih besar 6%. Paling banyak di Makan.")
        XCTAssertEqual(reason(.cashflow) { $0.monthlyIncome = [2_830_000]; $0.topExpenseCategory = nil }[1], "Lebih besar 6%.")
        XCTAssertEqual(reason(.cashflow) { $0.monthlyIncome = [4_615_000] }, ["Pemasukan masih tersisa 35%", nil, nil])
        XCTAssertEqual(reason(.cashflow) { $0.monthlyIncome = [0] },
                       ["Arus kas", "Catat gaji atau pemasukan lain dulu.", "Catat gaji atau pemasukan lain dulu."])
    }

    func testEmergencyFund() {
        XCTAssertEqual(reason(.emergencyFund) { $0.liquidBalance = 14_700_000 }[0], "Dana darurat belum penuh")
        XCTAssertEqual(reason(.emergencyFund) { $0.liquidBalance = 14_700_000 }[1], "Cukup untuk 4,9 bulan, sebaiknya 6 bulan.")
        XCTAssertEqual(reason(.emergencyFund) { $0.liquidBalance = 2_400_000 }[0], "Dana darurat masih sedikit")
        XCTAssertEqual(reason(.emergencyFund) { $0.liquidBalance = 2_400_000 }[1], "Cukup untuk 0,8 bulan, sebaiknya 6 bulan.")
        for balance in [0, -500_000, 100_000.0] {
            XCTAssertEqual(reason(.emergencyFund) { $0.liquidBalance = balance }[0], "Belum ada dana darurat")
            XCTAssertEqual(reason(.emergencyFund) { $0.liquidBalance = balance }[1], "Mulai sisihkan sedikit demi sedikit.")
        }
        XCTAssertEqual(reason(.emergencyFund) { $0.liquidBalance = 20_000_000 }, ["Dana darurat cukup untuk 6 bulan", nil, nil])
        XCTAssertEqual(reason(.emergencyFund) { $0.monthlyExpense = [0] }[0], "Saldo sudah tersimpan")
        XCTAssertEqual(reason(.emergencyFund) { $0.daysOfData = 5 }[1], "Bisa dinilai 9 hari lagi.")
        XCTAssertEqual(reason(.emergencyFund) { $0.daysOfData = 13 }[1], "Bisa dinilai 1 hari lagi.")
    }

    func testCard() {
        let visa = FinancialHealth.OverdueBill(cardName: "BCA Visa", amount: 2_900_000, daysLate: 5)
        let other = FinancialHealth.OverdueBill(cardName: "Mandiri", amount: 100_000, daysLate: 9)
        XCTAssertEqual(reason(.debt) { $0.creditDebt = 2_900_000; $0.overdueBills = [visa] },
                       ["Tagihan kartu terlambat", "BCA Visa Rp2,9 jt, lewat 5 hari.", "BCA Visa, lewat 5 hari."])
        XCTAssertEqual(reason(.debt) { $0.creditDebt = 2_900_000; $0.overdueBills = [visa, other, visa] }[1], "3 tagihan, lewat sampai 9 hari.")
        XCTAssertEqual(reason(.debt) { $0.creditDebt = 2_900_000; $0.liquidBalance = 1_200_000 },
                       ["Kas belum cukup melunasi kartu", "Utang Rp2,9 jt, kas Rp1,2 jt.", nil])
        XCTAssertEqual(reason(.debt) { $0.creditDebt = 9_000_000 }, ["Utang kartu kredit bisa dilunasi", nil, nil])
        XCTAssertEqual(reason(.debt) { _ in }, ["Tidak ada utang kartu kredit", nil, nil])
    }

    func testBudget() {
        XCTAssertEqual(reason(.budget) { $0.budgetSpent = 480_000 }[0], "Budget agak cepat habis")
        XCTAssertEqual(reason(.budget) { $0.budgetSpent = 480_000 }[1], "Sudah 48%, sebaiknya 45%.")
        XCTAssertEqual(reason(.budget) { $0.budgetSpent = 451_000 }[1], "Sudah 46%, sebaiknya 45%.") // never "45%, sebaiknya 45%"
        XCTAssertEqual(reason(.budget) { $0.budgetSpent = 220_000; $0.monthProgress = 0.05 }[1], "Sudah 22%, sebaiknya 20%.")
        XCTAssertEqual(reason(.budget) { $0.budgetSpent = 1_120_000 }[0], "Budget sudah terlewati")
        XCTAssertEqual(reason(.budget) { $0.budgetSpent = 1_120_000 }[1], "Terpakai 112%.")
        XCTAssertEqual(reason(.budget) { _ in }, ["Budget masih sesuai jadwal", nil, nil])
        XCTAssertEqual(reason(.budget) { $0.budgetTotal = 0 }[1], "Buat budget pertamamu dulu.")
    }

    // MARK: Section 4

    func testNextStep() {
        XCTAssertEqual(step { $0.creditDebt = 2_900_000; $0.safeToSpend = -1
                              $0.overdueBills = [.init(cardName: "BCA Visa", amount: 2_900_000, daysLate: 5)] },
                       "**Bayar dulu tagihan BCA Visa**, sudah lewat 5 hari.")
        XCTAssertEqual(step { $0.safeToSpend = 423_000; $0.liquidBalance = 14_700_000 },
                       "**Tahan belanja yang tidak wajib sampai 24 Jan.** Skormu bisa naik ke 98.")
        XCTAssertEqual(step { $0.safeToSpend = 800_000 }, "**Tahan belanja sedikit.** Skormu bisa naik ke 100.")
        XCTAssertEqual(step { $0.safeToSpend = 0 }, "**Tunda belanja sampai tagihan tertutup.**")
        XCTAssertEqual(step { $0.safeToSpend = -1 }, "**Tunda belanja sampai tagihan tertutup.**")
        XCTAssertEqual(step { $0.monthlyIncome = [3_100_000] }, "**Sisihkan 20% begitu gajian**, sebelum dipakai belanja.")
        XCTAssertEqual(step { $0.creditDebt = 90_000_000 }, "**Sisihkan uang untuk melunasi kartu** sebelum jatuh tempo.")
        XCTAssertEqual(step { $0.liquidBalance = 0; $0.budgetSpent = 1_200_000 }, "**Sisihkan sedikit tiap bulan** untuk dana darurat.")
        XCTAssertEqual(step { $0.budgetSpent = 1_200_000 }, "**Pelankan belanja** supaya budget cukup sampai 24 Jan.")
        XCTAssertEqual(step { $0.liquidBalance = 14_700_000 }, "**Pertahankan.** Keuanganmu dalam kondisi baik.")
        XCTAssertEqual(step { _ in }, "**Pertahankan.** Keuanganmu dalam kondisi baik.")
    }

    /// Amounts must not slip into the sentences shown while balances are hidden.
    func testNoMoneyInTheHiddenWords() {
        for safe in [-1, 0, 400_000, 900_000, 3_000_000.0] {
            for liquid in [0, 1_200_000, 30_000_000.0] {
                for overdue in [[], [FinancialHealth.OverdueBill(cardName: "BCA Visa", amount: 1, daysLate: 2)]] {
                    let health = FinancialHealth(input {
                        $0.safeToSpend = safe; $0.liquidBalance = liquid; $0.creditDebt = 2_900_000; $0.overdueBills = overdue
                    })
                    let step = health.nextStep(until: "24 Jan")
                    let words = health.factors.flatMap { [$0.reason.title, $0.reason.detail(showsMoney: false) ?? ""] } + [step.lead, step.rest]
                    XCTAssertFalse(words.contains { $0.contains("Rp") })
                }
            }
        }
    }
}
