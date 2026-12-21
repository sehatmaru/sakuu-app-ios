import SwiftUI

/// The notes of one build, in groups (Baru, Peningkatan, Perbaikan); an empty group is left out.
private struct ReleaseNotes: View {
    let release: AppRelease

    private func title(_ kind: AppRelease.Kind) -> String {
        switch kind {
        case .new: L("Baru")
        case .improved: L("Peningkatan")
        case .fixed: L("Perbaikan")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(AppRelease.Kind.allCases, id: \.self) { kind in
                let notes = release.notes(kind)
                if !notes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(title(kind)).font(.app(13, weight: .semibold)).foregroundStyle(Color.appTextSecondary)
                        ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.appPrimaryText)
                                    .frame(width: 18, height: 22)
                                Text(verbatim: note).font(.app(15)).lineSpacing(2).foregroundStyle(Color.appText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
        .padding(.top, 8)
    }
}

/// A newer build exists. Closing it, any way, holds the next one back for 12 hours.
struct AppUpdateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var tapped = false
    let release: AppRelease

    var body: some View {
        SmartSheet(tone: .neutral, icon: "arrow.down.circle.fill", title: L("Ada versi baru"),
                   message: L("Versi %@ (%lld) sudah tersedia.", release.version, release.build),
                   extra: { ReleaseNotes(release: release) },
                   footer: {
            SmartSheetFooter(primary: L("Perbarui"), secondary: L("Nanti saja"),
                             onPrimary: {
                                 tapped = true
                                 Analytics.track(.updateTapped, ["kind": "soft", "to_build": .int(release.build)])
                                 openURL(AppUpdateStore.updateURL); dismiss()
                             }, onSecondary: { dismiss() })
        })
        .onAppear { Analytics.track(.updatePromptShown, ["kind": "soft", "to_build": .int(release.build)]) }
        // Nanti saja and a swipe down both end here; Perbarui does not count as putting it off.
        .onDisappear { if !tapped { Analytics.track(.updateDismissed, ["kind": "soft", "to_build": .int(release.build)]) } }
    }
}

/// This build is below the required one: one button, no way out.
struct AppUpdateRequiredSheet: View {
    @Environment(\.openURL) private var openURL
    let release: AppRelease

    var body: some View {
        SmartSheet(tone: .neutral, icon: "arrow.down.circle.fill", title: L("Perbarui Sakuu untuk lanjut"),
                   message: L("Versi yang kamu pakai sudah tidak bisa dipakai lagi. Perbarui ke versi terbaru untuk melanjutkan."),
                   extra: { ReleaseNotes(release: release) },
                   footer: {
            SmartSheetFooter(primary: L("Perbarui"), onPrimary: {
                Analytics.track(.updateTapped, ["kind": "forced", "to_build": .int(release.build)])
                openURL(AppUpdateStore.updateURL)
            })
        })
        .interactiveDismissDisabled()
        .onAppear { Analytics.track(.updatePromptShown, ["kind": "forced", "to_build": .int(release.build)]) }
    }
}

/// Shown once, the first time a newer build opens.
struct WhatsNewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let release: AppRelease

    var body: some View {
        SmartSheet(tone: .neutral, icon: "sparkles", title: L("Diperbarui ke Sakuu v%@ (%lld)", release.version, release.build),
                   extra: { ReleaseNotes(release: release) },
                   footer: { SmartSheetFooter(primary: L("Mengerti"), onPrimary: { dismiss() }) })
            .onAppear { Analytics.track(.whatsNewShown) }
    }
}

/// On Beranda: asks for an update, or blocks, and tells what is new after one.
struct AppUpdateHost: ViewModifier {
    @ObservedObject private var store = AppUpdateStore.shared
    @Environment(\.scenePhase) private var scenePhase

    private func run() async {
        await store.check()
        await store.checkWhatsNew()
    }

