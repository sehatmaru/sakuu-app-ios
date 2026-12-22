import Foundation
import UserNotifications

final class NotificationManager: @unchecked Sendable {
    static let shared = NotificationManager()
    private init() {}

    /// Which Workspace an account or subscription belongs to, set by `ReminderSync` when the person has shared ones.
    /// The text then names it and a tap can open it (T4). Personal items have no tag, so their text stays as it was.
    struct SpaceTag: Sendable { let id: String; let name: String }
    private let tagLock = NSLock()
    nonisolated(unsafe) private var tags: [String: SpaceTag] = [:]
    func setTags(_ new: [String: SpaceTag]) { tagLock.lock(); tags = new; tagLock.unlock() }
    private func tag(_ key: String) -> SpaceTag? { tagLock.lock(); defer { tagLock.unlock() }; return tags[key] }

    func requestPermissionIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        NotificationPrefs.setAll(granted)
        await PushRegistration.refresh()
        Analytics.track(.notificationPermission, ["result": granted ? "granted" : "denied"])
    }

    /// Switch off: whatever this type still has waiting goes. Switch on: the next Beranda load schedules it again.
    func removePending(for kind: NotificationKind) async {
        guard let prefix = kind.pendingPrefix else { return }
        let center = UNUserNotificationCenter.current()
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// Drops every reminder still waiting (account reset).
    func cancelAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }

    private func identifier(for sub: CardSubscription) -> String {
        "subscription-\(sub.id)"
    }

    /// Three days before a renewal, so there's still time to cancel it.
    func schedule(for sub: CardSubscription) async {
        guard sub.isActive, let billingDate = sub.nextBillingDateAsDate else { return }
        let body = L("Diperpanjang 3 hari lagi sebesar %@. Batalkan dulu kalau sudah tidak dipakai.", sub.amount.formattedAsCurrency())
        await add(id: identifier(for: sub), title: L("Langganan: %@", sub.name), body: body, daysBefore: 3, date: billingDate, space: tag(sub.id))
    }

    /// Card bills still owed: a reminder three days and one day before the due date.
    func resyncCardDue(cards: [Account], statements: [CreditStatement]) async {
        let center = UNUserNotificationCenter.current()
        let stale = await center.pendingNotificationRequests().map(\.identifier)
            .filter { $0.hasPrefix("card-due-") || $0.hasPrefix(Self.latePrefix) }
        center.removePendingNotificationRequests(withIdentifiers: stale)
        let store = BillReminderStore()
        for (card, statement) in zip(cards, statements) where statement.remaining >= 1 {
            await scheduleLateReminder(card: card, statement: statement, store: store)
            let amount = statement.remaining.formattedAsCurrency()
            await add(id: "card-due-\(card.id)-3", title: L("Tagihan %@", card.name),
                      body: L("%@ jatuh tempo 3 hari lagi.", amount), daysBefore: 3, date: statement.dueDate, space: tag(card.id))
            await add(id: "card-due-\(card.id)-1", title: L("Tagihan %@", card.name),
                      body: L("%@ jatuh tempo besok.", amount), daysBefore: 1, date: statement.dueDate, space: tag(card.id))
        }
        // The statement after this one: set now, so a card still gets reminded when the app isn't opened between
        // its cut-off and its due date. The amount isn't known yet, so the text sends the user to the app.
        for (card, statement) in zip(cards, statements) where card.balance >= 1 {
            let day = TransactionDates.dayMonth.string(from: statement.nextDueDate)
            await add(id: "card-due-next-\(card.id)-3", title: L("Tagihan %@", card.name),
                      body: L("Jatuh tempo %@. Buka Sakuu untuk melihat jumlahnya.", day), daysBefore: 3, date: statement.nextDueDate, space: tag(card.id))
            await add(id: "card-due-next-\(card.id)-1", title: L("Tagihan %@", card.name),
                      body: L("Jatuh tempo besok. Buka Sakuu untuk melihat jumlahnya."), daysBefore: 1, date: statement.nextDueDate, space: tag(card.id))
        }
    }

    static let latePrefix = "card-late-"
    static let lateCategory = "CARD_LATE"
    static let recordAction = "CARD_LATE_RECORD"
    static let notYetAction = "CARD_LATE_NOT_YET"

    /// "Sudah kamu bayar?" the morning after the due date; once overdue, only the wake-up the
    /// user asked for with "Belum".
    private func scheduleLateReminder(card: Account, statement: CreditStatement, store: BillReminderStore) async {
        let fireDay: Date
        let daysBefore: Int
        if statement.status == .overdue {
            guard let until = store.snoozedUntil(card: card.id, statementDate: statement.statementDate) else { return }
            fireDay = until
            daysBefore = 0
        } else {
            fireDay = statement.dueDate
            daysBefore = -1
        }
        let text = Self.lateText(card: card, statement: statement)
        await add(id: Self.latePrefix + card.id, title: text.title, body: text.body,
                  daysBefore: daysBefore, date: fireDay, category: Self.lateCategory,
                  userInfo: Self.lateInfo(cardId: card.id, statementDate: statement.statementDate), space: tag(card.id))
    }

    static func lateText(card: Account, statement: CreditStatement) -> (title: String, body: String) {
        (L("Tagihan %@", card.name),
         L("%@ jatuh tempo %@ dan belum tercatat lunas. Sudah kamu bayar?", statement.remaining.formattedAsCurrency(),
           TransactionDates.dayMonth.string(from: statement.dueDate)))
    }

    private static func lateInfo(cardId: String, statementDate: Date) -> [String: Any] {
        ["cardId": cardId, "statementDate": statementDate.timeIntervalSince1970]
    }

    /// "Belum": stay quiet until tomorrow 09:00 and ask again then.
    func snoozeLateReminder(cardId: String, statementDate: Date, title: String, body: String, spaceId: String? = nil) async {
        let wake = BillReminderStore.tomorrowMorning()
        BillReminderStore().snooze(card: cardId, statementDate: statementDate, until: wake)
        // "Ingatkan besok" only works with notifications on, so ask right when the user wants one.
        await requestPermissionIfNeeded()
        // the title already names the Workspace; only the id has to travel again
        var info = Self.lateInfo(cardId: cardId, statementDate: statementDate)
        if let spaceId { info["spaceId"] = spaceId }
        await add(id: Self.latePrefix + cardId, title: title, body: body, daysBefore: 0, date: wake,
                  category: Self.lateCategory, userInfo: info)
    }

    /// Registers the "Sudah, catat" / "Belum" buttons on the overdue-bill notification.
    func registerCategories() {
        let record = UNNotificationAction(identifier: Self.recordAction, title: L("Sudah, catat"), options: [.foreground])
        let notYet = UNNotificationAction(identifier: Self.notYetAction, title: L("Belum"), options: [])
        let category = UNNotificationCategory(identifier: Self.lateCategory, actions: [record, notYet],
                                              intentIdentifiers: [], options: [])
        let announcement = UNNotificationCategory(identifier: NotificationRouter.announcementCategory, actions: [],
                                                  intentIdentifiers: [], options: [.customDismissAction])
        UNUserNotificationCenter.current().setNotificationCategories([category, announcement])
    }

    // MARK: Investment value reminders (Fitur 7 US3)

    static let dailyPrefix = "daily-record-"
    static let dailyRoute = "daily-record"

    /// The next 14 times the daily reminder rings. Today is left out once something was recorded or the time has passed.
    static func dailyReminderDates(now: Date, minutes: Int, recordedToday: Bool, calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0..<14).compactMap { offset in
            guard !(offset == 0 && recordedToday),
                  let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let time = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day),
                  time > now else { return nil }
            return time
        }
    }

    /// One-off requests for each coming day, rebuilt whenever the transactions, the time or the switch change.
    /// Local only: something recorded on another phone is known once this app has been opened.
    @MainActor
    func resyncDailyReminder() async {
        await removePending(for: .dailyRecord)
        guard NotificationPrefs.isOn(.dailyRecord) else { return }
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        let calendar = Calendar.current
        let recorded = TransactionStore.shared.transactions.contains { $0.type != .adjustment && calendar.isDateInToday($0.date) }
        for date in Self.dailyReminderDates(now: Date(), minutes: NotificationPrefs.dailyMinutes, recordedToday: recorded) {
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let content = UNMutableNotificationContent()
            content.title = L("Belum ada catatan hari ini")
            content.body = L("Ada pengeluaran? Catat selagi masih ingat.")
            content.sound = .default
            content.userInfo = ["route": Self.dailyRoute]
            let id = Self.dailyPrefix + "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
            try? await center.add(UNNotificationRequest(identifier: id, content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }

    static let investmentPrefix = "investment-update-"
    static let investmentRoute = "investment-update"

    /// Whether the system will show notifications: .notDetermined is asked for when the user turns a reminder on.
    func notificationsDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    /// One reminder for one wallet, replacing the one waiting. No amounts in the text.
    func scheduleInvestmentReminder(account: Account, transactions: [Transaction]) async {
        let center = UNUserNotificationCenter.current()
        let id = Self.investmentPrefix + account.id
        center.removePendingNotificationRequests(withIdentifiers: [id])
        let interval = NotificationPrefs.investmentInterval
        guard account.isInvestment, account.isActive else { return }
        let last = InvestmentSummary(account: account, transactions: transactions).lastUpdated
        guard let fire = interval.nextFire(lastUpdated: last) else { return }
        let age = last.map { max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: $0),
                                                                    to: Calendar.current.startOfDay(for: fire)).day ?? 0) }
        let body = age.map { L("Nilai %@ terakhir diperbarui %lld hari lalu.", account.name, $0) } ?? L("Nilai %@ belum pernah kamu perbarui.", account.name)
        await add(id: id, title: L("Perbarui nilai investasi"), body: body, daysBefore: 0, date: fire,
                  userInfo: ["route": Self.investmentRoute, "accountId": account.id], space: tag(account.id))
    }

    /// Every investment wallet's reminder follows its last update; wallets that were archived or deleted lose theirs.
    func resyncInvestmentReminders(accounts: [Account], transactions: [Transaction]) async {
        let center = UNUserNotificationCenter.current()
        let live = Set(accounts.filter { $0.isInvestment && $0.isActive }.map { Self.investmentPrefix + $0.id })
        let stale = await center.pendingNotificationRequests().map(\.identifier)
            .filter { $0.hasPrefix(Self.investmentPrefix) && !live.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: stale)
        for account in accounts where account.isInvestment && account.isActive {
            await scheduleInvestmentReminder(account: account, transactions: transactions.filter {
                $0.accountId == account.id || $0.counterpartyAccountId == account.id })
        }
    }

    /// Signing out or deleting the account.
    func removeInvestmentReminders() async {
        let center = UNUserNotificationCenter.current()
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.investmentPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        InvestmentReminderStore.clearAll()
    }

    // The trial-ending reminder was removed; this clears one that an older build already scheduled.
    func removePlusTrialReminder() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["plus-trial-ending"])
    }

    /// A one-off reminder at 09:00, `daysBefore` days before `date`; skipped once that's past.
    private func add(id: String, title: String, body: String, daysBefore: Int, date: Date,
                     category: String? = nil, userInfo: [String: Any] = [:], space: SpaceTag? = nil) async {
        await NotificationPrefs.migrateIfNeeded()
        if let kind = NotificationKind.owning(id: id), !NotificationPrefs.isOn(kind) { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }

        let calendar = Calendar.current
        guard let day = calendar.date(byAdding: .day, value: -daysBefore, to: calendar.startOfDay(for: date)),
              let fireDate = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day),
              fireDate > Date() else { return }

        let content = UNMutableNotificationContent()
        content.title = space.map { "\(title) · \($0.name)" } ?? title
        content.body = body
        content.sound = .default
        if let category { content.categoryIdentifier = category }
        content.userInfo = space.map { userInfo.merging(["spaceId": $0.id]) { a, _ in a } } ?? userInfo
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    func cancel(for sub: CardSubscription) async {
        await UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(for: sub)])
    }

    func resyncAll(subscriptions: [CardSubscription]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let activeIds = Set(subscriptions.map { identifier(for: $0) })
        let toRemove = pending
            .map { $0.identifier }
            .filter { $0.hasPrefix("subscription-") && !activeIds.contains($0) }
        if !toRemove.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: toRemove)
        }
        for sub in subscriptions {
            await schedule(for: sub)
        }
    }
}
