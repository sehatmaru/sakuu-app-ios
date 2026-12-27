import SwiftUI

/// What the pocket holds for the question on screen.
struct WalletFormPanel: View {
    @Bindable var form: WalletForm
    /// How tall it may get; the rows move closer on a small phone.
    let room: CGFloat
    /// The name is being typed on the card: the ready-made ones make way for the keyboard.
    let isTyping: Bool
    let onDone: () -> Void

    private static let top: CGFloat = 32
    private static let bottom: CGFloat = 22

    var body: some View {
        VStack(spacing: 0) {
            switch form.step {
            case .provider: logos
            case .name: naming
            case .network: networks
            case .statementDay, .dueDay: days
            case .limit, .amount: figures
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, Self.top)
        .padding(.bottom, Self.bottom)
        .disabled(form.isMovingOn || form.isSaving)
    }

    /// The height of one of `count` rows in what `rest` leaves of the room.
    private func row(_ count: Int, rest: CGFloat, from least: CGFloat, to most: CGFloat) -> CGFloat {
        min(max((room - Self.top - Self.bottom - rest) / CGFloat(count), least), most)
    }

    // MARK: Logos

    private static let tile = CGSize(width: 74, height: 46)

    private var logos: some View {
        tiles(count: form.providers.count + 1) { index in
            if index < form.providers.count {
                let icon = form.providers[index]
                tile(WalletForm.label(of: icon)) { form.pick(icon) } plate: {
                    if UIImage(named: icon.id) != nil {
                        LogoTile(logo: icon.id, size: Self.tile, radius: 13)
                    } else {
                        plate(.white) {
                            Image(systemName: icon.id == "emas" ? "dollarsign.circle" : icon.category.cardSymbol)
                                .font(.system(size: 20, weight: .medium)).foregroundStyle(icon.color)
                        }
                    }
                }
            } else {
                tile(L("Lainnya")) { form.pickOther() } plate: {
                    plate(.white.opacity(0.14)) { Image(systemName: "plus").font(.system(size: 18, weight: .medium)) }
                }
            }
        }
    }

    private var networks: some View {
        tiles(count: WalletForm.networks.count) { index in
            let network = WalletForm.networks[index]
            tile(network.label) { form.pickNetwork(network.id) } plate: { LogoTile(logo: network.id, size: Self.tile, radius: 13) }
        }
    }

    private func plate(_ fill: Color, @ViewBuilder symbol: () -> some View) -> some View {
        RoundedRectangle(cornerRadius: 13).fill(fill).frame(width: Self.tile.width, height: Self.tile.height).overlay(content: symbol)
    }

    private func tile(_ name: String, action: @escaping () -> Void, @ViewBuilder plate: () -> some View) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                plate()
                Text(name).font(.app(14)).lineLimit(1).frame(height: 18)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
    }

    private func tiles<Cell: View>(count: Int, @ViewBuilder cell: @escaping (Int) -> Cell) -> some View {
        let rows = (count + 2) / 3
        let gap = rows < 2 ? 22 : row(rows - 1, rest: CGFloat(rows) * 72, from: 8, to: 22)
        return pocketGrid(count: count, columns: 3, spacing: gap, cell: cell)
    }

    // MARK: Name and colour