    func body(content: Content) -> some View {
        content
            .task {
                // let Beranda settle first
                try? await Task.sleep(for: .seconds(1.5))
                await run()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await run() } }
            }
            .sheet(item: $store.available, onDismiss: { store.snooze() }) { release in
                AppUpdateSheet(release: release)
            }
            .sheet(item: $store.whatsNew) { release in
                WhatsNewSheet(release: release)
            }
            .sheet(isPresented: Binding(get: { store.blocking != nil }, set: { _ in })) {
                if let release = store.blocking { AppUpdateRequiredSheet(release: release) }
            }
    }
}

extension View {
    func appUpdateHost() -> some View { modifier(AppUpdateHost()) }
}

/// The notes of one build in a sheet, opened from the change log. Someone who is behind the newest build also gets
/// Perbarui here, with a line saying which build is out.
struct ReleaseDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @ObservedObject private var store = AppUpdateStore.shared
    let release: AppRelease

    /// The newest build in the change log, when this install is older than it.
    private var newer: AppRelease? {
        guard let latest = store.history.first, latest.build > AppUpdateStore.currentBuild else { return nil }
        return latest
    }

    var body: some View {
        SmartSheet(tone: .neutral, icon: "party.popper", title: L("Versi %@ (%lld)", release.version, release.build),
                   message: release.date.map { $0.formatted(.dateTime.day().month(.wide).year()) },
                   extra: {
            VStack(alignment: .leading, spacing: 16) {
                ReleaseNotes(release: release)
                if let newer {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.up.circle").font(.system(size: 18)).foregroundStyle(Color.appTextSecondary)
                        Text(L("Versi %@ (%lld) sudah tersedia. Kamu memakai %@ (%lld).", newer.version, newer.build,
                               AppUpdateStore.currentVersion, AppUpdateStore.currentBuild))
                            .font(.app(13)).foregroundStyle(Color.appTextSecondary).lineSpacing(2)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(Color.appFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }, footer: {
            if let newer {
                SmartSheetFooter(primary: L("Perbarui"), secondary: L("Tutup"),
                                 onPrimary: {
                                     Analytics.track(.updateTapped, ["kind": "history", "to_build": .int(newer.build)])
                                     openURL(AppUpdateStore.updateURL); dismiss()
                                 }, onSecondary: { dismiss() })
            } else {
                SmartSheetFooter(primary: L("Tutup"), onPrimary: { dismiss() })
            }
        })
    }
}

/// Profil › Yang baru: one row per build, newest first; a row opens its notes.
struct ReleaseHistoryView: View {
    @ObservedObject private var store = AppUpdateStore.shared
    @State private var selected: AppRelease?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !store.history.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(store.history) { release in row(release) }
                    }
                } else if store.historyFailed {
                    ErrorStateView(message: L("Riwayat versi belum bisa dimuat.")) { Task { await store.loadHistory() } }.padding(.top, 40)
                } else if store.historyLoaded {
                    EmptyMessage(icon: "party.popper", title: L("Belum ada riwayat"), message: L("Catatan tiap versi akan muncul di sini."))
                        .frame(maxWidth: .infinity).padding(.top, 60)
                } else {
                    loading
                }
            }
            .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground)
        .navigationTitle(L("Yang baru"))
        .navigationBarTitleDisplayMode(.inline)
        .hidesSmartButton()
        .task { await store.loadHistory() }
        .sheet(item: $selected) { ReleaseDetailSheet(release: $0) }
    }

    /// Same rows as the list, so nothing jumps when the data arrives.
    private var loading: some View {
        VStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 6) {
                    SkeletonBlock(width: 110, height: 17)
                    SkeletonBlock(width: 80, height: 13)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 14)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Memuat"))
    }

    private func row(_ release: AppRelease) -> some View {
        Button { selected = release } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: "\(release.version) (\(release.build))").font(.app(17, weight: .semibold)).foregroundStyle(Color.appText)
                        if release.build == AppUpdateStore.currentBuild {
                            Text("Versi yang kamu pakai").font(.app(13, weight: .medium)).foregroundStyle(Color.appPrimaryText)
                        }
                    }
                    if let date = release.date {
                        Text(date, format: .dateTime.day().month(.wide).year()).font(.app(13)).foregroundStyle(Color.appTextSecondary)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.appTextSecondary)
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}
