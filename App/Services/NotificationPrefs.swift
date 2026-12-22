import Foundation
import UserNotifications

/// The notification types a person can switch on or off (Profil > Pengaturan > Notifikasi). The choice lives on this
/// device only. `NotificationManager.add` and the draft notifiers read it before they schedule anything.
enum NotificationKind: String, CaseIterable, Identifiable {
    case cardDue, cardLate, subscription, dailyRecord, draftNew, draftReminder, investment, announcements

    var id: String { rawValue }

    enum Group: CaseIterable {
        case bills, notes, assets, news
        var title: String {
            switch self {
            case .bills: Lx("Tagihan", en: "Bills")
            case .notes: Lx("Catatan", en: "Notes")
            case .assets: Lx("Aset", en: "Assets")
            case .news: Lx("Kabar Sakuu", en: "Sakuu news")
            }
        }
        var kinds: [NotificationKind] { NotificationKind.allCases.filter { $0.group == self } }
    }

    var group: Group {
        switch self {
        case .cardDue, .cardLate, .subscription: .bills
        case .dailyRecord, .draftNew, .draftReminder: .notes
        case .investment: .assets
        case .announcements: .news
        }
    }

    var title: String {
        switch self {
        case .cardDue: L("Tagihan kartu kredit")
        case .cardLate: L("Kartu lewat jatuh tempo")
        case .subscription: L("Langganan dan tagihan berulang")
        case .dailyRecord: L("Pengingat catat harian")
        case .draftNew: L("Draf baru masuk")
        case .draftReminder: L("Draf belum disimpan")
        case .investment: L("Nilai investasi")
        case .announcements: L("Pengumuman")
        }
    }

    var detail: String {
        switch self {
        case .cardDue: L("3 hari dan 1 hari sebelum jatuh tempo")
        case .cardLate: L("Menanyakan apakah tagihan sudah kamu bayar")
        case .subscription: L("3 hari sebelum diperpanjang")
        case .dailyRecord: L("Hanya kalau hari itu belum ada catatan")
        case .draftNew: L("Saat Catat otomatis membuat draf")
        case .draftReminder: L("5 jam dan 1 hari setelah draf masuk")
        case .investment: L("Mengingatkan memperbarui nilai")
        case .announcements: L("Kabar dan pembaruan dari Sakuu")
        }
    }

    var icon: String {
        switch self {
        case .cardDue: "creditcard"
        case .cardLate: "exclamationmark.circle"
        case .subscription: "arrow.triangle.2.circlepath"
        case .dailyRecord: "square.and.pencil"
        case .draftNew: "tray.and.arrow.down"
        case .draftReminder: "bell"
        case .investment: "chart.line.uptrend.xyaxis"
        case .announcements: "megaphone"
        }
    }

    /// The `setting` value sent with `setting_changed`.
    var analyticsName: String {
        switch self {
        case .cardDue: "notif_card_due"
        case .cardLate: "notif_card_late"
        case .subscription: "notif_subscription"
        case .dailyRecord: "notif_daily_record"
        case .draftNew: "notif_draft_new"
        case .draftReminder: "draft_reminder"
        case .investment: "notif_investment"
        case .announcements: "notif_announcements"
        }
    }

    /// Prefix of the pending requests this type owns; nil when it only posts at once.
    var pendingPrefix: String? {
        switch self {
        case .cardDue: "card-due-"
        case .cardLate: NotificationManager.latePrefix
        case .subscription: "subscription-"
        case .dailyRecord: NotificationManager.dailyPrefix
        case .draftReminder: "draft-reminder-"
        case .investment: NotificationManager.investmentPrefix
        case .draftNew, .announcements: nil
        }
    }

    static func owning(id: String) -> NotificationKind? {
        allCases.first { $0.pendingPrefix.map(id.hasPrefix) ?? false }
    }
}

enum NotificationPrefs {
    private nonisolated(unsafe) static let defaults = UserDefaults.standard
    private static let migratedKey = "notifPrefsMigrated"
    private static let intervalKey = "notifInvestmentInterval"
    private static func key(_ kind: NotificationKind) -> String { "notifPref." + kind.rawValue }

    /// The person's own choice. The draft reminder keeps its old key so what people set in Smart Tracker is not lost.
    static func isOn(_ kind: NotificationKind) -> Bool {
        if kind == .draftReminder { return SmartTrackerWays.reminder }
        // a reminder every day is something a person asks for, so it starts off
        return defaults.object(forKey: key(kind)) as? Bool ?? (kind != .dailyRecord)
    }

    static func set(_ kind: NotificationKind, _ on: Bool) {
        if kind == .draftReminder { SmartTrackerWays.reminder = on } else { defaults.set(on, forKey: key(kind)) }
    }

    /// The answer to the first iOS prompt decides every switch, except the daily reminder, which only its own switch turns on.
    static func setAll(_ on: Bool) {
        for kind in NotificationKind.allCases where !on || kind != .dailyRecord { set(kind, on) }
        defaults.set(true, forKey: migratedKey)
    }

    /// When the daily reminder rings, in minutes after midnight (20.00 until changed).
    static var dailyMinutes: Int {
        get { defaults.object(forKey: "notifDailyMinutes") as? Int ?? 20 * 60 }
        set { defaults.set(newValue, forKey: "notifDailyMinutes") }
    }

    /// One interval for every investment wallet; never `.off`, that is the switch.
    static var investmentInterval: InvestmentReminder {
        get { defaults.string(forKey: intervalKey).flatMap(InvestmentReminder.init(rawValue:)).flatMap { $0 == .off ? nil : $0 } ?? .monthly }
        set { defaults.set(newValue.rawValue, forKey: intervalKey) }
    }

    /// Once per device, for people who answered the prompt before this page existed. Not asked yet: the prompt decides.
    static func migrateIfNeeded() async {
        guard !defaults.bool(forKey: migratedKey) else { return }
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        switch status {
        case .authorized, .provisional, .ephemeral:
            let old = InvestmentReminderStore.chosenIntervals()
            for kind in NotificationKind.allCases where kind != .investment && kind != .draftReminder && kind != .dailyRecord { set(kind, true) }
            set(.investment, !old.isEmpty)
            if let common = Dictionary(grouping: old, by: { $0 }).max(by: { $0.value.count < $1.value.count })?.key {
                investmentInterval = common
            }
        case .denied:
            setAll(false)
            return
        default:
            return
        }
        defaults.set(true, forKey: migratedKey)
    }
}