    @ViewBuilder private var naming: some View {
        if form.type == .cash, !isTyping {
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                ForEach([0, 2], id: \.self) { first in
                    GridRow {
                        ForEach(WalletForm.cashNames[first..<first + 2], id: \.self) { name in
                            PocketPill(title: name, isOn: form.cashName == name, height: 44) { form.pickCashName(name) }
                        }
                    }
                }
            }
            .padding(.bottom, 28)
        }
        colors.padding(.bottom, 30)
        PocketButton(title: L("Lanjut"), isBusy: form.isSaving, isEnabled: form.canContinue, action: onDone)
    }

    private var colors: some View {
        HStack(spacing: 0) {
            ForEach(form.type == .investment ? WalletForm.investmentSwatches : WalletForm.swatches, id: \.self) { hex in
                let isOn = form.color == hex
                Button { form.color = hex } label: {
                    Circle().fill(Color(hex: hex))
                        .overlay { Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1.5) }
                        .frame(width: 40, height: 40)
                        .background { if isOn { Circle().stroke(.white, lineWidth: 2).padding(-3) } }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(WalletColorSheet.name(hex))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, -5)
        .sensoryFeedback(.selection, trigger: form.color)
    }

    // MARK: Figures

    private var figures: some View {
        // the pills, the button and what is between them
        WalletFigurePad(figure: $form.figure, keyHeight: row(4, rest: 38 + 10 + 10 + 52, from: 48, to: 60),
                        title: form.step == .limit ? L("Lanjut") : form.type == .investment && form.amount == 0 ? L("Lewati") : L("Simpan"),
                        isSaving: form.isSaving, isEnabled: form.canContinue, onDone: onDone) {
            if form.type == .credit, form.step == .amount { billChoice } else { QuickAmounts(values: form.quickAmounts, figure: $form.figure) }
        }
    }

    /// Whether the bank already billed what is owed; nothing to ask while nothing is.
    private var billChoice: some View {
        HStack(spacing: 8) {
            PocketPill(title: L("Sudah dicetak"), isOn: form.isPrinted) { form.isPrinted = true }
            PocketPill(title: L("Belum dicetak"), isOn: !form.isPrinted) { form.isPrinted = false }
        }
        .opacity(form.amount > 0 ? 1 : 0.4)
        .disabled(form.amount == 0)
    }

    // MARK: Days

    private var days: some View {
        let picked = form.step == .statementDay ? form.statementDay : form.dueDay
        let height = row(5, rest: 0, from: 44, to: 58)
        return pocketGrid(count: 31, columns: 7) { index in
            let day = index + 1, isOn = picked == day
            Button { form.pickDay(day) } label: {
                Text(verbatim: "\(day)").font(.app(18, weight: isOn ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(isOn ? Color.appPocketInk : .appPocketText)
                    .frame(width: 42, height: 42)
                    .background(.white.opacity(isOn ? 1 : 0), in: Circle())
                    .frame(maxWidth: .infinity).frame(height: height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Tanggal %lld", day))
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
        .padding(.horizontal, -8)
        .padding(.top, -4)
        .sensoryFeedback(.selection, trigger: picked)
    }
}

/// Rows of `columns` equal cells in the pocket.
@MainActor private func pocketGrid<Cell: View>(count: Int, columns: Int, spacing: CGFloat = 0, @ViewBuilder cell: @escaping (Int) -> Cell) -> some View {
    Grid(horizontalSpacing: 0, verticalSpacing: spacing) {
        ForEach(0..<(count + columns - 1) / columns, id: \.self) { row in
            GridRow {
                ForEach(row * columns..<min((row + 1) * columns, count), id: \.self) { cell($0) }
            }
        }
    }
}

/// The number pad in the pocket with a row of choices above it and the white button below. Shared by Tambah dompet and setup.
struct WalletFigurePad<Choices: View>: View {
    @Binding var figure: Int
    let keyHeight: CGFloat
    let title: String
    var isSaving = false
    var isEnabled = true
    let onDone: () -> Void
    @ViewBuilder let choices: Choices

    var body: some View {
        VStack(spacing: 0) {
            choices.padding(.bottom, 10)
            keys
            PocketButton(title: title, isBusy: isSaving, isEnabled: isEnabled, action: onDone).padding(.top, 10)
        }
    }

    private var keys: some View {
        pocketGrid(count: NumberPad.keys.count, columns: 3) { index in
            let key = NumberPad.keys[index]
            Button { if let next = NumberPad.apply(key, to: figure) { figure = next } } label: {
                Group {
                    if key == "del" { Image(systemName: "delete.left").font(.system(size: 21)) } else { Text(verbatim: key).font(.app(25)) }
                }
                .frame(maxWidth: .infinity).frame(height: keyHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressFadeStyle())
            .accessibilityLabel(key == "del" ? L("Hapus") : key)
        }
        .padding(.horizontal, -4)
    }
}

struct QuickAmounts: View {
    let values: [Int]
    @Binding var figure: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(values, id: \.self) { value in
                PocketPill(title: Double(value).abbreviatedRupiah()) { figure = value }
            }
        }
    }
}

struct PocketPill: View {
    let title: String
    var isOn = false
    var height: CGFloat = 38
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.app(height > 40 ? 16 : 15, weight: isOn ? .semibold : .medium)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, 6)
                .foregroundStyle(isOn ? Color.appPocketInk : .appPocketText)
                .frame(maxWidth: .infinity).frame(height: height)
                .background(.white.opacity(isOn ? 1 : 0.13), in: Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The white button at the bottom of a pocket.
struct PocketButton: View {
    let title: String
    var isBusy = false
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isBusy { ProgressView().tint(.appPocketInk) } else { Text(title).font(.app(17, weight: .semibold)) }
            }
            .foregroundStyle(Color.appPocketInk)
            .frame(maxWidth: .infinity).frame(height: 52)
            .background(.white, in: Capsule())
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!isEnabled)
    }
}

private struct PressFadeStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.4 : 1)
    }
}
