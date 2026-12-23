import Foundation
import Observation

/// Everything that can change on a wallet's page. Simpan saves it together. Type, bank and card network stay as they are.
struct WalletEdit: Equatable {
    var name: String
    /// Hex without #; nil is the brand's own colour.
    var color: String?
    /// Not for a card: its debt is the two bills below.
    var balance: Int
    /// Card only: what is still owed on the printed bill, and the running bill after it.
    var billed = 0
    var running = 0
    var limit: Int
    var dueDay: Int?
    var statementDay: Int?
    var isDefault: Bool

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var debt: Int { billed + running }

    init(_ account: Account, billed: Double? = nil, running: Double? = nil) {
        name = account.name
        color = account.color
        balance = Int(account.balance.rounded())
        limit = Int((account.creditLimit ?? 0).rounded())
        dueDay = account.dueDay
        statementDay = account.statementDay
        isDefault = account.isDefault
        guard account.isCreditCard else { return }
        // without a statement the whole debt counts as the printed bill
        self.billed = Int((billed ?? account.balance).rounded())
        self.running = Int((running ?? 0).rounded())
    }

    /// The same changes on a wallet that was reloaded meanwhile: what the user did not touch takes the new value.
    func rebased(from old: WalletEdit, to new: WalletEdit) -> WalletEdit {
        var result = new
        func keep<Value: Equatable>(_ field: WritableKeyPath<WalletEdit, Value>) {
            if self[keyPath: field] != old[keyPath: field] { result[keyPath: field] = self[keyPath: field] }
        }
        keep(\.name); keep(\.color); keep(\.balance); keep(\.billed); keep(\.running)
        keep(\.limit); keep(\.dueDay); keep(\.statementDay); keep(\.isDefault)
        return result
    }

    /// The balance to store. An amount nobody changed keeps its exact value, so rounding never logs an adjustment.
    func newBalance(for account: Account, from saved: WalletEdit) -> Double {
        if account.isCreditCard { return account.balance + Double(debt - saved.debt) }
        return balance == saved.balance ? account.balance : Double(balance)
    }

    /// The wallet as it will look once saved.
    func applied(to account: Account, from saved: WalletEdit) -> Account {
        Account(id: account.id, name: name, type: account.type, icon: account.icon, isArchived: account.isArchived, isDefault: isDefault,
                openingBalance: account.openingBalance, currentBalance: newBalance(for: account, from: saved),
                creditLimit: account.isCreditCard && limit > 0 ? Double(limit) : account.creditLimit, dueDate: dueDay.map(String.init) ?? account.dueDate,
                subscriptionsTotal: account.subscriptionsTotal, statementDay: statementDay, color: color, cardNetwork: account.cardNetwork,
                openingUnbilledUntil: account.openingUnbilledUntil, openedAt: account.openedAt)
    }
}

/// The page's unsaved changes, shared by the page, its star in the toolbar and Simpan.
@MainActor @Observable
final class WalletDraft {
    private(set) var saved: WalletEdit
    var current: WalletEdit
    /// The wallet as it was when Simpan was tapped. The page shows it until everything is stored, so a change is never
    /// counted twice while the reload comes in.
    var saving: Account?

    var isSaving: Bool { saving != nil }

    var isDirty: Bool { current != saved }

    init(_ edit: WalletEdit) { (saved, current) = (edit, edit) }

    /// The wallet changed underneath, e.g. its bill was paid. While saving, the change is the draft's own.
    func follow(_ new: WalletEdit) {
        guard !isSaving, new != saved else { return }
        current = current.rebased(from: saved, to: new)
        saved = new
    }

    func markSaved(_ edit: WalletEdit) { saved = edit }
    func discard() { current = saved }
}
