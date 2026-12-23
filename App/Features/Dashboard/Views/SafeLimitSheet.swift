import SwiftUI

/// Behind "Cukup sampai …" on Beranda: what is safe to spend per day, and why the money lasts or not.
struct SafeLimitSheet: View {
    @ObservedObject var viewModel: DashboardViewModel
    let isVisible: Bool
    let onHealth: () -> Void

    private enum Case { case short, nothingLeft, noHabit, lasts, runsOut }

    private var state: Case {
        let outlook = viewModel.outlook
        if outlook.shortfall > 0 { return .short }
        if outlook.perDay == nil { return .nothingLeft }
        if outlook.usualPerDay <= 0 { return .noHabit }
        return outlook.isEnough ? .lasts : .runsOut
    }

    var body: some View {
        let state = state
        let outlook = viewModel.outlook
        let health = viewModel.health
        VStack(alignment: .leading, spacing: 0) {
            Text(state == .short ? Lx("Kurang", en: "Short by") : L("Batas aman per hari"))
                .font(.app(15)).foregroundStyle(Color.appTextSecondary)
                .padding(.top, 30)
            HStack(spacing: 12) {
                HeroAmount(value: state == .short ? outlook.shortfall : outlook.perDay ?? 0, size: .fitted,
                           color: state == .short ? .appError : .appText, isVisible: isVisible, weight: .ultraLight)
                Spacer(minLength: 0)
                PocketFace(level: health.isAvailable ? health.level : nil, size: 60, wakesEveryTime: true)
            }
            .frame(minHeight: 70)
            .accessibilityElement(children: .combine)

            switch state {
            case .lasts, .runsOut:
                let course = viewModel.balanceCourse
                sentence(state, course)
                BalanceCourseChart(course: course, isVisible: isVisible).padding(.top, 16)
                billsSentence.padding(.top, 8)
            case .short, .nothingLeft, .noHabit:
                sentence(state, nil)
                breakdown(state).padding(.top, 18)
            }

            Rectangle().fill(Color.appDivider).frame(height: 1).padding(.top, 14)
            healthRow
        }
        .monospacedDigit()
        .padding(.horizontal, 24)
        .filterSheet(isSnug: true)
    }

    // MARK: Words

    /// Amounts and dates never break in the middle.
    private func whole(_ text: String) -> String { text.replacingOccurrences(of: " ", with: "\u{00A0}") }
    private var lastDay: String { whole(PaydayCycle.current.lastDayLabel()) }
    private var hasBills: Bool { viewModel.cardDueTotal + viewModel.upcomingBillsTotal > 0 }

    private func sentence(_ state: Case, _ course: BalanceCourse?) -> some View {
        let usual = whole(viewModel.outlook.usualPerDay.abbreviatedRupiah())
        let days = viewModel.daysLeftInPeriod
        let text: Text = switch state {
        case .lasts where isVisible:
            .filling(L("Kalau belanja seperti biasa, %1$@ sehari, uangmu %2$@ di %3$@."), (usual, false),
                     (L("masih sisa %@", whole((course?.left ?? 0).abbreviatedRupiah())), true), (lastDay, false), strong: .appPrimaryText)
        case .lasts:
            .filling(L("Kalau belanja seperti biasa, uangmu %1$@ sampai %2$@."), (L("masih cukup"), true), (lastDay, false), strong: .appPrimaryText)
        case .runsOut:
            runsOut(usual, on: course?.runsOutOn.map { whole(TransactionDates.dayMonth.string(from: $0)) } ?? lastDay)
        case .noHabit:
            Text(verbatim: days == 1 ? Lx("Kalau dibagi rata untuk 1 hari sampai \(lastDay).", en: "Split evenly over 1 day until \(lastDay).")
                 : L("Kalau dibagi rata untuk %1$lld hari sampai %2$@.", days, lastDay))
        case .nothingLeft:
            Text(L("Saldo pas untuk tagihannya, tidak ada sisa."))
        case .short:
            .filling(L("Saldo %1$@ untuk tagihannya."), (L("belum cukup"), true), strong: .appError)
        }
        return text.sheetSentence().padding(.top, 8)
    }

    private func runsOut(_ usual: String, on day: String) -> Text {
        let end = L("habis sekitar %@", day)
        return isVisible
            ? .filling(L("Kalau belanja seperti biasa, %1$@ sehari, uangmu %2$@."), (usual, false), (end, true), strong: .appWarning)
            : .filling(L("Kalau belanja seperti biasa, uangmu %1$@."), (end, true), strong: .appWarning)
    }

    private var billsSentence: some View {
        let bills = viewModel.cardDueTotal + viewModel.upcomingBillsTotal
        let text: Text = hasBills
            ? .filling(L("Tagihan %1$@ sudah dihitung."), ("Rp" + (isVisible ? whole(bills.abbreviatedRupiah()) : hiddenAmount), true))
            : Text(verbatim: L("Tidak ada tagihan sampai %@", lastDay) + ".")
        return text.sheetSentence()
    }

    // MARK: Without a chart

    private func breakdown(_ state: Case) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            row(viewModel.hasInvestments ? L("Saldo kas") : L("Total saldo"), viewModel.balance)
            if viewModel.cardDueTotal > 0 { row(L("Tagihan kartu kredit"), -viewModel.cardDueTotal) }
            if viewModel.upcomingBillsTotal > 0 { row(Lx("Langganan", en: "Subscriptions"), -viewModel.upcomingBillsTotal) }
            if !hasBills {
                Text(L("Tidak ada tagihan sampai %@", lastDay))
                    .font(.app(15)).foregroundStyle(Color.appTextSecondary).frame(minHeight: 38)
            } else if state == .noHabit {
                DashedLine().stroke(Color.appStitch, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 4]))
                    .frame(height: 2).padding(.vertical, 8).accessibilityHidden(true)
                HStack {
                    Text(L("Aman dipakai")).fontWeight(.semibold)
                        + Text(verbatim: " " + L("untuk %lld hari", viewModel.daysLeftInPeriod)).foregroundStyle(Color.appTextSecondary)
                    Spacer(minLength: 12)
                    Text(money(viewModel.safeToSpend)).font(.app(16, weight: .semibold))
                }
                .font(.app(15)).foregroundStyle(Color.appText).frame(minHeight: 38)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func money(_ amount: Double) -> String {
        (amount < 0 ? "−Rp" : "Rp") + (isVisible ? abs(amount).formattedAsDigits() : hiddenAmount)
    }

    private func row(_ label: String, _ amount: Double) -> some View {
        HStack {
            Text(label).font(.app(15)).foregroundStyle(Color.appTextSecondary)
            Spacer(minLength: 12)
            Text(money(amount)).font(.app(16, weight: .medium)).foregroundStyle(Color.appText)
        }
        .frame(minHeight: 38)
        .accessibilityElement(children: .combine)
    }

    // MARK: Health

    /// The only place on Beranda that shows the score itself.
    private var healthRow: some View {
        let health = viewModel.health
        return Button(action: onHealth) {
            HStack(spacing: 8) {
                Text(L("Kesehatan finansial")).font(.app(15, weight: .medium)).foregroundStyle(Color.appText)
                Spacer(minLength: 0)
                Text(health.isAvailable ? L("%lld dari 100", health.score) : L("Belum ada skor"))
                    .font(.app(15))
                    .foregroundStyle(health.isAvailable ? health.level.color : Color.appTextSecondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.appTextTertiary)
            }
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

private extension Text {
    func sheetSentence() -> some View {
        font(.app(15)).foregroundStyle(Color.appTextSecondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }
}
