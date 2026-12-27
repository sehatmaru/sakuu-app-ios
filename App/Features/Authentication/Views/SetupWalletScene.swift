import SwiftUI

/// Wallet offered in setup; `id` maps onto `WalletIcon`, so the saved account shows the same logo everywhere.
struct SetupBank: Identifiable {
    let id: String
    let name: String
    let type = Account.AccountType.bank

    @MainActor var color: Color { WalletIcon.resolve(id)?.color ?? .appBrand }
    @MainActor var ink: Color { color.isLight ? Color(hex: "1C1C1E") : .white }

    /// The five banks of the Free plan's wallet limit, all on from the start; other wallets are added later under Dompet.
    static let all = [
        SetupBank(id: "bca", name: "BCA"), SetupBank(id: "mandiri", name: "Mandiri"), SetupBank(id: "bri", name: "BRI"),
        SetupBank(id: "bni", name: "BNI"), SetupBank(id: "jago", name: "Jago"),
    ]
}

/// Steps 1 and 2 of setup, one picture: five bank cards standing in the pocket to tap off, then the pocket grows into a
/// number pad and the cards come forward one at a time for their balance.
struct SetupWalletScene: View {
    /// Of the opening; infinity once it is over.
    let time: Double
    let opener: SetupOpener
    @Binding var name: String
    let isNameless: Bool
    let nameFocus: FocusState<Bool>.Binding
    let titleFocus: AccessibilityFocusState<Bool>.Binding
    let onName: () -> Void

    let isBalance: Bool
    @Binding var picked: [String]
    @Binding var amounts: [String: Double]
    /// The card in front in step 2.
    let current: String?
    let isShort: Bool
    let onWallets: () -> Void
    let onBalance: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var wallets: [SetupBank] { SetupBank.all.filter { picked.contains($0.id) } }
    private var currentIndex: Int { picked.firstIndex { $0 == current } ?? 0 }
    private var front: SetupBank? { wallets.isEmpty ? nil : wallets[currentIndex] }
    private var total: Double { picked.reduce(0) { $0 + (amounts[$1] ?? 0) } }
    private var motion: Animation? { reduceMotion ? nil : .timingCurve(0.22, 1.08, 0.32, 1, duration: 0.55) }

    // MARK: Places

    private struct Place: Equatable {
        var y: CGFloat = 0
        var height: CGFloat = 0
        var scale: CGFloat = 1
        var opacity = 1.0
        var z = 0.0
    }

    /// The pocket's height with the number pad: what the title and the cards leave, up to keys of 73.
    private func padHeight(floor: CGFloat) -> CGFloat {
        let top: CGFloat = isShort ? 76 + 6 + 3 * 8 + 112 : 88 + 14 + 3 * 10 + 158
        return min(floor - top, padChrome + 4 * 73)
    }
    /// Everything in the pocket that is not a key.
    private var padChrome: CGFloat { padTop + 38 + 10 + 10 + 52 + padBottom }
    private var padTop: CGFloat { isShort ? 20 : 26 }
    private var padBottom: CGFloat { isShort ? 16 : 20 }

    private func place(_ index: Int, pocket: CGFloat) -> Place {
        let id = SetupBank.all[index].id
        guard isBalance else {
            return Place(y: pocket - CGFloat(SetupBank.all.count - index) * (isShort ? 56 : 62), height: isShort ? 100 : 110, z: Double(index))
        }
        let shown: CGFloat = isShort ? 112 : 158
        let height = shown + 30
        // turned off: gone behind the pocket. Already filled in: down in the pocket
        guard let order = picked.firstIndex(of: id) else { return Place(y: pocket + 20, height: height, opacity: 0) }
        let behind = order - currentIndex
        guard behind >= 0 else { return Place(y: pocket + 20, height: height) }
        let depth = CGFloat(min(behind, 3))
        return Place(y: pocket - shown - depth * (isShort ? 8 : 10), height: height, scale: 1 - depth * 0.045,
                     opacity: behind > 3 ? 0 : 1, z: Double(20 - behind))
    }

    // MARK: Body

