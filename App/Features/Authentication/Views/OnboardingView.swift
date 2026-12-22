import SwiftUI

/// Fixed sample data for the demo on slide 1 (Enhancement 5): nothing is parsed, sent or saved.
struct IntroSample: Equatable {
    let sentence: String
    let name: String
    let isIncome: Bool
    let amount: Double
    let wallet: String
    let category: String

    static let all = [
        IntroSample(sentence: "kopi 25rb gopay", name: "Kopi", isIncome: false, amount: 25_000, wallet: "GoPay", category: "Makan & minum"),
        IntroSample(sentence: "bensin 50rb", name: "Bensin", isIncome: false, amount: 50_000, wallet: "Tunai", category: "Transportasi"),
        IntroSample(sentence: "gajian 5jt", name: "Gaji", isIncome: true, amount: 5_000_000, wallet: "BCA", category: "Pemasukan"),
    ]
}

private extension Animation {
    /// A spring from the prototype's stiffness and damping.
    static func sp(_ stiffness: Double, _ damping: Double) -> Animation {
        .interpolatingSpring(mass: 1, stiffness: stiffness, damping: damping)
    }
}

/// Five slides before sign-in: Smart Tracking, all wallets and budgets on one screen, a shared Workspace,
/// bank notifications that become drafts, and period insights.
/// Swiping follows the finger with a different parallax for each layer; each slide plays its own little scene
/// while it is current. Reduce Motion swaps the movement for a short fade.
struct OnboardingView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduce
    /// The page as a fraction: dragged live, then settled by a spring.
    @State private var pos = 0.0
    @State private var act = 0
    @State private var started = false
    @State private var dragBase: Double?

    private let slideCount = 5

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let column = min(342, w - 48)
            // the artwork is drawn for a 844pt screen: shorter ones shrink it
            let scale = max(0.6, min(column / 342, 1, (geo.size.height - 321) / 372))
            VStack(spacing: 0) {
                skipBar
                ZStack {
                    ForEach(0..<slideCount, id: \.self) { i in
                        IntroSlide(index: i, kind: i, pos: pos, isActive: started && act == i, width: w, column: column, scale: scale, reduce: reduce)
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(swipe(w))
                .clipped()
                footer
            }
        }
        .background(Color.appBackground)
        .sensoryFeedback(.selection, trigger: act)
        .onChange(of: act) { _, i in Analytics.track(.onboardingSlideViewed, ["slide": .int(i + 1)]) }
        .task {
            AppUpdateStore.shared.markInstallFresh()
            Analytics.track(.onboardingSlideViewed, ["slide": 1])
            try? await Task.sleep(for: .milliseconds(150))
            started = true
        }
    }

    // MARK: - Paging

    private func swipe(_ w: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                let base = dragBase ?? pos
                dragBase = base
                guard !reduce else { return }
                var p = base - value.translation.width / w
                if p < 0 { p *= 0.35 }
                let last = Double(slideCount - 1)
                if p > last { p = last + (p - last) * 0.35 }
                pos = p
                act = min(max(Int(p.rounded()), 0), slideCount - 1)
            }
            .onEnded { value in
                let base = dragBase ?? pos
                dragBase = nil
                let flick = -(value.predictedEndTranslation.width - value.translation.width) / w
                let from = reduce ? base - value.translation.width / w : pos
                go(Int((from + flick * 0.9).rounded()))
            }
    }

    private func go(_ index: Int) {
        let target = min(max(index, 0), slideCount - 1)
        withAnimation(reduce ? .easeOut(duration: 0.25) : .sp(190, 21)) { pos = Double(target) }
        act = target
    }

    // MARK: - Chrome

    private var skipBar: some View {
        HStack {
            Spacer()
            Button("Lewati") { Analytics.track(.onboardingSkipped, ["slide": .int(act + 1)]); onFinish() }
                .font(.app(16, weight: .medium))
                .foregroundStyle(Color.appPrimary)
                .frame(minWidth: 64, minHeight: 44)
        }
        .padding(.horizontal, 12)
    }

    private var footer: some View {
        let t = min(max(pos - Double(slideCount - 2), 0), 1)
        return VStack(spacing: 14) {
            GeometryReader { g in
                IntroProgress(p: (pos + 1) / Double(slideCount))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                        go(min(max(Int(v.location.x / g.size.width * Double(slideCount)), 0), slideCount - 1))
                    })
            }
            .frame(height: 44)
            .animation(reduce ? .easeOut(duration: 0.2) : nil, value: act)
            .accessibilityElement()
            .accessibilityLabel(L("Halaman %lld dari 5", act + 1))

            Button { if act < slideCount - 1 { go(act + 1) } else { Analytics.track(.onboardingFinished); onFinish() } } label: {
                ZStack {
                    Text("Lanjut").opacity(1 - t).offset(y: reduce ? 0 : -12 * t)
                    Text("Yuk, masuk").opacity(t).offset(y: reduce ? 0 : 12 * (1 - t))
                }
                .font(.app(17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(Color.appPrimary, in: Capsule())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel(act < slideCount - 1 ? L("Lanjut") : L("Yuk, masuk"))
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 10)
    }
}

