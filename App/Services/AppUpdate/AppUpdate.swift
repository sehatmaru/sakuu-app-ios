import Foundation
import SwiftUI
import Supabase

/// The part of Sakuu a new thing belongs to. It gives the card its icon, the one that part has elsewhere in the app.
enum ReleaseModule: String, CaseIterable, Sendable {
    case home, wallets, transactions, budgets, categories, statistics, smartTracker = "smart_tracker", workspace,
         subscription, notifications, export, profile, whatsNew = "whats_new"

    var icon: String {
        switch self {
        case .home: "house"
        case .wallets: "wallet.bifold"
        case .transactions: "list.bullet"
        case .budgets: "chart.pie"
        case .categories: "square.grid.2x2"
        case .statistics: "chart.bar"
        case .smartTracker: "sparkles"
        case .workspace: "building.2"
        case .subscription: "creditcard"
        case .notifications: "bell"
        case .export: "square.and.arrow.up"
        case .profile: "person.crop.circle"
        case .whatsNew: "party.popper"
        }
    }

    /// Words that name the module in a note, in both languages.
    private var words: [String] {
        switch self {
        case .home: ["beranda", "home"]
        case .wallets: ["dompet", "saldo", "kantong", "wallet", "balance", "pocket"]
        case .transactions: ["transaksi", "transaction"]
        case .budgets: ["budget"]
        case .categories: ["kategori", "categor"]
        case .statistics: ["statistik", "insight", "statistic"]
        case .smartTracker: ["siri", "smart tracker", "kolom catat", "draf", "quick entry"]
        case .workspace: ["workspace"]
        case .subscription: ["langganan", "sakuu pro", "subscription"]
        case .notifications: ["notifikasi", "pengingat", "notification", "reminder"]
        case .export: ["laporan", "ekspor", "pdf", "report", "export"]
        case .profile: ["profil", "akun", "account"]
        case .whatsNew: ["versi", "version"]
        }
    }

    /// The module named first in `text`; Yang baru itself when none is.
    static func named(in text: String) -> ReleaseModule {
        let text = text.lowercased()
        return allCases.compactMap { module in
            module.words.compactMap { text.range(of: $0)?.lowerBound }.min().map { (module, $0) }
        }.min { $0.1 < $1.1 }?.0 ?? .whatsNew
    }
}

/// One new thing in a build, shown as a card.
struct ReleaseCard: Codable, Equatable, Sendable {
    /// A `ReleaseModule` name; read from the words when it is missing or unknown.
    var module: String?
    let title: String
    var detail: String?

    var icon: String { (module.flatMap(ReleaseModule.init) ?? .named(in: title + " " + (detail ?? ""))).icon }

    init(module: String? = nil, title: String, detail: String? = nil) {
        self.module = module
        self.title = title
        self.detail = detail
    }

    /// A note from before cards: "Judul: penjelasan" splits at the first ": ", anything else is all title.
    init(note: String) {
        if let colon = note.range(of: ": ") {
            self.init(title: String(note[..<colon.lowerBound]), detail: note[colon.upperBound...].capitalizingFirst)
        } else {
            self.init(title: note.droppingPeriod)
        }
    }
}

private extension StringProtocol {
    var capitalizingFirst: String { prefix(1).uppercased() + dropFirst() }
    var droppingPeriod: String { hasSuffix(".") ? String(dropLast()) : String(self) }
}

/// One build as the server lists it (`latest_release`, `release_history`).
struct AppRelease: Codable, Identifiable, Equatable, Sendable {
    let build: Int
    let version: String
    let releasedAt: String?
    let notesId: [String]
    let notesEn: [String]
    /// Improved and fixed notes. Missing until the categories migration has run, so they decode as empty.
    let improvedId: [String]?
    let improvedEn: [String]?
    let fixedId: [String]?
    let fixedEn: [String]?
    /// Missing until the server has the columns; `cards` then builds them from the notes.
    let cardsId: [ReleaseCard]?
    let cardsEn: [ReleaseCard]?
    /// Only on `latest_release`: the highest build marked required, 0 when none.
    let requiredBuild: Int?

    var id: Int { build }

    enum Kind: CaseIterable { case new, improved, fixed }

