import SwiftUI

// Step 3 of setup (Gajian) and the sheet for a friend's code. Steps 1 and 2 are SetupWalletScene, 4 is PlusPaywallView.

/// Title and subtitle of a step, rising in one after the other.
struct SetupHeading: View {
    let title: String
    var subtitle: String?
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.app(30, weight: .bold))
                .tracking(0.2)
                .foregroundStyle(Color.appText)
                .rise(shown, y: 16, delay: 0, fade: 0.4, move: 0.5)
            if let subtitle {
                Text(subtitle)
                    .font(.app(16))
                    .lineSpacing(2.6)
                    .foregroundStyle(Color.appTextSecondary)
                    .rise(shown, y: 16, delay: 0.06, fade: 0.4, move: 0.5)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .onAppear { shown = true }
    }
}

// MARK: - Kode ajak

/// "Kode ajak dari teman": six letters over a stitched line. The sixth one sends the code; once it is accepted the sheet
/// closes by itself, a refused one clears and says why.
struct SetupCodeSheet: View {
    @Binding var isAccepted: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var problem: String?
    /// The code that was sent; the letters stay as they are until the answer.
    @State private var sent: String?
    @State private var shakes = 0
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Kode ajak dari teman").font(.app(22, weight: .bold)).tracking(-0.3).foregroundStyle(Color.appText)
            letters.padding(.top, 12)
            Group {
                if isAccepted {
                    Text("Kode diterima. Kamu dan temanmu dapat bonus setelah transaksi pertama.").foregroundStyle(Color.appPrimaryText)
                } else if let problem {
                    Text(problem).foregroundStyle(Color.appError)
                } else {
                    Text("Ketik 6 karakter dari temanmu").foregroundStyle(Color.appTextSecondary)
                }
            }
            .font(.app(15))
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: 40, alignment: .top)
            .padding(.top, 14).padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24).padding(.top, 24)
        .animation(.settle(0.3), value: problem)
        .animation(.settle(0.3), value: isAccepted)
        .filterSheet(isSnug: true, staysSmall: true)
        .task { isFocused = true }
    }

    private var letters: some View {
        HStack(spacing: 10) {
            ForEach(0..<6, id: \.self) { index in
                let letter = index < code.count ? code.uppercased().map(String.init)[index] : " "
                VStack(spacing: 4) {
                    Text(verbatim: letter).font(.app(34, weight: .light)).foregroundStyle(Color.appText)
                        .frame(maxWidth: .infinity).frame(height: 52)
                    DashedLine().stroke(index <= code.count ? Color.appPrimary : .appBorder, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 4]))
                        .frame(height: 2)
                }
            }
        }
        .opacity(sent != nil && !isAccepted ? 0.5 : 1)
        .modifier(ShakeEffect(shakes: CGFloat(shakes)))
        .accessibilityHidden(true)
        .overlay {
            // the system keyboard types into this field; the letters above only show what it holds
            TextField("", text: $code)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .focused($isFocused)
                .foregroundStyle(.clear).tint(.clear)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .accessibilityLabel("Kode ajak")
                .onChange(of: code) { _, value in edit(value) }
        }
    }

    private func edit(_ value: String) {
        if let sent { code = sent; return }
        // capitals are only shown and sent: rewriting the field at every letter loses the next one of a fast typist
        let clean = String(value.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(6))
        if clean != value { code = clean; return }
        if !clean.isEmpty { problem = nil }
        if clean.count == 6 { redeem(clean) }
    }

    private func redeem(_ code: String) {
        sent = code
        Task {
            do {
                try await SupabaseSDK.redeemReferralCode(code.uppercased())
                Analytics.track(.referralCodeApplied, ["ok": true])
                await accept()
            } catch {
                // this account already holds a code (used before the app was closed): nothing left to enter
                if "\(error)".contains("referral_already_used") { await accept(); return }
                Analytics.track(.referralCodeApplied, ["ok": false])
                problem = ReferralFailure.message(for: error)
                sent = nil
                self.code = ""
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                if !UIAccessibility.isReduceMotionEnabled { withAnimation(.settle(0.5)) { shakes += 1 } }
                AccessibilityNotification.Announcement(problem ?? "").post()
            }
        }
    }

    private func accept() async {
        isAccepted = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        AccessibilityNotification.Announcement(L("Kode diterima. Kamu dan temanmu dapat bonus setelah transaksi pertama.")).post()
        try? await Task.sleep(for: .milliseconds(1400))
        dismiss()
    }
}

