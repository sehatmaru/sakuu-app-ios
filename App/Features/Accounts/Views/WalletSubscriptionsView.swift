import SwiftUI

/// Tagihan berulang on one wallet: a month with each bill's icon on its day, then the month's bills, or one day's.
struct WalletSubscriptionsView: View {
    let account: Account
    let subscriptions: [CardSubscription]
    let categories: [Category]
    /// The category of every wallet's bills, one per bill.
    let usedCategoryIds: [String]

    private struct Editing: Identifiable {
        let existing: CardSubscription?
        let day: Int
        var id: String { existing?.id ?? "new-\(day)" }
    }

    @State private var form: Editing?
    @State private var monthOffset = 0
    /// nil shows the whole month.
    @State private var picked: Int?
    /// The bill just added: its cell grows in once the form is gone and the bill is loaded.
    @State private var landingID: String?
    @State private var isFormGone = false
    @State private var isLanded = false
    @State private var pendingToast: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("isBalanceVisible") private var isBalanceVisible = true
    @Environment(\.dismiss) private var dismiss

    private static let dueColor = Color(light: 0xC2410C, dark: 0xF07A45)
    private static let dueFill = Color(light: 0xFFF1E8, dark: 0x3A2418)

    private var month: BillCalendar { BillCalendar(subscriptions: subscriptions, offset: monthOffset) }

