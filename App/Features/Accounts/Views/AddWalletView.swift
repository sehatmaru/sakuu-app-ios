import SwiftUI

/// Tambah dompet: pick a card from the pocket, fill it in, and it goes into its stack. Every step is one question over the
/// same card and the same green pocket, which stand on the bottom of the screen; the pocket holds what there is to answer.
struct AddWalletView: View {
    @Bindable var form: WalletForm
    /// True for a type the free plan can no longer add (US9); the offer shows instead of the next step.
    let isLimited: (Account.AccountType) -> Bool
    /// The saved wallet while its card goes into its stack: `pull` runs from 1 to 0 and `origin` is its place there.
    var landing: Account?
    var isMain = false
    var statement: CreditStatement?
    var isBalanceVisible = true
    var pull: CGFloat = 1
    var origin = CardOrigin()
    let onSave: (NewWallet) async -> Bool

    @State private var plusReason: PlusReason?
    @State private var saveFailed = false
    @State private var headHeight: CGFloat = 34
    @State private var panelHeight: CGFloat = 0
    /// Goes to true as the cards come up.
    @State private var isUp = false
    @FocusState private var nameFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// In stack order, with a few names to recognise each by.
    static var types: [(type: Account.AccountType, label: String, examples: String)] { [
        (.bank, L("Bank"), "BCA, BNI, Jago"),
        (.ewallet, L("E-wallet"), "GoPay, OVO, DANA"),
        (.cash, L("Tunai"), L("Dompet, celengan")),
        (.credit, L("Kartu kredit"), "Visa, Mastercard"),
        (.investment, L("Investasi"), L("Bibit, emas, saham")),
    ] }

    // MARK: Places

    /// Where the card and the pocket stand, from the top of the page.
    private struct Places: Equatable {
        var pocket: CGFloat = 0
        var pocketHeight: CGFloat = 0
        var card: CGFloat = 0
        var cardHeight: CGFloat = 0
        /// Between the cards to pick from.
        var gap: CGFloat = 88
        /// The question makes way when the keyboard leaves no room for it on a small phone.
        var showsQuestion = true
    }

    private static let headTop: CGFloat = 18
    /// How deep the card stands in the pocket.
    private static let depth: CGFloat = 7
    private static let bottomGap: CGFloat = 26

    /// The card gives way first, then the rows in the pocket: this much is theirs while the card still has 150.
    private func room(in height: CGFloat) -> CGFloat {
        height - Self.bottomGap + Self.depth - (Self.headTop + headHeight + 14) - 150
    }

    private func places(height: CGFloat, keyboardTop: CGFloat?) -> Places {
        let floor = height - Self.bottomGap
        let head = Self.headTop + headHeight + 14
        var places = Places()
        guard form.type != nil else {
            places.pocketHeight = 76
            places.pocket = floor - 76
            places.gap = min(88, (places.pocket - head) / CGFloat(Self.types.count))
            return places
        }
        let isNaming = keyboardTop != nil && form.step == .name
        places.pocketHeight = isNaming ? panelHeight : max(panelHeight, 270)
        places.pocket = floor - places.pocketHeight
        if let keyboardTop {
            // the pocket stands on the keyboard for its colours and button, or slides behind it with the card in view
            places.pocket = isNaming ? keyboardTop - 12 - places.pocketHeight : min(places.pocket, keyboardTop - 12)
        }
        var space = places.pocket + Self.depth - head
        if keyboardTop != nil, space < 110 { (places.showsQuestion, space) = (false, places.pocket + Self.depth - 8) }
        places.cardHeight = min(max(space, 100), keyboardTop == nil ? 216 : 150)
        places.card = places.pocket + Self.depth - places.cardHeight
        return places
    }

    // MARK: Motion

    private func motion(_ duration: Double, delay: Double = 0) -> Animation? {
        reduceMotion ? nil : .timingCurve(0.2, 0.95, 0.25, 1, duration: duration).delay(delay)
    }

    private struct Question: Hashable {
        let type: Account.AccountType?
        let step: WalletForm.Step
    }

