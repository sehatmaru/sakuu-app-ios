import SwiftUI

/// Budget baru: the amount for a category without one, weighed against past periods.
/// Present full screen; `onAdded` runs after the done state, just before it closes.
struct AddBudgetView: View {
    @ObservedObject var viewModel: BudgetListViewModel
    let userId: String
    let category: Category
    var onAdded: (Category) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @AppStorage("isBalanceVisible") private var isBalanceVisible = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var amount = 0
    @State private var isSaving = false
    @State private var isDone = false
    @State private var errorMessage: String?

    private var cycle: PaydayCycle { .current }

    var body: some View {
        NavigationStack { amountPage }
            .background(Color.appBackground)
    }

    private var amountPage: some View {
        let past = PastSpending.last(categoryId: category.id, transactions: viewModel.allExpenseTransactions)
        return BudgetAmountPage(category: category, label: L("Budget tiap periode"), typed: $amount,
                                spent: viewModel.spentThisPeriod(categoryId: category.id),
                                average: viewModel.threeMonthAverage(categoryId: category.id), past: past,
                                onClose: { dismiss() },
                                canSave: amount > 0, isSaving: isSaving, isDone: isDone, errorMessage: errorMessage,
                                onSave: save) {
            if !past.isEmpty { pastRow(past) }
        }
    }

    /// The last finished periods against the amount being typed; a tap takes over what one of them cost.
    private func pastRow(_ past: [PastSpending]) -> some View {
        let enough = past.filter { $0.spent <= Double(amount) }.count
        let title: Text = amount == 0 ? Text(L("Pengeluaran periode lalu"))
            : enough > 0 ? .filling(L("Cukup untuk %1$@ periode lalu"), (Lx("\(enough) dari \(past.count)", en: "\(enough) of \(past.count)"), true))
            : .filling(L("Tidak cukup untuk %1$@"), (L("%lld periode lalu", past.count), true))
        return VStack(alignment: .leading, spacing: 8) {
            title
                .scaledFont(15)
                .monospacedDigit()
                .foregroundStyle(Color.appTextSecondary)
                .changesAtOnce()
                .padding(.horizontal, 24)
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(past) { period in
                        let figures = BudgetFigures(amount: Double(amount), spent: period.spent, isVisible: isBalanceVisible)
                        let range = PaydayCycle.current.rangeLabel(for: period.interval.start)
                        Button { use(period.spent) } label: {
                            BudgetPeriodTile(left: amount > 0 ? figures.left : nil, color: figures.color,
                                             amount: BudgetFigures.exact(period.spent, isVisible: isBalanceVisible), range: range)
                        }
                        .buttonStyle(PressScaleStyle())
                        .disabled(period.spent == 0)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(range + ", " + L("terpakai %@", money(period.spent)))
                        .accessibilityHint(L("Pakai jumlah ini"))
                        .accessibilityAddTraits(.isButton)
                    }
                }
            }
            .contentMargins(.horizontal, 12, for: .scrollContent)
            .scrollIndicators(.hidden)
        }
        .padding(.top, 30)
    }

    // MARK: Logic

    private func money(_ value: Double) -> String {
        isBalanceVisible ? value.formattedAsCurrency() : "Rp" + hiddenAmount
    }

    private func use(_ spent: Double) {
        guard spent > 0, !isDone, !isSaving else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { amount = Int(spent) }
    }

    private func save() {
        guard amount > 0, !isDone, !isSaving else { return }
        isSaving = true
        errorMessage = nil
        let start = ISO8601DateFormatter().string(from: cycle.period(containing: Date()).start)
        Task {
            let ok = await viewModel.setBudget(categoryId: category.id, name: category.name, amount: Double(amount),
                                               periodUnit: "month", periodInterval: 1,
                                               startDate: start, endDate: nil, userId: userId)
            isSaving = false
            guard ok else {
                errorMessage = L("Gagal menyimpan budget. Coba lagi.")
                return
            }
            isDone = true
            try? await Task.sleep(for: .milliseconds(1400))
            onAdded(category)
            WorkspaceStore.shared.announceSharedChange()
            dismiss()
        }
    }
}
