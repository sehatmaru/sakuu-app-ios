import SwiftUI

/// Kesehatan finansial in full: the score, every factor behind it, and what to do next.
struct HealthDetailView: View {
    let health: FinancialHealth
    /// Factors whose advice box the user toggled; nil until then, so the biggest gap starts open.
    @State private var openKinds: Set<FinancialHealth.Kind>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if health.isAvailable {
                    hero
                    SectionDivider()
                    factorsSection
                } else {
                    emptyHero
                }
                Text("Setiap faktor punya poin maksimal, dan skor adalah poin yang kamu dapat dibagi poin yang bisa dinilai. Faktor yang belum bisa dinilai, misalnya karena belum punya kartu kredit, dilewati. Skor diperbarui setiap kamu mencatat transaksi.")
                    .font(.app(13))
                    .foregroundStyle(Color.appTextTertiary)
                    .lineSpacing(2)
                    .padding(.horizontal, 24)
                    .padding(.top, 28)
                    .padding(.bottom, 100)
            }
        }
        .background(Color.appBackground)
        .navigationTitle("Kesehatan finansial")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    // MARK: Score

    /// Before the first transaction: the same layout as the filled screen (score, bar, line, factors), every part still waiting.
    private var emptyHero: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("–")
                            .font(.app(64, weight: .light))
                            .tracking(-2.4)
                            .foregroundStyle(Color.appTextTertiary)
                        Text("/ 100")
                            .font(.app(17))
                            .foregroundStyle(Color.appTextSecondary)
                    }
                    Spacer()
                    Text(L("Belum ada skor"))
                        .font(.app(17, weight: .semibold))
                        .foregroundStyle(Color.appTextSecondary)
                }
                SegmentBar(value: 0, count: 40, height: 22, spacing: 3)
                    .padding(.top, 16)
                Text("Skor muncul setelah kamu mencatat pemasukan atau pengeluaran.")
                    .font(.app(15))
                    .foregroundStyle(Color.appBody)
                    .lineSpacing(3)
                    .padding(.top, 18)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 32)
            SectionDivider()
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: L("Yang akan dinilai"))
                ForEach(waiting) { factorRow($0, compact: false) }
                    .padding(.top, 6)
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
        }
    }

    /// The factors as they will look, none rated yet. The card factor is left out: it only counts with a card.
    private var waiting: [FinancialHealth.Factor] {
        [FinancialHealth.Factor(kind: .spendable, points: 0, maxPoints: 30, summary: L("Dihitung setelah ada transaksi."), tip: nil, isPending: true),
         FinancialHealth.Factor(kind: .cashflow, points: 0, maxPoints: 20, summary: L("Butuh pemasukan tercatat."), tip: nil, isPending: true),
         FinancialHealth.Factor(kind: .emergencyFund, points: 0, maxPoints: 20,
                                summary: L("Butuh %lld hari data.", FinancialHealth.minDays), tip: nil, isPending: true),
         FinancialHealth.Factor(kind: .budget, points: 0, maxPoints: 10, summary: L("Butuh budget bulan ini."), tip: nil, isPending: true)]
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(health.score)")
                        .font(.app(64, weight: .light))
                        .tracking(-2.4)
                        .foregroundStyle(Color.appText)
                        .contentTransition(.numericText())
                    Text("/ 100")
                        .font(.app(17))
                        .foregroundStyle(Color.appTextSecondary)
                }
                Spacer()
                Text(health.label)
                    .font(.app(17, weight: .semibold))
                    .foregroundStyle(health.color)
            }

            SegmentBar(value: Double(health.score) / 100, color: health.color, count: 40, height: 22, spacing: 3)
                .padding(.top, 16)

            Text(verdict)
                .font(.app(15))
                .foregroundStyle(Color.appBody)
                .lineSpacing(3)
                .padding(.top, 18)
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 32)
    }

    private var verdict: String {
        var text = L("Kamu dapat %lld dari 100 poin.", health.score)
        if let weakest = health.weakest {
            text += " " + L("Yang paling mengurangi: %@, kurang %lld poin.", weakest.title, weakest.missing)
        } else {
            text += " " + L("Semua faktor di bawah dalam kondisi baik.")
        }
        let pending = health.factors.filter(\.isPending).map(\.title)
        if !pending.isEmpty {
            text += " " + L("Belum dinilai dan tidak dihitung: %@.", pending.joined(separator: ", "))
        }
        return text
    }

    // MARK: Factors

    private var needsWork: [FinancialHealth.Factor] {
        health.factors.filter { !$0.isPending && $0.missing > 0 }.sorted { $0.missing > $1.missing }
    }
    private var doingWell: [FinancialHealth.Factor] { health.factors.filter { !$0.isPending && $0.missing == 0 } }
    private var notRated: [FinancialHealth.Factor] { health.factors.filter(\.isPending) }

    @ViewBuilder
    private var factorsSection: some View {
        group(L("Perlu dibenahi"), needsWork, compact: false)
        group(L("Sudah baik"), doingWell, compact: true)
        group(L("Belum dinilai"), notRated, compact: false)
    }

    @ViewBuilder
    private func group(_ title: String, _ factors: [FinancialHealth.Factor], compact: Bool) -> some View {
        if !factors.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: title)
                ForEach(factors) { factorRow($0, compact: compact) }
                    .padding(.top, 6)
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
        }
    }

    private func isOpen(_ kind: FinancialHealth.Kind) -> Bool {
        (openKinds ?? Set(needsWork.prefix(1).map(\.kind))).contains(kind)
    }

    private func toggle(_ kind: FinancialHealth.Kind) {
        var set = openKinds ?? Set(needsWork.prefix(1).map(\.kind))
        if !set.insert(kind).inserted { set.remove(kind) }
        withAnimation(.easeOut(duration: 0.2)) { openKinds = set }
    }

    /// The advice for one factor: a tinted box that opens to the step and a button to the screen where it is done.
    private func adviceBox(_ factor: FinancialHealth.Factor, tip: String) -> some View {
        let tint = factor.isPending ? Color.appTextSecondary : factor.color
        let open = isOpen(factor.kind)
        return VStack(alignment: .leading, spacing: 0) {
            Button { toggle(factor.kind) } label: {
                HStack {
                    Text(factor.missing > 0 ? L("Cara menambah +%lld poin", factor.missing) : L("Cara memulai"))
                        .font(.app(14, weight: .semibold))
                        .foregroundStyle(tint)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(tint)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? L("Terbuka") : L("Tertutup"))
            if open {
                Text(tip)
                    .font(.app(14))
                    .foregroundStyle(Color.appBody)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Color.clear.frame(height: 14)
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        .padding(.top, 4)
    }

    private func factorRow(_ factor: FinancialHealth.Factor, compact: Bool) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: factor.icon)
                .font(.system(size: 18))
                .foregroundStyle(Color.appTextSecondary)
                .frame(width: 24, height: 22)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(factor.title)
                        .font(.app(16, weight: .medium))
                        .foregroundStyle(Color.appText)
                    Spacer()
                    (Text(factor.isPending ? "–" : "\(factor.points)").foregroundStyle(Color.appText)
                     + Text("/\(factor.maxPoints)").foregroundStyle(Color.appTextTertiary))
                        .font(.app(15))
                        .monospacedDigit()
                }
                if !compact {
                    Text(factor.about)
                        .font(.app(13))
                        .foregroundStyle(Color.appTextTertiary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SegmentBar(value: factor.ratio, color: factor.color, count: 20, height: 6, spacing: 2)
                Text(factor.summary)
                    .font(.app(14, weight: .medium))
                    .foregroundStyle(Color.appTextSecondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                if !compact, let tip = factor.tip { adviceBox(factor, tip: tip) }
            }
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

extension FinancialHealth {
    /// Green when healthy, amber in the middle, red when it needs work.
    var color: Color { Self.color(forShare: Double(score) / 100) }

    static func color(forShare share: Double) -> Color {
        switch share {
        case 0.8...: .appPrimary
        case 0.6..<0.8: .appWarning
        default: .appError
        }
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

extension FinancialHealth.Factor {
    var color: Color { FinancialHealth.color(forShare: ratio) }
}
