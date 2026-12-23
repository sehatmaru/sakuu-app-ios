import Foundation
import UserNotifications

/// Tells the user there are new drafts (local notification and app badge).
enum DraftNotifier {
    /// userInfo value that makes a tap open Konfirmasi transaksi.
    static let route = "drafts"

    /// "Pemasukan baru di draf" with "Rp25.000 di BCA. Ketuk untuk menyimpan."; several drafts say how many. Still a draft, so the tap opens the queue.
    @MainActor static func announce(_ drafts: [Draft]) async {
        guard NotificationPrefs.isOn(.draftNew), let first = drafts.first else { return }
        guard drafts.count == 1, let amount = first.amount else {
            await post(title: L("%lld draf baru", drafts.count), body: L("Ketuk untuk memeriksanya."), route: route)
            return
        }
        let title: String
        switch first.kind {
        case .expense: title = L("Pengeluaran baru di draf")
        case .income: title = L("Pemasukan baru di draf")
        case .transfer: title = L("Transfer baru di draf")
        case .cardPayment: title = L("Pembayaran kartu baru di draf")
        }
        let wallet = DraftStore.shared.accounts.first { $0.id == first.accountId }?.name ?? first.sourceName
        let body = wallet.map { L("%@ di %@. Ketuk untuk menyimpan.", amount.formattedAsCurrency(), $0) } ?? L("%@. Ketuk untuk menyimpan.", amount.formattedAsCurrency())
        await post(title: title, body: body, route: route)
    }

    /// Why an automation could not read anything. A Shortcuts automation runs in the background and its dialog is never shown.
    static func explain(title: String, body: String) async { await post(title: title, body: body, route: nil) }

    /// Takes back every draft notification, shown or still waiting. Others stay, `explain` included: it has no route.
    /// `isEmpty` is asked again right before removing, so the notification of a draft that just arrived survives.
    static func clear(ifStill isEmpty: @MainActor () -> Bool) async {
        let center = UNUserNotificationCenter.current()
        let shown = await center.deliveredNotifications().map(\.request).filter(isAboutDrafts).map(\.identifier)
        let waiting = await center.pendingNotificationRequests().filter(isAboutDrafts).map(\.identifier)
        guard !(shown.isEmpty && waiting.isEmpty), await isEmpty() else { return }
        center.removeDeliveredNotifications(withIdentifiers: shown)
        center.removePendingNotificationRequests(withIdentifiers: waiting)
    }

    static func isAboutDrafts(_ request: UNNotificationRequest) -> Bool {
        request.content.userInfo["route"] as? String == route
    }

    private static func post(title: String, body: String, route: String?) async {
        let center = UNUserNotificationCenter.current()
        await NotificationManager.shared.requestPermissionIfNeeded()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if let route { content.userInfo = ["route": route] }
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier: "draft-\(UUID().uuidString)", content: content,
                                                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)))
    }
}
