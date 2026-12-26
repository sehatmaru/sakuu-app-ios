import SwiftUI

/// The dark sheet is itself 1C1C1E, so tiles and the search field need a lighter fill to show there.
private let pickerFill = Color(light: 0xF2F2F4, dark: 0x363636)

/// The sheet shell for picking a wallet or category (design "Pilih Dompet Kategori" 6): title,
/// a search field, then scrolling content. Opens half-height; pull up for the full list. With a `height` it opens at that.
struct SelectionSheet<Content: View>: View {
    let title: String
    let searchPrompt: String
    @Binding var query: String
    let onDone: () -> Void
    var height: CGFloat?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Text(title).font(.app(22, weight: .bold)).tracking(-0.3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 10)

            SearchField(prompt: searchPrompt, text: $query, fill: pickerFill)
            .padding(.horizontal, 20)
            .padding(.top, 2)
            .padding(.bottom, 4)

            ScrollView {
                content
                    .padding(.bottom, 24)
            }
            .sheetScrollSlack()
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .foregroundStyle(Color.appText)
        .modifier(SelectionSheetHeight(height: height))
        .fillsBehindKeyboard()
    }
}

private struct SelectionSheetHeight: ViewModifier {
    let height: CGFloat?

    func body(content: Content) -> some View {
        if let height {
            content.presentationDetents([.height(height)]).presentationDragIndicator(.visible)
        } else {
            content.adaptiveSheet()
        }
    }
}

/// A picked tile fills with its own colour, with a white tick, a coloured glow and a small lift, as on the onboarding wallet step.
private extension View {
    func pickedTile(_ isOn: Bool, color: Color, radius: CGFloat, base: Color = pickerFill) -> some View {
        background(isOn ? color : base, in: RoundedRectangle(cornerRadius: radius))
            .overlay(alignment: .topTrailing) {
                Circle().fill(.white)
                    .frame(width: 20, height: 20)
                    .overlay { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(color.isLight ? Color(hex: "1C1C1E") : color) }
                    .padding(8)
                    .opacity(isOn ? 1 : 0)
                    .scaleEffect(isOn ? 1 : 0.3)
                    .animation(.timingCurve(0.3, 1.5, 0.5, 1, duration: 0.32), value: isOn)
            }
            .shadow(color: isOn ? color.opacity(0.32) : .clear, radius: 9, y: 8)
            .offset(y: isOn ? -2 : 0)
            .animation(.timingCurve(0.3, 1.3, 0.5, 1, duration: 0.32), value: isOn)
    }
}

private func sectionTitle(_ text: String, top: CGFloat) -> some View {
    Text(text)
        .font(.app(13, weight: .semibold))
        .foregroundStyle(Color(light: 0x8E8E93, dark: 0x8E8E93))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, top)
}

private func emptyResult(_ text: String) -> some View {
    Text(text)
        .font(.app(15))
        .foregroundStyle(Color.appTextSecondary)
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
}

// MARK: - Wallets

extension [Transaction] {
    /// The last three wallets used, newest first.
    func recentWalletIds(among list: [Account]) -> [String] {
        let allowed = Set(list.map(\.id))
        var seen: [String] = []
        for txn in newestFirst() {
            for id in [txn.accountId] + [txn.counterpartyAccountId].compactMap({ $0 }) where allowed.contains(id) && !seen.contains(id) {
                seen.append(id)
            }
            if seen.count >= 3 { break }
        }
        return seen
    }
}

/// Wallet sheet: the last three used as big tiles, then everything grouped Bank / E-wallet / Tunai /
/// Kartu kredit. The picked one gets a ring and a tick wherever it shows; the main wallet says "Default".
struct WalletPickerSheet: View {
    let title: String
    let accounts: [Account]
    let selectedId: String?
    let mainId: String?
    /// Most recent first; only the first three show.
    let recentIds: [String]
    /// Title of the recent group; the draft sheets show the most used instead of the last used.
    var recentTitle: String = L("Terakhir dipakai")
    let onDone: () -> Void
    let onPick: (Account) -> Void
    /// Wallets shown but not pickable, with the reason shown where the balance would be.
    var disabled: [String: String] = [:]
    /// A line under the Kas or Investasi group, e.g. why a wallet is locked.
    var kasNote: String?
    var investmentNote: String?
    /// A card under the list that points to another action.
    var footer: Footer?

    struct Footer {
        let text: String
        let actionTitle: String
        let action: () -> Void
    }

    @State private var query = ""
    @AppStorage("isBalanceVisible") private var isBalanceVisible = true

