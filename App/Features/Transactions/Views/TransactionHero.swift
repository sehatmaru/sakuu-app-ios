import SwiftUI

/// The day the Transaksi page is on. Hero and calendar read it, the list writes it while scrolling; kept apart from the
/// page's own state so a scroll never works the whole list out again.
@MainActor @Observable
final class DayFocus {
    var selected: Date
    /// The calendar sits at the top of the screen and the hero is out of sight.
    @ObservationIgnored var isPinned = false
    /// The list reports days while it settles after a tap or a swipe in the calendar; until then they don't count.
    @ObservationIgnored private var heldUntil = Date.distantPast

    init(_ day: Date) { selected = day }

    func hold() { heldUntil = Date().addingTimeInterval(0.45) }

    /// The list scrolled to `day`.
    func scrolled(to day: Date) {
        guard Date() > heldUntil, day != selected else { return }
        selected = day
    }
}

/// "Selisih +Rp38,2 jt": the first word quiet, the rest medium.
struct LeadText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        let cut = text.firstIndex(of: " ") ?? text.endIndex
        (Text(text[..<cut]).foregroundStyle(Color.appTextSecondary) + Text(text[cut...]).fontWeight(.medium).foregroundStyle(Color.appText))
            .font(.app(15))
            .monospacedDigit()
            .lineLimit(1)
    }
}

extension TransactionDays.Period {
    /// "+Rp38,2 jt" or "−Rp4 jt".
    func netText(isVisible: Bool) -> String {
        guard isVisible else { return "Rp" + hiddenAmount }
        return (net > 0 ? "+" : net < 0 ? "−" : "") + BudgetFigures.short(net, isVisible: true)
    }
}

/// The period, then Keluar and Masuk side by side, which are also the page's filter, and Selisih under them.
struct TransactionHero<Trailing: View>: View {
    let days: TransactionDays
    let focus: DayFocus
    let flow: TransactionDays.Flow?
    let isVisible: Bool
    let onPeriod: () -> Void
    let onFlow: (TransactionDays.Flow) -> Void
    /// At the end of the Selisih line, in the running period only.
    @ViewBuilder var trailing: Trailing

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let period = days.period(containing: focus.selected)
        let isRunning = period.id == days.periods.first?.id
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onPeriod) {
                HStack(spacing: 6) {
                    Text(PaydayCycle.current.label(for: period.interval.start))
                        .font(.app(15))
                        .contentTransition(.numericText())
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(Color.appTextSecondary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
            .accessibilityHint(L("Pilih periode"))

            let columns = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            columns {
                amount(.expense, Lx("Keluar", en: "Out"), period.expense, isComplete: period.isComplete)
                amount(.income, Lx("Masuk", en: "In"), period.income, isComplete: period.isComplete)
            }
            .padding(.top, 8)

            Group {
                if period.isComplete {
                    let net = LeadText(L("Selisih %@", period.netText(isVisible: isVisible))).frame(minHeight: 44)
                    if isRunning {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) { net; Spacer(minLength: 0); trailing }
                            VStack(alignment: .leading, spacing: 0) { net; trailing }
                        }
                    } else {
                        net
                    }
                } else {
                    SkeletonBlock(width: 150, height: 15, radius: 5).frame(minHeight: 44)
                }
            }
            .contentTransition(.numericText())
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: period.id)
    }

    private func amount(_ kind: TransactionDays.Flow, _ label: String, _ value: Double, isComplete: Bool) -> some View {
        Button { onFlow(kind) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.app(15)).foregroundStyle(Color.appTextSecondary)
                if isComplete {
                    HeroAmount(value: value, size: .medium, isVisible: isVisible, weight: .ultraLight, isShort: true)
                } else {
                    SkeletonBlock(width: 110, height: 34, radius: 8).padding(.vertical, 7)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(flow == nil || flow == kind ? 1 : 0.32)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: flow)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(isComplete ? "Rp" + (isVisible ? value.formattedAsDigits() : hiddenAmount) : L("Memuat"))
        .accessibilityHint(L("Filter"))
        .accessibilityAddTraits(flow == kind ? [.isButton, .isSelected] : .isButton)
    }
}

/// The calendar of Transaksi: one week at a time, swiped sideways back to the first transaction. It follows the day in
/// `focus` and never moves the list itself: a tap or a finished swipe is handed to the page.
struct WeekCalendar: View {
    let days: TransactionDays
    let focus: DayFocus
    let flow: TransactionDays.Flow?
    let isVisible: Bool
    let onPick: (Date) -> Void
    /// The Monday of the week swiped to.
    let onSwipe: (Date) -> Void

    @State private var position = ScrollPosition(edge: .trailing)
    @State private var width: CGFloat = 0
    @State private var isDragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Its own height, so the page knows where the list starts while the calendar is pinned.
    static let height: CGFloat = 8 + 16 + 5 + SpendingDayCell.height() + fade
    private static let fade: CGFloat = 12

