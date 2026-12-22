import SwiftUI

/// Tambah budget: pick an expense category without a budget, then its amount, weighed against past periods.
/// Present full screen; `onAdded` runs after the done state, just before it closes.
struct AddBudgetView: View {
    @ObservedObject var viewModel: BudgetListViewModel
    let userId: String
    var onAdded: (Category) -> Void

    /// With `category`, opens straight on the amount step for it (tapping a row without a budget).
    init(viewModel: BudgetListViewModel, userId: String, category: Category? = nil,
         onAdded: @escaping (Category) -> Void = { _ in }) {
        self.viewModel = viewModel
        self.userId = userId
        self.onAdded = onAdded
        _category = State(initialValue: category)
        opensOnAmount = category != nil
    }

    @Environment(\.dismiss) private var dismiss
    @AppStorage("isBalanceVisible") private var isBalanceVisible = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Opened from a category without a budget: there is no category step behind it, so the page closes instead of going back.
    private let opensOnAmount: Bool
    @State private var category: Category?
    @State private var amount = 0
    @State private var isSaving = false
    @State private var isDone = false
    @State private var errorMessage: String?
    @State private var showsNewCategory = false

    private var cycle: PaydayCycle { .current }

    var body: some View {
        NavigationStack {
            if opensOnAmount, let category {
                amountPage(category)
            } else {
                pickStep
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(item: $category) { amountPage($0) }
            }
        }
        .background(Color.appBackground)
        .sheet(isPresented: $showsNewCategory) {
            CategoryFormView(mode: .new(.expense), categories: viewModel.categories, hiddenIds: [],
                             userId: userId) { outcome in
                guard case .saved(let created, _) = outcome else { return }
                Task { await continueWith(created) }
            }
        }
    }

    /// A category made from here: if its form already set a budget we're done, otherwise go on
    /// to the amount step with it.
    private func continueWith(_ created: Category) async {
        let budgets = (try? await SupabaseRepository.shared.fetchBudgets(userId: userId)) ?? []
        if budgets.contains(where: { $0.categoryId == created.id && $0.isActive }) {
            onAdded(created)
            dismiss()
        } else {
            open(created)
        }
    }

    private func open(_ item: Category) {
        amount = 0
        isDone = false
        errorMessage = nil
        category = item
    }

    // MARK: Step 1

    private var pickStep: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Batal") { dismiss() }
                    .font(.app(17))
                    .foregroundStyle(Color.appPrimary)
                Spacer()
            }
            .overlay {
                Text("Tambah budget").font(.app(17, weight: .semibold)).foregroundStyle(Color.appText)
            }
            .frame(height: 44)
            .padding(.horizontal, 20)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Pilih kategori")
                        .font(.app(28, weight: .bold))
                        .tracking(-0.6)
                        .foregroundStyle(Color.appText)
                        .padding(.horizontal, 24)
                        .padding(.top, 6)

                    Button { showsNewCategory = true } label: {
                        HStack(spacing: 14) {
                            Circle()
                                .strokeBorder(Color.appBorder, lineWidth: 1.5)
                                .frame(width: 40, height: 40)
                                .overlay {
                                    Image(systemName: "plus")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(Color.appPrimary)
                                }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Kategori baru")
                                    .font(.app(16, weight: .medium))
                                    .foregroundStyle(Color.appPrimary)
                                Text("Buat kategori sekaligus atur budgetnya")
                                    .font(.app(13))
                                    .foregroundStyle(Color.appTextSecondary)
                            }
                            Spacer()
                            chevron
                        }
                        .frame(height: 64)
                        .padding(.leading, 24)
                        .padding(.trailing, 20)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RowPressStyle())
                    .padding(.top, 14)

                    Text("Belum punya budget")
                        .font(.app(13, weight: .semibold))
                        .foregroundStyle(Color.appTextSecondary)
                        .padding(.horizontal, 24)
                        .padding(.top, 18)
                        .padding(.bottom, 4)

                    ForEach(viewModel.availableCategories) { item in
                        categoryRow(item)
                    }

                    if viewModel.availableCategories.isEmpty {
                        Text("Semua kategori sudah punya budget.")
                            .font(.app(15))
                            .foregroundStyle(Color.appTextSecondary)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                    }

                    let budgeted = viewModel.visibleBudgets.count
                    if budgeted > 0 {
                        Text("\(budgeted) kategori lain sudah punya budget.")
                            .font(.app(13))
                            .foregroundStyle(Color.appTextTertiary)
                            .padding(.horizontal, 24)
                            .padding(.top, 16)
                    }
                }
                .padding(.bottom, 60)
            }
        }
        .background(Color.appBackground)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.appTextTertiary)
    }

    private func categoryRow(_ item: Category) -> some View {
        let avg = viewModel.threeMonthAverage(categoryId: item.id)
        return Button {
            open(item)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: item.icon ?? "tag")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.appTextSecondary)
                    .frame(width: 40)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(.app(16))
                            .foregroundStyle(Color.appText)
                            .lineLimit(1)
                        Text(L("Rata-rata 3 bulan %@", money(avg)))
                            .font(.app(13))
                            .monospacedDigit()
                            .foregroundStyle(Color.appTextSecondary)
                    }
                    Spacer(minLength: 8)
                    chevron
                }
                .frame(height: 64)
                .rowSeparator()
            }
            .padding(.leading, 24)
            .padding(.trailing, 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }

    // MARK: Step 2

    private func amountPage(_ category: Category) -> some View {
        let past = PastSpending.last(categoryId: category.id, transactions: viewModel.allExpenseTransactions)
        return BudgetAmountPage(category: category, label: L("Budget tiap periode"), typed: $amount,
                                spent: viewModel.spentThisPeriod(categoryId: category.id),
                                average: viewModel.threeMonthAverage(categoryId: category.id), past: past,
                                onClose: opensOnAmount ? { dismiss() } : nil,
                                canSave: amount > 0, isSaving: isSaving, isDone: isDone, errorMessage: errorMessage,
                                onSave: { save(category) }) {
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

    private func save(_ category: Category) {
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