// MARK: - One slide

private struct IntroSlide: View {
    let index: Int
    /// What the slide shows: 0 Smart Tracking, 1 wallets, 2 Workspace, 3 bank notifications, 4 period insights.
    let kind: Int
    let pos: Double
    let isActive: Bool
    let width: CGFloat
    let column: CGFloat
    let scale: CGFloat
    let reduce: Bool

    private var d: Double { Double(index) - pos }

    private struct Copy { let title: String; let text: String }
    private var copy: Copy {
        switch kind {
        case 0: Copy(title: L("Smart Tracking, catat tanpa ribet."), text: L("Ketik, ucapkan, foto struk, atau bagikan dari aplikasi lain. Sakuu menyusunnya jadi draf untuk kamu cek."))
        case 1: Copy(title: L("Semua dompet dan budgetmu, satu layar."), text: L("Bank, e-wallet, tunai, sampai kartu kredit. Sisa budget kelihatan jelas, dari hijau sampai merah."))
        case 2: Copy(title: L("Catat bersama, tetap rapi."), text: L("Buat Workspace untuk pasangan, keluarga, atau usaha. Setiap catatan menunjukkan siapa yang mencatat."))
        case 3: Copy(title: L("Notifikasi bank jadi catatan."), text: L("Sekali pasang, tiap notifikasi transaksi dari bank atau e-wallet jadi draf. Kamu tinggal cek dan simpan."))
        default: Copy(title: L("Lihat ke mana uangmu pergi."), text: L("Tiap periode gajian dibandingkan dengan rata-rata sebelumnya, lengkap dengan temuan singkat yang mudah dibaca."))
        }
    }

    var body: some View {
        let visible = reduce ? true : abs(d) < 1.05
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                Circle()
                    .fill(Color.appPrimary.opacity(kind == 1 ? 0.0 : 0.10))
                    .overlay { if kind == 1 { Circle().fill(Color.appFill) } }
                    .frame(width: 320, height: 320)
                    .offset(x: 11, y: 26)
                    .enters(isActive, y: 0, zoom: true, delay: 0, k: 90, c: 14, reduce: reduce)
                    .parallax(d, width, 0.55, reduce: reduce)
                IntroDots(index: kind, reduce: reduce)
                    .enters(isActive, y: -20, zoom: false, delay: 0.1, k: 110, c: 11, reduce: reduce)
                    .parallax(d, width, 1.7, reduce: reduce)
                Group {
                    switch kind {
                    case 0: IntroSmartScene(isActive: isActive, reduce: reduce)
                    case 1: IntroWalletsScene(isActive: isActive, reduce: reduce)
                    case 2: IntroWorkspaceScene(isActive: isActive, reduce: reduce)
                    case 3: IntroBankScene(isActive: isActive, reduce: reduce)
                    default: IntroInsightScene(isActive: isActive, reduce: reduce)
                    }
                }
                .enters(isActive, y: 26, zoom: true, delay: 0, k: 120, c: 15, reduce: reduce)
                .parallax(d, width, 1.12, reduce: reduce)
            }
            .frame(width: 342, height: 372, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: 342 * scale, height: 372 * scale, alignment: .topLeading)
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 0) {
                IntroTitle(text: copy.title, isActive: isActive, reduce: reduce)
                    .parallax(d, width, 1, reduce: reduce)
                    .padding(.top, 16)
                Text(copy.text)
                    .font(.app(16))
                    .lineSpacing(4)
                    .foregroundStyle(Color.appTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .enters(isActive, y: 18, zoom: false, delay: 0.16, k: 220, c: 22, reduce: reduce)
                    .parallax(d, width, 0.88, reduce: reduce)
                    .padding(.top, 12)
            }
            .frame(width: column, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, 4)
        .opacity(visible ? 1 : 0)
        .allowsHitTesting(isActive)
    }
}

private extension View {
    /// Rises in (and zooms a little) when `on`; leaves quicker than it came.
    func enters(_ on: Bool, y: CGFloat, zoom: Bool, delay: Double, k: Double, c: Double, reduce: Bool) -> some View {
        opacity(on ? 1 : 0)
            .offset(y: reduce || on ? 0 : y)
            .scaleEffect(zoom && !reduce && !on ? 0.92 : 1)
            .animation(on ? (reduce ? .easeOut(duration: 0.25) : .sp(k, c).delay(delay)) : (reduce ? .easeOut(duration: 0.15) : .sp(k * 2.2, c * 1.6)), value: on)
    }

    /// Slides sideways at its own pace while the page is dragged, and fades away from the centre.
    func parallax(_ d: Double, _ width: CGFloat, _ factor: Double, reduce: Bool) -> some View {
        offset(x: reduce ? 0 : CGFloat(d) * width * factor)
            .opacity(reduce ? 1 : min(max(1 - abs(d) * 1.25, 0), 1))
    }
}

