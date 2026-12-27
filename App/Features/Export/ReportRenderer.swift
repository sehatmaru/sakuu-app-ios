import SwiftUI
import UIKit

/// Draws the PDF report (Fitur 8, redesign "Laporan keuangan"): A4 portrait, 595 × 842 pt, up to five light pages.
/// Cover with three progress rings, spending donut, budget tiles, asset treemap and the score with its advice.
/// Pages with nothing to show are left out. One type scale on every page: 12, 13, 15, 17, 24, 30 and 40 for hero figures.
/// In the free preview the advice detail is left out of the file (a same-length replacement is drawn in pale grey),
/// so what can be copied is the replacement.
@MainActor
enum ReportRenderer {
    // MARK: Page, palette and type scale

    private static let page = CGSize(width: 595, height: 842)
    private static let left: CGFloat = 40, right: CGFloat = 555, span: CGFloat = 515

    private enum Size {
        static let caption: CGFloat = 12, body: CGFloat = 13, emphasis: CGFloat = 15, heading: CGFloat = 17
        static let number: CGFloat = 24, title: CGFloat = 30, display: CGFloat = 40
    }

    private static func color(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
    private static let ink = color(0x111111), grey = color(0x6E6E73), mute = color(0x8E8E93)
    private static let panel = color(0xF4F4F6), divider = color(0xE1E1E5), white = color(0xFFFFFF)
    private static let green = color(0x16875A), gold = color(0xD4A93C), purple = color(0x8B6FD6)
    private static let coverBackground = color(0xEAF4EE), coverTrack = color(0xD3E8DC), coverText = color(0x5E7A6C)
    private static let assetBackground = color(0xFAF8F3), skeleton = color(0xE5E5EA)

    /// Slice colours of the donut: dot, pill background, pill text. The last one is "Lainnya".
    private static let slicePalette: [(UIColor, UIColor, UIColor)] = [
        (color(0xD9577F), color(0xFBE6EC), color(0xB03A5E)), (color(0x4A86E8), color(0xE4EDFC), color(0x2F62B8)),
        (color(0xC98A2B), color(0xF8EEDA), color(0x8F5F12)), (color(0x8B6FD6), color(0xEEE9FA), color(0x5B44A8)),
        (color(0xD2622E), color(0xFBE9E0), color(0xA4461B)), (color(0x3E9E7A), color(0xE0F3EB), color(0x25735A)),
        (color(0xB5B5BA), color(0xEDEDF0), color(0x5E5E63)),
    ]

    /// Tile, track, ring and text colours per budget status.
    private static func tone(_ status: ReportModel.BudgetStatus) -> (tile: UIColor, track: UIColor, ring: UIColor, text: UIColor) {
        switch status {
        case .over: (color(0xFDECEC), color(0xF6CFCF), color(0xE5484D), color(0xB42318))
        case .near: (color(0xFDF1E3), color(0xF7DDBB), color(0xE58A2B), color(0xA4540A))
        case .safe: (color(0xE7F4EC), color(0xCBE6D5), green, color(0x0F6B47))
        }
    }

    // MARK: Entry

    private enum Kind { case cover, categories, budget, assets, analysis }

    static func data(_ model: ReportModel) -> Data {
        var kinds: [Kind] = [.cover]
        if !model.allSlices.isEmpty { kinds.append(.categories) }
        if model.hasBudgets { kinds.append(.budget) }
        if !assetWallets(model).isEmpty { kinds.append(.assets) }
        if model.analysis != nil { kinds.append(.analysis) }
        return UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: page)).pdfData { context in
            for (index, kind) in kinds.enumerated() {
                context.beginPage()
                let number = index + 1, total = kinds.count
                switch kind {
                case .cover: drawCover(model, number: number, total: total)
                case .categories: drawCategories(model, number: number, total: total)
                case .budget: drawBudget(model, number: number, total: total)
                case .assets: drawAssets(model, number: number, total: total)
                case .analysis: drawAnalysis(model, number: number, total: total)
                }
            }
        }
    }

    /// Wallets with money in them, biggest first; the assets page needs the wallet list, so private mode has none.
    private static func assetWallets(_ model: ReportModel) -> [ReportModel.WalletLine] {
        guard model.showsWallets else { return [] }
        return model.wallets.filter { !$0.isCreditCard && $0.balance > 0 }.sorted { $0.balance > $1.balance }
    }

    private static func rupiah(_ value: Double, _ model: ReportModel, sign: Bool = false) -> String {
        ReportModel.rupiah(value, sign: sign, hidden: model.isPrivate)
    }

    /// "Rp58,7 jt", "+Rp58,7 jt", "−Rp1,2 jt"; hidden: "Rp••••••".
    private static func short(_ value: Double, _ model: ReportModel, sign: Bool = false, unit: Bool = true) -> String {
        let mark = value < 0 ? "−" : (sign && value > 0 ? "+" : "")
        if model.isPrivate { return mark + "Rp••••••" }
        return mark + (unit ? "Rp" : "") + abs(value).abbreviatedRupiah()
    }

    // MARK: 1 Cover

    private static func drawCover(_ model: ReportModel, number: Int, total: Int) {
        fill(coverBackground, CGRect(origin: .zero, size: page))
        brand("SakuuLogo", left, 33, height: 40)
        tags(model, baseline: 60)
        put(L("Laporan keuangan"), left, 138, Size.display, ink, .semibold, kern: -1.2)
        let pillWidth = measure(model.periodTitle, Size.emphasis, .semibold) + 36
        card(CGRect(x: left, y: 158, width: pillWidth, height: 34), 17, white)
        put(model.periodTitle, left + pillWidth / 2, 180, Size.emphasis, green, .semibold, align: .center)
        put("\(model.userName) · \(model.periodKind)", left, 222, Size.body, coverText, maxWidth: span)

        // Rings, outermost first: saved share of income, health score, budget used. A missing one is left out.
        var rings: [(label: String, value: String, sub: String, progress: Double, tint: UIColor)] = []
        if let rate = model.savingsRate {
            rings.append((L("Ditabung"), ReportModel.percent(rate), L("dari pemasukan"), max(0, rate), green))
        }
        if let score = model.analysis?.score {
            rings.append((L("Skor kesehatan"), "\(score.value)", score.label ?? L("Sementara"), Double(score.value) / 100, gold))
        }
        if model.hasBudgets, model.totalBudget > 0 {
            let used = model.totalSpent / model.totalBudget
            rings.append((L("Budget"), ReportModel.percent(used), L("terpakai"), used, purple))
        }
        let center = CGPoint(x: 297, y: 432)
        if rings.isEmpty { ring(center, 144, 24, progress: 0, tint: green, track: coverTrack) }
        for (index, item) in rings.enumerated() {
            ring(center, [180, 144, 108][index], 24, progress: item.progress, tint: item.tint, track: coverTrack)
        }
        put(L("Net periode ini"), center.x, center.y - 18, Size.body, coverText, .medium, align: .center)
        let net = short(model.net, model, sign: true)
        put(net, center.x, center.y + 22, measure(net, Size.display, .light, kern: -1) <= 176 ? Size.display : Size.title, ink, .light,
            align: .center, kern: -1)
        if !model.isPrivate { put(rupiah(model.net, model, sign: true), center.x, center.y + 44, Size.caption, coverText, align: .center) }

        let gap: CGFloat = 13
        let width = rings.isEmpty ? 0 : (span - gap * CGFloat(rings.count - 1)) / CGFloat(rings.count)
        for (index, item) in rings.enumerated() {
            let x = left + CGFloat(index) * (width + gap)
            card(CGRect(x: x, y: 664, width: width, height: 98), 20, white)
            dot(CGPoint(x: x + 20, y: 688), 5, item.tint)
            put(item.label, x + 32, 692, Size.caption, coverText, .medium, maxWidth: width - 44)
            put(item.value, x + 16, 732, Size.title, ink, .light, kern: -1)
            put(item.sub, x + 16, 750, Size.caption, mute, maxWidth: width - 28)
        }
        footer(number, total, muted: coverText, line: false)
    }

    // MARK: 2 Categories

    private static func drawCategories(_ model: ReportModel, number: Int, total: Int) {
        header(model)
        titleBlock(L("Ke mana uangmu pergi"), L("Pengeluaran per kategori periode ini"))

        // Slices under 5% would crowd the labels: they share "Lainnya".
        var slices: [(name: String, share: Double)] = []
        var rest = 0.0
        for slice in model.allSlices {
            if slices.count < 6, slice.share >= 0.05 { slices.append((slice.name, slice.share)) } else { rest += slice.share }
        }
        if rest > 0.0005 { slices.append((L("Lainnya"), rest)) }

        let center = CGPoint(x: 297, y: 345), radius: CGFloat = 134, stroke: CGFloat = 30, gap: CGFloat = 7
        var cumulative = 0.0
        var placed: [CGRect] = []
        for (index, slice) in slices.enumerated() {
            let isRest = index == slices.count - 1 && slice.name == L("Lainnya")
            let style = slicePalette[isRest ? 6 : min(index, 5)]
            let pad = Double((stroke + gap) / 2 / radius)
            let start = -Double.pi / 2 + cumulative * 2 * .pi, end = start + slice.share * 2 * .pi
            let path = UIBezierPath(arcCenter: center, radius: radius, startAngle: start + pad, endAngle: max(start + pad + 0.001, end - pad), clockwise: true)
            path.lineWidth = stroke; path.lineCapStyle = .round
            style.0.setStroke(); path.stroke()
            // Label pill beside the middle of the slice.
            let mid = (cumulative + slice.share / 2) * 2 * .pi
            let s = CGFloat(sin(mid)), c = CGFloat(-cos(mid)), reach = radius + stroke / 2 + 12
            let label = "\(shortName(slice.name)) \(Int((slice.share * 100).rounded()))%"
            let width = measure(label, Size.body, .medium) + 26
            var anchor = CGPoint(x: center.x + reach * s, y: center.y + reach * c)
            if abs(s) <= 0.35 { anchor.y += 18 * (c > 0 ? 1 : -1) }
            let x = s > 0.35 ? anchor.x : (s < -0.35 ? anchor.x - width : anchor.x - width / 2)
            var box = CGRect(x: x, y: anchor.y - 14, width: width, height: 28)
            while placed.contains(where: { $0.insetBy(dx: -2, dy: -2).intersects(box) }) && box.minY > 80 && box.maxY < 560 {
                box.origin.y += anchor.y > center.y ? 6 : -6
            }
            placed.append(box)
            card(box, 14, style.1)
            put(label, box.midX, box.midY + 4.5, Size.body, style.2, .medium, align: .center)
            cumulative += slice.share
        }
        put(L("Total keluar"), center.x, center.y - 18, Size.body, grey, align: .center)
        put(short(model.expense, model), center.x, center.y + 22, Size.title, ink, .semibold, align: .center, kern: -1)
        if !model.isPrivate { put(rupiah(model.expense, model), center.x, center.y + 44, Size.caption, mute, align: .center) }

        card(CGRect(x: left, y: 570, width: span, height: 84), 22, panel)
        fill(divider, CGRect(x: 296.5, y: 586, width: 1, height: 52))
        put("↑ " + L("Total keluar"), 168, 598, Size.caption, grey, align: .center)
        put(rupiah(model.expense, model), 168, 630, Size.number, ink, .semibold, align: .center, kern: -0.4, maxWidth: 235)
        put("↓ " + L("Total masuk"), 426, 598, Size.caption, grey, align: .center)
        put(rupiah(model.income, model, sign: true), 426, 630, Size.number, green, .semibold, align: .center, kern: -0.4, maxWidth: 235)

        card(CGRect(x: left, y: 666, width: span, height: 100), 22, panel)
        fill(divider, CGRect(x: 211.5, y: 682, width: 1, height: 68))
        fill(divider, CGRect(x: 382.5, y: 682, width: 1, height: 68))
        put(L("Net"), 126, 696, Size.caption, grey, align: .center)
        put(short(model.net, model, sign: true), 126, 730, Size.number, model.net < 0 ? color(0xB42318) : ink, .semibold, align: .center, kern: -0.4, maxWidth: 160)
        let days = max(1, Calendar.current.dateComponents([.day], from: model.interval.start, to: model.interval.end).day ?? 30)
        put(L("Rata-rata harian"), 297, 696, Size.caption, grey, align: .center)
        put(short(model.expense / Double(days), model), 297, 728, Size.number, ink, .semibold, align: .center, kern: -0.4, maxWidth: 160)
        put(L("selama %lld hari", days), 297, 744, Size.caption, mute, align: .center)
        put(L("Ditabung"), 469, 696, Size.caption, grey, align: .center)
        if let rate = model.savingsRate {
            let negative = rate < 0
            card(CGRect(x: 437, y: 708, width: 64, height: 30), 15, negative ? color(0xFDECEC) : color(0xDDF2E6))
            put(ReportModel.percent(rate), 469, 729, Size.emphasis, negative ? color(0xB42318) : color(0x0F6B47), .semibold, align: .center)
        } else {
            put("–", 469, 729, Size.emphasis, mute, align: .center)
        }
        footer(number, total)
    }

    /// The pill has little room: long names keep their first word ("Personal Spending" becomes "Personal").
    private static func shortName(_ name: String) -> String {
        guard name.count > 12, let first = name.split(separator: " ").first, first.count >= 4 else { return name }
        return String(first)
    }

    // MARK: 3 Budget

    private static func drawBudget(_ model: ReportModel, number: Int, total: Int) {
        header(model)
        put(L("Budget"), left, 118, Size.title, ink, .semibold, kern: -0.8)
        put(L("Seberapa jauh tiap pos sudah terpakai periode ini"), left, 142, Size.body, grey)
        var dy: CGFloat = 0
        if let note = model.estimateNote {
            for (index, line) in wrapped(note, Size.body, .regular, width: span, maxLines: 2).enumerated() {
                put(line, left, 160 + CGFloat(index) * 16, Size.body, grey, maxWidth: span)
            }
            dy = 18
        }

        let used = model.totalBudget > 0 ? model.totalSpent / model.totalBudget : 0
        card(CGRect(x: left, y: 164 + dy, width: span, height: 170), 26, panel)
        ring(CGPoint(x: 125, y: 249 + dy), 54, 15, progress: used, tint: green, track: divider)
        put(ReportModel.percent(used), 125, 259 + dy, Size.title, ink, .light, align: .center, kern: -0.8)
        put(L("Terpakai periode ini"), 215, 208 + dy, Size.caption, grey)
        put(short(model.totalSpent, model), 215, 254 + dy, Size.display, ink, .light, kern: -1.4)
        put(L("dari %@", short(model.totalBudget, model)), 215, 278 + dy, Size.body, grey)
        var pillX: CGFloat = 215
        let counts: [(ReportModel.BudgetStatus, String)] = [
            (.over, L("%lld lewat", model.budgets.filter { $0.status == .over }.count)),
            (.near, L("%lld mendekati", model.budgets.filter { $0.status == .near }.count)),
            (.safe, L("%lld aman", model.budgets.filter { $0.status == .safe }.count)),
        ]
        for (status, text) in counts where !text.hasPrefix("0 ") {
            let width = measure(text, Size.caption, .semibold) + 22
            card(CGRect(x: pillX, y: 294 + dy, width: width, height: 24), 12, tone(status).tile)
            put(text, pillX + width / 2, 310 + dy, Size.caption, tone(status).text, .semibold, align: .center)
            pillX += width + 8
        }

        let columns: [CGFloat] = [40, 215, 390], top = 352 + dy
        let shown = Array(model.budgets.prefix(11))
        for (index, budget) in shown.enumerated() {
            let x = columns[index % 3], y = top + CGFloat(index / 3) * 106
            let style = tone(budget.status)
            card(CGRect(x: x, y: y, width: 165, height: 96), 18, style.tile)
            ring(CGPoint(x: x + 33, y: y + 48), 21, 6, progress: budget.progress, tint: style.ring, track: style.track)
            put(ReportModel.percent(budget.progress), x + 33, y + 52, Size.caption, style.text, .semibold, align: .center)
            let lines = wrapped(budget.name, Size.body, .semibold, width: 94, maxLines: 2)
            for (row, line) in lines.enumerated() {
                put(line, x + 62, y + 36 + CGFloat(row) * 15, Size.body, ink, .semibold, maxWidth: 94)
            }
            if !model.isPrivate {
                put("\(short(budget.spent, model, unit: false)) / \(short(budget.amount, model, unit: false))",
                    x + 62, y + 36 + CGFloat(lines.count) * 15 + 4, Size.caption, grey, maxWidth: 94)
            }
        }
        let legendCell = min(shown.count, 11)
        let lx = columns[legendCell % 3], ly = top + CGFloat(legendCell / 3) * 106
        let legend: [(ReportModel.BudgetStatus, String)] = [(.over, L("Lewat · mulai 100%")), (.near, L("Mendekati · 80–99%")), (.safe, L("Aman · di bawah 80%"))]
        for (row, item) in legend.enumerated() {
            dot(CGPoint(x: lx + 10, y: ly + 26 + CGFloat(row) * 22), 5, tone(item.0).ring)
            put(item.1, lx + 24, ly + 30 + CGFloat(row) * 22, Size.caption, grey)
        }
        if model.budgets.count > shown.count {
            put(L("+%lld budget lainnya", model.budgets.count - shown.count), lx + 24, ly + 30 + 66, Size.caption, mute)
        }
        footer(number, total)
    }

    // MARK: 4 Assets

    private static func drawAssets(_ model: ReportModel, number: Int, total: Int) {
        fill(assetBackground, CGRect(origin: .zero, size: page))
        header(model)
        titleBlock(L("Aset"), L("Total uang di semua dompetmu, per %@", shortDate(model.createdAt)))
        put(short(model.totalWallets, model), left, 196, Size.display, ink, .light, kern: -1.4)
        put(rupiah(model.totalWallets, model), left, 222, Size.body, mute)

        // Six tiles at most: the five biggest wallets and the rest together.
        let wallets = assetWallets(model)
        var items: [(name: String, value: Double, isInvestment: Bool?)] = wallets.prefix(wallets.count > 6 ? 5 : 6).map { ($0.name, $0.balance, $0.isInvestment) }
        if wallets.count > 6 { items.append((L("Lainnya"), wallets.dropFirst(5).reduce(0) { $0 + $1.balance }, nil)) }
        let grandTotal = wallets.reduce(0) { $0 + $1.balance }
        let rects = treemap(items.map(\.value), in: CGRect(x: 40, y: 252, width: 515, height: 368).insetBy(dx: -3, dy: -3))
        let golds: [(UIColor, UIColor, UIColor)] = [(color(0xE3B94A), color(0x4A3600), color(0x2A1E00)), (color(0xEBCB78), color(0x4A3600), color(0x2A1E00)),
                                                    (color(0xD4A93C), color(0x4A3600), color(0x2A1E00)), (color(0xF2DC9E), color(0x4A3600), color(0x2A1E00))]
        let greens: [(UIColor, UIColor, UIColor)] = [(green, color(0xCFEBDD), white), (color(0x3E9E7A), color(0xE6F4EC), white),
                                                     (color(0x7CC3A0), color(0x0F4D36), color(0x0F4D36))]
        var goldIndex = 0, greenIndex = 0
        for (index, item) in items.enumerated() {
            let box = rects[index].insetBy(dx: 3, dy: 3)
            let style: (UIColor, UIColor, UIColor)
            switch item.isInvestment {
            case .some(true): style = golds[goldIndex % golds.count]; goldIndex += 1
            case .some(false): style = greens[greenIndex % greens.count]; greenIndex += 1
            case .none: style = (color(0xA8D5BF), color(0x0F4D36), color(0x0F4D36))
            }
            card(box, 18, style.0)
            put(item.name, box.minX + 14, box.minY + 26, Size.body, style.1, .medium, maxWidth: box.width - 28)
            let value = short(item.value, model, unit: false)
            if box.width >= 140 && box.height >= 120 {
                put(value, box.minX + 14, box.maxY - 34, Size.title, style.2, .light, kern: -1, maxWidth: box.width - 28)
                let percent = "\(Int((item.value / grandTotal * 100).rounded()))%"
                put(index == 0 ? L("%@ dari total", percent) : percent, box.minX + 14, box.maxY - 14, Size.caption, style.1, maxWidth: box.width - 28)
            } else if box.height >= 50 {
                put(value, box.maxX - 14, box.maxY - 14, Size.heading, style.2, .medium, align: .right, kern: -0.3, maxWidth: box.width - 28)
            }
        }

        let investment = wallets.filter(\.isInvestment), cash = wallets.filter { !$0.isInvestment }
        let invTotal = investment.reduce(0) { $0 + $1.balance }, cashTotal = cash.reduce(0) { $0 + $1.balance }
        let debt = model.wallets.filter(\.isCreditCard).reduce(0) { $0 + max($1.balance, 0) }
        var rows: [(UIColor, String, String)] = []
        if !investment.isEmpty {
            rows.append((color(0xE3B94A), L("Investasi · %lld dompet · %lld%%", investment.count, Int((invTotal / grandTotal * 100).rounded())), rupiah(invTotal, model)))
        }
        if !cash.isEmpty {
            rows.append((green, L("Kas dan bank · %lld dompet · %lld%%", cash.count, Int((cashTotal / grandTotal * 100).rounded())), rupiah(cashTotal, model)))
        }
        if debt > 0 { rows.append((color(0xE5484D), L("Tagihan kartu · di luar total"), rupiah(-debt, model))) }
        let cardHeight = CGFloat(46 + 24 * rows.count)
        card(CGRect(x: left, y: 640, width: span, height: cardHeight), 22, white)
        // The bar: investment and cash share what is left after the card strip, which is only a marker.
        let barWidth: CGFloat = 475, strip: CGFloat = debt > 0 ? 61 : 0, gaps = CGFloat(rows.count - 1) * 3
        let money = barWidth - strip - gaps
        var x: CGFloat = 60
        for (index, row) in rows.enumerated() {
            let share = index == rows.count - 1 && debt > 0 ? strip : money * CGFloat((index == 0 && !investment.isEmpty ? invTotal : cashTotal) / grandTotal)
            card(CGRect(x: x, y: 660, width: share, height: 12), 6, row.0)
            x += share + 3
        }
        for (index, row) in rows.enumerated() {
            let baseline = 698 + CGFloat(index) * 24
            dot(CGPoint(x: 66, y: baseline - 4), 5, row.0)
            put(row.1, 80, baseline, Size.body, ink, .medium, maxWidth: 330)
            put(row.2, 535, baseline, Size.body, grey, align: .right)
        }
        footer(number, total)
    }

    /// Squarified treemap: `values` biggest first, filling `rect`.
    private static func treemap(_ values: [Double], in rect: CGRect) -> [CGRect] {
        let sum = values.reduce(0, +)
        guard sum > 0 else { return values.map { _ in .zero } }
        let areas = values.map { CGFloat($0 / sum) * rect.width * rect.height }
        var result: [CGRect] = [], free = rect, row: [CGFloat] = [], index = 0
        func worst(_ row: [CGFloat], _ side: CGFloat) -> CGFloat {
            let s = row.reduce(0, +)
            guard let big = row.max(), let small = row.min(), s > 0 else { return .infinity }
            return max(side * side * big / (s * s), s * s / (side * side * small))
        }
        func lay() {
            let s = row.reduce(0, +)
            if free.width >= free.height {
                let w = s / free.height
                var y = free.minY
                for area in row { let h = area / w; result.append(CGRect(x: free.minX, y: y, width: w, height: h)); y += h }
                free = CGRect(x: free.minX + w, y: free.minY, width: free.width - w, height: free.height)
            } else {
                let h = s / free.width
                var x = free.minX
                for area in row { let w = area / h; result.append(CGRect(x: x, y: free.minY, width: w, height: h)); x += w }
                free = CGRect(x: free.minX, y: free.minY + h, width: free.width, height: free.height - h)
            }
            row = []
        }
        while index < areas.count {
            let side = min(free.width, free.height)
            if row.isEmpty || worst(row + [areas[index]], side) <= worst(row, side) { row.append(areas[index]); index += 1 } else { lay() }
        }
        if !row.isEmpty { lay() }
        return result
    }

    // MARK: 5 Score, advice, findings

    private static func drawAnalysis(_ model: ReportModel, number: Int, total: Int) {
        guard let analysis = model.analysis else { return }
        let hidden = model.hidesAnalysisDetail
        header(model)
        titleBlock(L("Langkah berikutnya"), L("Skor dan tiga saran untuk periode berikutnya"))

        let sentence = model.headline.map(\.text).joined()
        var tint = green, soft = coverBackground, track = coverTrack
        if let score = analysis.score {
            if score.value < 40 { (tint, soft, track) = (color(0xE5484D), color(0xFDECEC), color(0xF6CFCF)) }
            else if score.value < 60 { (tint, soft, track) = (color(0xE58A2B), color(0xFDF1E3), color(0xF7DDBB)) }
        }
        card(CGRect(x: left, y: 164, width: span, height: 112), 24, soft)
        if let score = analysis.score {
            ring(CGPoint(x: 112, y: 220), 34, 10, progress: Double(score.value) / 100, tint: tint, track: track)
            put("\(score.value)", 112, 229, Size.number, ink, .light, align: .center, kern: -0.6)
            put(L("Skor kesehatan"), 172, 196, Size.caption, coverText)
            put(score.label ?? L("Sementara"), 172, 226, Size.number, ink, .semibold, kern: -0.6)
            for (row, line) in wrapped(sentence, Size.body, .regular, width: 359, maxLines: 2).enumerated() {
                put(line, 172, 248 + CGFloat(row) * 16, Size.body, color(0x2F5A47), maxWidth: 359)
            }
        } else {
            for (row, line) in wrapped(sentence, Size.body, .regular, width: 459, maxLines: 3).enumerated() {
                put(line, 64, 214 + CGFloat(row) * 18, Size.body, color(0x2F5A47), maxWidth: 459)
            }
        }

        put(L("Saran"), left, 312, Size.heading, ink, .semibold)
        let suggestions = Array(analysis.suggestions.prefix(3))
        card(CGRect(x: left, y: 326, width: span, height: CGFloat(80 * suggestions.count)), 24, panel)
        let marks: [(UIColor, UIColor)] = [(green, white), (gold, color(0x2A1E00)), (purple, white)]
        for (index, suggestion) in suggestions.enumerated() {
            let y = 326 + CGFloat(index) * 80
            if index > 0 { fill(divider, CGRect(x: 64, y: y, width: 467, height: 1)) }
            dot(CGPoint(x: 74, y: y + 40), 16, marks[index].0)
            put("\(index + 1)", 74, y + 45, Size.emphasis, marks[index].1, .semibold, align: .center)
            let action = measure(suggestion.action, Size.emphasis, .semibold) <= 296 ? suggestion.action : suggestion.shortAction
            put(hidden ? masked(action) : action, 104, y + 32, Size.emphasis, hidden ? skeleton : ink, .semibold, maxWidth: 296)
            let long = wrapped(suggestion.reason, Size.body, .regular, width: 325, maxLines: 9)
            let lines = long.count <= 2 ? long : wrapped(suggestion.shortReason, Size.body, .regular, width: 325, maxLines: 2)
            for (row, line) in lines.prefix(2).enumerated() {
                put(hidden ? masked(line) : line, 104, y + 52 + CGFloat(row) * 16, Size.body, hidden ? skeleton : grey, maxWidth: 325)
            }
            if !suggestion.impact.isEmpty {
                put(hidden ? masked(suggestion.impact) : suggestion.impact, 531, y + 38, Size.heading, hidden ? skeleton : ink, .semibold,
                    align: .right, kern: -0.3, maxWidth: 110)
                put(L("perkiraan dampak"), 531, y + 56, Size.caption, mute, align: .right)
            }
        }

        let findings = Array(analysis.findings.prefix(4))
        let findingsTop = 326 + CGFloat(80 * suggestions.count) + 42
        put(L("Temuan"), left, findingsTop - 14, Size.heading, ink, .semibold)
        card(CGRect(x: left, y: findingsTop, width: span, height: CGFloat(18 + 24 * findings.count)), 24, panel)
        for (index, finding) in findings.enumerated() {
            let baseline = findingsTop + 29 + CGFloat(index) * 24
            let dotColor: UIColor = switch finding.tone {
            case .danger: color(0xD93636)
            case .warning: color(0xC4610A)
            case .positive: green
            case .neutral: purple
            }
            dot(CGPoint(x: 64, y: baseline - 4), 4, dotColor)
            put(finding.title, 78, baseline, Size.body, ink, .medium, maxWidth: 330)
            put(hidden ? masked(finding.evidence) : finding.evidence, 531, baseline, Size.caption, hidden ? skeleton : grey, align: .right, maxWidth: 130)
        }

        var notes = [model.footnote, PeriodAnalysis.disclaimer]
        if let note = analysis.note { notes.append(note) }
        var baseline = findingsTop + CGFloat(18 + 24 * findings.count) + 28
        for line in notes.flatMap({ wrapped($0, Size.caption, .regular, width: span, maxLines: 3) }).prefix(5) {
            put(line, left, baseline, Size.caption, mute, maxWidth: span)
            baseline += 15
        }
        footer(number, total)
    }

    /// Same length and layout, nothing readable: letters become "x" and digits "0".
    private static func masked(_ string: String) -> String {
        String(string.map { $0.isLetter ? "x" : ($0.isNumber ? "0" : $0) })
    }

    // MARK: Header, title, footer

    private static func header(_ model: ReportModel) {
        brand("SakuuLogo", left, 30, height: 32)
        let period = model.periodTitle
        put(period, right, 55, Size.caption, grey, align: .right)
        tags(model, baseline: 55, trailing: measure(period, Size.caption, .regular) + 12)
    }

    /// "Mode privasi" and "Pratinjau" pills, right-aligned, left of `trailing` points from the right margin.
    private static func tags(_ model: ReportModel, baseline: CGFloat, trailing: CGFloat = 0) {
        var x = right - trailing
        for tag in (model.isPrivate ? [L("Mode privasi")] : []) + (model.isPreview ? [L("Pratinjau")] : []) {
            let width = measure(tag, Size.caption, .medium) + 18
            x -= width
            card(CGRect(x: x, y: baseline - 14, width: width, height: 20), 10, color(0xEDEDF0))
            put(tag, x + width / 2, baseline, Size.caption, color(0x3A3A3C), .medium, align: .center)
            x -= 6
        }
    }

    private static func titleBlock(_ title: String, _ subtitle: String) {
        put(title, left, 118, Size.title, ink, .semibold, kern: -0.8)
        put(subtitle, left, 142, Size.body, grey, maxWidth: span)
    }

    private static func footer(_ number: Int, _ total: Int, muted: UIColor = mute, line: Bool = true) {
        if line { fill(color(0xEDEDF0), CGRect(x: left, y: 800, width: span, height: 1)) }
        // the wordmark alone: the logo's stitches and chip vanish at this size
        let after = left + brand("SakuuWordmarkGreen", left, 811, height: 10) + 8
        put("·", after, 821, Size.caption, muted)
        put("Money, made simple", after + 11, 821, Size.caption, muted)
        put("\(number) / \(total)", right, 821, Size.caption, muted, align: .right)
    }

    // MARK: Drawing helpers

    private static func font(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont { .systemFont(ofSize: size, weight: weight) }

    private static func measure(_ string: String, _ size: CGFloat, _ weight: UIFont.Weight, kern: CGFloat = 0) -> CGFloat {
        ceil((string as NSString).size(withAttributes: [.font: font(size, weight), .kern: kern]).width)
    }

    /// One line of text whose baseline sits on `baseline`; too long for `maxWidth`, it ends in an ellipsis.
    private static func put(_ string: String, _ x: CGFloat, _ baseline: CGFloat, _ size: CGFloat, _ tint: UIColor,
                            _ weight: UIFont.Weight = .regular, align: NSTextAlignment = .left, kern: CGFloat = 0, maxWidth: CGFloat? = nil) {
        let face = font(size, weight)
        var text = string
        if let maxWidth, measure(text, size, weight, kern: kern) > maxWidth {
            var cut = text
            while cut.count > 1, measure(cut + "…", size, weight, kern: kern) > maxWidth { cut.removeLast() }
            text = cut + "…"
        }
        let attributes: [NSAttributedString.Key: Any] = [.font: face, .foregroundColor: tint, .kern: kern]
        let width = (text as NSString).size(withAttributes: attributes).width
        let origin = align == .center ? x - width / 2 : (align == .right ? x - width : x)
        (text as NSString).draw(at: CGPoint(x: origin, y: baseline - face.ascender), withAttributes: attributes)
    }

    /// Greedy word wrap by measured width; what does not fit in `maxLines` stays on the last line, which `put` cuts.
    private static func wrapped(_ string: String, _ size: CGFloat, _ weight: UIFont.Weight, width: CGFloat, maxLines: Int) -> [String] {
        var lines: [String] = [], current = ""
        for word in string.split(separator: " ") {
            let candidate = current.isEmpty ? String(word) : current + " " + word
            if measure(candidate, size, weight) <= width || current.isEmpty {
                current = candidate
            } else if lines.count < maxLines - 1 {
                lines.append(current); current = String(word)
            } else {
                current = candidate
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }

    private static func fill(_ tint: UIColor, _ rect: CGRect) {
        tint.setFill()
        UIRectFill(rect)
    }

    private static func card(_ rect: CGRect, _ radius: CGFloat, _ tint: UIColor) {
        tint.setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: radius).fill()
    }

    private static func dot(_ center: CGPoint, _ radius: CGFloat, _ tint: UIColor) {
        tint.setFill()
        UIBezierPath(ovalIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)).fill()
    }

    /// Track plus a round-capped arc from 12 o'clock; zero progress is a dot so the ring still shows where it starts.
    private static func ring(_ center: CGPoint, _ radius: CGFloat, _ width: CGFloat, progress: Double, tint: UIColor, track: UIColor) {
        let base = UIBezierPath(arcCenter: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: true)
        base.lineWidth = width
        track.setStroke(); base.stroke()
        let value = max(0, min(progress, 1))
        if value < 0.001 { return dot(CGPoint(x: center.x, y: center.y - radius), width / 2, tint) }
        let arc = UIBezierPath(arcCenter: center, radius: radius, startAngle: -.pi / 2, endAngle: -.pi / 2 + 2 * .pi * value, clockwise: true)
        arc.lineWidth = width; arc.lineCapStyle = .round
        tint.setStroke(); arc.stroke()
    }

    private static func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = "d MMM yyyy"
        return formatter.string(from: date)
    }

    /// Draws a brand file at its own proportions and returns its width.
    @discardableResult
    private static func brand(_ name: String, _ x: CGFloat, _ y: CGFloat, height: CGFloat) -> CGFloat {
        guard let image = UIImage(named: name) else { return 0 }
        let width = height * image.size.width / image.size.height
        image.draw(in: CGRect(x: x, y: y, width: width, height: height))
        return width
    }
}