    var body: some View {
        GeometryReader { geo in
            let floor = geo.size.height + geo.safeAreaInsets.bottom - (isShort ? 14 : 24)
            let pocketHeight = isBalance ? padHeight(floor: floor) : isShort ? 112 : 122
            let isAsked = opener.isResumed || opener.stage == .asking
            // the green card stands higher when the keyboard is coming
            let center: CGFloat = isAsked ? (isShort ? 118 : 188) : (isShort ? 186 : 232)
            ZStack(alignment: .top) {
                headings
                ForEach(Array(SetupBank.all.enumerated()), id: \.element.id) { index, bank in
                    let place = place(index, pocket: floor - pocketHeight)
                    let flight = SetupCardFlight(time: time, index: index, place: place.y, height: place.height, center: center,
                                                 scale: 310 / max(geo.size.width - 48, 1))
                    card(bank, height: place.height, check: flight.check)
                        .rotation3DEffect(.degrees(flight.turn), axis: (0, 1, 0), perspective: 0.35)
                        .scaleEffect(flight.scale)
                        .scaleEffect(place.scale, anchor: .top)
                        .offset(y: place.y)
                        .opacity(place.opacity)
                        .animation(motion, value: place)
                        .offset(y: flight.y)
                        .opacity(flight.opacity)
                        .zIndex(place.z)
                }
                .padding(.horizontal, 24)
                pocket(height: pocketHeight)
                    .offset(y: floor - pocketHeight)
                    .animation(motion, value: pocketHeight)
                    .offset(y: SetupOpener.pocketDrop(time))
                    .padding(.horizontal, 24)
                    .zIndex(30)
                if time < 1.6 {
                    SetupGreetingCard(time: time, isResumed: opener.isResumed, isAsking: opener.stage == .asking, name: $name,
                                      isNameless: isNameless, focus: nameFocus, onSubmit: onName)
                        .offset(y: center - SetupGreetingCard.height / 2)
                        .zIndex(40)
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .ignoresSafeArea(.keyboard)
    }

    private var headings: some View {
        let shown = SetupOpener.track(time, from: 0, at: 2.45, [(2.9, 1, .easeOut)])
        return ZStack(alignment: .top) {
            heading(L("Dompet apa yang kamu pakai?"), L("Ketuk yang tidak kamu pakai.") + "\n" + L("Dompet lain bisa ditambahkan nanti."), lines: 2, isShown: !isBalance)
                .accessibilityFocused(titleFocus)
            // one line: the cards start right under it
            heading(L("Saldonya sekarang?"), total > 0 ? L("Total %@", total.formattedAsCurrency()) : L("Kira-kira saja, boleh dikosongkan."), lines: 1, isShown: isBalance)
        }
        .padding(.top, isShort ? 8 : 20)
        .opacity(shown)
        .offset(y: 16 * (1 - shown))
    }

    private func heading(_ title: String, _ note: String, lines: Int, isShown: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.app(30, weight: .bold)).tracking(0.2).foregroundStyle(Color.appText)
                .lineLimit(lines).minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
            Text(note).font(.app(16)).lineSpacing(2.6).foregroundStyle(Color.appTextSecondary).monospacedDigit()
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .opacity(isShown ? 1 : 0)
        .animation(.easeInOut(duration: 0.3), value: isShown)
        .accessibilityHidden(!isShown || time.isFinite)
    }

    // MARK: Card

    private func card(_ bank: SetupBank, height: CGFloat, check: CGFloat) -> some View {
        let isOn = picked.contains(bank.id), isFront = isBalance && bank.id == front?.id
        let amount = amounts[bank.id] ?? 0
        let shape = RoundedRectangle(cornerRadius: WalletStrip.radius)
        return Button { toggle(bank.id) } label: {
            ZStack(alignment: .topLeading) {
                HStack(spacing: 12) {
                    CardLogoBox(logo: bank.id, symbol: bank.type.cardSymbol, color: bank.color, size: CGSize(width: 46, height: 28), radius: 7)
                        .grayscale(isOn ? 0 : 1).opacity(isOn ? 1 : 0.55)
                    Text(bank.name).font(.app(16, weight: .semibold)).tracking(-0.2)
                        .foregroundStyle(isOn ? bank.ink : .appTextSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    mark(bank, isOn: isOn).scaleEffect(check).opacity(isBalance ? 0 : 1)
                }
                .frame(height: isShort ? 56 : 62)
                figure(bank, amount: amount, isFront: isFront)
                    .padding(.top, isShort ? 54 : 76)
                    .opacity(isFront ? 1 : 0)
            }
            .animation(.easeOut(duration: 0.3), value: isFront)
            .padding(.horizontal, 15)
            .frame(height: height, alignment: .top)
            .background { shape.strokeBorder(Color.appBorder, lineWidth: 1).opacity(isOn ? 0 : 1) }
            .background {
                ZStack(alignment: .top) {
                    bank.color
                    CardSurface.sweep.frame(height: max(height, WalletFace.height))
                    CardSurface.dim
                }
                .opacity(isOn ? 1 : 0)
            }
            .background(Color.appBackground)
            .clipShape(shape)
            .background { RoundedRectangle(cornerRadius: WalletStrip.radius + 1.5).fill(Color.appBackground).padding(-1.5) }
            .contentShape(shape)
            .animation(.easeOut(duration: 0.3), value: isOn)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isBalance)
        .geometryGroup()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isBalance ? bank.name + ", " + amount.formattedAsCurrency() : bank.name)
        .accessibilityAddTraits(isBalance ? [] : isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityRemoveTraits(isBalance ? .isButton : [])
        .accessibilityAction { if !isBalance { toggle(bank.id) } }
        .accessibilityHidden(isBalance && !isFront || time.isFinite)
    }

    private func mark(_ bank: SetupBank, isOn: Bool) -> some View {
        ZStack {
            Circle().strokeBorder(Color.appBorder, lineWidth: 1.5).opacity(isOn ? 0 : 1)
            Circle().fill(bank.ink)
                .overlay { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(bank.color) }
                .scaleEffect(isOn ? 1 : 0.5).opacity(isOn ? 1 : 0)
        }
        .frame(width: 24, height: 24)
    }

    private func figure(_ bank: SetupBank, amount: Double, isFront: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 4) {
                Group {
                    Text(verbatim: "Rp").font(.app(17)).padding(.top, 6)
                    Text(amount.formattedAsDigits()).font(.app(isShort ? 37 : 42, weight: .ultraLight)).tracking(-1.5)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .contentTransition(.numericText())
                        .animation(.snappy(duration: 0.2), value: amount)
                }
                .opacity(amount > 0 ? 1 : 0.6)
                if isFront { AmountCursor(color: bank.ink, height: 34).padding(.top, isShort ? 6 : 8) }
            }
            .frame(height: 48, alignment: .top)
            if !isShort { Text("Saldo").font(.app(13)) }
        }
        .monospacedDigit()
        .foregroundStyle(bank.ink)
    }

    /// Always in the order offered. A wallet turned off forgets its balance.
    private func toggle(_ id: String) {
        let isOn = picked.contains(id)
        picked = SetupBank.all.map(\.id).filter { $0 == id ? !isOn : picked.contains($0) }
        if isOn { amounts[id] = nil }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    // MARK: Pocket

    private func pocket(height: CGFloat) -> some View {
        let shown = SetupOpener.ramp(time, 2.6, 2.95)
        return ZStack(alignment: .top) {
            // only one of the two is on screen, so VoiceOver can't reach the other
            if isBalance { pad(height: height).transition(.opacity) } else { summary.transition(.opacity) }
        }
        .animation(.easeInOut(duration: 0.25), value: isBalance)
        .padding(.horizontal, 20)
        .opacity(shown)
        .foregroundStyle(Color.appPocketText)
        .frame(maxWidth: .infinity)
        .frame(height: height, alignment: .top)
        .pocketCloth()
        .geometryGroup()
        .accessibilityHidden(time.isFinite)
    }

    private var summary: some View {
        VStack(spacing: 0) {
            Text(picked.isEmpty ? L("Tambahkan dompetmu nanti") : L("%lld dompet dipilih", picked.count)).font(.app(15))
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.2), value: picked.count)
                .frame(height: 20)
            Spacer(minLength: 0)
            PocketButton(title: picked.isEmpty ? L("Lanjut tanpa dompet") : L("Lanjut"), action: onWallets)
        }
        .padding(.top, isShort ? 17 : 22).padding(.bottom, isShort ? 16 : 18)
        .frame(height: isShort ? 112 : 122)
    }

    @ViewBuilder private func pad(height: CGFloat) -> some View {
        let bank = front, isLast = currentIndex >= wallets.count - 1
        let figure = Binding { Int(bank.flatMap { amounts[$0.id] } ?? 0) } set: { if let bank { amounts[bank.id] = Double($0) } }
        WalletFigurePad(figure: figure, keyHeight: max((height - padChrome) / 4, 44),
                        title: isLast ? L("Lanjut") : figure.wrappedValue == 0 ? L("Lewati %@", bank?.name ?? "") : L("Berikutnya"),
                        onDone: onBalance) {
            QuickAmounts(values: [100_000, 500_000, 1_000_000, 5_000_000], figure: figure)
        }
        .padding(.top, padTop)
    }
}
