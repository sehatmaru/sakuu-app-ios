import SwiftUI

/// A title over a few rows with nothing to confirm, exactly as tall as they are.
private struct FittedSheet<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.app(22, weight: .bold)).tracking(-0.3)
                .accessibilityAddTraits(.isHeader)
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
        type == .investment ? AddWalletView.investmentSwatches : AddWalletView.swatches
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

/// A card's figures as rows with their value on the right: the limit and its two dates, or its two bills.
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
    let account: Account
    @Binding var edit: WalletEdit
    let isBalanceVisible: Bool
    @State private var open: Figure?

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
        FittedSheet(title: title) {
            VStack(spacing: 0) {
                ForEach(figures) { figure in
                    Button { open = figure } label: {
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
        .sheet(item: $open) { figure in
            switch figure {
            case .limit: amount(.limit, \.limit)
            case .billed: amount(.billed, \.billed)
            case .running: amount(.running, \.running)
            case .statementDay:
                FittedSheet(title: L("Tanggal cetak tagihan")) {
                    DayGrid(day: $edit.statementDay, note: L("Belanja setelah tanggal ini masuk ke tagihan bulan berikutnya."))
                }
            case .dueDay:
                FittedSheet(title: L("Jatuh tempo")) {
                    DayGrid(day: $edit.dueDay, note: L("Tagihan dicatat sebagai utang dan tidak mengurangi total saldo."))
                }
            }
        }
    }

    private func amount(_ kind: AdjustAmountView.Kind, _ field: WritableKeyPath<WalletEdit, Int>) -> some View {
        AdjustAmountView(account: account, kind: kind, current: edit[keyPath: field], limit: edit.limit, total: edit.debt) { value in
            withAnimation(.settle(0.42)) { edit[keyPath: field] = value }
        }
    }
}

/// The days of a month, 1 to 31; a tap picks one and closes the sheet.
private struct DayGrid: View {
    @Binding var day: Int?
    let note: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
                ForEach(1...31, id: \.self) { number in
                    let isOn = day == number
                    Button {
                        withAnimation(.settle(0.4)) { day = number }
                        // the ring lands first
                        Task { try? await Task.sleep(for: .seconds(0.26)); dismiss() }
                    } label: {
                        Text(verbatim: "\(number)")
                            .font(.app(16, weight: isOn ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(isOn ? .white : Color.appText)
                            .frame(width: 38, height: 38)
                            .background(isOn ? Color.appPrimary : .clear, in: Circle())
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Tanggal %lld", number))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            Text(note).font(.app(13)).foregroundStyle(Color.appTextSecondary).lineSpacing(3)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }
}
