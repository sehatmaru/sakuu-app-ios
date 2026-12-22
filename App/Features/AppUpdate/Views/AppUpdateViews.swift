import SwiftUI

/// The pocket above the title of a sheet; its note pops up while the sheet comes to rest.
private struct SheetPocket: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var paper: CGFloat = 0

    var body: some View {
        ReleasePocket(paper: reduceMotion ? 1 : paper, width: 60)
            .onAppear { withAnimation(.spring(duration: 0.28, bounce: 0.3).delay(0.32)) { paper = 1 } }
    }
}

/// The cards and fixes of one build in a sheet; nothing at all for a build without notes.
private struct SheetNotes: View {
    let release: AppRelease
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false

    var body: some View {
        if release.hasNotes {
            VStack(alignment: .leading, spacing: 14) {
                if !release.cards.isEmpty {
                    ReleaseCards(cards: release.cards, inSheet: true)
                        .opacity(isShown || reduceMotion ? 1 : 0)
                        .offset(y: isShown || reduceMotion ? 0 : 10)
                        .onAppear { withAnimation(.easeOut(duration: 0.3).delay(0.3)) { isShown = true } }
                }
                if let fixes = release.fixesLine {
                    Text(verbatim: fixes).scaledFont(13).lineSpacing(3).foregroundStyle(Color.appTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 10)
        }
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
                   message: L("Versi %@ (%lld)", release.version, release.build),
                   illustration: AnyView(SheetPocket()),
                   extra: { SheetNotes(release: release) },
                   footer: {
            SmartSheetFooter(primary: L("Perbarui"), secondary: L("Lewati"),
                             onPrimary: {
                                 tapped = true
                                 Analytics.track(.updateTapped, ["kind": "soft", "to_build": .int(release.build)])
                                 openURL(AppUpdateStore.updateURL); dismiss()
                             }, onSecondary: { dismiss() })
        })
        .onAppear { Analytics.track(.updatePromptShown, ["kind": "soft", "to_build": .int(release.build)]) }
        // Lewati and a swipe down both end here; Perbarui does not count as putting it off.
        .onDisappear { if !tapped { Analytics.track(.updateDismissed, ["kind": "soft", "to_build": .int(release.build)]) } }
    }
}

/// This build is below the required one: one button, no way out.
struct AppUpdateRequiredSheet: View {
    @Environment(\.openURL) private var openURL
    let release: AppRelease

    var body: some View {
        SmartSheet(tone: .neutral, icon: "arrow.down.circle.fill", title: L("Perbarui Sakuu untuk lanjut"),
                   message: L("Versi yang kamu pakai sudah tidak bisa dipakai lagi."),
                   illustration: AnyView(SheetPocket()),
                   footer: {
            SmartSheetFooter(primary: L("Perbarui"), onPrimary: {
                Analytics.track(.updateTapped, ["kind": "forced", "to_build": .int(release.build)])
                openURL(AppUpdateStore.updateURL)
            })
        })
        .interactiveDismissDisabled()
        .presentationDragIndicator(.hidden)
        .onAppear { Analytics.track(.updatePromptShown, ["kind": "forced", "to_build": .int(release.build)]) }
    }
}

/// Shown once, the first time a newer build opens.
struct WhatsNewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let release: AppRelease

