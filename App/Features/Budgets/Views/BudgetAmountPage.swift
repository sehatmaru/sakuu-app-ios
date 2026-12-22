import SwiftUI

/// Setting a budget's amount: the number being typed next to its pocket, one sentence on what it means, and the number keys.
/// Budget baru and Ubah budget share it and put their own row of periods in `extras`. Goes inside a `NavigationStack`.
struct BudgetAmountPage<Extras: View>: View {
    let category: Category
    let label: String
    /// What has been typed; 0 = nothing yet.
    @Binding var typed: Int
    /// Ubah budget: the amount in force, shown as a placeholder and used until something is typed. nil for a new budget.
    var current: Double?
    /// Spent in the category this period.
    let spent: Double
    let average: Double
    let past: [PastSpending]
    /// nil when the page was pushed and has a back button of its own.
    var onClose: (() -> Void)?
    let canSave: Bool
    let isSaving: Bool
    var isDone = false
    var errorMessage: String?
    let onSave: () -> Void
    @ViewBuilder let extras: Extras

    @AppStorage("isBalanceVisible") private var isBalanceVisible = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var cycle: PaydayCycle { .current }
    private var amount: Double { typed > 0 ? Double(typed) : current ?? 0 }
    private var isLocked: Bool { isSaving || isDone }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(label)
                        .scaledFont(15)
                        .foregroundStyle(Color.appTextSecondary)
                        .monospacedDigit()
                        .changesAtOnce()
                    HStack(spacing: 10) {
                        number
                        Spacer(minLength: 0)
                        pocket
                    }
                    .frame(minHeight: 72)
                    sentence
                        .scaledFont(15)
                        .lineSpacing(3)
                        .monospacedDigit()
                        .foregroundStyle(Color.appTextSecondary)
                        .changesAtOnce()
                        // room for two lines, so nothing below moves while typing
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                        .padding(.top, 8)
                }
                .padding(.horizontal, 24)
                .padding(.top, 14)
                extras
                    .opacity(isDone ? 0 : 1)
                    .offset(y: isDone && !reduceMotion ? 10 : 0)
                    .allowsHitTesting(!isLocked)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            if let errorMessage {
                Text(errorMessage)
                    .font(.app(13))
                    .foregroundStyle(Color.appError)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 10)
            }
            AmountPad(color: .appPrimary, isEnabled: canSave, isSaving: isSaving, onPress: press, onSave: onSave)
                .disabled(isLocked)
                .opacity(isDone ? 0 : 1)
                .offset(y: isDone && !reduceMotion ? 10 : 0)
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: isDone)
        .background(Color.appBackground)
        .navigationTitle(category.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(onClose != nil || isLocked)
        .toolbar {
            if let onClose {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onClose) {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.appText)
                    }
                    .disabled(isLocked)
                    .accessibilityLabel(L("Batal"))
                }
            }
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(category.name).font(.app(17, weight: .semibold)).foregroundStyle(Color.appText)
                    Text(current == nil ? L("Budget baru") : L("Ubah budget")).font(.app(12)).foregroundStyle(Color.appTextSecondary)
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        }
    }

    // MARK: Amount

    private var isPlaceholder: Bool { typed == 0 }

    private var number: some View {
        // the longer the number, the smaller, so the pocket keeps its place
        let size: CGFloat = amount >= 100_000_000 ? 34 : amount >= 10_000_000 ? 40 : amount >= 1_000_000 ? 46 : 54
        // the amount in force is not being typed, so it hides with the others
        let digits = isPlaceholder && current != nil && !isBalanceVisible ? hiddenAmount : amount.formattedAsDigits()
        return HStack(alignment: .top, spacing: 0) {
            Text("Rp").font(.app(21)).foregroundStyle(Color.appTextSecondary).padding(.top, 9).padding(.trailing, 4)
            HStack(spacing: 3) {
                if isPlaceholder && current != nil { cursor }
                Text(digits)
                    .font(.app(size, weight: .ultraLight))
                    .tracking(-2.2)
                    .foregroundStyle(isPlaceholder ? Color.appTextTertiary : .appText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                if !(isPlaceholder && current != nil) { cursor }
            }
            .frame(height: 62)
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(isPlaceholder ? full(amount) : amount.formattedAsCurrency())
    }

    private var cursor: some View {
        TimelineView(.periodic(from: .now, by: 0.55)) { context in
            RoundedRectangle(cornerRadius: 1).fill(Color.appPrimary)
                .frame(width: 2, height: 44)
                .opacity(reduceMotion || Int(context.date.timeIntervalSinceReferenceDate / 0.55).isMultiple(of: 2) ? 1 : 0)
        }
        .opacity(isDone ? 0 : 1)
    }

    private var pocket: some View {
        let figures = BudgetFigures(amount: amount, spent: spent, isVisible: isBalanceVisible)
        return BudgetPocket(icon: category.icon ?? "tag", left: amount > 0 ? figures.left : nil, color: figures.color, width: 72, duration: 0.35)
            .keyframeAnimator(initialValue: 1.0, trigger: isDone) { view, scale in
                view.scaleEffect(reduceMotion ? 1 : scale)
            } keyframes: { _ in
                CubicKeyframe(0.86, duration: 0.12)
                SpringKeyframe(1, duration: 0.5, spring: .bouncy)
            }
    }

    // MARK: Sentence

    @ViewBuilder
    private var sentence: some View {
        if isDone {
            Text(L("Budget tersimpan")).fontWeight(.semibold).foregroundStyle(Color.appText) + Text(verbatim: ". " + L("Berlaku tiap periode") + ".")
        } else if isPlaceholder {
            if average > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(L("Biasanya %@ per periode.", full(average)))
                    Button(L("Pakai")) { fill(Int((average / 1000).rounded(.up)) * 1000) }
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.appPrimaryText)
                        .padding(12)
                        .contentShape(Rectangle())
                        .padding(-12)
                        .disabled(isLocked)
                }
            } else {
                Text(L("Belum ada pengeluaran di periode lalu."))
            }
        } else {
            verdict
        }
    }

    /// What the typed amount means for this period.
    private var verdict: Text {
        if amount < spent {
            let over = BudgetFigures.exact(spent - amount, isVisible: isBalanceVisible)
            return .filling(L("Sudah terpakai %1$@ periode ini, jadi langsung "), (BudgetFigures.exact(spent, isVisible: isBalanceVisible), true))
                + Text(Lx("lewat \(over)", en: "\(over) over")).fontWeight(.semibold).foregroundStyle(Color.appError) + Text(verbatim: ".")
        }
        guard let perDay = Budget.perDay(amount: amount, spent: spent, daysLeft: cycle.days().left + 1) else {
            return Text(L("Budget periode ini sudah habis."))
        }
        let day = L("%@/hari", BudgetFigures.short(perDay, isVisible: isBalanceVisible))
        let until = cycle.lastDayLabel().replacingOccurrences(of: " ", with: "\u{00A0}")
        if current == nil, spent > 0 {
            return .filling(L("Bisa pakai %1$@ sampai %2$@, sudah terpakai %3$@."), (day, true), (until, false),
                            (BudgetFigures.exact(spent, isVisible: isBalanceVisible), false))
        }
        let sentence = Text.filling(L("Bisa pakai %1$@ sampai %2$@."), (day, true), (until, false))
        guard current != nil, !past.isEmpty else { return sentence }
        let enough = past.filter { $0.spent <= amount }.count
        return sentence + Text(verbatim: " " + (enough > 0 ? L("Cukup untuk %1$lld dari %2$lld periode lalu.", enough, past.count)
                                                    : L("Tidak cukup untuk periode lalu.")))
    }

    private func full(_ value: Double) -> String { isBalanceVisible ? value.formattedAsCurrency() : "Rp" + hiddenAmount }

    // MARK: Typing

    private func press(_ key: String) {
        guard !isLocked, let next = NumberPad.apply(key, to: typed) else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { typed = next }
    }

    private func fill(_ value: Int) {
        guard !isLocked, value > 0 else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { typed = value }
    }
}

/// One period in the row under the amount: its pocket, an amount and its dates.
struct BudgetPeriodTile: View {
    /// nil = dashed: no amount yet, or a period the new amount does not reach.
    let left: Double?
    let color: Color
    let amount: String
    let range: String
    var isFaded = false

    var body: some View {
        VStack(spacing: 1) {
            BudgetPocket(left: left, color: color, width: 52, duration: 0.35)
                .padding(.bottom, 6)
            Text(amount)
                .font(.app(14, weight: isFaded ? .regular : .semibold))
                .foregroundStyle(isFaded ? Color.appTextTertiary : .appText)
                .changesAtOnce()
            Text(range)
                .font(.app(12))
                .foregroundStyle(Color.appTextSecondary)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.vertical, 8)
        .frame(width: 112)
        .contentShape(Rectangle())
    }
}

extension View {
    /// Text that follows the number being typed: swapped without a fade, so the old and new words never overlap.
    func changesAtOnce() -> some View { transaction { $0.animation = nil } }
}