    var body: some View {
        let month = month
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                monthHeader(month)
                calendarGrid(month)
                list(month).padding(.top, 12)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 60)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground)
        .navigationTitle("Tagihan berulang")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .background { KeepSwipeBack(isOn: true) }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { barButton("chevron.left", L("Kembali")) { dismiss() } }.withoutGlass()
            ToolbarItem(placement: .topBarTrailing) {
                barButton("plus", L("Tambah")) { form = Editing(existing: nil, day: picked ?? Calendar.current.component(.day, from: Date())) }
            }
            .withoutGlass()
        }
        .fullScreenCover(item: $form) { form in
            AddSubscriptionView(categories: categories, account: account, subscriptions: subscriptions, usedCategoryIds: usedCategoryIds,
                                existing: form.existing, day: form.day) { toast, added in
                if let added { land(added) }
                pendingToast = toast
                Task {
                    // After the cover has slid away.
                    try? await Task.sleep(for: .milliseconds(450))
                    isFormGone = true
                    // a new bill's cell comes first, unless its reload is slow
                    if added != nil { try? await Task.sleep(for: .seconds(2)) }
                    showToast()
                }
            }
        }
        .onChange(of: isFormGone && subscriptions.contains { $0.id == landingID }) { _, isReady in
            guard isReady else { return }
            isLanded = true
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                showToast()
            }
        }
    }

    /// The whole month a new bill is first charged in, with its cell held back until the form is gone.
    private func land(_ bill: CardSubscription) {
        let first = BillCalendar(subscriptions: []).month
        monthOffset = bill.nextBillingDateAsDate.flatMap { Calendar.current.dateComponents([.month], from: first, to: $0).month } ?? 0
        picked = nil
        (isFormGone, isLanded) = (false, false)
        landingID = bill.id
    }

    private func showToast() {
        guard let pendingToast else { return }
        self.pendingToast = nil
        ToastCenter.shared.show(pendingToast, icon: .success)
    }

    private func barButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(Color.appText)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: Calendar

    private func go(_ step: Int) {
        withAnimation(.settle(0.35)) {
            monthOffset += step
            picked = nil
        }
    }

    private func monthHeader(_ month: BillCalendar) -> some View {
        HStack(spacing: 0) {
            Text(TransactionDates.formatter("MMMM yyyy").string(from: month.month))
                .font(.app(17, weight: .semibold)).foregroundStyle(Color.appText)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            arrow("chevron.left", L("Bulan sebelumnya"), -1)
            arrow("chevron.right", L("Bulan berikutnya"), 1).padding(.trailing, -10)
        }
        .padding(.top, 8)
    }

    private func arrow(_ symbol: String, _ label: String, _ step: Int) -> some View {
        Button { go(step) } label: {
            Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(Color.appTextSecondary)
                .frame(width: 40, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
        .accessibilityLabel(label)
    }

    private func calendarGrid(_ month: BillCalendar) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        let weekdays = [L("Senin"), L("Selasa"), L("Rabu"), L("Kamis"), L("Jumat"), L("Sabtu"), L("Minggu")]
        return VStack(spacing: 0) {
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(weekdays.indices, id: \.self) { index in
                    Text(weekdays[index].prefix(1)).font(.app(11, weight: .medium)).foregroundStyle(Color.appTextTertiary).frame(height: 28)
                }
            }
            .accessibilityHidden(true)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(0..<(month.leadingBlanks + month.length), id: \.self) { index in
                    let day = index - month.leadingBlanks + 1
                    if day < 1 { Color.clear.frame(height: 46) } else { cell(day, month) }
                }
            }
            .id(monthOffset)
            .transition(.opacity)
        }
        .contentShape(Rectangle())
        .gesture(SidewaysPan(onMove: { _, _ in }, onSwipe: { distance in
            if abs(distance) > 50 { go(distance < 0 ? 1 : -1) }
        }))
    }

    private func isDueDay(_ day: Int, _ month: BillCalendar) -> Bool {
        account.isCreditCard && account.dueDay.map(month.clamped) == day
    }

    private func cell(_ day: Int, _ month: BillCalendar) -> some View {
        let isPast = month.isPast(day), isToday = month.isToday(day), isPicked = picked == day
        let isDue = isDueDay(day, month)
        let bills = month.bills(on: day).filter(\.isActive)
        let count = bills.count + (isDue ? 1 : 0)
        let (ink, fill): (Color, Color) = isDue ? (Self.dueColor, Self.dueFill)
            : count == 0 ? (isToday ? .appPrimary : isPast ? .appTextTertiary : .appText, .clear)
            : isPast ? (.appTextSecondary, .appFill) : (.appPrimaryText, .appPrimary.opacity(0.14))
        let shape = RoundedRectangle(cornerRadius: 12)
        return Button {
            withAnimation(.settle(0.3)) { picked = isPicked ? nil : day }
        } label: {
            VStack(spacing: 2) {
                if count > 0 {
                    Image(systemName: isDue ? "creditcard" : icon(of: bills[0])).font(.system(size: 16)).frame(height: 20)
                    Text(verbatim: "\(day)").font(.app(11, weight: .semibold))
                } else {
                    Text(verbatim: "\(day)").font(.app(15, weight: isToday ? .bold : .regular))
                }
            }
            .monospacedDigit()
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity).frame(height: 46)
            .background(fill, in: shape)
            .overlay(alignment: .topTrailing) {
                if count > 1 {
                    Text(verbatim: "\(count)").font(.app(9, weight: .bold)).monospacedDigit().foregroundStyle(ink).padding(.top, 4).padding(.trailing, 5)
                }
            }
            .overlay { if isPicked { shape.strokeBorder(Color.appText, lineWidth: 2) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .modifier(GrowIn(isHeld: bills.contains { $0.id == landingID } && !isLanded && !reduceMotion))
        .accessibilityLabel(count == 0 ? L("Tanggal %lld", day) : L("Tanggal %lld, %lld tagihan", day, count))
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    // MARK: List

    @ViewBuilder private func list(_ month: BillCalendar) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let picked {
                let bills = month.bills(on: picked)
                title(TransactionDates.formatter("EEEE, d MMMM").string(from: month.date(picked)))
                if isDueDay(picked, month) { dueRow }
                ForEach(bills) { bill in
                    row(bill, detail: [bill.isActive ? categoryName(bill) : L("Dijeda"), yearly(bill)])
                }
                if bills.isEmpty, !isDueDay(picked, month) { message(L("Tidak ada tagihan. Ketuk + untuk menambah di tanggal ini.")) }
            } else if subscriptions.isEmpty {
                message(L("Belum ada tagihan. Ketuk + untuk menambah.")).padding(.top, 12)
            } else {
                section(L("Akan datang"), month.coming, month)
                section(L("Sudah dicatat"), month.recorded, month)
                let paused = subscriptions.filter { !$0.isActive }
                if monthOffset == 0, !paused.isEmpty {
                    title(L("Dijeda"))
                    ForEach(paused) { row($0, detail: [categoryName($0), yearly($0)]) }
                }
                Text("Dicatat otomatis sebagai pengeluaran di tanggalnya.")
                    .font(.app(13)).foregroundStyle(Color.appTextTertiary)
                    .padding(.top, 20)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id([monthOffset, picked ?? 0])
        .transition(.asymmetric(insertion: .opacity, removal: .identity))
    }

    @ViewBuilder private func section(_ name: String, _ bills: [(day: Int, bill: CardSubscription)], _ month: BillCalendar) -> some View {
        if !bills.isEmpty {
            title(name)
            ForEach(bills, id: \.bill.id) { day, bill in
                row(bill, detail: [month.isToday(day) ? L("Hari ini") : TransactionDates.dayMonth.string(from: month.date(day)), categoryName(bill)])
            }
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.app(13, weight: .semibold)).foregroundStyle(Color.appTextSecondary)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 16).padding(.bottom, 2)
    }

    private func message(_ text: String) -> some View {
        Text(text).font(.app(15)).foregroundStyle(Color.appTextSecondary).lineSpacing(3).padding(.top, 8)
    }

    private func category(_ bill: CardSubscription) -> Category? { categories.first { $0.id == bill.categoryId } }
    private func icon(of bill: CardSubscription) -> String { category(bill)?.icon ?? "repeat" }
    private func categoryName(_ bill: CardSubscription) -> String { category(bill)?.name ?? L("Lainnya") }
    private func yearly(_ bill: CardSubscription) -> String? { bill.frequency == .yearly ? L("tiap tahun") : nil }

    private func row(_ bill: CardSubscription, detail: [String?]) -> some View {
        Button { form = Editing(existing: bill, day: picked ?? 1) } label: {
            rowFace(icon(of: bill), .appTextSecondary, bill.name, detail.compactMap { $0 }.joined(separator: ", "), .appTextSecondary) {
                Text(isBalanceVisible ? bill.amount.formattedAsCurrency() : "Rp" + hiddenAmount)
                    .font(.app(16)).foregroundStyle(Color.appText).monospacedDigit().fixedSize()
            }
        }
        .buttonStyle(RowPressStyle())
        .opacity(bill.isActive ? 1 : 0.5)
    }

    private var dueRow: some View {
        rowFace("creditcard", Self.dueColor, L("Jatuh tempo %@", account.name), L("Bayar sebelum tanggal ini"), .appWarning) { EmptyView() }
            .accessibilityElement(children: .combine)
    }

    private func rowFace(_ icon: String, _ tint: Color, _ title: String, _ detail: String, _ detailColor: Color,
                         @ViewBuilder amount: () -> some View) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(tint).frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.app(16, weight: .medium)).foregroundStyle(Color.appText)
                Text(detail).font(.app(13)).foregroundStyle(detailColor)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            amount()
        }
        .frame(height: 64)
        .contentShape(Rectangle())
    }
}

/// Half its size and unseen while held, then it springs to its own.
private struct GrowIn: ViewModifier {
    let isHeld: Bool

    func body(content: Content) -> some View {
        content.scaleEffect(isHeld ? 0.5 : 1).opacity(isHeld ? 0 : 1)
            .animation(isHeld ? nil : .spring(duration: 0.4, bounce: 0.35), value: isHeld)
    }
}
