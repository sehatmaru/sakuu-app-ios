import Foundation
import SwiftUI
import UserNotifications

/// The "Konfirmasi transaksi" queue and what Saku learned from corrections. Everything lives on the device
/// (one JSON file); the raw sentence is never kept, only the draft that came out of it. Drafts expire
/// after 30 days. Siri, Shortcuts and the share extension add to the same file.
@MainActor
final class DraftStore: ObservableObject {
    static let shared = DraftStore()

    @Published private(set) var drafts: [Draft] = []
    /// Notifications that are already recorded; the queue shows them for 7 days (Enhancement 3, K5, K10).
    @Published private(set) var notices: [SkippedNotice] = []
    /// A draft the queue should open in the editor as soon as it appears ("Isi manual" in the quick result).
    @Published var editRequest: UUID?
    /// Wallets, categories and recent transactions, kept for parsing offline and the duplicate check.
    @Published private(set) var accounts: [Account] = []
    @Published private(set) var categories: [Category] = []
    /// Bank and e-wallet apps whose notifications have reached Saku (shown as "Sudah terhubung").
    @Published private(set) var connectedApps: [String] = []
    private var recent: [Transaction] = []
    /// Card installments and registered recurring bills, read only for the "already recorded" match.
    private var installments: [CardInstallment] = []
    private var subscriptions: [CardSubscription] = []

    private struct Snapshot: Codable {
        var drafts: [Draft] = []
        /// Skipped notices; optional so older files still load (Enhancement 3).
        var notices: [SkippedNotice]?
        var accounts: [Account] = []
        var categories: [Category] = []
        var connectedApps: [String] = []
    }

    var isGuest = false