    var body: some View {
        SmartSheet(tone: .neutral, icon: "sparkles", title: L("Sakuu sudah diperbarui"),
                   message: L("Versi %@ (%lld)", release.version, release.build),
                   illustration: AnyView(SheetPocket()),
                   extra: { SheetNotes(release: release) },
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

/// Profil › Yang baru: every build on one stitched thread, newest first. One build is open at a time, and the pocket sits there.
struct ReleaseHistoryView: View {
    @ObservedObject private var store = AppUpdateStore.shared

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                Group {
                    if !store.history.isEmpty {
                        ReleaseTimeline(releases: store.history, scroller: scroller)
                    } else if store.historyFailed {
                        ErrorStateView(message: L("Riwayat versi belum bisa dimuat.")) { Task { await store.loadHistory() } }
                            .padding(.horizontal, 24).padding(.top, 40)
                    } else if store.historyLoaded {
                        EmptyMessage(icon: "party.popper", title: L("Belum ada riwayat"), message: L("Catatan tiap versi akan muncul di sini."))
                            .frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.top, 60)
                    } else {
                        loading
                    }
                }
                .padding(.top, 8).padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .background(Color.appBackground)
        .navigationTitle(L("Yang baru"))
        .navigationBarTitleDisplayMode(.inline)
        .hidesSmartButton()
        .task { await store.loadHistory() }
    }

    /// Same places as the timeline with its first build open, so nothing jumps when the data arrives.
    private var loading: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                SkeletonBlock(width: 140, height: 13).padding(.top, 18)
                SkeletonBlock(height: 152, radius: 20)
            }
            .padding(.bottom, 22)
            ForEach(0..<5, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 6) {
                    SkeletonBlock(width: 170, height: 17)
                    SkeletonBlock(width: 120, height: 13)
                }
                .padding(.vertical, 16)
                .overlay(alignment: .topLeading) {
                    Circle().fill(Color.appBorder).frame(width: 12, height: 12).offset(x: -46, y: 20)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, ReleaseTimeline.textInset + 24).padding(.trailing, 24)
        .overlay(alignment: .topLeading) { ReleasePocket(paper: 0).offset(x: 24, y: 4) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Memuat"))
    }
}

private struct ReleaseTimeline: View {
    let releases: [AppRelease]
    let scroller: ScrollViewProxy

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    /// nil = the newest one.
    @State private var tapped: Int?
    @State private var paper: CGFloat = 0
    /// The thread has been sewn down to the last build.
    @State private var isSewn = false
    @State private var move: Task<Void, Never>?

    /// Where the words start, from the rail's left edge.
    static let textInset: CGFloat = 62

    private var openBuild: Int? { tapped ?? releases.first?.build }
    /// From a row's top to the middle of its first line, where the dot sits.
    private var dotCenter: CGFloat { 15 + 11 * scale }

