import SwiftUI

private enum CardUI {
    static let box = Color(light: 0xF7F7F8, dark: 0x2A2A2A)
    static let warmInk = Color(light: 0xC2410C, dark: 0xFFA05C)

    static func month(_ date: Date) -> String {
        let f = DateFormatter(); f.locale = AppLanguage.locale; f.dateFormat = "LLLL"
        return f.string(from: date).capitalized(with: AppLanguage.locale)
    }
}

/// Design 3b: a credit card's history grouped by billing cycle, with search.
struct CardHistoryView: View {
    let account: Account
    let statement: CreditStatement?
    let transactions: [Transaction]
    let categories: [Category]
    let accounts: [Account]
    let isBalanceVisible: Bool

    @State private var searchText = ""
    @State private var expanded: Set<Date> = []
    /// Installments of this card still being billed, by purchase transaction id.
    @State private var running: [String: RunningInstallment] = [:]

    private var query: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cycles: [CreditStatement.BillingCycle] { CreditStatement.cycles(card: account, transactions: transactions) }

    private func money(_ value: Double) -> String { isBalanceVisible ? value.formattedAsCurrency() : "Rp" + hiddenAmount }

    private func visible(_ cycle: CreditStatement.BillingCycle) -> [Transaction] {
        let names = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })
        let list = cycle.transactions.newestFirst()
        guard !query.isEmpty else { return list }
        return list.filter { $0.matches(search: query, categoryName: $0.categoryId.flatMap { names[$0] }) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                searchField
                let all = cycles
                if transactions.isEmpty {
                    EmptyMessage(icon: "clock.arrow.circlepath", title: L("Belum ada transaksi"),
                                 message: L("Transaksi yang kamu catat di %@ akan muncul di sini.", account.name))
                        .padding(.top, 80)
                } else {
                    ForEach(Array(all.enumerated()), id: \.element.id) { index, cycle in
                        cycleBox(cycle, index: index)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .fillsBehindKeyboard()
        .task(id: transactions.count) { await loadInstallments() }
    }

    private func loadInstallments() async {
        guard account.isCreditCard,
              let plans = try? await SupabaseRepository.shared.fetchInstallments(accountIds: [account.id]) else { return }
        let end = PaydayCycle.current.period(containing: Date()).end.addingTimeInterval(-1)
        let found = RunningInstallments.compute(installments: plans, transactions: transactions, accounts: accounts, periodEnd: end)
        running = Dictionary(found.map { ($0.transactionId, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 16)).foregroundStyle(Color.appTextTertiary)
            TextField("Cari transaksi atau kategori", text: $searchText)
                .font(.app(16))
                .submitLabel(.search)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Color.appFill, in: RoundedRectangle(cornerRadius: 12))
        .padding(.top, 4)
    }

    private func period(_ c: CreditStatement.BillingCycle) -> String {
        TransactionDates.dayMonth.string(from: c.start) + " – " + TransactionDates.dayMonth.string(from: c.end)
    }

    @ViewBuilder private func cycleBox(_ cycle: CreditStatement.BillingCycle, index: Int) -> some View {
        let rows = visible(cycle)
        let isLatestBilled = index == 1
        let isOpen = cycle.isOpen
        let hasContent = !cycle.transactions.isEmpty || (isOpen && (statement?.unbilled ?? 0) >= 1)
        let searching = !query.isEmpty
        if (searching && rows.isEmpty) || (!searching && !hasContent && index > 1) {
            EmptyView()
        } else if isOpen || isLatestBilled {
            expandedBox(cycle, rows: rows, isLatestBilled: isLatestBilled)
        } else {
            let isExpanded = searching || expanded.contains(cycle.id)
            collapsedBox(cycle, rows: rows, isExpanded: isExpanded)
        }
    }

    /// One header for every bill box: title and period on the left, the amount over its status on the right.
    private func cycleHeader(_ cycle: CreditStatement.BillingCycle, title: String, amount: Double,
                             status: String?, statusColor: Color, chevron: String? = nil) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.app(16, weight: .semibold)).lineLimit(1)
                Text(period(cycle)).font(.app(13)).foregroundStyle(Color.appTextSecondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(money(amount)).font(.app(16, weight: .semibold)).monospacedDigit().lineLimit(1)
                if let status {
                    Text(status).font(.app(13)).fontWeight(.medium).foregroundStyle(statusColor).lineLimit(1)
                }
            }
            if let chevron {
                Image(systemName: chevron).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.appTextTertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardUI.box)
        .contentShape(Rectangle())
    }

    private func expandedBox(_ cycle: CreditStatement.BillingCycle, rows: [Transaction], isLatestBilled: Bool) -> some View {
        let s = statement
        let amount = cycle.isOpen ? (s?.unbilled ?? cycle.charged) : (s?.statementAmount ?? cycle.charged)
        let remaining = isLatestBilled ? (s?.remaining ?? 0) : 0
        let overdue = s?.status == .overdue
        let status: String?
        let color: Color
        if cycle.isOpen {
            status = L("Ditagih %@", TransactionDates.dayMonth.string(from: cycle.end)); color = Color.appTextSecondary
        } else if remaining >= 1 {
            status = L("Sisa %@", money(remaining)); color = overdue ? Color.appError : CardUI.warmInk
        } else if amount >= 1 {
            status = L("Lunas"); color = Color.appPrimary
        } else {
            status = nil; color = Color.appTextSecondary
        }
        return VStack(spacing: 0) {
            cycleHeader(cycle, title: cycle.isOpen ? L("Belum ditagih") : L("Tagihan %@", CardUI.month(cycle.dueDate)),
                        amount: amount, status: status, statusColor: color)
            ForEach(rows) { txn in transactionRow(txn) }
        }
        .foregroundStyle(Color.appText)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.appSeparator, lineWidth: 1))
        .padding(.top, 16)
    }

    private func collapsedBox(_ cycle: CreditStatement.BillingCycle, rows: [Transaction], isExpanded: Bool) -> some View {
        let settled = cycle.charged < 1 || cycle.paid >= cycle.charged - 1
        return VStack(spacing: 0) {
            Button {
                withAnimation(.settle(0.35)) {
                    if expanded.contains(cycle.id) { expanded.remove(cycle.id) } else { expanded.insert(cycle.id) }
                }
            } label: {
                cycleHeader(cycle, title: L("Tagihan %@", CardUI.month(cycle.dueDate)), amount: cycle.charged,
                            status: settled ? L("Lunas") : L("Sisa %@", money(max(cycle.charged - cycle.paid, 0))),
                            statusColor: settled ? Color.appPrimary : CardUI.warmInk,
                            chevron: isExpanded ? "chevron.up" : "chevron.down")
            }
            .buttonStyle(.plain)
            if isExpanded { ForEach(rows) { txn in transactionRow(txn) } }
        }
        .foregroundStyle(Color.appText)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.appSeparator, lineWidth: 1))
        .padding(.top, 16)
    }

    private func transactionRow(_ txn: Transaction) -> some View {
        NavigationLink(destination: TransactionDetailView(transaction: txn, categories: categories, accounts: accounts).detailPage()) {
            TransactionRowView(transaction: txn, categories: categories, accounts: accounts, showBalance: isBalanceVisible, showDate: true,
                               installment: running[txn.id].map { ($0.billedNow, $0.months) },
                               installmentMonthly: running[txn.id]?.monthly)
                .padding(.horizontal, 16)
                .overlay(alignment: .top) { Rectangle().fill(Color.appSeparator).frame(height: 1) }
        }
        .buttonStyle(RowPressStyle())
    }
}