    /// Comes in from the side it lies on; up from below when the pocket has just opened.
    private var entry: StepEntry {
        let isFirst = form.goesForward && form.stepIndex == 0
        return StepEntry(from: isFirst ? CGSize(width: 0, height: 60) : CGSize(width: form.goesForward ? 36 : -36, height: 0),
                         animation: reduceMotion ? .easeOut(duration: 0.2) : isFirst ? motion(0.52, delay: 0.16) : motion(0.34),
                         isStill: reduceMotion)
    }

    // MARK: Body

    var body: some View {
        GeometryReader { geo in
            let bottom = geo.safeAreaInsets.bottom
            let height = geo.size.height + bottom
            // more than a home indicator is the keyboard
            let places = places(height: height, keyboardTop: bottom > 100 ? geo.size.height : nil)
            ZStack(alignment: .topLeading) {
                question
                    .opacity(places.showsQuestion && isUp && landing == nil ? 1 : 0)
                    .animation(.easeOut(duration: 0.2), value: isUp)
                    .animation(.easeOut(duration: 0.2), value: landing == nil)
                ForEach(Array(Self.types.enumerated()), id: \.element.type) { index, entry in
                    card(index: index, entry: entry, places: places, height: height)
                }
                if let landing { landingCard(landing, places: places).zIndex(9) }
                pocket(places, room: room(in: height), height: height).zIndex(11)
            }
            .padding(.horizontal, 24)
        }
        .background {
            Color.appBackground.ignoresSafeArea()
                .opacity(isUp ? 1 : 0)
                .animation(.easeOut(duration: 0.22), value: isUp)
                .pullFade(shownPull, from: 0.7, to: 0.72)
        }
        .foregroundStyle(Color.appText)
        .onAppear { isUp = true }
        .onChange(of: form.isClosing) { _, closing in if closing { isUp = false } }
        .onChange(of: form.step) { _, step in
            nameFocused = false
            // the field is on the card a moment later
            if step == .name, form.isOther, form.name.isEmpty { Task { try? await Task.sleep(for: .seconds(0.05)); nameFocused = true } }
        }
        .onChange(of: nameFocused) { _, focused in if !focused { form.finishTyping() } }
        .plusOffer($plusReason)
        .alert("Gagal menyimpan dompet", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Periksa koneksi lalu coba lagi.")
        }
    }

    private var shownPull: CGFloat { landing == nil ? 1 : pull }

    /// The card as its stack draws it, under the one that was filled in: they change over before it moves.
    private func landingCard(_ account: Account, places: Places) -> some View {
        var origin = origin
        origin.y -= places.card
        return WalletFace(pull: pull, origin: origin, account: account, isMain: isMain, statement: statement,
                          isBalanceVisible: isBalanceVisible, restHeight: places.cardHeight) {}
            .offset(y: places.card)
    }

    // MARK: Question