    private struct Row: Equatable { let build: Int; let bounds: Anchor<CGRect> }
    private struct RowsKey: PreferenceKey {
        static let defaultValue: [Row] = []
        static func reduce(value: inout [Row], nextValue: () -> [Row]) { value += nextValue() }
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(releases.enumerated()), id: \.element.id) { index, release in
                row(release, index: index)
                    .id(release.build)
                    .anchorPreference(key: RowsKey.self, value: .bounds) { [Row(build: release.build, bounds: $0)] }
            }
        }
        .backgroundPreferenceValue(RowsKey.self) { rows in
            GeometryReader { proxy in
                if let first = rows.first, let last = rows.last {
                    let top = proxy[first.bounds].minY + dotCenter
                    Seam()
                        .trim(from: 0, to: isSewn ? 1 : 0)
                        .stroke(Color.appStitch, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                        .frame(width: 2, height: max(0, proxy[last.bounds].minY + dotCenter - top))
                        .offset(x: 24 + 21, y: top)
                        .animation(reduceMotion ? nil : .linear(duration: 0.6).delay(0.2), value: isSewn)
                }
            }
            .accessibilityHidden(true)
        }
        .overlayPreferenceValue(RowsKey.self) { rows in
            GeometryReader { proxy in
                if let open = rows.first(where: { $0.build == openBuild }) {
                    ReleasePocket(paper: paper).offset(x: 24, y: proxy[open.bounds].minY + 4)
                }
            }
            .allowsHitTesting(false)
        }
        .onAppear {
            guard !isSewn else { return }
            isSewn = true
            withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.3)) { paper = 1 }
        }
    }

    private func open(_ release: AppRelease) {
        guard release.build != openBuild else { return }
        move?.cancel()
        guard !reduceMotion else {
            tapped = release.build
            paper = 1
            move = Task { scroller.scrollTo(release.build) }
            return
        }
        withAnimation(.easeOut(duration: 0.16)) { paper = 0 }
        withAnimation(.settle(0.42)) { tapped = release.build }
        move = Task {
            try? await Task.sleep(for: .milliseconds(340))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.28, bounce: 0.35)) { paper = 1 }
            // once the rows have their new heights
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            withAnimation(.settle(0.35)) { scroller.scrollTo(release.build) }
        }
    }

    // MARK: - One build

    private func row(_ release: AppRelease, index: Int) -> some View {
        let isOpen = release.build == openBuild
        let isMine = release.build == AppUpdateStore.currentBuild
        return VStack(alignment: .leading, spacing: 0) {
            Button { open(release) } label: { header(release, isOpen: isOpen, isMine: isMine) }
                .buttonStyle(RowPressStyle())
                .allowsHitTesting(!isOpen)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([isOpen ? nil : release.headline, day(release), L("versi %@ (%lld)", release.version, release.build),
                                     isMine ? L("Versi yang kamu pakai") : nil].compactMap { $0 }.joined(separator: ", "))
                .accessibilityAddTraits(isOpen ? .isHeader : .isButton)
                .accessibilityRemoveTraits(isOpen ? .isButton : [])
                .accessibilityAction { open(release) }
            if isOpen { notes(release, isNewest: index == 0).transition(.opacity) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, Self.textInset + 24).padding(.trailing, 24)
        .overlay(alignment: .topLeading) {
            Circle().fill(isMine ? Color.appPrimary : .appBorder)
                .frame(width: 12, height: 12)
                .background(Circle().fill(Color.appBackground).padding(-4))
                .scaleEffect(isSewn ? 1 : 0)
                .animation(reduceMotion ? nil : .settle(0.14).delay(0.2 + 0.6 * Double(index) / Double(max(releases.count, 1))), value: isSewn)
                .opacity(isOpen ? 0 : 1)
                .offset(x: 24 + 16, y: dotCenter - 6)
                .accessibilityHidden(true)
        }
        // the notes appear at full height, the row grows over them
        .clipped()
    }

    private func header(_ release: AppRelease, isOpen: Bool, isMine: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if !isOpen {
                    Text(verbatim: release.headline).scaledFont(16, weight: .medium).foregroundStyle(Color.appText).transition(.opacity)
                }
                Text(verbatim: [day(release), "\(release.version) (\(release.build))"].compactMap { $0 }.joined(separator: " · "))
                    .scaledFont(13).foregroundStyle(Color.appTextSecondary)
                if isMine {
                    Text("Versi yang kamu pakai").scaledFont(13, weight: .medium).foregroundStyle(Color.appPrimaryText)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.appTextSecondary)
                .padding(.top, 4)
                .opacity(isOpen ? 0 : 1)
        }
        .padding(.top, 15).padding(.bottom, isOpen ? 10 : 15)
        .contentShape(Rectangle())
    }

    private func notes(_ release: AppRelease, isNewest: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !release.cards.isEmpty { ReleaseCards(cards: release.cards) }
            if let fixes = release.fixesLine {
                Text(verbatim: fixes).scaledFont(13).lineSpacing(3).foregroundStyle(Color.appTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, release.cards.isEmpty ? 0 : 14)
            }
            if isNewest, release.build > AppUpdateStore.currentBuild {
                Button {
                    Analytics.track(.updateTapped, ["kind": "history", "to_build": .int(release.build)])
                    openURL(AppUpdateStore.updateURL)
                } label: {
                    Text(L("Perbarui")).scaledFont(16, weight: .semibold).foregroundStyle(.white)
                        .padding(.horizontal, 22).frame(minHeight: 44)
                        .background(Color.appPrimary, in: Capsule())
                }
                .buttonStyle(PressScaleStyle())
                .padding(.top, 16)
            }
        }
        // room for the pocket when there is little or nothing to show
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .topLeading)
        .padding(.bottom, 22)
    }

    /// "17 Desember", with the year only when it is not this one.
    private func day(_ release: AppRelease) -> String? {
        guard let date = release.date else { return nil }
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.dateFormat = Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year) ? "d MMMM" : "d MMMM yyyy"
        return formatter.string(from: date)
    }
}

/// A straight line down.
private struct Seam: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.midX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        }
    }
}