    /// Which page to show; a longer history adds pages before it.
    private struct Page: Equatable { let index: Int, count: Int }
    private var page: Page { Page(index: days.weeks.firstIndex(of: days.week(of: focus.selected)) ?? days.weeks.count - 1, count: days.weeks.count) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(StatistikMoney.weekdays.indices, id: \.self) { index in
                    Text(StatistikMoney.weekdays[index].short).font(.app(11)).foregroundStyle(Color.appTextSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 24)
            .frame(height: 16)
            .padding(.top, 8)
            .padding(.bottom, 5)
            .accessibilityHidden(true)

            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(days.weeks, id: \.self) { monday in
                        week(monday).containerRelativeFrame(.horizontal)
                    }
                }
            }
            .frame(height: SpendingDayCell.height())
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .scrollPosition($position)
            .defaultScrollAnchor(.trailing, for: .initialOffset)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onScrollPhaseChange { _, phase, context in
                if phase == .interacting { isDragging = true }
                guard phase == .idle, isDragging, width > 0 else { return }
                isDragging = false
                let index = min(max(Int((context.geometry.contentOffset.x / width).rounded()), 0), days.weeks.count - 1)
                if index != page.index { onSwipe(days.weeks[index]) }
            }
            .onChange(of: page) { old, new in
                guard !isDragging, width > 0 else { return }
                let isStep = old.count == new.count && abs(old.index - new.index) <= 3
                withAnimation(isStep && !reduceMotion ? .settle(0.35) : nil) { position.scrollTo(x: CGFloat(new.index) * width) }
            }
        }
        .background(Color.appBackground)
        // what scrolls under it fades out instead of being cut
        .padding(.bottom, Self.fade)
        .background(alignment: .bottom) {
            LinearGradient(colors: [.appBackground, .appBackground.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: Self.fade)
        }
        .frame(height: Self.height)
    }

    private func week(_ monday: Date) -> some View {
        HStack(spacing: 4) {
            ForEach(days.days(inWeek: monday), id: \.self) { date in cell(date) }
        }
        .padding(.horizontal, 24)
    }

    @ViewBuilder private func cell(_ date: Date) -> some View {
        let number = Calendar.current.component(.day, from: date)
        if date > days.today {
            SpendingDayCell(day: number, amount: nil, shade: .future(outlined: true)).accessibilityHidden(true)
        } else {
            let day = days.day(date)
            let isLoaded = days.period(containing: date).isComplete
            let value = flow == .income ? day?.income ?? 0 : day?.expense ?? 0
            let short = value > 0 ? StatistikMoney(isVisible: isVisible).cell(value) : flow == .income ? nil : " "
            let shade: SpendingDayCell.Shade = !isLoaded ? .loading : flow == .income ? (value > 0 ? .income : .level(0)) : .level(day?.level ?? 0)
            Button { onPick(date) } label: {
                SpendingDayCell(day: number, amount: isLoaded && isVisible ? short : nil, shade: shade, isSelected: date == focus.selected)
                    .contentShape(Rectangle())
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: flow)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken(date, isLoaded ? value : nil))
            .accessibilityAddTraits(date == focus.selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(named: L("Minggu sebelumnya")) { step(-1) }
            .accessibilityAction(named: L("Minggu berikutnya")) { step(1) }
        }
    }

    /// "Minggu, 13 Desember, keluar Rp1.000.000", which VoiceOver reads as rupiah.
    private func spoken(_ date: Date, _ value: Double?) -> String {
        let name = TransactionDates.formatter("EEEE, d MMMM").string(from: date)
        guard let value else { return name + ", " + L("Memuat") }
        let word = flow == .income ? Lx("masuk", en: "in") : Lx("keluar", en: "out")
        return name + ", " + word + " Rp" + (isVisible ? value.formattedAsDigits() : hiddenAmount)
    }

    private func step(_ offset: Int) {
        let index = page.index + offset
        if days.weeks.indices.contains(index) { onSwipe(days.weeks[index]) }
    }
}

/// "Pilih periode": every payday period with what was left of it, newest first; older ones are downloaded as they come into view.
struct PeriodPickerSheet: View {
    let days: TransactionDays
    let selected: Date
    let isVisible: Bool
    let onLoad: (Date) async -> Void
    let onPick: (TransactionDays.Period) -> Void

    var body: some View {
        PickerSheet(title: L("Pilih periode"), actionTitle: nil, onDone: {}) {
            LazyVStack(spacing: 0) {
                ForEach(days.periods) { row($0) }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        // a long list changes its measured height while it loads, so it opens at half height instead
        .environment(\.fixedSheetDetents, days.periods.count > 6)
    }

    /// The year too, once it is not this one.
    private func label(_ period: TransactionDays.Period) -> String {
        let year = Calendar.current.component(.year, from: period.interval.end)
        let label = PaydayCycle.current.label(for: period.interval.start)
        return year == Calendar.current.component(.year, from: days.periods[0].interval.end) ? label : label + " \(year)"
    }

    private func row(_ period: TransactionDays.Period) -> some View {
        let isPicked = period.id == selected
        return Button { onPick(period) } label: {
            HStack(spacing: 10) {
                Text(label(period))
                    .font(.app(16, weight: isPicked ? .semibold : .regular)).foregroundStyle(Color.appText)
                Spacer(minLength: 8)
                if period.isComplete {
                    Text(period.netText(isVisible: isVisible)).font(.app(15)).foregroundStyle(Color.appTextSecondary)
                } else {
                    SkeletonBlock(width: 76, height: 14, radius: 5)
                }
                if isPicked {
                    Image(systemName: "checkmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.appPrimary)
                }
            }
            .monospacedDigit()
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .task { if !period.isComplete { await onLoad(period.interval.start) } }
    }
}
