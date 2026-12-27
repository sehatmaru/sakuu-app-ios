import SwiftUI

/// Kesehatan finansial, read from top to bottom: the condition, the one thing to do, what lowers the score, what is fine.
struct HealthDetailView: View {
    let health: FinancialHealth
    /// False while balances are hidden on Beranda: the sentences then leave the amounts out.
    let showsMoney: Bool
    @State private var isShown = UIAccessibility.isReduceMotionEnabled

    private struct Row {
        enum Mark { case lowers(Color), good, notRated }
        let mark: Mark
        let title: String
        var detail: String?
        var points = 0
    }

    private var groups: [(title: String, rows: [Row])] {
        guard health.isAvailable else {
            return [(L("Yang akan dinilai"), [
                Row(mark: .notRated, title: L("Belanja harian"), detail: L("Dibanding uang yang aman dipakai.")),
                Row(mark: .notRated, title: L("Arus kas"), detail: L("Berapa pemasukan yang tersisa.")),
                Row(mark: .notRated, title: L("Dana darurat"), detail: L("Berapa bulan saldomu cukup.")),
                Row(mark: .notRated, title: L("Budget"), detail: L("Masih sesuai jadwal atau tidak."))
            ])]
        }
        let lowering = health.drops.map { drop in
            Row(mark: .lowers(drop.factor.ratio < 0.6 ? .appError : .appWarning), title: drop.factor.reason.title,
                detail: drop.factor.reason.detail(showsMoney: showsMoney), points: drop.points)
        }
        let good = health.factors.filter { !$0.isPending && $0.missing == 0 }.map { Row(mark: .good, title: $0.reason.title) }
        let waiting = health.factors.filter(\.isPending)
            .map { Row(mark: .notRated, title: $0.reason.title, detail: $0.reason.detail(showsMoney: showsMoney)) }
        return [(L("Yang menurunkan skormu"), lowering), (L("Yang sudah bagus"), good), (L("Belum bisa dinilai"), waiting)]
            .filter { !$0.1.isEmpty }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero
                sentence.padding(.top, 14)
                let groups = groups
                ForEach(groups.indices, id: \.self) { g in
                    let before = groups[..<g].reduce(0) { $0 + $1.rows.count }
                    Text(groups[g].title)
                        .font(.app(15, weight: .medium))
                        .foregroundStyle(Color.appTextSecondary)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 34)
                        .padding(.bottom, 4)
                    ForEach(groups[g].rows.indices, id: \.self) { r in
                        row(groups[g].rows[r]).rise(isShown, y: 14, delay: 0.3 + 0.035 * Double(before + r), fade: 0.46, move: 0.46)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 60)
        }
        .background(Color.appBackground)
        .navigationTitle(L("Kesehatan finansial"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task {
            // after the first layout, or the layout itself would be animated too
            try? await Task.sleep(for: .milliseconds(60))
            isShown = true
        }
    }

    // MARK: Score

    private var label: String { health.isAvailable ? health.label : L("Belum ada skor") }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.app(19, weight: .semibold))
                .foregroundStyle(health.isAvailable ? health.level.color : Color.appTextSecondary)
            HStack(spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    if health.isAvailable {
                        let value = isShown ? Double(health.score) : 0
                        CountingText(value: value) { String(Int($0.rounded())) }
                            .animation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.65), value: value)
                            .font(.app(88, weight: .ultraLight))
                            .tracking(-4)
                            .monospacedDigit()
                            .foregroundStyle(Color.appText)
                        Text(L("dari 100")).font(.app(17)).foregroundStyle(Color.appTextSecondary)
                    } else {
                        Text(verbatim: "–").font(.app(88, weight: .ultraLight)).foregroundStyle(Color.appTextTertiary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                PocketFace(level: health.isAvailable ? health.level : nil, size: 84, wakesEveryTime: true)
            }
            .frame(height: 88)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(health.isAvailable
            ? [L("Kesehatan finansial"), L("%lld dari 100", health.score), label].joined(separator: ", ")
            : [L("Kesehatan finansial"), label].joined(separator: ", "))
    }

    private var sentence: some View {
        let step = health.isAvailable ? health.nextStep(until: PaydayCycle.current.lastDayLabel())
            : (lead: L("Catat transaksi pertamamu."), rest: " " + L("Skornya langsung muncul."))
        return (Text(verbatim: Self.whole(step.lead)).fontWeight(.semibold).foregroundStyle(Color.appText)
                + Text(verbatim: Self.whole(step.rest)).foregroundStyle(Color.appTextSecondary))
            .font(.app(19))
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A number stays on the line of its unit: "Rp1,1 jt", "6 bulan", "24 Jan".
    private static func whole(_ text: String) -> String {
        text.replacingOccurrences(of: #"(\d) (?=\p{L})"#, with: "$1\u{00A0}", options: .regularExpression)
    }

    // MARK: Rows

    private func row(_ row: Row) -> some View {
        HStack(alignment: .top, spacing: 14) {
            mark(row.mark)
            VStack(alignment: .leading, spacing: 1) {
                Text(Self.whole(row.title)).font(.app(18, weight: .semibold)).foregroundStyle(Color.appText)
                    .frame(minHeight: 26)
                if let detail = row.detail {
                    Text(Self.whole(detail)).font(.app(16)).foregroundStyle(Color.appTextSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if row.points > 0, case .lowers(let color) = row.mark {
                Text(verbatim: "−\(row.points)").font(.app(18, weight: .semibold)).monospacedDigit().foregroundStyle(color)
                    .frame(minHeight: 26)
            }
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([row.points > 0 ? L("%1$@, mengurangi %2$lld poin", row.title, row.points) : row.title, row.detail]
            .compactMap { $0 }.joined(separator: ". "))
    }

    @ViewBuilder
    private func mark(_ mark: Row.Mark) -> some View {
        switch mark {
        case .lowers(let color): filled("arrow.down", color)
        case .good: filled("checkmark", .appPrimary)
        case .notRated:
            Circle().inset(by: 1).stroke(Color.appBorder, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [3.5, 3.9]))
                .frame(width: 26, height: 26)
        }
    }

    private func filled(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
            .frame(width: 26, height: 26).background(color, in: Circle())
    }
}

extension FinancialHealth.Level {
    var color: Color {
        switch self {
        case .healthy: .appPrimary
        case .fair: .appWarning
        case .attention, .poor: .appError
        }
    }
}
