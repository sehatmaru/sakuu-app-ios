import SwiftUI

/// Search on Transaksi, in place of the page: one field with the filters inside it, a sentence that adds the results up,
/// then the results per day out of the whole history.
struct TransactionSearchView: View {
    @ObservedObject var viewModel: TransactionListViewModel
    let isBalanceVisible: Bool
    let onClose: () -> Void

    @ObservedObject private var store = TransactionStore.shared
    @ObservedObject private var workspace = WorkspaceStore.shared
    @State private var query = ""
    @State private var filter = TransactionFilter()
    @State private var showsFilter = false
    @State private var didFocus = false
    @FocusState private var isFocused: Bool

    var body: some View {
        let results = viewModel.search(query, filter: filter)
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                field
                Button(L("Batal"), action: onClose)
                    .font(.app(16))
                    .foregroundStyle(Color.appText)
                    .frame(minHeight: 44)
                    .buttonStyle(RowPressStyle())
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 4)

            List {
                if store.isComplete {
                    sentence(results)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24)
                        .padding(.top, 10)
                        .flatRow()
                }
                list(results)
                if !store.isComplete {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                        .accessibilityLabel(L("Memuat"))
                        .flatRow()
                }
                Color.clear.frame(height: 16).flatRow()
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 0)
            .listRowSpacing(0)
            .scrollDismissesKeyboard(.immediately)
        }
        .background(Color.appBackground)
        .task { await store.loadAll() }
        .onAppear {
            // not again on the way back from a transaction
            guard !didFocus else { return }
            didFocus = true
            isFocused = true
        }
        .sheet(isPresented: $showsFilter) {
            let wallets = wallets
            TransactionFilterSheet(filter: filter, categories: viewModel.categories,
                                   members: workspace.showsAttribution ? workspace.activeMembers : [], accounts: wallets,
                                   recentWalletIds: viewModel.allTransactions.recentWalletIds(among: wallets), isLoading: !store.isComplete,
                                   count: { viewModel.search(query, filter: $0).count }) { filter = $0 }
        }
        .trackScreen("search")
    }

    // MARK: Field

    private var label: String? {
        filter.label(category: { id in viewModel.categories.first { $0.id == id }?.name }, recorder: { id in
            guard let member = workspace.member(id) else { return L("Dicatat oleh") }
            return member.isMe ? L("Dicatat kamu") : L("Dicatat %@", member.firstName)
        }, wallet: { id in viewModel.accounts.first { $0.id == id }?.name })
    }

    /// The wallets in use, then the archived ones that still have transactions.
    private var wallets: [Account] {
        let used = Set(viewModel.allTransactions.flatMap { [$0.accountId, $0.counterpartyAccountId].compactMap { $0 } })
        return viewModel.accounts.filter(\.isActive) + viewModel.accounts.filter { !$0.isActive && used.contains($0.id) }
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 16)).foregroundStyle(Color.appTextSecondary)
            if let label { token(label) }
            TextField(label == nil ? L("Cari catatan atau kategori") : L("Cari"), text: $query)
                .font(.app(16))
                .submitLabel(.search)
                .autocorrectionDisabled()
                .focused($isFocused)
                .accessibilityLabel(L("Cari transaksi"))
            Button {
                isFocused = false
                showsFilter = true
            } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 17)).foregroundStyle(Color.appText)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
            .accessibilityLabel(L("Filter"))
        }
        .padding(.leading, 14)
        .frame(height: 44)
        .background(Color.appFill, in: Capsule())
    }

    /// The filters in use, in one capsule: its words open the sheet, its cross clears them all.
    private func token(_ label: String) -> some View {
        HStack(spacing: 0) {
            Button {
                isFocused = false
                showsFilter = true
            } label: {
                Text(label).font(.app(14)).lineLimit(1).padding(.leading, 11).frame(height: 44).contentShape(Rectangle())
            }
            Button { filter.reset() } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 30, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(L("Hapus filter"))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.appBackground)
        .background { Capsule().fill(Color.appText).frame(height: 28) }
        .frame(maxWidth: 170, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: Results

    private func total(_ results: [Transaction], _ type: Transaction.TransactionType) -> Double {
        results.reduce(0) { $1.type == type ? $0 + $1.amount : $0 }
    }

    /// "84 transaksi, keluar Rp1,9 jt, masuk Rp4,4 jt". Transfers count as transactions but add to neither total.
    private func sentence(_ results: [Transaction]) -> some View {
        var text: Text
        if results.isEmpty {
            text = strong(L("Tidak ada yang cocok.")) + Text(" " + L("Coba kata lain atau lepas filternya."))
        } else {
            text = strong(L("%lld transaksi", results.count))
            for (word, value) in [(Lx("keluar", en: "out"), total(results, .expense)), (Lx("masuk", en: "in"), total(results, .income))] where value > 0 {
                text = text + Text(", " + word + " ") + strong(BudgetFigures.short(value, isVisible: isBalanceVisible))
            }
        }
        return text.font(.app(15)).foregroundStyle(Color.appTextSecondary).monospacedDigit().lineSpacing(3)
    }

    private func strong(_ text: String) -> Text { Text(text).fontWeight(.medium).foregroundStyle(Color.appText) }

    private struct Day: Identifiable {
        let id: Date
        var transactions: [Transaction]
    }

    private func grouped(_ results: [Transaction]) -> [Day] {
        var days: [Day] = []
        for transaction in results.newestFirst() {
            if let last = days.last, Calendar.current.isDate(last.id, inSameDayAs: transaction.date) {
                days[days.count - 1].transactions.append(transaction)
            } else {
                days.append(Day(id: Calendar.current.startOfDay(for: transaction.date), transactions: [transaction]))
            }
        }
        return days
    }

    private func list(_ results: [Transaction]) -> some View {
        let running = viewModel.runningByTransaction
        let isIncome = filter.transactionTypes == [.income]
        return ForEach(grouped(results)) { day in
            let sum = total(day.transactions, isIncome ? .income : .expense)
            TransactionDayHeader(date: day.id, total: sum > 0 ? sum : nil, isIncome: isIncome, isVisible: isBalanceVisible).flatRow()
            ForEach(day.transactions) { transaction in
                TransactionListRow(transaction: transaction, categories: viewModel.categories, accounts: viewModel.accounts,
                                   installment: running[transaction.id], isBalanceVisible: isBalanceVisible, onDelete: viewModel.delete)
            }
        }
    }
}