// MARK: - Title with words rising one after another

private struct IntroTitle: View {
    let text: String
    let isActive: Bool
    let reduce: Bool

    var body: some View {
        FlowLayout(spacing: 7) {
            ForEach(Array(text.split(separator: " ").enumerated()), id: \.offset) { j, word in
                Text(String(word))
                    .font(.app(30, weight: .bold)).tracking(-0.7)
                    .foregroundStyle(Color.appText)
                    // lines sit 35pt apart as in the design (the flow layout's gap is added to this)
                    .frame(height: 28)
                    .opacity(isActive ? 1 : 0)
                    .offset(y: reduce || isActive ? 0 : 34)
                    .rotationEffect(.degrees(reduce || isActive ? 0 : 5), anchor: .bottomLeading)
                    .animation(isActive ? (reduce ? .easeOut(duration: 0.25) : .sp(200, 16).delay(0.08 + Double(j) * 0.055)) : .sp(440, 26), value: isActive)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Floating dots

private struct IntroDots: View {
    let index: Int
    let reduce: Bool

    private var dots: [(x: CGFloat, y: CGFloat, size: CGFloat, color: Color)] {
        let tint = Color.appPrimary.opacity(0.12), grey = Color(light: 0xE5E5EA, dark: 0x404040)
        switch index {
        case 0: return [(208, 338, 18, tint), (302, 350, 10, grey), (-20, 70, 14, tint), (346, 196, 12, .appPrimary)]
        case 1: return [(-18, 150, 22, grey), (336, 96, 14, tint), (-14, 60, 10, .appPrimary)]
        case 2: return [(-16, 110, 16, tint), (338, 150, 12, grey), (320, 330, 18, tint)]
        case 3: return [(-16, 60, 14, tint), (340, 176, 12, grey), (326, 340, 16, tint)]
        default: return []
        }
    }

    var body: some View {
        TimelineView(.animation(paused: reduce)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack(alignment: .topLeading) {
                ForEach(Array(dots.enumerated()), id: \.offset) { j, dot in
                    Circle().fill(dot.color)
                        .frame(width: dot.size, height: dot.size)
                        .offset(x: dot.x + (reduce ? 0 : sin(t * 0.7 + Double(j) * 2.1) * 5),
                                y: dot.y + (reduce ? 0 : sin(t * 0.9 + Double(j) * 1.7) * 9))
                }
            }
            .frame(width: 342, height: 372, alignment: .topLeading)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Draft card shared by the Smart Tracking and bank notification slides

private struct IntroDraftCard: View {
    let sample: IntroSample
    private let soft = Color(light: 0xF7F7F8, dark: 0x2A2A2A)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L(sample.name)).font(.app(20, weight: .semibold)).tracking(-0.3)
                Spacer()
                Text("Draf")
                    .font(.app(12, weight: .semibold)).foregroundStyle(Color.appPrimary)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.appPrimary.opacity(0.12), in: Capsule())
            }
            Spacer(minLength: 0)
            HStack(alignment: .top, spacing: 0) {
                Text(sample.isIncome ? "+" : "−").font(.app(40, weight: .light))
                Text("Rp").font(.app(16)).foregroundStyle(Color.appTextSecondary).padding(.top, 5).padding(.horizontal, 3)
                Text(sample.amount.formattedAsDigits()).font(.app(40, weight: .light)).tracking(-1.4)
            }
            .monospacedDigit()
            .foregroundStyle(sample.isIncome ? Color.appPrimary : Color.appText)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                chip(L(sample.wallet))
                chip(L(sample.category))
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(width: 342, height: 150)
        .background(soft, in: RoundedRectangle(cornerRadius: 20))
        .foregroundStyle(Color.appText)
    }

    private func chip(_ text: String) -> some View {
        Text(text).font(.app(13, weight: .medium))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color.appBackground, in: Capsule())
    }
}

// MARK: - Progress: a row of budget ticks with a swell that follows the page

private struct IntroProgress: View, @MainActor Animatable {
    var p: Double

    var animatableData: Double {
        get { p }
        set { p = newValue }
    }

    var body: some View {
        let count = 30
        let lead = p * Double(count)
        HStack(spacing: 3) {
            ForEach(0..<count, id: \.self) { i in
                let d = Double(i) + 0.5 - lead
                let fill = min(max(0.5 - d, 0), 1)
                let swell = exp(-pow(d / 2.6, 2))
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.appPrimary.opacity(0.16 + 0.84 * fill))
                    .frame(height: 6 + 16 * swell)
            }
        }
        .frame(height: 22)
    }
}

// MARK: - Slide 1: Smart Tracking, four ways in and one draft

private struct IntroSmartScene: View {
    let isActive: Bool
    let reduce: Bool