/// A short sideways shake, driven by a counter that goes up each time it should play.
struct ShakeEffect: GeometryEffect {
    var shakes: CGFloat
    var animatableData: CGFloat {
        get { shakes }
        set { shakes = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 8 * sin(shakes * .pi * 4) * (1 - shakes.truncatingRemainder(dividingBy: 1)), y: 0))
    }
}

// MARK: - 3 · Gajian

/// "Kapan kamu gajian?": the day grid that exists elsewhere, with the period it gives and what is safe to spend in it.
struct SetupPaydayStep: View {
    @Binding var payday: Int?
    /// The balances typed in the step before.
    let total: Double
    /// iPhone SE: tighter, so everything fits without scrolling.
    let isShort: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SetupHeading(title: L("Kapan kamu gajian?"), subtitle: L("Budget dan ringkasanmu dimulai saat gaji masuk."))
                    .padding(.top, isShort ? 8 : 20)
                    .padding(.bottom, isShort ? 10 : 18)
                PaydayDayPicker(selection: $payday, rowHeight: isShort ? 36 : 44)
                SetupPeriodCard(day: payday ?? 1, total: total, isShort: isShort)
                    .opacity(payday == nil ? 0.5 : 1)
                    .animation(.easeInOut(duration: 0.26), value: payday == nil)
                    .padding(.top, isShort ? 8 : 14)
            }
            .padding(.bottom, isShort ? 0 : 28)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// The running period for a payday: its dates, the days left, and what is safe to spend per day once there is a balance.
struct SetupPeriodCard: View {
    let day: Int
    var total = 0.0
    var isShort = false
    var now = Date()

    /// Days of the period, the day it is today (counted from 1) and how many are left to the next payday.
    struct Numbers: Equatable {
        let total: Int
        let elapsed: Int
        let left: Int
    }

    static func numbers(day: Int, now: Date, calendar: Calendar = .current) -> Numbers {
        let period = PaydayCycle(day: day).period(containing: now, calendar: calendar)
        let total = max(calendar.dateComponents([.day], from: period.start, to: period.end).day ?? 30, 1)
        let elapsed = min(max((calendar.dateComponents([.day], from: period.start, to: calendar.startOfDay(for: now)).day ?? 0) + 1, 1), total)
        return Numbers(total: total, elapsed: elapsed, left: total - elapsed + 1)
    }

    var body: some View {
        let cycle = PaydayCycle(day: day)
        let left = Self.numbers(day: day, now: now).left
        let next = PaydayCycle.dayMonth.string(from: cycle.period(containing: now).end)
        VStack(alignment: .leading, spacing: 0) {
            Text("Periode sekarang").font(.app(13)).foregroundStyle(Color.appTextSecondary)
            Text(cycle.rangeLabel(for: now)).font(.app(24, weight: .light)).tracking(-0.3).padding(.top, 2)
                .contentTransition(.numericText())
            Text(L("%lld hari lagi", left) + " " + (day == 1 ? L("sampai periode berikutnya") : L("sampai gajian %@", next)))
                .font(.app(14)).foregroundStyle(Color.appTextSecondary).padding(.top, 4)
            if let perDay = SafeOutlook(safeToSpend: total, daysLeft: left, usualPerDay: 0).perDay {
                Rectangle().fill(Color.appDivider).frame(height: 1).padding(.vertical, isShort ? 9 : 14)
                HStack(alignment: .firstTextBaseline) {
                    Text("Aman dipakai per hari").font(.app(15))
                    Spacer(minLength: 8)
                    Text(perDay.formattedAsCurrency()).font(.app(17, weight: .semibold)).contentTransition(.numericText())
                }
                .foregroundStyle(Color.appText)
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 20).padding(.vertical, isShort ? 12 : 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appFill, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
        .padding(.horizontal, 24)
        .animation(.settle(0.3), value: day)
    }
}