    private let fileURL: URL

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultURL
        load()
    }

    /// App Group container when the app has one (so the share extension can write too), else Application Support.
    private static var defaultURL: URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SmartTracker.appGroup)
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("smart-tracker.json")
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL), let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        // card bills are paid by hand in Saku; an older draft of that kind becomes one to fill in manually
        drafts = snapshot.drafts.map { draft in
            guard draft.kind == .cardPayment else { return draft }
            var copy = draft
            copy.kind = .expense
            copy.isUnreadable = true
            copy.accountId = nil
            copy.counterpartyAccountId = nil
            return copy
        }
        accounts = snapshot.accounts
        categories = snapshot.categories
        connectedApps = snapshot.connectedApps
        notices = snapshot.notices ?? []
        purgeExpired()
    }

    private func persist() {
        let snapshot = Snapshot(drafts: drafts, notices: notices, accounts: accounts, categories: categories, connectedApps: connectedApps)
        if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: fileURL, options: .atomic) }
        updateBadge()
        DraftReminder.reschedule(drafts)
        clearNotificationsIfDone()
    }

    /// No drafts left: their notifications have nothing to open any more.
    private func clearNotificationsIfDone() {
        guard drafts.isEmpty else { return }
        Task { await DraftNotifier.clear(ifStill: { self.drafts.isEmpty }) }
    }

    func rescheduleReminder() { DraftReminder.reschedule(drafts) }

    /// Drafts the user never handled are dropped after 30 days; skipped notices once their day is over (K10).
    func purgeExpired(now: Date = Date()) {
        let kept = drafts.filter { $0.expiresAt > now }
        let keptNotices = notices.filter { $0.expiresAt > now }
        if kept.count != drafts.count { drafts = kept }
        if keptNotices.count != notices.count { notices = keptNotices }
        if kept.count != drafts.count || keptNotices.count != notices.count { persist() }
        DraftImageStore.prune(keeping: Set(drafts.compactMap(\.imageId)))
    }

    /// Removes the pictures of drafts that are gone. Waits a little after a discard so Urungkan still finds its picture.
    func pruneImages(after seconds: Double = 0) {
        Task {
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            DraftImageStore.prune(keeping: Set(drafts.compactMap(\.imageId)))
        }
    }

    /// Drafts that disappear within three days, for the in-app notice.
    var expiringSoon: Int {
        let limit = Calendar.current.date(byAdding: .day, value: 3, to: Date()) ?? Date()
        return drafts.filter { $0.expiresAt < limit }.count
    }

    private func updateBadge() {
        UNUserNotificationCenter.current().setBadgeCount(drafts.count)
    }

    // MARK: Reference data

    /// A draft made in one workspace and opened after switching points at wallets and categories that do not exist here
    /// (the server would refuse them). Those picks are cleared so the person chooses again (Backlog 20, A7 "draf pilih ulang").
    func dropChoicesNotHere() {
        let accountIds = Set(accounts.map(\.id)), categoryIds = Set(categories.map(\.id))
        var changed = false
        for index in drafts.indices {
            if let id = drafts[index].accountId, !accountIds.contains(id) { drafts[index].accountId = nil; changed = true }
            if let id = drafts[index].counterpartyAccountId, !accountIds.contains(id) { drafts[index].counterpartyAccountId = nil; changed = true }
            if let id = drafts[index].categoryId, !categoryIds.contains(id) { drafts[index].categoryId = nil; changed = true }
        }
        if changed { persist() }
    }

    /// Reloads wallets, categories and recent transactions; keeps the old ones when offline.
    func refreshReferenceData(userId: String) async {
        async let accountsTask = SupabaseRepository.shared.fetchAccounts(userId: userId)
        async let categoriesTask = SupabaseRepository.shared.fetchCategories()
        async let transactionsTask = TransactionStore.shared.fetchAll(userId: userId)
        let fetchedAccounts = try? await accountsTask
        let fetchedCategories = try? await categoriesTask
        if let fetchedAccounts { accounts = fetchedAccounts }
        if let fetchedCategories { categories = fetchedCategories }
        if fetchedAccounts != nil, fetchedCategories != nil { dropChoicesNotHere() }
        if let fetched = try? await transactionsTask { recent = fetched }
        // Installments and registered bills, read only for the "already recorded" match (Enhancement 3).
        let cardIds = accounts.filter(\.isCreditCard).map(\.id)
        if !cardIds.isEmpty, let fetched = try? await SupabaseRepository.shared.fetchInstallments(accountIds: cardIds) {
            installments = fetched
        }
        let accountIds = accounts.map(\.id)
        if !accountIds.isEmpty, let fetched = try? await SupabaseRepository.shared.fetchSubscriptions(accountIds: accountIds) {
            subscriptions = fetched
        }
        persist()
        recheckDuplicates()
    }

    /// Reference data without the network (tests).
    func seedReferenceData(accounts: [Account]? = nil, recent: [Transaction]? = nil,
                           installments: [CardInstallment]? = nil, subscriptions: [CardSubscription]? = nil) {
        if let accounts { self.accounts = accounts }
        if let recent { self.recent = recent }
        if let installments { self.installments = installments }
        if let subscriptions { self.subscriptions = subscriptions }
    }

    var context: SmartParser.Context {
        SmartParser.Context(accounts: accounts, categories: categories)
    }

    // MARK: Adding

    /// Reads a sentence and queues what it finds. Returns the new drafts.
    @discardableResult
    func add(text: String, source: Draft.Source) -> [Draft] {
        // the words stay on the phone (shown on the card; Siri and notification drafts can also be read again with AI)
        add(SmartParser.parse(text, source: source, context: context).map { draft in
            var draft = draft
            draft.rawText = text
            return draft
        })
    }

    /// The language model's reading of a text (the server checks the allowance); `.unavailable(.failed)` when AI is off or for a guest.
    func aiRead(_ text: String, source: Draft.Source, onRequest: Bool = false) async -> RemoteSmartParser.Outcome {
        guard RemoteSmartParser.isAvailable else { return .unavailable(.failed) }
        return await RemoteSmartParser.parse(text, source: source, onRequest: onRequest, context: context)
    }

    /// `noTransaction`: AI read the text and found nothing to record, so the draft is probably not a transaction.
    enum RescanResult { case done, outOfQuota, failed, noTransaction }

    /// Drafts the rules read because AI could not: marks why, for "Dibaca tanpa AI".
    static func markFallback(_ drafts: inout [Draft], _ why: RemoteSmartParser.Fallback) {
        for i in drafts.indices { drafts[i].reader = .rules; drafts[i].fallbackReason = why.reason }
    }

    /// "Pindai ulang dengan AI": the saved original text of a draft (a sentence, a notification, or the text read from a picture) is read again; the draft takes
    /// the AI's reading (more than one transaction in it adds the rest as new drafts). Nothing changes when AI fails.
    func rescan(_ id: UUID) async -> RescanResult {
        guard let index = drafts.firstIndex(where: { $0.id == id }), let text = drafts[index].rawText else { return .failed }
        switch await aiRead(text, source: drafts[index].source, onRequest: true) {
        case .outOfQuota: return .outOfQuota
        case .unavailable(.empty): return .noTransaction
        case .unavailable: return .failed
        case .drafts(let read):
            guard let slot = drafts.firstIndex(where: { $0.id == id }) else { return .failed }
            var first = read[0]
            let old = drafts[slot]
            first.id = old.id
            first.createdAt = old.createdAt
            first.sourceName = old.sourceName
            first.rawText = old.rawText
            drafts[slot] = first
            var extra = Array(read.dropFirst())
            for i in extra.indices { extra[i].sourceName = old.sourceName; extra[i].rawText = old.rawText }
            drafts.insert(contentsOf: extra, at: slot + 1)
            persist()
            return .done
        }
    }

    @discardableResult
    func add(_ new: [Draft]) -> [Draft] {
        let marked = new.map { draft -> Draft in
            var draft = withDuplicateNote(draft)
            if draft.reader == nil { draft.reader = .rules }
            return draft
        }
        drafts.insert(contentsOf: marked, at: 0)
        persist()
        for d in marked { Analytics.track(.draftCreated, ["way": .string(Analytics.wayName(d.source)), "engine": d.reader == .ai ? "ai" : "local"]) }
        return marked
    }

    func update(_ draft: Draft) {
        guard let index = drafts.firstIndex(where: { $0.id == draft.id }) else { return }
        drafts[index] = withDuplicateNote(draft)
        persist()
    }

    /// Puts a draft back where it was (Urungkan), newest first like the rest.
    func restore(_ draft: Draft) {
        guard !drafts.contains(where: { $0.id == draft.id }) else { return }
        let index = drafts.firstIndex { $0.createdAt < draft.createdAt } ?? drafts.count
        drafts.insert(draft, at: index)
        persist()
    }

    // MARK: Already recorded (Enhancement 3)

    /// Queues what a notification produced: a draft that is already recorded as a running installment
    /// or an active recurring bill is kept as a skipped notice instead (K1, K5).
    @discardableResult
    func addFromNotification(_ new: [Draft], appName: String) -> (added: Int, skipped: Int) {
        var added: [Draft] = []
        for var draft in new {
            if draft.sourceName == nil { draft.sourceName = appName }
            if let match = AlreadyRecorded.match(draft: draft, installments: runningInstallments,
                                                 subscriptions: subscriptions, recent: recent) {
                notices.insert(SkippedNotice(draft: draft, match: match), at: 0)
            } else {
                added.append(draft)
            }
        }
        if !added.isEmpty {
            drafts.insert(contentsOf: added.map { var d = withDuplicateNote($0); if d.reader == nil { d.reader = .rules }; return d }, at: 0)
        }
        persist()
        return (added.count, new.count - added.count)
    }

    /// "Batalkan" on a skipped notice: the notification becomes a draft again, like before (K5).
    func cancelNotice(_ notice: SkippedNotice) {
        guard let index = notices.firstIndex(where: { $0.id == notice.id }) else { return }
        add([notices.remove(at: index).draft])
    }

    /// "Mengerti": the notice is read and gone for good.
    func dismissNotice(_ notice: SkippedNotice) {
        notices.removeAll { $0.id == notice.id }
        persist()
    }

    /// The other way around (K6): a recurring bill just posted its transaction, so waiting notification
    /// drafts that match it are skipped with the same notice.
    func skipWaitingDrafts(billName: String, amount: Double, accountId: String, billingDate: Date) {
        let calendar = Calendar.current
        var skipped: [SkippedNotice] = []
        drafts.removeAll { draft in
            guard draft.source == .notification, let draftAmount = draft.amount,
                  abs(draftAmount - amount) < AlreadyRecorded.billTolerance,
                  draft.accountId == nil || draft.accountId == accountId,
                  AlreadyRecorded.within(days: AlreadyRecorded.dayWindow, of: billingDate, draft.date, calendar)
            else { return false }
            skipped.append(SkippedNotice(draft: draft, match: .bill(name: billName)))
            return true
        }
        if !skipped.isEmpty {
            notices.insert(contentsOf: skipped, at: 0)
            persist()
        }
    }

    /// The installments still running now, read only for the match (K1, K13: paid-off plans are not here).
    private var runningInstallments: [RunningInstallment] {
        RunningInstallments.compute(installments: installments, transactions: recent, accounts: accounts, periodEnd: Date())
    }

    func discard(_ id: UUID, tracked: Bool = true) {
        if tracked, let d = drafts.first(where: { $0.id == id }) { Analytics.track(.draftDiscarded, ["way": .string(Analytics.wayName(d.source))]) }
        drafts.removeAll { $0.id == id }
        persist()
        pruneImages(after: 75)
    }

    /// Text and pictures shared from other apps become drafts; the inbox is emptied so the raw text is not kept.
    /// AI reads first when it is on (rules as the fallback, 4 s each); the share extension already told the user.
    func ingestSharedText() {
        purgeExpired()
        clearNotificationsIfDone()
        let texts = ShareInbox.drain()
        guard !texts.isEmpty else { return }
        Task { for text in texts { await ingestShared(text) } }
    }

    /// Text read from a picture handed over by a Shortcut; returns how many drafts joined the queue.
    func ingestPhoto(lines: [String], imageId: UUID? = nil) async -> (drafts: [Draft], outOfQuota: Bool) {
        let before = drafts.count
        let out = await ingestShared(ShareInbox.photoMark + lines.joined(separator: "\n"), imageId: imageId)
        return (Array(drafts.prefix(max(0, drafts.count - before))), out)
    }

    /// True when the AI allowance was used up while reading.
    @discardableResult private func ingestShared(_ text: String, imageId: UUID? = nil) async -> Bool {
        let isPhoto = text.hasPrefix(ShareInbox.photoMark)
        var rules: [Draft]
        let body: String
        if isPhoto {
            // text read from a shared picture (the picture itself never reached the app); reading pictures is Saku Plus
            guard PlusStore.cachedIsPlus else { return false }
            let lines = text.dropFirst(ShareInbox.photoMark.count).components(separatedBy: "\n")
            rules = ImageParser.parse(lines: lines, context: context).drafts
            body = lines.joined(separator: "\n")
        } else {
            rules = SmartParser.parse(text, source: .share, context: context)
            body = text
        }
        for i in rules.indices { rules[i].reader = .rules }
        // the words (and the picture, when there is one) stay with the draft so the card can show them
        let keep: (Draft) -> Draft = { var d = $0; if !body.isEmpty { d.rawText = body }; d.imageId = imageId; return d }
        rules = rules.map(keep)
        var outOfQuota = false
        if RemoteSmartParser.isAvailable, !body.isEmpty {
            switch await aiRead(body, source: isPhoto ? .photo : .share) {
            case .drafts(let remote): add(remote.map(keep)); return false
            case .outOfQuota: outOfQuota = true; Self.markFallback(&rules, .quota)
            case .unavailable(let why): Self.markFallback(&rules, why)
            }
        }
        if !rules.isEmpty { add(rules) }
        return outOfQuota
    }

    // MARK: Duplicates

    /// "Mirip dengan transaksi …": same amount, same wallet, same day as a saved transaction or another draft.
    func duplicateNote(for draft: Draft) -> String? {
        guard let amount = draft.amount, let accountId = draft.accountId else { return nil }
        let calendar = Calendar.current
        if let match = recent.first(where: {
            $0.accountId == accountId && abs($0.amount - amount) < 0.5 && calendar.isDate($0.date, inSameDayAs: draft.date)
                && $0.type != .adjustment
        }) {
            return L("Mirip dengan transaksi %@ %@ (%@)", match.displayNote ?? L("tanpa catatan"), amount.formattedAsCurrency(),
                     Self.dayFormat.string(from: match.date))
        }
        if drafts.contains(where: {
            $0.id != draft.id && $0.resolved(with: accounts).accountId == accountId && $0.amount == amount && calendar.isDate($0.date, inSameDayAs: draft.date)
        }) {
            return L("Mirip dengan draf lain di daftar ini")
        }
        return nil
    }

    private func withDuplicateNote(_ draft: Draft) -> Draft {
        var copy = draft
        copy.duplicateNote = duplicateNote(for: draft.resolved(with: accounts))
        return copy
    }

    private func recheckDuplicates() {
        drafts = drafts.map { withDuplicateNote($0) }
    }

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d MMM"
        f.locale = AppLanguage.locale
        return f
    }()

    // MARK: Saving

    enum SaveError: Error { case incomplete, noUser }

    /// Writes the draft as a real transaction, then remembers the user's choices for next time.
    /// Returns the new transaction's id so a save can be undone.
    @discardableResult
    func save(_ saved: Draft, userId: String) async throws -> String? {
        // stamped with the chosen day and the time the draft arrived, not the time it is saved
        var draft = saved
        draft.date = saved.date.atTime(of: saved.createdAt)
        guard draft.isComplete, let amount = draft.amount else { throw SaveError.incomplete }
        if draft.kind == .cardPayment && draft.accountId == nil { try await saveOutsideCardPayment(draft); return nil }
        guard let accountId = draft.accountId else { throw SaveError.incomplete }
        Analytics.way = Analytics.wayName(draft.source)
        defer { Analytics.way = nil }
        let repo = SupabaseRepository.shared
        let account = accounts.first { $0.id == accountId }
        let created: Transaction
        switch draft.kind {
        case .expense, .income:
            created = try await repo.createTransaction(
                accountId: accountId, categoryId: draft.categoryId, amount: amount,
                type: draft.kind == .income ? .income : .expense, description: draft.savedTitle, note: nil,
                date: draft.date, userId: userId, isCreditAccount: account?.isCreditCard ?? false,
                startsPeriod: draft.startsPeriod == true)
        case .transfer, .cardPayment:
            guard let counterparty = draft.counterpartyAccountId else { throw SaveError.incomplete }
            created = try await repo.createTransfer(primaryAccountId: accountId, counterpartyAccountId: counterparty, amount: amount,
                                              description: draft.savedTitle, note: nil, date: draft.date)
        }
        if draft.kind == .expense { await applyPlans(of: draft, to: created, account: account) }
        Analytics.track(.draftSaved, ["way": .string(Analytics.wayName(draft.source))])
        discard(draft.id, tracked: false)
        NotificationCenter.default.post(name: .dataDidChange, object: nil)
        return created.id
    }

    /// The installment or recurring bill chosen on the draft, set now that the transaction exists (TC9). The expense is saved
    /// either way: a plan that fails stays off and the user can add it from Detail transaksi.
    private func applyPlans(of draft: Draft, to created: Transaction, account: Account?) async {
        let repo = SupabaseRepository.shared
        if let months = draft.installmentMonths, let account, account.isCreditCard {
            let from = InstallmentConversion.startsFrom(purchaseDate: created.date, card: account)
            do { try await repo.createInstallment(accountId: account.id, transactionId: created.id, months: months, startsFrom: from) }
            catch { print("❌ draft installment failed: \(error)") }
        }
        if let frequency = draft.repeatFrequency, let account {
            let calendar = Calendar.current
            let component: Calendar.Component = frequency == .yearly ? .year : .month
            let today = calendar.startOfDay(for: Date())
            var next = calendar.startOfDay(for: created.date)
            repeat { next = calendar.date(byAdding: component, value: 1, to: next) ?? next } while next < today
            do {
                let bill = try await repo.createSubscription(accountId: account.id, name: draft.savedTitle ?? "Tagihan", amount: created.amount,
                                                             frequency: frequency, nextBillingDate: CardInstallment.dateOnly.string(from: next),
                                                             categoryId: draft.categoryId, note: nil, sourceTransactionId: created.id)
                await NotificationManager.shared.schedule(for: bill)
            } catch { print("❌ draft recurring bill failed: \(error)") }
        }
    }

    /// Saves a draft that was never queued (the quick result sheet): same as `save`, nothing to remove from the queue.
    func saveImmediately(_ draft: Draft, userId: String) async throws {
        _ = try await save(draft, userId: userId)
    }

    /// A card bill paid from outside Saku (no source wallet named): lowers the card's debt only.
    func saveOutsideCardPayment(_ draft: Draft) async throws {
        guard let amount = draft.amount, let card = draft.counterpartyAccountId else { throw SaveError.incomplete }
        try await SupabaseRepository.shared.createCardPayment(cardId: card, amount: amount, note: draft.savedTitle, date: draft.date)
        discard(draft.id)
        NotificationCenter.default.post(name: .dataDidChange, object: nil)
    }

    func noteConnected(app: String) {
        guard !app.isEmpty, !connectedApps.contains(app) else { return }
        connectedApps.append(app)
        persist()
    }

    func forgetEverything() {
        drafts = []
        DraftImageStore.removeAll()
        connectedApps = []
        NotificationFilter.clearRecent()
        persist()
    }

    /// Signing out: nothing of this account stays on the device for the next one.
    func reset() {
        AIQuotaStore.shared.reset()
        drafts = []
        DraftImageStore.removeAll()
        accounts = []
        categories = []
        connectedApps = []
        recent = []
        NotificationFilter.clearRecent()
        persist()
    }
}

enum SmartTracker {
    static let appGroup = ShareInbox.appGroup
}