    private struct Way { let icon: String; let label: String; let sample: Int; let input: String }
    private static let ways = [
        Way(icon: "keyboard", label: "Ketik", sample: 0, input: "kopi 25rb gopay"),
        Way(icon: "mic", label: "Suara", sample: 1, input: "bensin 50rb"),
        Way(icon: "camera.viewfinder", label: "Foto", sample: 3, input: "Struk Alfamart"),
        Way(icon: "square.and.arrow.up", label: "Bagikan", sample: 2, input: "Gaji masuk Rp5.000.000"),
    ]
    private static let samples = IntroSample.all + [
        IntroSample(sentence: "Struk Alfamart", name: "Belanja", isIncome: false, amount: 87_500, wallet: "BCA", category: "Belanja"),
    ]

    @State private var way = 0
    @State private var shown = 0
    @State private var typed = ""
    @State private var listening = false
    @State private var scan = 0.0
    @State private var cardIn = false
    @State private var landed = 0
    @State private var loop: Task<Void, Never>?

    private var sample: IntroSample { Self.samples[shown] }
    private let soft = Color(light: 0xF7F7F8, dark: 0x2A2A2A)

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(Color(light: 0xA1A1A6, dark: 0x787878), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                .frame(width: 342, height: 150)
                .overlay { Text("Draf muncul di sini").font(.app(14)).foregroundStyle(Color.appTextSecondary) }
                .opacity(cardIn ? 0 : 1)
                .animation(.easeOut(duration: 0.2), value: cardIn)
            draftCard
                .opacity(cardIn ? 1 : 0)
                .offset(y: reduce || cardIn ? 0 : 60)
                .scaleEffect(reduce || cardIn ? 1 : 0.9, anchor: .bottom)
                .animation(reduce ? .easeOut(duration: 0.2) : cardIn ? .sp(190, 14) : .sp(420, 34), value: cardIn)
            field.offset(y: 172)
            methods.offset(y: 262)
        }
        .frame(width: 342, height: 372, alignment: .topLeading)
        .sensoryFeedback(.impact(weight: .light), trigger: landed)
        .task(id: isActive) {
            if isActive {
                try? await Task.sleep(for: .milliseconds(550))
                guard !Task.isCancelled else { return }
                start(0)
            } else {
                loop?.cancel()
                withAnimation(.sp(300, 26)) { cardIn = false }
                typed = ""; listening = false; scan = 0; way = 0
            }
        }
    }

    private var draftCard: some View { IntroDraftCard(sample: sample) }

    private var field: some View {
        HStack(spacing: 12) {
            Image(systemName: Self.ways[way].icon)
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.appPrimary)
                .frame(width: 32, height: 32).background(Color.appPrimary.opacity(0.12), in: Circle())
                .contentTransition(.symbolEffect(.replace))
            ZStack(alignment: .leading) {
                if typed.isEmpty && !listening && scan == 0 {
                    Text("Ketik atau ucapkan…").font(.app(17)).foregroundStyle(Color.appTextTertiary)
                }
                if listening { waveform }
                Text(typed).font(.app(17)).foregroundStyle(Color.appText).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(width: 342, height: 56)
        .background(Color.appBackground, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.appBorder, lineWidth: 1))
        .overlay(alignment: .top) {
            if scan > 0 && typed.isEmpty {
                Capsule().fill(Color.appPrimary.opacity(0.7)).frame(height: 2)
                    .padding(.horizontal, 12).offset(y: 6 + scan * 42)
            }
        }
    }