    /// The notes of one group in the app language; Indonesian when the English ones are empty.
    func notes(_ kind: Kind) -> [String] {
        let (id, en): ([String]?, [String]?) = switch kind {
        case .new: (notesId, notesEn)
        case .improved: (improvedId, improvedEn)
        case .fixed: (fixedId, fixedEn)
        }
        if AppLanguage.code == "en", let en, !en.isEmpty { return en }
        return id ?? []
    }

    /// What is new, one card each, in the app language; Indonesian when the English ones are empty.
    var cards: [ReleaseCard] {
        if AppLanguage.code == "en", let cardsEn, !cardsEn.isEmpty { return cardsEn }
        if let cardsId, !cardsId.isEmpty { return cardsId }
        return (notes(.new) + notes(.improved)).map(ReleaseCard.init(note:))
    }

    /// The most important thing in this build, or its number when it has no notes.
    var headline: String {
        cards.first?.title ?? notes(.fixed).first?.droppingPeriod.capitalizingFirst ?? L("Versi %@ (%lld)", version, build)
    }

    /// "Juga diperbaiki: a, b, dan c." Older notes are whole sentences, which keep a line each. nil without fixes.
    var fixesLine: String? {
        let fixes = notes(.fixed)
        guard !fixes.isEmpty else { return nil }
        if fixes.contains(where: { $0.hasSuffix(".") }) { return ([L("Juga diperbaiki:")] + fixes).joined(separator: "\n") }
        let formatter = ListFormatter()
        formatter.locale = AppLanguage.locale
        return L("Juga diperbaiki: %@.", formatter.string(from: fixes) ?? fixes.joined(separator: ", "))
    }

    var hasNotes: Bool { !cards.isEmpty || !notes(.fixed).isEmpty }

    var date: Date? { releasedAt.flatMap(Self.parse) }

    enum CodingKeys: String, CodingKey {
        case build, version
        case releasedAt = "released_at"
        case notesId = "notes_id"
        case notesEn = "notes_en"
        case improvedId = "improved_id"
        case improvedEn = "improved_en"
        case fixedId = "fixed_id"
        case fixedEn = "fixed_en"
        case cardsId = "cards_id"
        case cardsEn = "cards_en"
        case requiredBuild = "required_build"
    }

    private static func parse(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}

enum UpdateDecision: Equatable { case none, soft, blocking }

/// The rules in one place, with no network or storage, so they can be tested.
enum AppUpdatePolicy {
    /// The shortest wait between two checks, and how long "Lewati" holds the sheet back.
    static let interval: TimeInterval = 12 * 3600

    static func decide(current: Int, latest: Int, required: Int, snoozedUntil: Date?, now: Date) -> UpdateDecision {
        if required > current { return .blocking }
        guard latest > current else { return .none }
        if let snoozedUntil, now < snoozedUntil { return .none }
        return .soft
    }

    /// A blocked person is checked every time, so a lifted block is noticed at once.
    static func isCheckDue(lastCheck: Date?, now: Date, blocked: Bool) -> Bool {
        if blocked { return true }
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= interval
    }

    /// `lastSeen` 0 means no build was recorded yet. A new install is marked while it is still on onboarding, sign-in or
    /// setup (`markInstallFresh`), so a 0 that reaches Beranda is a person who updated from a build without this feature.
    static func shouldShowWhatsNew(lastSeen: Int, current: Int) -> Bool {
        lastSeen == 0 || current > lastSeen
    }
}

@MainActor
final class AppUpdateStore: ObservableObject {
    static let shared = AppUpdateStore()

    /// A newer build exists (a sheet that can be closed).
    @Published var available: AppRelease?
    /// This build is below the required one (a sheet that cannot be closed).
    @Published private(set) var blocking: AppRelease?
    /// The notes of the build the person just updated to, once.
    @Published var whatsNew: AppRelease?
    @Published private(set) var history: [AppRelease] = []
    @Published private(set) var historyFailed = false
    @Published private(set) var historyLoaded = false

    private let defaults = UserDefaults.standard

    private enum Key {
        static let lastCheck = "appUpdateLastCheck"
        static let snoozedUntil = "appUpdateSnoozedUntil"
        static let lastSeenBuild = "appUpdateLastSeenBuild"
        static let blocked = "appUpdateBlocked"
        static let history = "appUpdateHistory"
    }

