import SwiftUI

/// What the add-wallet flow hands back to be saved.
struct NewWallet: Equatable {
    var name: String
    var type: Account.AccountType
    /// Saldo for cash, bank and e-wallet; the current bill (debt) for a card.
    var balance: Double
    var icon: String?
    /// Hex without #; nil keeps the brand colour.
    var color: String?
    var creditLimit: Double?
    var dueDate: String?
    var statementDay: Int?
    var cardNetwork: String?
    /// Cards: the starting bill wasn't printed yet; set to the next cut-off ("yyyy-MM-dd").
    var openingUnbilledUntil: String?
    var isDefault: Bool
}

/// Tambah dompet while it is being filled in: one question per step, in the order the type needs.
@MainActor @Observable
final class WalletForm {
    enum Step { case provider, name, network, limit, statementDay, dueDay, amount }

    /// True when an active wallet of this type already has the name.
    @ObservationIgnored let nameTaken: (String, Account.AccountType) -> Bool

    /// nil while the type is still to be picked.
    private(set) var type: Account.AccountType?
    private(set) var step = Step.provider
    private(set) var goesForward = true
    private(set) var provider: WalletIcon?
    /// "Lainnya": no logo, so the name and colour are asked for.
    private(set) var isOther = false
    var name = ""
    /// What the picks named it; an emptied name goes back to this.
    private(set) var autoName = ""
    private(set) var cashName: String?
    var color = ""
    private(set) var network: String?
    var limit = 0
    /// The balance, the capital put in, or what a card owes.
    var amount = 0
    /// The starting bill was already printed by the bank (false: spending since the last cut-off).
    var isPrinted = true
    private(set) var statementDay: Int?
    private(set) var dueDay: Int?
    var isDefault = false
    var isSaving = false
    /// The cards go back down before the page is gone.
    var isClosing = false
    /// A pick stays in view for a moment before the next question; taps wait meanwhile.
    private(set) var isMovingOn = false

    init(nameTaken: @escaping (String, Account.AccountType) -> Bool = { _, _ in false }) {
        self.nameTaken = nameTaken
    }

    // MARK: Choices

    static let typeColors: [Account.AccountType: String] = [
        .bank: "0066AE", .ewallet: "00AA44", .cash: "616161", .credit: "1A1F71", .investment: "946200",
    ]
    static let swatches = ["616161", "16875A", "0066AE", "472B91", "C2410C", "9D174D"]
    static let investmentSwatches = ["946200", "0F6E5C", "5B3FA8", "0066AE", "9D174D", "616161"]
    /// Card issuers and the card colour each one gets.
    static let issuers: [(id: String, color: String)] = [
        ("bca", "0060AF"), ("mandiri", "003D79"), ("bni", "006885"), ("bri", "00529C"),
    ]
    static let networks: [(id: String, label: String)] = [
        ("visa", "Visa"), ("mastercard", "Mastercard"), ("jcb", "JCB"), ("amex", "Amex"), ("gpn", "GPN"),
    ]
    static var cashNames: [String] { [L("Dompet tunai"), L("Celengan"), L("Uang darurat"), L("Amplop belanja")] }

    var providers: [WalletIcon] {
        switch type {
        case .bank, .ewallet, .investment: WalletIcon.icons(for: type ?? .bank)
        case .credit: Self.issuers.compactMap { issuer in WalletIcon.allIcons.first { $0.id == issuer.id } }
        default: []
        }
    }

    /// Emas is a word, the other platforms are names.
    static func label(of icon: WalletIcon) -> String { icon.id == "emas" ? Lx("Emas", en: "Gold") : icon.name }

    // MARK: Steps

    var steps: [Step] {
        switch type {
        case nil: []
        case .cash: [.name, .amount]
        case .credit: [.provider] + (isOther ? [.name] : []) + [.network, .limit, .statementDay, .dueDay, .amount]
        default: [.provider] + (isOther ? [.name] : []) + [.amount]
        }
    }

    var stepIndex: Int { steps.firstIndex(of: step) ?? 0 }
    var isLast: Bool { type != nil && step == steps.last }
    /// The default wallet is where spending lands, which a card or an investment never is.
    var asksForDefault: Bool { step == .amount && type != nil && type != .credit && type != .investment }

    var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    var canContinue: Bool {
        switch step {
        case .name: !trimmedName.isEmpty
        case .limit: limit > 0
        default: true
        }
    }

