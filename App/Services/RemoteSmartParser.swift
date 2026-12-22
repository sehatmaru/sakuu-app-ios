import Foundation
import Supabase

/// Asks the `smart-parse` Edge Function (a language model) to read a sentence the on-device rules could not.
/// Sends only the sentence, wallet and category names and today's date. Any failure just returns nil and the
/// draft stays as the rules made it (the user's own words in the note), so offline and errors are never fatal.
enum RemoteSmartParser {
    /// What the server answered: drafts, "this month's AI help is used up" (HTTP 402), or nothing usable.
    enum Outcome: Equatable {
        case drafts([Draft])
        case outOfQuota
        case unavailable(Fallback)
    }

    /// Why the rules had to read it instead of AI; the word is shown on the draft ("Dibaca tanpa AI").
    enum Fallback: Equatable {
        case offline, failed, slow, quota
        /// AI answered, and found no transaction in the text (a promotion, a chat message).
        case empty

        /// nil when failing is not worth telling the user about.
        var reason: String? {
            switch self {
            case .offline: L("tidak ada koneksi")
            case .failed, .empty: nil
            case .slow: L("AI terlalu lama")
            case .quota: L("jatah habis")
            }
        }
    }

    /// How long the screen waits for AI before the rules' reading is used. A sentence usually comes back in 1.5 to 2.5 s, but the
    /// first call after a quiet while takes longer (4 s cut those off, BUG-33); the capture bar has an X for who won't wait.
    /// A picture's text is long, and "Baca dengan AI" was asked for on purpose: both get more time.
    static func timeout(for source: Draft.Source, onRequest: Bool = false) -> Duration {
        onRequest || source == .photo || source == .share ? .seconds(15) : .seconds(8)
    }

    /// Shown on the draft the user fills in by hand when the monthly AI help is used up.
    static var outOfQuotaNote: String { L("Jatah bantuan AI bulan ini habis. Isi manual.") }

    private struct Reply: Decodable {
        struct Item: Decodable {
            let kind: String
            let amount: Double?
            let title: String?
            let wallet: String?
            let toWallet: String?
            let category: String?
            let daysAgo: Int?
        }
        let drafts: [Item]
    }

    /// Whether AI may read: the switch is on and this is a real account (guests stay on the rules).
    @MainActor static var isAvailable: Bool { SmartTrackerConsent.isGranted && !DraftStore.shared.isGuest }

    static func parse(_ text: String, source: Draft.Source, onRequest: Bool = false, context: SmartParser.Context) async -> Outcome {
        await withTaskGroup(of: Outcome.self) { group in
            group.addTask { await request(text, source: source, context: context) }
            group.addTask {
                try? await Task.sleep(for: timeout(for: source, onRequest: onRequest))
                // called off by the person: not a slow answer
                if !Task.isCancelled { Analytics.track(.aiFailed, ["stage": "slow"]) }
                return .unavailable(.slow)
            }
            let first = await group.next() ?? .unavailable(.failed)
            group.cancelAll()
            return first
        }
    }

    private static func request(_ text: String, source: Draft.Source, context: SmartParser.Context) async -> Outcome {
        let payload: [String: AnyJSON] = [
            "text": .string(SmartTextScrubber.clean(text)),
            "wallets": .array(context.accounts.filter(\.isActive).map { .string($0.name) }),
            "categories": .array(context.categories.filter { !CategoryCatalog.isSystem($0) }.map { .string($0.name) }),
            "today": .string(ISO8601DateFormatter().string(from: context.now)),
        ]
        let reply: Reply
        do {
            reply = try await SupabaseSDK.client.functions.invoke("smart-parse", options: FunctionInvokeOptions(body: payload))
        } catch FunctionsError.httpError(let code, _) where code == 402 {
            Task { @MainActor in await AIQuotaStore.shared.refresh() }
            Analytics.track(.aiQuotaExhausted)
            return .outOfQuota
        } catch let error as URLError where error.code == .notConnectedToInternet || error.code == .networkConnectionLost {
            Analytics.track(.aiFailed, ["stage": "network"])
            return .unavailable(.offline)
        } catch where Task.isCancelled || (error as? URLError)?.code == .cancelled {
            // the wait ran out or the person tapped X; the timeout above counts the first
            return .unavailable(.slow)
        } catch FunctionsError.httpError(let code, _) {
            Analytics.track(.aiFailed, ["stage": "http", "code": .int(code)])
            return .unavailable(.failed)
        } catch {
            Analytics.track(.aiFailed, ["stage": "parse"])
            return .unavailable(.failed)
        }
        // the allowance refreshes after the answer is on screen, not inside the wait
        Task { @MainActor in await AIQuotaStore.shared.refresh() }
        let drafts = reply.drafts.compactMap { item -> Draft? in
            guard let amount = item.amount, amount > 0, let kind = Draft.Kind(rawValue: item.kind) else { return nil }
            var draft = Draft()
            draft.kind = kind
            draft.amount = amount
            draft.title = item.title ?? ""
            draft.source = source
            draft.reader = .ai
            draft.accountId = context.accounts.first { $0.name == item.wallet }?.id
            draft.counterpartyAccountId = context.accounts.first { $0.name == item.toWallet }?.id
            draft.categoryId = context.categories.first { $0.name == item.category }?.id
            draft.date = Calendar.current.date(byAdding: .day, value: -(item.daysAgo ?? 0), to: context.now) ?? context.now
            return draft
        }
        return drafts.isEmpty ? .unavailable(.empty) : .drafts(drafts)
    }
}