    private var waveform: some View {
        TimelineView(.animation(paused: reduce)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<22, id: \.self) { i in
                    Capsule().fill(Color.appPrimary)
                        .frame(width: 3, height: reduce ? 12 : 6 + 22 * abs(sin(t * 7 + Double(i) * 0.6)))
                }
            }
        }
    }

    private var methods: some View {
        HStack(spacing: 0) {
            ForEach(Self.ways.indices, id: \.self) { i in
                let on = way == i
                Button { start(i) } label: {
                    VStack(spacing: 8) {
                        Image(systemName: Self.ways[i].icon)
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(on ? Color.appBackground : Color.appText)
                            .frame(width: 56, height: 56)
                            .background(on ? Color.appText : Color.appFill, in: Circle())
                        Text(L(Self.ways[i].label)).font(.app(12, weight: .medium))
                            .foregroundStyle(on ? Color.appText : Color.appTextSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PressScaleStyle())
            }
        }
        .frame(width: 342)
        .animation(.easeOut(duration: 0.2), value: way)
    }

    /// Plays one way after another; tapping a way restarts the loop from it.
    private func start(_ first: Int) {
        loop?.cancel()
        loop = Task { @MainActor in
            var i = first
            while !Task.isCancelled {
                await play(i)
                guard !Task.isCancelled else { return }
                try? await Task.sleep(for: .milliseconds(1800))
                i = (i + 1) % Self.ways.count
            }
        }
    }

    private func play(_ i: Int) async {
        withAnimation(.easeOut(duration: 0.2)) { way = i; cardIn = false }
        typed = ""; scan = 0; listening = false
        try? await Task.sleep(for: .milliseconds(reduce ? 150 : 400))
        guard !Task.isCancelled else { return }
        let w = Self.ways[i]
        switch i {
        case 0: await type(w.input, ms: 34...62)
        case 1:
            listening = true
            try? await Task.sleep(for: .milliseconds(reduce ? 200 : 1100))
            listening = false
            await type(w.input, ms: 14...26)
        case 2:
            withAnimation(.easeInOut(duration: reduce ? 0.05 : 0.9)) { scan = 1 }
            try? await Task.sleep(for: .milliseconds(reduce ? 80 : 950))
            typed = w.input; scan = 0
        default:
            try? await Task.sleep(for: .milliseconds(reduce ? 80 : 350))
            typed = w.input
        }
        guard !Task.isCancelled else { return }
        try? await Task.sleep(for: .milliseconds(280))
        shown = w.sample
        withAnimation { cardIn = true }
        try? await Task.sleep(for: .milliseconds(300))
        landed += 1
    }

    private func type(_ text: String, ms: ClosedRange<Int>) async {
        for n in 1...text.count {
            typed = String(text.prefix(n))
            try? await Task.sleep(for: .milliseconds(reduce ? 8 : Int.random(in: ms)))
            if Task.isCancelled { return }
        }
    }
}

// MARK: - Slide 2: wallets fan out, budgets fill

private struct IntroWalletsScene: View {
    let isActive: Bool
    let reduce: Bool

    private struct Wallet { let name: String; let kind: String; let amount: String; let color: Color }
    private let wallets = [
        Wallet(name: "Kartu kredit", kind: "Kredit", amount: "Rp2.400.000", color: Color(hex: "111111")),
        Wallet(name: "Tunai", kind: "Tunai", amount: "Rp350.000", color: Color(hex: "6E6E73")),
        Wallet(name: "GoPay", kind: "E-wallet", amount: "Rp875.000", color: Color(hex: "16875A")),
        Wallet(name: "BCA", kind: "Bank", amount: "Rp4.250.000", color: Color(hex: "143A73")),
    ]
    private struct Row { let name: String; let label: String; let color: Color; let labelColor: Color; let filled: Int }
    private let rows = [
        Row(name: "Makan", label: "Sisa Rp1.250.000", color: .appPrimary, labelColor: .appTextSecondary, filled: 12),
        Row(name: "Belanja", label: "Hampir habis", color: .appWarning, labelColor: .appWarning, filled: 26),
        Row(name: "Hiburan", label: "Lewat Rp120.000", color: .appError, labelColor: .appError, filled: 30),
    ]

    /// 0 hidden below, 1 fanned out, 2 stacked.
    @State private var stages = [0, 0, 0, 0]
    @State private var barsOn = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(wallets.indices, id: \.self) { i in card(i) }
            ForEach(rows.indices, id: \.self) { j in budgetRow(j).offset(y: 244 + CGFloat(j) * 44) }
        }
        .frame(width: 342, height: 372, alignment: .topLeading)
        .task(id: isActive) {
            if isActive {
                if reduce {
                    stages = [2, 2, 2, 2]; barsOn = true
                    return
                }
                try? await Task.sleep(for: .milliseconds(200))
                for i in wallets.indices {
                    guard !Task.isCancelled else { return }
                    withAnimation(.sp(150, 15)) { stages[i] = 1 }
                    try? await Task.sleep(for: .milliseconds(45))
                }
                try? await Task.sleep(for: .milliseconds(800))
                for i in wallets.indices {
                    guard !Task.isCancelled else { return }
                    withAnimation(.sp(150, 15)) { stages[i] = 2 }
                    try? await Task.sleep(for: .milliseconds(45))
                }
                try? await Task.sleep(for: .milliseconds(250))
                barsOn = true
            } else {
                withAnimation(reduce ? .easeOut(duration: 0.15) : .sp(300, 26)) { stages = [0, 0, 0, 0] }
                barsOn = false
            }
        }
    }

    private func pose(_ i: Int, _ stage: Int) -> (x: CGFloat, y: CGFloat, angle: Double, scale: CGFloat, opacity: Double) {
        let o = Double(i) - 1.5
        switch stage {
        case 1: return (CGFloat(o * 42), 56, o * 11, 1, 1)
        case 2: return (0, CGFloat(i) * 30, 0, 0.85 + 0.05 * CGFloat(i), 1)
        default: return (0, 110, 0, 0.9, 0)
        }
    }

    private func card(_ i: Int) -> some View {
        let w = wallets[i], p = pose(i, stages[i])
        return VStack(alignment: .leading) {
            HStack {
                Text(L(w.name)).font(.app(15, weight: .semibold))
                Spacer()
                Text(L(w.kind)).font(.app(12, weight: .medium))
            }
            Spacer(minLength: 0)
            Text(w.amount).font(.app(26, weight: .light)).tracking(-0.6)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18).padding(.vertical, 12)
        .frame(width: 280, height: 132)
        .background(w.color, in: RoundedRectangle(cornerRadius: 20))
        .rotationEffect(.degrees(p.angle), anchor: UnitPoint(x: 0.5, y: 1.3))
        .scaleEffect(p.scale)
        .opacity(p.opacity)
        .offset(x: 31 + p.x, y: p.y)
    }

    private func budgetRow(_ j: Int) -> some View {
        let r = rows[j]
        return VStack(spacing: 6) {
            HStack {
                Text(L(r.name)).font(.app(15, weight: .medium))
                Spacer()
                Text(L(r.label)).font(.app(13, weight: j == 0 ? .regular : .medium)).foregroundStyle(r.labelColor)
            }
            SegmentTrack(count: 30, filled: barsOn ? r.filled : 0, color: r.color, track: Color(light: 0xE5E5EA, dark: 0x404040),
                         delay: reduce ? 0 : Double(j) * 0.14, step: reduce ? 0 : 0.016)
                .frame(height: 8)
        }
        .foregroundStyle(Color.appText)
        .frame(width: 342)
    }
}