    private var question: some View {
        let (title, note) = Self.question(for: form)
        return VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.app(28, weight: .semibold)).tracking(-0.8)
                .foregroundStyle(Color.appText)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: form.type == nil ? 230 : nil, alignment: .leading)
            if let note {
                Text(note).font(.app(15)).foregroundStyle(isOverLimit ? Color.appError : .appTextSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(entry)
        .id(Question(type: form.type, step: form.step))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headHeight = $0 }
        .offset(y: Self.headTop)
    }

    private var isOverLimit: Bool { form.type == .credit && form.step == .amount && form.amount > form.limit }

    static func question(for form: WalletForm) -> (String, String?) {
        guard let type = form.type else { return (L("Mau tambah dompet apa?"), nil) }
        switch form.step {
        case .provider:
            return (type == .bank ? L("Bank apa?") : type == .ewallet ? L("E-wallet apa?")
                    : type == .credit ? L("Kartu dari bank apa?") : L("Investasi di mana?"), nil)
        case .name: return (L("Namanya apa?"), form.isOther ? L("Ketik di kartunya.") : nil)
        case .network: return (L("Jenis kartunya?"), nil)
        case .limit: return (L("Berapa limitnya?"), nil)
        case .statementDay: return (L("Tagihan dicetak tanggal?"), L("Belanja setelahnya masuk bulan depan."))
        case .dueDay: return (L("Jatuh tempo tanggal?"), L("Batas bayar setiap bulan."))
        case .amount:
            guard type == .credit else {
                return (type == .investment ? L("Modalnya sudah berapa?") : L("Saldonya sekarang?"), L("Boleh dikosongkan."))
            }
            return (L("Utangnya sekarang?"), form.amount > form.limit ? L("Utangnya melebihi limit.")
                    : form.amount == 0 ? L("Kosongkan kalau tidak ada.")
                    : form.isPrinted ? L("Perlu dibayar sebelum jatuh tempo.") : L("Baru ditagih di cetak berikutnya."))
        }
    }

    // MARK: Cards

    /// One of the five to pick from. The picked one becomes the card of the page and the rest leave the screen behind the pocket.
    private func card(index: Int, entry: (type: Account.AccountType, label: String, examples: String), places: Places, height: CGFloat) -> some View {
        let isPicked = form.type == entry.type
        let isWaiting = form.type == nil
        let color = isPicked ? form.cardColor : Color(hex: WalletForm.typeColors[entry.type] ?? "")
        let y = !isUp ? height + 40 + CGFloat(index) * 10
            : isWaiting ? places.pocket - places.gap * CGFloat(Self.types.count - index)
            : isPicked ? places.card : height + 40 + CGFloat(index) * 14
        return ZStack(alignment: .topLeading) {
            typeFace(entry.type, label: entry.label, examples: entry.examples, color: color).opacity(isPicked ? 0 : 1)
            if isPicked { WalletFormFace(form: form, label: entry.label, nameFocused: $nameFocused).transition(.opacity) }
        }
        .foregroundStyle(isPicked && color.isLight ? Color(hex: "1C1C1E") : .white)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: isPicked ? places.cardHeight : 130, alignment: .top)
        .background(CardSurface.dim)
        .background { CardSurface.sweep }
        .background(color.animation(.easeOut(duration: 0.45), value: color))
        .clipShape(RoundedRectangle(cornerRadius: WalletStrip.radius))
        .background { RoundedRectangle(cornerRadius: WalletStrip.radius + 1.5).fill(Color.appBackground).padding(-1.5) }
        .contentShape(RoundedRectangle(cornerRadius: WalletStrip.radius))
        .gesture(TapGesture().onEnded { choose(entry.type) }, isEnabled: isWaiting)
        .accessibilityElement(children: isWaiting ? .combine : .contain)
        .accessibilityAddTraits(isWaiting ? .isButton : [])
        .accessibilityHidden(!isWaiting && !isPicked)
        // fades as one picture, so its outline does not shine through
        .compositingGroup()
        .pullFade(shownPull, from: 0.86, to: 1)
        // what appears on the card moves with it
        .geometryGroup()
        .offset(y: y)
        .animation(isUp ? motion(0.56, delay: Double(index) * 0.04) : .easeIn(duration: 0.3), value: isUp)
        .animation(motion(0.6), value: form.type)
        .animation(motion(0.5), value: places)
        .zIndex(isPicked ? 10 : Double(index))
    }

    private func typeFace(_ type: Account.AccountType, label: String, examples: String, color: Color) -> some View {
        HStack(spacing: 12) {
            CardLogoBox(logo: nil, symbol: type.cardSymbol, color: color, size: CGSize(width: 42, height: 26), radius: 7)
            Text(label).font(.app(16, weight: .medium)).tracking(-0.2)
            Spacer(minLength: 8)
            Text(examples).font(.app(13)).opacity(0.85)
        }
        .lineLimit(1)
        .padding(.horizontal, 15)
        .frame(height: 68)
    }

    private func choose(_ type: Account.AccountType) {
        if isLimited(type) { plusReason = type == .investment ? .investmentWallets : .moneyWallets; return }
        form.pick(type)
    }

    // MARK: Pocket

    private func pocket(_ places: Places, room: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .top) {
            if form.type == nil {
                Text("Ambil satu kartu").font(.app(15, weight: .medium)).padding(.top, 29)
            } else {
                WalletFormPanel(form: form, room: room, isTyping: nameFocused, onDone: advance)
                    .modifier(entry)
                    .id(form.step)
                    .opacity(landing == nil ? 1 : 0)
                    .animation(.easeOut(duration: 0.2), value: landing == nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
            }
        }
        .foregroundStyle(Color.appPocketText)
        .frame(maxWidth: .infinity)
        .frame(height: max(places.pocketHeight, 0), alignment: .top)
        .pocketCloth()
        .geometryGroup()
        .offset(y: isUp && landing == nil ? places.pocket : height + 40)
        .animation(isUp ? motion(0.56, delay: 0.2) : .easeIn(duration: 0.3), value: isUp)
        .animation(.easeIn(duration: 0.38), value: landing == nil)
        .animation(motion(0.6), value: form.type)
        .animation(motion(0.5), value: places)
    }

    // MARK: Saving

    /// The white button: the next question, or save on the last one.
    private func advance() {
        nameFocused = false
        guard form.isLast else { form.next(); return }
        guard let wallet = form.wallet, !form.isSaving else { return }
        if form.nameTaken(wallet.name, wallet.type) {
            ToastCenter.shared.show(L("Nama dompet ini sudah dipakai. Pakai nama lain."), icon: .error)
            return
        }
        form.isSaving = true
        Task {
            let ok = await onSave(wallet)
            form.isSaving = false
            saveFailed = !ok
        }
    }
}