    /// With an investment wallet in the list, bank, e-wallet and cash fold into "Kas" next to "Investasi".
    private var groups: [(title: String, items: [Account], note: String?)] {
        if accounts.contains(where: \.isInvestment) {
            return [(L("Kas"), accounts.filter { [.bank, .ewallet, .cash].contains($0.type) }, kasNote),
                    (L("Investasi"), accounts.filter(\.isInvestment), investmentNote),
                    (L("Kartu kredit"), accounts.filter(\.isCreditCard), nil)]
        }
        let all: [(Account.AccountType, String)] = [(.bank, L("Bank")), (.ewallet, L("E-wallet")), (.cash, L("Tunai")), (.credit, L("Kartu kredit"))]
        return all.map { type, title in (title, accounts.filter { $0.type == type }, nil) }
    }

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var recent: [Account] { recentIds.prefix(3).compactMap { id in accounts.first { $0.id == id } } }
    private var results: [Account] { accounts.filter { $0.name.localizedCaseInsensitiveContains(trimmed) } }

    /// Opens at half height, one drag from full, instead of fitting its content.
    var body: some View { sheet.environment(\.fixedSheetDetents, true) }

    private var sheet: some View {
        SelectionSheet(title: title, searchPrompt: L("Cari dompet"), query: $query, onDone: onDone) {
            if !trimmed.isEmpty {
                if results.isEmpty {
                    emptyResult(L("Tidak ada dompet “%@”", trimmed))
                } else {
                    smallGrid(results).padding(.top, 8)
                }
            } else {
                if !recent.isEmpty {
                    sectionTitle(recentTitle, top: 12)
                    smallGrid(recent).padding(.top, 8)
                }
                ForEach(groups, id: \.title) { group in
                    if !group.items.isEmpty {
                        sectionTitle(group.title, top: 18)
                        smallGrid(group.items).padding(.top, 8)
                        if let note = group.note {
                            Text(note)
                                .font(.app(13))
                                .foregroundStyle(Color.appTextSecondary)
                                .lineSpacing(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 24)
                                .padding(.top, 8)
                        }
                    }
                }
                if let footer { footerCard(footer) }
            }
        }
    }

