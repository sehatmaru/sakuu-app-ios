import Foundation

/// The setup answers so far, kept on the phone so closing the app halfway doesn't lose them.
/// Cleared once the setup is saved. Stored per account (guests share one key, they have no account yet).
struct SetupDraft: Codable, Equatable {
    var step = 1
    var name = ""
    var payday: Int?
    var picked: [String] = []
    var amounts: [String: Double] = [:]
    /// The code was already redeemed on the server; it can only be used once, so it must survive a restart.
    var referralAccepted = false
    /// Nil: saved before the Budget and Cara mencatat steps were removed. 2: name, wallets, balances, categories,
    /// payday, Pro. 3: wallets, balances, payday, Pro.
    var version: Int?
    // Optional, or a draft saved before they existed could not be read at all.
    var openerDone: Bool?
    var walletsSkipped: Bool?
    /// The wallet whose balance was on screen last.
    var card: String?

    static let currentVersion = 3

    private var isCurrent: Bool { (version ?? 0) >= Self.currentVersion }

    /// The step in version 2 numbers.
    private var oldStep: Int { version == nil && step > 4 ? (step >= 8 ? 6 : 5) : step }

    var currentStep: Int {
        guard !isCurrent else { return step }
        switch oldStep {
        case ...2: return 1
        case 3: return 2
        case 4, 5: return 3
        default: return 4
        }
    }

    /// The name is known and the opening animation has played.
    var isPastOpener: Bool { isCurrent ? openerDone == true : oldStep > 1 }

    /// The wallets left on, in the order they are offered. Before version 3 none meant nothing was chosen yet: all on.
    func wallets(from offered: [String]) -> [String] {
        let kept = offered.filter(picked.contains)
        return kept.isEmpty && !isCurrent ? offered : kept
    }

    /// Analytics keep the numbers of the old steps, so the charts stay comparable: 1 name, 2 wallets, 3 balances,
    /// 5 payday, 6 Pro.
    static func analyticsStep(_ step: Int, isAskingName: Bool = false) -> Int {
        isAskingName ? 1 : step <= 2 ? step + 1 : step + 2
    }
}

enum SetupDraftStore {
    private static func key(_ owner: String) -> String { "setupDraft." + owner }

    static func load(owner: String, defaults: UserDefaults = .standard) -> SetupDraft? {
        guard let data = defaults.data(forKey: key(owner)) else { return nil }
        return try? JSONDecoder().decode(SetupDraft.self, from: data)
    }

    static func save(_ draft: SetupDraft, owner: String, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(draft) { defaults.set(data, forKey: key(owner)) }
    }

    static func clear(owner: String, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(owner))
    }
}