extension View {
    /// The big pocket that stands on the bottom of the screen: its cloth, the stitching and the gap to the cards behind it.
    func pocketCloth() -> some View {
        background(Color.appPocket)
            .overlay(alignment: .top) {
                DashedLine().stroke(Color.appPocketStitch, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 4]))
                    .frame(height: 2).padding(.horizontal, 16).padding(.top, 9)
            }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 32, bottomTrailingRadius: 32, topTrailingRadius: 18))
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 19.5, bottomLeadingRadius: 33.5, bottomTrailingRadius: 33.5, topTrailingRadius: 19.5)
                    .fill(Color.appBackground).padding(-1.5)
            }
    }
}

/// A step's question and answers slide in as it opens; what was there is gone at once.
private struct StepEntry: ViewModifier {
    let from: CGSize
    let animation: Animation?
    let isStill: Bool
    @State private var isIn = false

    func body(content: Content) -> some View {
        content
            .opacity(isIn ? 1 : 0)
            .offset(isIn || isStill ? .zero : from)
            .onAppear { withAnimation(animation) { isIn = true } }
            .transition(.identity)
    }
}

// MARK: - Header

/// One short line per question, green up to the one on screen.
struct WalletFormProgress: View {
    let form: WalletForm

    var body: some View {
        HStack(spacing: 4) {
            ForEach(form.steps, id: \.self) { step in
                Capsule().fill((form.steps.firstIndex(of: step) ?? 0) <= form.stepIndex ? Color.appPrimary : .appDivider)
            }
        }
        .frame(width: 117, height: 3)
        .animation(.settle(0.4), value: form.stepIndex)
        .accessibilityElement()
        .accessibilityLabel(L("Langkah %1$lld dari %2$lld", form.stepIndex + 1, form.steps.count))
        .accessibilityHidden(form.type == nil)
    }
}

struct WalletFormStar: View {
    @Bindable var form: WalletForm

    var body: some View {
        WalletStarButton(isOn: form.isDefault) {
            form.isDefault.toggle()
            if form.isDefault { ToastCenter.shared.show(L("Jadi dompet default")) }
        }
        .disabled(form.isSaving)
    }
}

// MARK: - Card

/// What stands on the card while it is filled in: logo and name, the figure, and a credit card's network and due day.
struct WalletFormFace: View {
    @Bindable var form: WalletForm
    /// The type's name, until there is one of its own.
    let label: String
    let nameFocused: FocusState<Bool>.Binding
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var ink: Color { form.cardColor.isLight ? Color(hex: "1C1C1E") : .white }
    private var asksForFigure: Bool { form.step == .amount || form.step == .limit }

