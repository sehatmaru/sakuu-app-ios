import SwiftUI

/// A title over a few rows with nothing to confirm, exactly as tall as they are.
struct FittedSheet<Content: View>: View {
    let title: String
    /// Back to the rows this content took the place of.
    var onBack: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: -14) {
                if let onBack {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold))
                            .frame(width: 44, height: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Kembali"))
                }
                Text(title).font(.app(22, weight: .bold)).tracking(-0.3).accessibilityAddTraits(.isHeader)
            }
            // the title stands where it does without the arrow
            .frame(height: 27)
            .padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 8)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Color.appText)
        .filterSheet()
    }
}

/// Colour of a cash or investment wallet: one row of swatches, seen on the card at once.
struct WalletColorSheet: View {
    let type: Account.AccountType
    @Binding var color: String?
    @Environment(\.dismiss) private var dismiss

    static func swatches(for type: Account.AccountType) -> [String] {
        type == .investment ? WalletForm.investmentSwatches : WalletForm.swatches
    }

    static func name(_ hex: String?) -> String {
        switch hex?.uppercased() {
        case "616161": L("Abu-abu")
        case "16875A": L("Hijau")
        case "0F6E5C": L("Hijau tua")
        case "0066AE": L("Biru")
        case "472B91", "5B3FA8": L("Ungu")
        case "C2410C": L("Oranye")
        // the gold investment wallet has this key too
        case "946200": Lx("Emas", en: "Gold")
        case "9D174D": L("Merah anggur")
        default: L("Warna bawaan")
        }
    }

    var body: some View {
        FittedSheet(title: L("Warna")) {
            HStack(spacing: 0) {
                ForEach(Self.swatches(for: type), id: \.self) { hex in
                    let isOn = color?.uppercased() == hex
                    Button {
                        withAnimation(.easeInOut(duration: 0.3)) { color = hex }
                        closeSoon()
                    } label: {
                        Circle().fill(Color(hex: hex)).frame(width: 36, height: 36)
                            .overlay { Circle().stroke(Color.appText, lineWidth: 2.5).padding(-4).opacity(isOn ? 1 : 0) }
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Self.name(hex))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func closeSoon() {
        Task { try? await Task.sleep(for: .seconds(0.26)); dismiss() }
    }
}

/// A card's figures as rows with their value on the right: the limit and its two dates, or its two bills. A tapped row
/// puts its number pad or its days in place of the rows, in the same sheet.
struct CardFiguresSheet: View {
    enum Figure: Identifiable {
        case limit, statementDay, dueDay, billed, running
        var id: Self { self }

        var title: String {
            switch self {
            case .limit: L("Limit kredit")
            case .statementDay: L("Cetak tagihan")
            case .dueDay: L("Jatuh tempo")
            case .billed: L("Tagihan terbit")
            case .running: L("Tagihan berjalan")
            }
        }
    }

    let title: String
    let figures: [Figure]
    @Binding var edit: WalletEdit
    let isBalanceVisible: Bool
    @State private var open: Figure?
    @State private var amount = 0
    /// The first digit replaces the old amount.
    @State private var isFresh = true
    @State private var shake: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func value(_ figure: Figure) -> String {
        func money(_ amount: Int) -> String { WalletStrip.money(Double(amount), isVisible: isBalanceVisible) }
        func day(_ day: Int?) -> String { day.map { L("Tanggal %lld", $0) } ?? L("Belum diisi") }
        switch figure {
        case .limit: return edit.limit > 0 ? money(edit.limit) : L("Belum diisi")
        case .statementDay: return day(edit.statementDay)
        case .dueDay: return day(edit.dueDay)
        case .billed: return money(edit.billed)
        case .running: return money(edit.running)
        }
    }

    var body: some View {
        FittedSheet(title: open?.title ?? title, onBack: open == nil ? nil : { show(nil) }) {
            Group {
                switch open {
                case nil: rows
                case .limit: amountPage(\.limit)
                case .billed: amountPage(\.billed)
                case .running: amountPage(\.running)
                case .statementDay: dayPage(\.statementDay, L("Belanja setelahnya masuk bulan depan."))
                case .dueDay: dayPage(\.dueDay, L("Batas bayar setiap bulan."))
                }
            }
            .id(open)
            // the new content fades in at its own height
            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2)), removal: .identity))
        }
    }

