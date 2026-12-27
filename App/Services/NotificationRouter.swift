import SwiftUI
import UserNotifications

/// Handles taps on the overdue-bill notification: "Belum" snoozes it until tomorrow morning,
/// "Sudah, catat" (or the notification itself) asks Beranda to open Catat tagihan for that card.
@MainActor
final class NotificationRouter: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    /// The card whose bill the user wants to record; Beranda clears it once the sheet is open.
    @Published var pendingCardId: String?
    /// Set when the user taps the "new drafts" notification; Beranda opens Konfirmasi transaksi and clears it.
    @Published var opensDrafts = false
    /// Set when the user taps "setujui baca gambar" from the share extension; Beranda opens the agreement sheet and clears it.
    /// The investment wallet whose "Perbarui nilai" the user was reminded of; Dompet opens it and clears this.
    @Published var pendingInvestmentId: String?
    /// Where an announcement (Push Manager) asked to land; Dashboard opens it and clears this.
    @Published var pendingDestination: String?
    nonisolated static let announcementCategory = "SAKU_ANNOUNCEMENT"
    /// A Profil page an announcement asked for; Profil opens it and clears this.
    @Published var pendingProfilePage: String?
    /// Catat otomatis was asked for from outside Profil; Profil opens it and clears this. It waits here because a tab that was
    /// never opened hears no notification.
    @Published var pendingAutoRecord: AutoRecordPage?

    enum AutoRecordPage: Equatable { case list, recipe(AutoRecipe) }
    nonisolated static let announcementDestinations: Set<String> = [
        "home", "transactions", "budgets", "reports", "profile", "subscription", "workspace",
        "paywall", "add_transaction", "wallets", "drafts", "categories", "notifications", "invite", "whats_new",
    ]

    /// The reminder is about a card or wallet of another Workspace: open that one first, so the sheet finds it.
    static func openSpace(_ id: String?) {
        guard let id = SpaceStore.normalized(id), id != SpaceStore.activeSpaceId,
              let space = WorkspaceStore.shared.spaces.first(where: { $0.id.uuidString.lowercased() == id }) else { return }
        WorkspaceStore.shared.open(space)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// Uses the completion-handler form and calls it on the main thread on purpose: when the `async` form
    /// finished on a background thread, UIKit's snapshot step after the tap asserted "main thread" and the
    /// app aborted (every notification tap crashed, visible in the device crash logs).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content
        let route = content.userInfo["route"] as? String
        let category = content.categoryIdentifier
        let cardId = content.userInfo["cardId"] as? String
        let investmentId = content.userInfo["accountId"] as? String
        let statementTime = content.userInfo["statementDate"] as? Double ?? 0
        let spaceId = content.userInfo["spaceId"] as? String
        let action = response.actionIdentifier
        let requestId = response.notification.request.identifier
        let title = content.title
        let body = content.body
        let deliveryId = content.userInfo["d"] as? String
        let destination = content.userInfo["dest"] as? String
        nonisolated(unsafe) let finish = completionHandler

        Task { @MainActor in
            defer { finish() }
            if category == NotificationRouter.announcementCategory {
                if let deliveryId {
                    if action == UNNotificationDismissActionIdentifier {
                        await PushRegistration.report(delivery: deliveryId, event: "dismissed")
                    } else if action == UNNotificationDefaultActionIdentifier {
                        await PushRegistration.report(delivery: deliveryId, event: "opened")
                    }
                }
                if action == UNNotificationDefaultActionIdentifier {
                    Analytics.track(.notificationOpened, ["kind": "announcement"])
                    let safe = destination.flatMap { NotificationRouter.announcementDestinations.contains($0) ? $0 : nil } ?? "home"
                    NotificationRouter.shared.pendingDestination = safe
                }
                return
            }
            if route == NotificationManager.dailyRoute {
                Analytics.track(.notificationOpened, ["kind": "daily_record"])
                NotificationRouter.shared.pendingDestination = "add_transaction"
                return
            }
            if route == DraftNotifier.route {
                Analytics.track(.notificationOpened, ["kind": "draft_new"])
                NotificationRouter.shared.opensDrafts = true
                return
            }
            if route == NotificationManager.investmentRoute, let investmentId {
                Analytics.track(.notificationOpened, ["kind": "investment"])
                NotificationRouter.openSpace(spaceId)
                NotificationRouter.shared.pendingInvestmentId = investmentId
                return
            }
            if category == NotificationManager.lateCategory {
                Analytics.track(.notificationOpened, ["kind": "card_late"])
            } else if requestId.hasPrefix("subscription-") {
                Analytics.track(.notificationOpened, ["kind": "subscription"])
            } else if requestId.hasPrefix("draft") {
                Analytics.track(.notificationOpened, ["kind": "draft_reminder"])
            } else {
                Analytics.track(.notificationOpened, ["kind": "card_due"])
            }
            guard category == NotificationManager.lateCategory, let cardId else { return }
            if action == NotificationManager.notYetAction {
                await NotificationManager.shared.snoozeLateReminder(
                    cardId: cardId, statementDate: Date(timeIntervalSince1970: statementTime), title: title, body: body, spaceId: spaceId)
            } else {
                NotificationRouter.openSpace(spaceId)
                NotificationRouter.shared.pendingCardId = cardId
            }
        }
    }
}

/// Installs the notification delegate before the first notification can arrive.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        NotificationManager.shared.registerCategories()
        AppLock.shared.start()
        _ = UIViewController.sakuWatchesPops
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in PushRegistration.tokenReceived(deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}
}