    private var caption: String {
        switch form.type {
        case .investment: L("Nilai awal")
        case .credit where form.step == .amount:
            L("Utang, sisa limit %@", (form.amount > form.limit ? "−Rp" : "Rp") + Double(form.limit - form.amount).abbreviatedRupiah())
        case .credit: L("Limit kredit")
        default: L("Saldo")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                CardLogoBox(logo: form.provider.flatMap { UIImage(named: $0.id) != nil ? $0.id : nil }, symbol: form.symbol,
                            color: form.cardColor, size: CGSize(width: 48, height: 30))
                    // a picked logo pops in
                    .keyframeAnimator(initialValue: 1.0, trigger: form.provider) { box, scale in box.scaleEffect(scale) } keyframes: { _ in
                        CubicKeyframe(reduceMotion || form.provider == nil ? 1 : 0.5, duration: 0.01)
                        SpringKeyframe(1, duration: 0.46, spring: .bouncy)
                    }
                if form.step == .provider {
                    Text(form.provider == nil ? label : form.name).lineLimit(1)
                } else {
                    nameField
                }
            }
            .font(.app(18, weight: .medium)).tracking(-0.2)
            .frame(height: 30)
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 8) {
                figure
                Spacer(minLength: 0)
                if let network = form.network {
                    VStack(alignment: .trailing, spacing: 8) {
                        LogoTile(logo: network, size: CGSize(width: 36, height: 23), radius: 6)
                        if let day = form.dueDay { Text(L("Tempo tgl %lld", day)).font(.app(13)).opacity(0.88) }
                    }
                    .fixedSize()
                }
            }
        }
        .padding(18)
    }

    /// Typed right on the card. The hidden text gives the field its width, so the pencil stands after the name.
    private var nameField: some View {
        HStack(spacing: 10) {
            Text(form.name.isEmpty ? L("Ketik nama dompet") : form.name).lineLimit(1).padding(.trailing, 4).hidden()
                .overlay(alignment: .leading) {
                    TextField("", text: $form.name, prompt: Text("Ketik nama dompet").foregroundStyle(ink.opacity(0.6)))
                        .tint(ink)
                        .focused(nameFocused)
                        .submitLabel(.done)
                        .onChange(of: form.name) { _, name in if name.count > 28 { form.name = String(name.prefix(28)) } }
                        .accessibilityLabel(L("Nama dompet"))
                }
            if !nameFocused.wrappedValue {
                Button { nameFocused.wrappedValue = true } label: {
                    Image(systemName: "pencil").font(.system(size: 14)).opacity(0.85)
                        .frame(width: 30, height: 44, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Ubah nama"))
            }
        }
        .disabled(form.isSaving || form.isMovingOn)
    }

    private var figure: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                Text(verbatim: "Rp").font(.app(17)).padding(.top, 6)
                Text(Double(form.figure).formattedAsDigits()).font(.app(40, weight: .ultraLight)).tracking(-1.4)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.2), value: form.figure)
                if asksForFigure { AmountCursor(color: ink, height: 32).padding(.top, 8) }
            }
            .opacity(form.figure > 0 ? 1 : 0.55)
            .frame(height: 48, alignment: .top)
            Text(caption).font(.app(13)).opacity(0.88).lineLimit(1).minimumScaleFactor(0.8)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}

/// A logo on a white plate; GPN has none, so its name in red.
struct LogoTile: View {
    let logo: String
    let size: CGSize
    let radius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: radius).fill(.white)
            .frame(width: size.width, height: size.height)
            .overlay {
                if logo == "gpn" {
                    Text(verbatim: "GPN").font(.app(size.height * 0.38, weight: .heavy)).foregroundStyle(Color(hex: "C8102E"))
                } else {
                    Image(logo).resizable().scaledToFit().frame(width: size.width * 0.76, height: size.height * 0.62)
                }
            }
    }
}