    private func show(_ figure: Figure?) {
        switch figure {
        case .limit: amount = edit.limit
        case .billed: amount = edit.billed
        case .running: amount = edit.running
        default: break
        }
        isFresh = true
        withAnimation(reduceMotion ? nil : .settle(0.3)) { open = figure }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(figures) { figure in
                Button { show(figure) } label: {
                    HStack(spacing: 6) {
                        Text(figure.title).font(.app(16))
                        Spacer(minLength: 12)
                        Text(value(figure)).font(.app(16, weight: .medium)).monospacedDigit()
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.appTextTertiary)
                    }
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                    .frame(minHeight: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowPressStyle())
            }
        }
        .padding(.horizontal, 24)
    }

    // MARK: Amount

    private func amountPage(_ field: WritableKeyPath<WalletEdit, Int>) -> some View {
        let line = edit.line(field, amount)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                Text(verbatim: "Rp").font(.app(18)).foregroundStyle(Color.appTextSecondary).padding(.top, 8)
                Text(Double(amount).formattedAsDigits())
                    .font(.app(48, weight: .ultraLight)).tracking(-1.9)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                AmountCursor(height: 40).padding(.top, 8)
            }
            .monospacedDigit()
            .frame(height: 56, alignment: .top)
            .accessibilityElement(children: .combine)
            .offset(x: shake)
            .animation(.easeOut(duration: 0.06), value: shake)
            .padding(.top, 4)
            sentence(line)
                .font(.app(15)).lineSpacing(3).monospacedDigit()
                .foregroundStyle(Color.appTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            AmountPad(color: .appPrimary, isEnabled: !line.isBlocked, onPress: press, onSave: {
                guard !line.isBlocked else { return $shake.wobble() }
                edit[keyPath: field] = amount
                show(nil)
            }, title: "Selesai")
                .padding(.horizontal, -12)
                .padding(.top, 16).padding(.bottom, 8)
        }
        .padding(.horizontal, 24)
    }

    private func press(_ key: String) {
        guard let next = NumberPad.apply(key, to: isFresh ? 0 : amount) else { return }
        isFresh = false
        withAnimation(.snappy(duration: 0.2)) { amount = next }
    }

    private func sentence(_ line: WalletEdit.FigureLine) -> Text {
        func money(_ amount: Int) -> String { Double(amount).formattedAsCurrency() }
        switch line {
        case .noLimit: return Text(L("Limit belum diisi."))
        case .limitLeft(let left): return .filling(L("Sisa limit jadi %@.", "%1$@"), [.strong(money(left))])
        case .limitBelowDebt(let over):
            return .filling(L("%1$@, lebih %2$@."), [.strong(L("Utangnya sudah melebihi limit ini"), .appWarning), Text(verbatim: money(over))])
        case .debt(let debt, let left?):
            return .filling(L("Total utang jadi %1$@, sisa limit %2$@."), [.strong(money(debt)), Text(verbatim: money(left))])
        case .debt(let debt, nil): return .filling(L("Total utang jadi %@.", "%1$@"), [.strong(money(debt))])
        case .overLimit(let limit): return .strong(L("Melebihi limit kredit"), .appError) + Text(verbatim: " " + money(limit) + ".")
        }
    }

    // MARK: Day

    private func dayPage(_ field: WritableKeyPath<WalletEdit, Int?>, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(note).font(.app(15)).foregroundStyle(Color.appTextSecondary)
            DayGrid(day: edit[keyPath: field], onPick: { edit[keyPath: field] = $0 }) { show(nil) }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }
}

/// The days of a month, 1 to 31. A tap picks one, and once the ring has landed `onDone` moves on.
struct DayGrid: View {
    let day: Int?
    /// Days with something on them get a dot; nil leaves no room for dots.
    var busy: Set<Int>?
    let onPick: (Int) -> Void
    let onDone: () -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: busy == nil ? 4 : 2) {
            ForEach(1...31, id: \.self) { number in
                let isOn = day == number, isBusy = busy?.contains(number) == true
                Button {
                    withAnimation(.settle(0.4)) { onPick(number) }
                    Task { try? await Task.sleep(for: .seconds(0.26)); onDone() }
                } label: {
                    VStack(spacing: 2) {
                        Text(verbatim: "\(number)")
                            .font(.app(16, weight: isOn ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(isOn ? .white : Color.appText)
                            .frame(width: 38, height: 38)
                            .background(isOn ? Color.appPrimary : .clear, in: Circle())
                        if busy != nil { Circle().fill(Color.appPrimary).frame(width: 4, height: 4).opacity(isBusy ? 1 : 0) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isBusy ? L("Tanggal %lld, sudah ada tagihan", number) : L("Tanggal %lld", number))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}
