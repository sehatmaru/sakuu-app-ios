import SwiftUI

/// Ubah budget: a new amount, for good or for a number of periods, with the periods ahead under it. Simpan stays off until
/// something would change. Present full screen.
struct AdjustBudgetView: View {
    let budget: Budget
    let category: Category
    @ObservedObject var viewModel: BudgetListViewModel
    var onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("isBalanceVisible") private var isBalanceVisible = true
    /// 0 = nothing typed yet, the amount in force stays.
    @State private var typed = 0
    @State private var isTemporary: Bool
    /// How many periods a temporary amount runs, this one included.
    @State private var periods: Int
    @State private var isSaving = false
    @State private var failed = false

    init(budget: Budget, category: Category, viewModel: BudgetListViewModel, onSaved: @escaping () -> Void) {
        self.budget = budget
        self.category = category
        self.viewModel = viewModel
        self.onSaved = onSaved
        let running = BudgetPlan(budget: budget).temporaryPeriods
        _isTemporary = State(initialValue: running != nil)
        _periods = State(initialValue: running ?? 1)
    }

    private var cycle: PaydayCycle { .current }
    private var plan: BudgetPlan { BudgetPlan(budget: budget) }
    private var amount: Double { typed > 0 ? Double(typed) : plan.amount }
    private var duration: BudgetAmountDuration { isTemporary ? .periods(periods) : .forever }
    /// How many of the periods shown get the new amount.
    private var reach: Int { isTemporary ? periods : BudgetPlan.maxPeriods }

    private func short(_ value: Double) -> String { BudgetFigures.exact(value, isVisible: isBalanceVisible) }

    var body: some View {
        NavigationStack {
            BudgetAmountPage(category: category,
                             label: typed > 0 ? L("Sebelumnya %@", short(plan.amount)) : L("Budget sekarang, ketik untuk mengganti"),
                             typed: $typed, current: plan.amount, spent: budget.spent,
                             average: viewModel.threeMonthAverage(categoryId: category.id),
                             past: PastSpending.last(categoryId: category.id, transactions: viewModel.allExpenseTransactions),
                             onClose: { dismiss() },
                             canSave: plan.isChanged(typed: typed, duration: duration), isSaving: isSaving, onSave: save) {
                VStack(spacing: 0) {
                    durationPicker
                    Group {
                        if isTemporary { untilRow } else {
                            Text(L("Dipakai terus mulai periode ini."))
                                .scaledFont(15)
                                .foregroundStyle(Color.appTextSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .changesAtOnce()
                    .frame(minHeight: 44)
                    .padding(.top, 14)
                }
                .padding(.horizontal, 24)
                .padding(.top, 22)
                periodsAhead
                    .padding(.top, 10)
            }
        }
        .confirmDialog(isPresented: $failed, icon: "exclamationmark.triangle", title: L("Gagal menyimpan"),
                       message: L("Perubahan budget belum tersimpan. Coba lagi."), confirmTitle: nil, cancelTitle: L("Tutup"))
    }

    // MARK: How long

    private var durationPicker: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { temporary in
                let isOn = isTemporary == temporary
                Button {
                    guard !isOn else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { isTemporary = temporary }
                } label: {
                    Text(temporary ? L("Sementara") : L("Selamanya"))
                        .scaledFont(15, weight: isOn ? .semibold : .regular)
                        .foregroundStyle(isOn ? Color.appText : .appTextSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { if isOn { Capsule().fill(Color.appBackground).padding(.horizontal, 3).padding(.vertical, 7) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        // the track is 36 high, the touch area 44
        .background { Capsule().fill(Color.appFill).padding(.vertical, 4) }
    }

    /// "Sampai 24 Des", what it goes back to, and the buttons that move the last day one period.
    private var untilRow: some View {
        let last = cycle.lastDayLabel(for: cycle.period(offset: periods - 1).start)
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(Lx("Sampai \(last)", en: "Until \(last)"))
                    .scaledFont(17, weight: .semibold)
                    .foregroundStyle(Color.appText)
                Text(periods == 1 ? L("Lalu kembali ke %@", short(plan.base)) : L("%1$lld periode, lalu kembali ke %2$@", periods, short(plan.base)))
                    .scaledFont(13)
                    .foregroundStyle(Color.appTextSecondary)
            }
            .monospacedDigit()
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            step(-1, icon: "minus", label: L("Kurangi satu periode"))
            step(1, icon: "plus", label: L("Tambah satu periode"))
        }
    }

    private func step(_ change: Int, icon: String, label: String) -> some View {
        let isEnabled = (1...BudgetPlan.maxPeriods).contains(periods + change)
        return Button {
            guard isEnabled else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { periods += change }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.appText)
                .frame(width: 44, height: 44)
                .background(Color.appFill, in: Circle())
        }
        .buttonStyle(PressScaleStyle())
        .buttonRepeatBehavior(.enabled)
        .opacity(isEnabled ? 1 : 0.35)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }

    // MARK: Periods ahead

    /// Twelve periods from this one on: the ones with the new amount filled, the ones after it dashed with the budget's own.
    private var periodsAhead: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(0..<BudgetPlan.maxPeriods, id: \.self) { index in
                        let isReached = index < reach
                        // this period as it stands, the ones ahead still untouched
                        let figures = BudgetFigures(amount: amount, spent: index == 0 ? budget.spent : 0, isVisible: isBalanceVisible)
                        BudgetPeriodTile(left: isReached ? figures.left : nil, color: figures.color,
                                         amount: short(isReached ? amount : plan.base),
                                         range: cycle.rangeLabel(for: cycle.period(offset: index).start), isFaded: !isReached)
                            .accessibilityElement(children: .combine)
                            .id(index)
                    }
                }
            }
            .contentMargins(.horizontal, 12, for: .scrollContent)
            .scrollIndicators(.hidden)
            .onAppear { showLast(proxy) }
            .onChange(of: periods) { withAnimation(reduceMotion ? nil : .settle(0.35)) { showLast(proxy) } }
            .onChange(of: isTemporary) { withAnimation(reduceMotion ? nil : .settle(0.35)) { showLast(proxy) } }
        }
    }

    /// Keeps the last period of a temporary amount in view.
    private func showLast(_ proxy: ScrollViewProxy) {
        if isTemporary, periods > 3 { proxy.scrollTo(periods - 1, anchor: .trailing) } else { proxy.scrollTo(0, anchor: .leading) }
    }

    private func save() {
        guard !isSaving, plan.isChanged(typed: typed, duration: duration) else { return }
        isSaving = true
        Task {
            let amount = amount
            let ok = await viewModel.saveAmount(budget: budget, amount: amount, duration: duration)
            isSaving = false
            if ok {
                dismiss()
                onSaved()
                WorkspaceStore.shared.announceSharedChange()
            } else {
                // the temporary amount may be gone by now; keep what was about to be saved for the next try
                typed = Int(amount)
                failed = true
            }
        }
    }
}
