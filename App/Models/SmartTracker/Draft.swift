import Foundation

/// A transaction waiting to be checked ("Konfirmasi transaksi"). Nothing is saved until the user agrees.
/// Drafts live on the device (JSON file); the raw sentence is never stored, only what was understood.
struct Draft: Identifiable, Codable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        case expense, income
        /// Between two wallets, including top ups and deposits into an investment wallet.
        case transfer
        /// A card bill paid from outside Saku.
        case cardPayment
    }

    enum Reader: String, Codable { case ai, rules }

    enum Source: String, Codable {
        case typed, voice, siri, share, notification, photo
    }

    var id = UUID()
    var kind: Kind = .expense
    var amount: Double?
    /// What the user called it ("Kopi"); for unreadable input, their own words.
    var title = ""
    /// The wallet money leaves (expense, transfer, card payment) or arrives in (income).
    var accountId: String?
    /// Transfer destination (a wallet or investment wallet); the card for a card payment.
    var counterpartyAccountId: String?
    var categoryId: String?
    var date = Date()
    var source: Source = .typed
    var createdAt = Date()
    /// Where it came from in words, e.g. the bank app of a notification ("BCA").
    var sourceName: String?
    /// "Mirip dengan transaksi …" warning from the duplicate check.
    var duplicateNote: String?
    /// Something Saku could not see in a picture ("Tanggal tidak terlihat"); the user is asked to check it.
    var note: String?
    /// The sentence could not be understood; `title` holds the original text.
    var isUnreadable = false
    /// Investment deposit wanted but no investment wallet to receive it.
    var needsInvestmentWallet = false
    /// Who read the text into this draft: the language model or the on-device rules. Nil for drafts from before AI-first.
    var reader: Reader?
    /// Why the rules read it when AI was expected ("tidak ada koneksi", "AI terlalu lama", ...); shown as "Dibaca tanpa AI".
    var fallbackReason: String?
    /// The original text of a notification or Siri draft, kept on this phone until the draft is saved or dropped (at most
    /// 30 days), so "Pindai ulang dengan AI" can read it again.
    var rawText: String?
    /// The picture a photo draft was read from, kept on this phone (`DraftImageStore`) so the card can open it again.
    var imageId: UUID?
    /// An early salary: nil = the user has not been asked yet, true = start the period on this date, false = keep it.
    var startsPeriod: Bool?
    /// 0% installment months chosen on the draft (card expenses only); applied when the draft is confirmed.
    var installmentMonths: Int?
    /// Also a recurring bill; applied when the draft is confirmed. Excludes an installment.
    var repeatFrequency: CardSubscription.Frequency?

    var expiresAt: Date { Calendar.current.date(byAdding: .day, value: 30, to: createdAt) ?? createdAt }

    /// The name that goes into the transaction. Empty means the user cleared it, so the save
    /// keeps it empty instead of filling a default back in (BUG-38).
    var savedTitle: String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// What still blocks saving, in the order the editor asks for it.
    enum Missing: Equatable { case amount, account, counterparty, category }

    var missing: [Missing] {
        var result: [Missing] = []
        if (amount ?? 0) <= 0 { result.append(.amount) }
        // a card bill with no source wallet was paid outside Saku; it only lowers the card's debt
        if accountId == nil && kind != .cardPayment { result.append(.account) }
        if (kind == .transfer || kind == .cardPayment) && counterpartyAccountId == nil { result.append(.counterparty) }
        if (kind == .expense || kind == .income) && categoryId == nil { result.append(.category) }
        return result
    }

    /// A copy with the main wallet filled in when the words named none. Only for showing, checking and saving: the stored
    /// `accountId` stays nil, because a bill notification without a wallet has to match any wallet, and because the choice
    /// has to follow when another wallet becomes the main one. A card bill without a wallet was paid outside Sakuu.
    func resolved(with accounts: [Account]) -> Draft {
        guard accountId == nil, kind != .cardPayment,
              let main = accounts.first(where: { $0.isDefault && $0.isActive && !$0.isInvestment }),
              main.id != counterpartyAccountId else { return self }
        var copy = self
        copy.accountId = main.id
        return copy
    }

    /// Ready for one-tap save; "Simpan semua" only takes these.
    var isComplete: Bool { missing.isEmpty && !isUnreadable }
}