    func pick(_ type: Account.AccountType) {
        self.type = type
        (provider, isOther, network, statementDay, dueDay) = (nil, false, nil, nil, nil)
        (limit, amount, isPrinted, isDefault) = (0, 0, true, false)
        color = Self.typeColors[type] ?? ""
        (name, autoName, cashName) = ("", "", nil)
        if type == .cash { pickCashName(Self.cashNames[0]) }
        goesForward = true
        step = steps[0]
    }

    func pick(_ icon: WalletIcon) {
        provider = icon
        if type == .credit, let issuer = Self.issuers.first(where: { $0.id == icon.id }) { color = issuer.color }
        rename(Self.label(of: icon))
        moveOn()
    }

    func pickOther() {
        isOther = true
        next()
    }

    func pickCashName(_ label: String) {
        cashName = label
        name = ""
        rename(label)
    }

    func pickNetwork(_ id: String) {
        network = id
        if let provider, let label = Self.networks.first(where: { $0.id == id })?.label { rename("\(provider.name) \(label)") }
        moveOn()
    }

    func pickDay(_ day: Int) {
        if step == .statementDay { statementDay = day } else { dueDay = day }
        moveOn()
    }

    /// A name typed by hand stays.
    private func rename(_ base: String) {
        guard let type, trimmedName.isEmpty || name == autoName else { return }
        var free = base, number = 2
        while nameTaken(free, type) { (free, number) = ("\(base) \(number)", number + 1) }
        (name, autoName) = (free, free)
    }

    /// The name field was left.
    func finishTyping() {
        name = trimmedName.isEmpty ? autoName : trimmedName
        if name != autoName { cashName = nil }
    }

    private func moveOn() {
        isMovingOn = true
        Task {
            try? await Task.sleep(for: .seconds(0.43))
            isMovingOn = false
            next()
        }
    }

    func next() {
        guard canContinue, !isLast, !isMovingOn else { return }
        goesForward = true
        step = steps[stepIndex + 1]
    }

    /// One step back, keeping what is filled in; back at the logos the choice starts over. False when there is nothing before it.
    func back() -> Bool {
        guard let type else { return false }
        guard !isMovingOn, !isSaving else { return true }
        goesForward = false
        if stepIndex == 0 {
            self.type = nil
        } else if steps[stepIndex - 1] == .provider {
            pick(type)
            goesForward = false
        } else {
            step = steps[stepIndex - 1]
        }
        return true
    }

    // MARK: Card

    /// Card colour now: the issuer's for cards, the brand's for everything else with a logo, or the pick.
    var cardColor: Color {
        if let provider, type != .credit { return provider.color }
        return Color(hex: color)
    }

    var symbol: String { provider?.id == "emas" ? "dollarsign.circle" : (type ?? .bank).cardSymbol }

    // MARK: Amount

    /// The figure on the card and on the number pad: a card's limit until its last question.
    var figure: Int {
        get { type == .credit && step != .amount ? limit : amount }
        set { if type == .credit, step != .amount { limit = newValue } else { amount = newValue } }
    }

    var quickAmounts: [Int] {
        if step == .limit { return [5_000_000, 10_000_000, 20_000_000, 50_000_000] }
        return type == .investment ? [1_000_000, 5_000_000, 10_000_000, 50_000_000] : [100_000, 500_000, 1_000_000, 5_000_000]
    }

    // MARK: Save

    var wallet: NewWallet? {
        guard let type else { return nil }
        let isCredit = type == .credit
        return NewWallet(
            name: trimmedName.isEmpty ? L("Dompet baru") : trimmedName,
            type: type,
            balance: Double(amount),
            icon: type == .cash ? "cash" : provider?.id,
            // Brand colours come with the logo; cards and "Lainnya" keep the colour on the card.
            color: isCredit || provider == nil ? color : nil,
            creditLimit: isCredit ? Double(limit) : nil,
            dueDate: isCredit ? dueDay.map(String.init) : nil,
            statementDay: isCredit ? statementDay : nil,
            cardNetwork: isCredit ? network : nil,
            openingUnbilledUntil: isCredit && amount > 0 && !isPrinted
                ? statementDay.map { CreditStatement.nextCutoffString(statementDay: $0) } : nil,
            isDefault: !isCredit && isDefault
        )
    }
}