// MARK: - Slide 3: a Workspace two people fill together

private struct IntroWorkspaceScene: View {
    let isActive: Bool
    let reduce: Bool

    private struct Item { let name: String; let who: Int; let amount: Double }
    private static let people: [(name: String, initial: String, color: Color)] = [
        ("Dewi", "D", Color(hex: "16875A")), ("Rizky", "R", Color(hex: "143A73")),
    ]
    private let items = [
        Item(name: "Belanja bulanan", who: 0, amount: 320_000),
        Item(name: "Listrik dan air", who: 1, amount: 450_000),
        Item(name: "Makan malam", who: 0, amount: 85_000),
        Item(name: "Bensin", who: 1, amount: 150_000),
    ]
    @State private var shown = 0
    @State private var typing: Int?
    @State private var headerOn = false
    @State private var total = 0.0
    @State private var landed = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            header.offset(y: 6)
            totalBlock.offset(y: 84)
            ForEach(items.indices, id: \.self) { i in
                slot(i).offset(y: 152 + CGFloat(i) * 54)
            }
        }
        .frame(width: 342, height: 372, alignment: .topLeading)
        .sensoryFeedback(.impact(weight: .light), trigger: landed)
        .task(id: isActive) {
            if isActive {
                if reduce { headerOn = true; shown = items.count; total = items.reduce(0) { $0 + $1.amount }; return }
                try? await Task.sleep(for: .milliseconds(250))
                withAnimation(.sp(150, 15)) { headerOn = true }
                var sum = 0.0
                for (i, item) in items.enumerated() {
                    try? await Task.sleep(for: .milliseconds(420))
                    guard !Task.isCancelled else { return }
                    withAnimation(.sp(200, 18)) { typing = i }
                    try? await Task.sleep(for: .milliseconds(950))
                    guard !Task.isCancelled else { return }
                    sum += item.amount
                    withAnimation(.sp(170, 16)) { typing = nil; shown = i + 1 }
                    withAnimation(.easeOut(duration: 0.7)) { total = sum }
                    landed += 1
                }
            } else {
                withAnimation(reduce ? .easeOut(duration: 0.15) : .sp(300, 26)) { headerOn = false; shown = 0; typing = nil; total = 0 }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "house.fill").font(.system(size: 22)).foregroundStyle(.white)
                .frame(width: 52, height: 52).background(Color.appPrimary, in: Circle())
            VStack(alignment: .leading, spacing: 5) {
                Text("Rumah").font(.app(22, weight: .bold)).tracking(-0.3)
                HStack(spacing: -4) {
                    ForEach(Self.people.indices, id: \.self) { i in
                        avatar(i, size: 26)
                            .scaleEffect(typing.map { items[$0].who == i } == true ? 1.2 : 1)
                    }
                    Text("2 anggota").font(.app(13)).foregroundStyle(Color.appTextSecondary).padding(.leading, 14)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.appText)
        .frame(width: 342, alignment: .leading)
        .opacity(headerOn ? 1 : 0)
        .offset(y: headerOn ? 0 : 18)
    }

    private var totalBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Pengeluaran bersama").font(.app(13)).foregroundStyle(Color.appTextSecondary)
            CountingText(value: total) { $0.formattedAsCurrency() }
                .font(.app(32, weight: .light)).tracking(-1).monospacedDigit()
                .foregroundStyle(Color.appText)
        }
        .frame(width: 342, alignment: .leading)
        .opacity(headerOn ? 1 : 0)
    }

    private func avatar(_ i: Int, size: CGFloat) -> some View {
        Text(Self.people[i].initial).font(.app(size * 0.5, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size).background(Self.people[i].color, in: Circle())
            .overlay(Circle().stroke(Color.appBackground, lineWidth: 2))
    }

    @ViewBuilder private func slot(_ i: Int) -> some View {
        let item = items[i]
        let edge: Edge = item.who == 0 ? .leading : .trailing
        ZStack {
            if i < shown {
                row(item)
                    .transition(.asymmetric(insertion: .move(edge: edge).combined(with: .opacity), removal: .opacity))
            } else if typing == i {
                bubble(item.who)
                    .transition(.scale(scale: 0.6, anchor: item.who == 0 ? .leading : .trailing).combined(with: .opacity))
            }
        }
        .frame(width: 342, height: 54, alignment: .leading)
    }

    private func row(_ item: Item) -> some View {
        HStack(spacing: 12) {
            avatar(item.who, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(L(item.name)).font(.app(16)).foregroundStyle(Color.appText)
                Text(L("dicatat %@", Self.people[item.who].name)).font(.app(13)).foregroundStyle(Color.appTextSecondary)
            }
            Spacer(minLength: 0)
            Text("−" + item.amount.formattedAsCurrency()).font(.app(16)).monospacedDigit().foregroundStyle(Color.appText)
        }
        .frame(width: 342, height: 54)
    }

    private func bubble(_ who: Int) -> some View {
        HStack(spacing: 10) {
            avatar(who, size: 32)
            TimelineView(.animation(paused: reduce)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { d in
                        Circle().fill(Color.appTextSecondary).frame(width: 7, height: 7)
                            .offset(y: reduce ? 0 : -4 * max(0, sin(t * 7 - Double(d) * 0.9)))
                    }
                }
                .padding(.horizontal, 14).frame(height: 32)
                .background(Color.appFill, in: Capsule())
            }
        }
    }
}

