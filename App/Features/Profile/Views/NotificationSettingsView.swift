import SwiftUI
import UserNotifications

/// Profil > Pengaturan > Notifikasi: one switch per notification type, grouped. A switch shows on only when the person
/// chose it and iOS allows notifications; turning one on while iOS has not been asked yet asks (the answer sets every
/// switch), and while iOS said no it explains where to change that.
struct NotificationSettingsView: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var status: UNAuthorizationStatus = .notDetermined
    @State private var choices: [NotificationKind: Bool] = [:]
    @State private var interval = NotificationPrefs.investmentInterval
    @State private var dailyTime = Date()
    @State private var showsDenied = false

    private var allowed: Bool { status == .authorized || status == .provisional || status == .ephemeral }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(NotificationKind.Group.allCases, id: \.self) { group in
                    Text(group.title).font(.app(13, weight: .semibold)).foregroundStyle(Color.appTextSecondary)
                        .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 2)
                    ForEach(group.kinds) { kind in
                        switchRow(kind)
                        if kind == .dailyRecord, shown(kind) { timeRow }
                        if kind == .investment, shown(kind) { intervalRow }
                    }
                }
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground)
        .navigationTitle(L("Notifikasi"))
        .navigationBarTitleDisplayMode(.inline)
        .hidesSmartButton()
        .task { await refresh() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await refresh() } } }
        .confirmDialog(isPresented: $showsDenied, icon: "bell.slash", title: L("Notifikasi Sakuu mati"),
                       message: L("Nyalakan di Pengaturan iPhone supaya pengingat bisa sampai."),
                       confirmTitle: L("Buka Pengaturan iPhone"), cancelTitle: L("Tutup")) {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
    }

    private func shown(_ kind: NotificationKind) -> Bool { allowed && (choices[kind] ?? false) }

    private func switchRow(_ kind: NotificationKind) -> some View {
        HStack(spacing: 14) {
            Image(systemName: kind.icon).font(.system(size: 20)).foregroundStyle(Color.appTextSecondary).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).font(.app(17)).foregroundStyle(Color.appText)
                Text(kind.detail).font(.app(13)).lineSpacing(2).foregroundStyle(Color.appTextSecondary)
            }
            Spacer(minLength: 8)
            Toggle(kind.title, isOn: Binding(get: { shown(kind) }, set: { toggle(kind, $0) }))
                .labelsHidden().tint(Color.appPrimary).frame(minWidth: 51, minHeight: 44)
        }
        .padding(.horizontal, 24).padding(.vertical, 12).frame(minHeight: 64)
    }

    private var timeRow: some View {
        HStack(spacing: 14) {
            Color.clear.frame(width: 24, height: 1)
            DatePicker(selection: Binding(get: { dailyTime }, set: setDailyTime), displayedComponents: .hourAndMinute) {
                Text(L("Jam")).font(.app(15)).foregroundStyle(Color.appText)
            }
            .tint(Color.appPrimary).frame(minHeight: 44)
        }
        .padding(.horizontal, 24).padding(.bottom, 8)
    }

    private var intervalRow: some View {
        HStack(spacing: 14) {
            Color.clear.frame(width: 24, height: 1)
            Text(L("Seberapa sering")).font(.app(15)).foregroundStyle(Color.appText)
            Spacer(minLength: 8)
            Menu {
                Picker(L("Seberapa sering"), selection: Binding(get: { interval }, set: setInterval)) {
                    ForEach(InvestmentReminder.allCases.filter { $0 != .off }) { Text($0.title).tag($0) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(interval.title).font(.app(15))
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(Color.appTextSecondary).frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 8)
    }

    private func refresh() async {
        await NotificationPrefs.migrateIfNeeded()
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        choices = Dictionary(uniqueKeysWithValues: NotificationKind.allCases.map { ($0, NotificationPrefs.isOn($0)) })
        interval = NotificationPrefs.investmentInterval
        dailyTime = Calendar.current.startOfDay(for: Date()).addingTimeInterval(TimeInterval(NotificationPrefs.dailyMinutes * 60))
    }

    private func toggle(_ kind: NotificationKind, _ on: Bool) {
        Task {
            if on {
                switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
                case .notDetermined:
                    await NotificationManager.shared.requestPermissionIfNeeded()
                    await refresh()
                    // the answer set every switch but the daily reminder, which still has to be turned on below
                    guard kind == .dailyRecord, allowed else { return }
                case .denied:
                    showsDenied = true
                    return
                default: break
                }
            }
            NotificationPrefs.set(kind, on)
            choices[kind] = on
            // the server copy follows in the background: the switch must not wait for the network
            if kind == .announcements { Task { await PushRegistration.refresh() } }
            Analytics.track(.settingChanged, ["setting": .string(kind.analyticsName), "value": on ? "on" : "off"])
            if !on {
                await NotificationManager.shared.removePending(for: kind)
            } else if kind == .dailyRecord {
                await NotificationManager.shared.resyncDailyReminder()
            } else if kind == .draftReminder {
                DraftStore.shared.rescheduleReminder()
            } else if kind == .subscription, let userId = authViewModel.currentUser?.id {
                await SubscriptionBillingService.resyncNotifications(userId: userId)
            }
            await refresh()
        }
    }

    private func setDailyTime(_ new: Date) {
        dailyTime = new
        let parts = Calendar.current.dateComponents([.hour, .minute], from: new)
        NotificationPrefs.dailyMinutes = (parts.hour ?? 20) * 60 + (parts.minute ?? 0)
        Task { await NotificationManager.shared.resyncDailyReminder() }
    }

    private func setInterval(_ new: InvestmentReminder) {
        interval = new
        NotificationPrefs.investmentInterval = new
    }
}