    private func footerCard(_ footer: Footer) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 18))
                .foregroundStyle(Color.appInvestment)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 8) {
                Text(footer.text).font(.app(14)).lineSpacing(2)
                Button(action: footer.action) {
                    HStack(spacing: 4) {
                        Text(footer.actionTitle).font(.app(14, weight: .semibold))
                        Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold))
                    }
                    .foregroundStyle(Color.appPrimary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color.appFill, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 20)
        .padding(.top, 18)
    }

    private func smallGrid(_ items: [Account]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(items) { smallTile($0) }
        }
        .padding(.horizontal, 20)
    }

    static func logoName(_ account: Account) -> String? {
        if account.isCreditCard, let network = account.networkId, network != "gpn" { return network }
        return account.brandLogo
    }

    private func balance(_ account: Account) -> String {
        if let reason = disabled[account.id] { return reason }
        guard isBalanceVisible else { return "Rp" + hiddenAmount }
        return account.isCreditCard
            ? L("Sisa Rp%@", (account.availableCredit ?? 0).formattedAsDigits())
            : (account.balance < 0 ? "−Rp" : "Rp") + account.balance.formattedAsDigits()
    }

    private func assetTag() -> some View {
        Text("ASET")
            .font(.app(9, weight: .heavy))
            .tracking(0.3)
            .foregroundStyle(Color.appInvestment)
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(Color.appInvestmentTint, in: Capsule())
    }

    private func smallTile(_ account: Account) -> some View {
        let isOn = account.id == selectedId
        let isDisabled = disabled[account.id] != nil
        let color = account.walletColor
        let ink: Color = isOn ? (color.isLight ? Color(hex: "1C1C1E") : .white) : Color.appText
        return Button { if !isDisabled { onPick(account) } } label: {
            VStack(alignment: .leading, spacing: 0) {
                WalletSwatch(account: account, width: 27, height: 18, onTile: isOn ? ink : nil)
                    .frame(height: 18, alignment: .leading)
                Spacer(minLength: 0)
                Text(account.name).font(.app(13, weight: .semibold)).lineLimit(1)
                Text(balance(account))
                    .font(.app(11.5))
                    .foregroundStyle(isOn ? ink.opacity(0.85) : Color.appTextSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 72)
            .pickedTile(isOn, color: color, radius: 12)
            .overlay(alignment: .topTrailing) {
                if account.isInvestment && !isOn { assetTag().padding(7).padding(.trailing, 0) }
            }
            .opacity(isDisabled ? 0.45 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(account.name + (account.id == mainId ? L(", default") : ""))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var mainBadge: some View {
        Text("Default")
            .font(.app(10, weight: .semibold))
            .foregroundStyle(Color.appPrimary)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Color.appPrimary.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
            .fixedSize()
    }
}

// MARK: - Categories

/// Category sheet: every category as a grey pocket, four in a row, "Sering dipakai" first and the rest A–Z. The picked one
/// turns green and rises, then the sheet closes by itself.
struct CategoryPickerSheet: View {
    let title: String
    let categories: [Category]
    let selectedId: String?
    /// Most used first; only the first four show.
    let frequentIds: [String]
    /// Closes the sheet, a moment after `onPick`.
    let onDone: () -> Void
    let onPick: (Category) -> Void

    @State private var query = ""
    @State private var picked: String?
    @State private var closing: Task<Void, Never>?
    @State private var isShown = UIAccessibility.isReduceMotionEnabled

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var frequent: [Category] { frequentIds.prefix(Self.perRow).compactMap { id in categories.first { $0.id == id } } }
    private var rest: [Category] {
        let top = Set(frequent.map(\.id))
        return categories.filter { !top.contains($0.id) }.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }
    private var results: [Category] {
        categories.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        // counted from every category, not from what the search leaves, so the sheet keeps its height while typing
        SelectionSheet(title: title, searchPrompt: L("Cari kategori"), query: $query, onDone: onDone,
                       height: min(Self.height(frequent: frequent.count, rest: rest.count), UIScreen.main.bounds.height * 0.9)) {
            if !trimmed.isEmpty {
                if results.isEmpty {
                    emptyResult(L("Tidak ada kategori “%@”", trimmed))
                } else {
                    grid(results).padding(.top, Self.titleTop)
                }
            } else {
                if !frequent.isEmpty {
                    groupTitle(L("Sering dipakai"))
                    grid(frequent)
                }
                if !rest.isEmpty {
                    groupTitle(L("Semua kategori"))
                    grid(rest, after: frequent.count)
                }
            }
        }
        .onAppear { isShown = true }
        .onDisappear { closing?.cancel() }
    }

    // The sheet's height is added up from these and never measured: the grid is lazy, so its content height is an estimate
    // that changes as rows appear, and a sheet that follows it chases that estimate (it used to freeze).
    private static let perRow = 4
    /// The pocket, and two lines of name.
    private static let tileHeight: CGFloat = 90
    private static let rowSpacing: CGFloat = 16
    private static let titleTop: CGFloat = 18
    /// A group's title with the room under it.
    private static let titleHeight: CGFloat = 29
    /// The sheet's title and the search field above the scrolling part, and the room under it.
    private static let chrome: CGFloat = 59 + 44 + 24

    private static func gridHeight(_ count: Int) -> CGFloat {
        let rows = CGFloat((count + perRow - 1) / perRow)
        return rows * tileHeight + max(rows - 1, 0) * rowSpacing
    }

    static func height(frequent: Int, rest: Int) -> CGFloat {
        [frequent, rest].filter { $0 > 0 }.reduce(chrome) { $0 + titleTop + titleHeight + gridHeight($1) }
    }

    private func groupTitle(_ text: String) -> some View {
        Text(text).font(.app(14, weight: .semibold)).foregroundStyle(Color.appTextSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: Self.titleHeight, alignment: .top)
            .padding(.horizontal, 24)
            .padding(.top, Self.titleTop)
            .accessibilityAddTraits(.isHeader)
    }

    private func grid(_ items: [Category], after count: Int = 0) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: Self.perRow), spacing: Self.rowSpacing) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                tile(item).rise(isShown, y: 14, delay: 0.035 * Double(min(count + index, 12)), fade: 0.46, move: 0.46)
            }
        }
        .frame(height: Self.gridHeight(items.count), alignment: .top)
        .padding(.horizontal, 14)
    }

    private func tile(_ category: Category) -> some View {
        let isOn = category.id == (picked ?? selectedId)
        return Button { pick(category) } label: {
            CategoryChoice(name: category.name, icon: category.icon ?? "tag", isOn: isOn)
                .frame(maxWidth: .infinity)
                .frame(height: Self.tileHeight, alignment: .top)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// The pick counts at once; the sheet stays a moment longer so the pocket can be seen turning green.
    private func pick(_ category: Category) {
        guard closing == nil else { return }
        picked = category.id
        onPick(category)
        closing = Task {
            guard (try? await Task.sleep(for: .milliseconds(340))) != nil else { return }
            onDone()
        }
    }
}