// MARK: - Slide 4: a bank notification becomes a draft

private struct IntroBankScene: View {
    let isActive: Bool
    let reduce: Bool

    private struct Bank { let icon: String; let app: String; let text: String; let amount: String; let draft: IntroSample }
    private static let banks = [
        Bank(icon: "bca", app: "BCA", text: "Transaksi debit %@ di KOPI KENANGAN", amount: "Rp25.000",
             draft: IntroSample(sentence: "", name: "Kopi", isIncome: false, amount: 25_000, wallet: "BCA", category: "Makan & minum")),
        Bank(icon: "gopay", app: "GoPay", text: "Kamu membayar %@ ke Gojek", amount: "Rp18.000",
             draft: IntroSample(sentence: "", name: "Gojek", isIncome: false, amount: 18_000, wallet: "GoPay", category: "Transportasi")),
        Bank(icon: "bca", app: "BCA", text: "Dana masuk %@ dari PT MAJU JAYA", amount: "Rp5.000.000",
             draft: IntroSample(sentence: "", name: "Gaji", isIncome: true, amount: 5_000_000, wallet: "BCA", category: "Pemasukan")),
    ]

    @State private var index = 0
    @State private var bannerIn = false
    @State private var marked = false
    @State private var flow = false
    @State private var cardIn = false
    @State private var landed = 0

    private var bank: Bank { Self.banks[index] }

    var body: some View {
        ZStack(alignment: .topLeading) {
            banner
                .opacity(bannerIn ? 1 : 0)
                .offset(y: reduce || bannerIn ? 0 : -70)
                .scaleEffect(reduce || bannerIn ? 1 : 0.94, anchor: .top)
                .animation(reduce ? .easeOut(duration: 0.2) : bannerIn ? .sp(170, 15) : .sp(400, 34), value: bannerIn)
            connector.offset(x: 342 / 2 - 18, y: 108)
            IntroDraftCard(sample: bank.draft)
                .opacity(cardIn ? 1 : 0)
                .offset(y: reduce || cardIn ? 0 : 50)
                .scaleEffect(reduce || cardIn ? 1 : 0.92, anchor: .top)
                .animation(reduce ? .easeOut(duration: 0.2) : cardIn ? .sp(190, 14) : .sp(420, 34), value: cardIn)
                .offset(y: 170)
        }
        .frame(width: 342, height: 372, alignment: .topLeading)
        .sensoryFeedback(.impact(weight: .light), trigger: landed)
        .task(id: isActive) {
            if isActive {
                if reduce { bannerIn = true; marked = true; flow = true; cardIn = true; return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(450))
                    bannerIn = true; landed += 1
                    try? await Task.sleep(for: .milliseconds(900))
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeOut(duration: 0.3)) { marked = true }
                    try? await Task.sleep(for: .milliseconds(500))
                    guard !Task.isCancelled else { return }
                    withAnimation(.sp(180, 14)) { flow = true }
                    try? await Task.sleep(for: .milliseconds(260))
                    cardIn = true; landed += 1
                    try? await Task.sleep(for: .milliseconds(2600))
                    guard !Task.isCancelled else { return }
                    cardIn = false; bannerIn = false
                    withAnimation(.easeOut(duration: 0.25)) { marked = false; flow = false }
                    try? await Task.sleep(for: .milliseconds(500))
                    index = (index + 1) % Self.banks.count
                }
            } else {
                bannerIn = false; cardIn = false; marked = false; flow = false; index = 0
            }
        }
    }

    private var banner: some View {
        HStack(alignment: .top, spacing: 12) {
            WalletIconView(icon: WalletIcon.resolve(bank.icon), size: 38)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(bank.app).font(.app(15, weight: .semibold))
                    Spacer(minLength: 6)
                    Text("sekarang").font(.app(12)).foregroundStyle(Color.appTextSecondary)
                }
                messageText
                    .font(.app(14)).foregroundStyle(Color.appText).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Color.appText)
        .padding(14)
        .frame(width: 342, alignment: .topLeading)
        .background(Color.appFill, in: RoundedRectangle(cornerRadius: 22))
    }

    private var messageText: Text {
        let parts = bank.text.components(separatedBy: "%@")
        let amount = Text(bank.amount).fontWeight(.semibold).foregroundColor(marked ? .appPrimary : .appText)
        return Text(parts[0]) + amount + Text(parts.count > 1 ? parts[1] : "")
    }

    private var connector: some View {
        Image(systemName: "arrow.down")
            .font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background(Color.appPrimary, in: Circle())
            .scaleEffect(flow ? 1 : 0.01)
            .offset(y: reduce || flow ? 0 : -16)
            .opacity(flow ? 1 : 0)
    }
}

