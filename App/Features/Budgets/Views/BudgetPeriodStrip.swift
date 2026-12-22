import SwiftUI

/// A row of small pockets, one per period and the newest first, that picks the period a page shows. Used by Detail budget and Riwayat budget.
struct BudgetPeriodStrip: View {
    struct Item: Identifiable {
        var id: Date { interval.start }
        let interval: DateInterval
        let amount: Double
        let spent: Double
    }

    let items: [Item]
    /// Start of the period on show.
    let picked: Date
    /// Placeholders after the items while the older periods load.
    var isLoading = false
    let isVisible: Bool
    let onPick: (Date) -> Void
    /// The oldest pocket came into view: time to load more.
    let onReachEnd: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 4) {
                    ForEach(items) { item in
                        card(item) {
                            guard item.id != picked else { return }
                            UISelectionFeedbackGenerator().selectionChanged()
                            onPick(item.id)
                            withAnimation(reduceMotion ? nil : .settle(0.3)) { proxy.scrollTo(item.id, anchor: .center) }
                        }
                        .onAppear { if item.id == items.last?.id { onReachEnd() } }
                    }
                    if isLoading {
                        ForEach(0..<3, id: \.self) { _ in placeholder }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .contentMargins(.horizontal, 14, for: .scrollContent)
            .scrollIndicators(.hidden)
            // opened on an older period: its pocket may be far to the right
            .onChange(of: isLoading) { if picked != items.first?.id { proxy.scrollTo(picked, anchor: .center) } }
        }
    }

    private var placeholder: some View {
        VStack(spacing: 7) {
            PocketOutline().fill(Color.appFill).shimmer().clipShape(PocketOutline()).frame(width: 36, height: 34)
            SkeletonBlock(width: 84, height: 11, radius: 5)
            SkeletonBlock(width: 60, height: 11, radius: 5)
        }
        // as tall as a card, so nothing below moves when they arrive
        .frame(width: 112, height: 89)
        .accessibilityHidden(true)
    }

    private func card(_ item: Item, action: @escaping () -> Void) -> some View {
        let figures = BudgetFigures(amount: item.amount, spent: item.spent, isVisible: isVisible)
        let isPicked = item.id == picked
        return Button(action: action) {
            VStack(spacing: 1) {
                BudgetPocket(left: figures.left, color: figures.color, width: 36)
                    .padding(.bottom, 5)
                Text(PaydayCycle.current.rangeLabel(for: item.interval.start))
                    .font(.app(12.5, weight: isPicked ? .semibold : .regular))
                    .foregroundStyle(isPicked ? Color.appText : .appTextSecondary)
                Text(figures.status)
                    .font(.app(12))
                    .foregroundStyle(figures.isOver ? Color.appError : .appTextSecondary)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 5)
            .padding(.top, 10)
            .padding(.bottom, 9)
            .frame(width: 112)
            .background { if isPicked { RoundedRectangle(cornerRadius: 18).fill(Color.appFill) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("%1$@ sampai %2$@", TransactionDates.dayMonthLong.string(from: item.interval.start),
                              TransactionDates.dayMonthLong.string(from: item.interval.end.addingTimeInterval(-1))) + ", " + figures.spoken)
        .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
    }
}