    /// The Apple ID of Sakuu (K5).
    private static let appId = "6845101403"

    static var currentBuild: Int { Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0 }
    static var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    /// nil in Debug: the old project has no `app_releases`, and a Debug build never asks to update.
    nonisolated static var channel: String? {
        #if DEBUG
        nil
        #else
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" ? "testflight" : "appstore"
        #endif
    }

    static var updateURL: URL {
        channel == "testflight"
            ? URL(string: "itms-beta://beta.itunes.apple.com/v1/app/\(appId)")!
            : URL(string: "https://apps.apple.com/app/id\(appId)")!
    }

    // MARK: - Update check

    func check() async {
        guard let channel = Self.channel else { return }
        // Only the server's answer blocks, so being offline never does (T7). A person who was blocked is asked again
        // every time, so a lifted block is noticed at once.
        guard AppUpdatePolicy.isCheckDue(lastCheck: defaults.object(forKey: Key.lastCheck) as? Date, now: Date(), blocked: defaults.bool(forKey: Key.blocked)) else { return }
        do {
            let latest: AppRelease? = try await SupabaseSDK.client.rpc("latest_release", params: ["p_channel": channel]).execute().value
            defaults.set(Date(), forKey: Key.lastCheck)
            apply(latest)
        } catch {
            // offline or a server error: no message, and nobody is blocked by it
        }
    }

    /// Closing the sheet, however it is closed, holds the next one back for 12 hours.
    func snooze() {
        defaults.set(Date().addingTimeInterval(AppUpdatePolicy.interval), forKey: Key.snoozedUntil)
        available = nil
    }

    private func apply(_ latest: AppRelease?) {
        guard let latest else { available = nil; blocking = nil; return }
        let decision = AppUpdatePolicy.decide(current: Self.currentBuild, latest: latest.build, required: latest.requiredBuild ?? 0,
                                              snoozedUntil: defaults.object(forKey: Key.snoozedUntil) as? Date, now: Date())
        switch decision {
        case .none: available = nil; blocking = nil
        case .soft: if available != latest { available = latest }; blocking = nil
        case .blocking: if blocking != latest { blocking = latest }; available = nil
        }
        defaults.set(decision == .blocking, forKey: Key.blocked)
    }

    // MARK: - What's new

    /// Called while onboarding, sign-in or setup is on screen: a new install has nothing "new" to show.
    func markInstallFresh() {
        if defaults.integer(forKey: Key.lastSeenBuild) == 0 { defaults.set(Self.currentBuild, forKey: Key.lastSeenBuild) }
    }

    func checkWhatsNew() async {
        guard let channel = Self.channel else { return }
        let current = Self.currentBuild
        guard AppUpdatePolicy.shouldShowWhatsNew(lastSeen: defaults.integer(forKey: Key.lastSeenBuild), current: current) else { return }
        // offline: try again the next time the app opens
        guard let list = await fetchHistory(channel) else { return }
        defaults.set(current, forKey: Key.lastSeenBuild)
        if available == nil, blocking == nil, let mine = list.first(where: { $0.build == current }), mine.hasNotes { whatsNew = mine }
    }

    // MARK: - History

    func loadHistory() async {
        historyFailed = false
        if let list = await fetchHistory(Self.channel ?? "testflight") {
            history = list
        } else if history.isEmpty {
            history = cachedList()
            historyFailed = history.isEmpty
        }
        historyLoaded = true
    }

    private struct HistoryParams: Encodable {
        let p_channel: String
        let p_limit: Int
    }

    /// nil when the call failed; the last good list is kept as the offline copy.
    private func fetchHistory(_ channel: String) async -> [AppRelease]? {
        do {
            let list: [AppRelease] = try await SupabaseSDK.client.rpc("release_history", params: HistoryParams(p_channel: channel, p_limit: 30)).execute().value
            if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: Key.history) }
            return list
        } catch {
            return nil
        }
    }

    // MARK: - Local copy

    private func cachedList() -> [AppRelease] {
        defaults.data(forKey: Key.history).flatMap { try? JSONDecoder().decode([AppRelease].self, from: $0) } ?? []
    }
}