// MARK: - Slide 5: this period against the average

private struct IntroInsightScene: View {
    let isActive: Bool
    let reduce: Bool

    /// Spending of three earlier periods and this one, in millions of rupiah.
    private let values: [Double] = [3.1, 3.4, 3.0, 4.2]
    private let average = 3.17
    private let chartHeight: CGFloat = 170
    @State private var grown = false
    @State private var amount = 0.0
    @State private var noteIn = false
    @State private var landed = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Pengeluaran").font(.app(13)).foregroundStyle(Color.appTextSecondary)
                CountingText(value: amount) { $0.formattedAsCurrency() }
                    .font(.app(30, weight: .light)).tracking(-0.8).monospacedDigit()
                    .foregroundStyle(Color.appText)
            }
            .frame(width: 342, alignment: .leading)
            chart.offset(y: 64)
            note.offset(y: 262)
        }
        .frame(width: 342, height: 372, alignment: .topLeading)
        .sensoryFeedback(.impact(weight: .light), trigger: landed)
        .task(id: isActive) {
            if isActive {
                if reduce { grown = true; amount = 4_200_000; noteIn = true; return }
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(.easeOut(duration: 0.9)) { amount = 4_200_000 }
                withAnimation(.sp(150, 15)) { grown = true }
                try? await Task.sleep(for: .milliseconds(1100))
                guard !Task.isCancelled else { return }
                withAnimation(.sp(170, 15)) { noteIn = true }
                landed += 1
            } else {
                withAnimation(reduce ? .easeOut(duration: 0.15) : .sp(300, 26)) { grown = false; noteIn = false; amount = 0 }
            }
        }
    }

    private var chart: some View {
        let maxValue = 4.6
        return ZStack(alignment: .bottomLeading) {
            HStack(alignment: .bottom, spacing: 16) {
                ForEach(values.indices, id: \.self) { i in
                    let last = i == values.count - 1
                    RoundedRectangle(cornerRadius: 8)
                        .fill(last ? Color.appText : Color(light: 0xE5E5EA, dark: 0x404040))
                        .frame(height: grown ? chartHeight * values[i] / maxValue : 6)
                        .frame(width: 58)
                        .animation(reduce ? nil : .sp(120, 14).delay(Double(i) * 0.09), value: grown)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: 342, height: chartHeight, alignment: .bottom)
            Rectangle().fill(Color.clear).frame(width: 342, height: 1)
                .overlay(DashedLine().stroke(Color.appPrimary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                .offset(y: -chartHeight * average / maxValue)
                .opacity(grown ? 1 : 0)
                .animation(.easeOut(duration: 0.4).delay(0.5), value: grown)
            Text("Rata-rata 3 periode").font(.app(12, weight: .medium)).foregroundStyle(Color.appPrimary)
                .padding(.horizontal, 8).padding(.vertical, 3).background(Color.appBackground, in: Capsule())
                .offset(x: 8, y: -chartHeight * average / maxValue - 14)
                .opacity(grown ? 1 : 0)
                .animation(.easeOut(duration: 0.4).delay(0.6), value: grown)
        }
        .frame(width: 342, height: chartHeight + 8, alignment: .bottomLeading)
    }

    private var note: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.appBackground)
                .frame(width: 36, height: 36).background(Color.appWarning, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(L("%@ melonjak", L("Makan & minum"))).font(.app(16, weight: .semibold))
                Text(L("%@ naik %lld%% dari rata-rata 3 periode.", L("Makan & minum"), 18))
                    .font(.app(14)).foregroundStyle(Color.appTextSecondary)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.appText)
        .padding(16)
        .frame(width: 342, alignment: .leading)
        .background(Color.appWarning.opacity(0.09), in: RoundedRectangle(cornerRadius: 24))
        .opacity(noteIn ? 1 : 0)
        .offset(y: reduce || noteIn ? 0 : 24)
        .scaleEffect(reduce || noteIn ? 1 : 0.96, anchor: .top)
    }
}

#Preview {
    OnboardingView {}
}
