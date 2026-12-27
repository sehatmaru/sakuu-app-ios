import Foundation
import Supabase

enum SupabaseSDK {
    #if DEBUG
    // Debug builds stay on the old project (Mumbai) while the Singapore project is set up for release.
    private static let projectURL = "https://tenopunaydfhtkpywldr.supabase.co"
    private static let anonKey = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InRlbm9wdW5heWRmaHRrcHl3bGRyIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODA5NTMzMjcsImV4cCI6MjA5NjUyOTMyN30.UtViSySycifdW09nTht1mt-8Oxkt30qattOa7SBO_gg"
    #else
    // Release builds (TestFlight, App Store) use the Singapore project.
    private static let projectURL = "https://osafrqathjokmmojhuoc.supabase.co"
    private static let anonKey = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im9zYWZycWF0aGpva21tb2podW9jIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTY3NzIzNTEsImV4cCI6MjExMjM0ODM1MX0.lorbcEcReh6S--rMUJSAKHl-2CmIAba3w9YkILV9JGs"
    #endif

    static let client = SupabaseClient(supabaseURL: URL(string: projectURL)!, supabaseKey: anonKey)

    /// Workspace data (wallets, transactions, budgets, categories, payday): the same client, with the workspace header.
    static let space = SpaceClient(base: client)

    static func fetchProfile(authUserId: UUID) async throws -> UserProfile {
        let profile: UserProfile = try await client
            .from("user_profiles")
            .select()
            .eq("auth_user_id", value: authUserId)
            .single()
            .execute()
            .value
        SpaceStore.setDefault(profile.defaultSpaceId?.uuidString)
        PaydaySetting.day = profile.paydayDay
        HomeBalanceSetting.mode = profile.homeBalanceMode
        await syncSmartTrackerConsent(profile)
        if profile.workspaceNewsSeenAt != nil { UserDefaults.standard.set(true, forKey: workspaceNewsKey) }
        await refreshPaydaySchedule()
        await refreshPaydayShifts()
        await PlusStore.shared.apply(profile)
        // the server may still show an ended trial for a purchase the App Store confirms: read it before the summary can show
        await PlusPurchases.shared.refresh()
        await PlusStore.shared.markProfileReady()
        return profile
    }

    /// Enhancement 3 US5: the guest session is about to be left for an existing account; the server deletes the
    /// guest's data 30 days later unless it is used again (`clearGuestAbandoned`).
    static func markGuestAbandoned() async throws {
        try await client.rpc("mark_guest_abandoned").execute()
    }

    /// A guest session is open: the server notes it (once an hour) and lifts the abandoned mark. Guests idle for 90 days are deleted.
    static func touchGuestSeen() async throws {
        try await client.rpc("touch_guest_seen").execute()
    }

    static func clearGuestAbandoned() async throws {
        try await client.rpc("clear_guest_abandoned").execute()
    }

    /// The first-run setup is finished: the server may send the welcome email now.
    static func completeSetup() async throws {
        try await client.rpc("complete_setup").execute()
    }

    /// US8: puts the account in one Plus state (free, trial, active, grace, ended) for testing; the server
    /// only allows it while its test switch is on (`test_plus_off`).
    static func setTestPlusState(_ state: String) async throws {
        try await client.rpc("set_test_plus_state", params: ["p_state": AnyJSON.string(state)]).execute()
    }

    // MARK: Referral (Fitur 2)

    /// The "Ajak teman" page's data: code, this month's progress and the friends.
    static func fetchReferralSummary() async throws -> ReferralSummary {
        let response = try await client.rpc("referral_summary").execute()
        return try ReferralSummary.decode(response.data)
    }

    /// Uses a friend's code (a real account only, once, never its own). Throws the server's plain error code.
    static func redeemReferralCode(_ code: String) async throws {
        try await client.rpc("redeem_referral_code", params: ["p_code": AnyJSON.string(code)]).execute()
    }

    /// P7: this account lost Pro because its subscription moved to another account, and has not been told yet.
    static func hasUnseenPlusTransfer() async -> Bool {
        struct Row: Decodable { let moved_at: String }
        let rows: [Row]? = try? await client.rpc("plus_transfer_notice").execute().value
        return !(rows ?? []).isEmpty
    }

    static func markPlusTransferSeen() async {
        _ = try? await client.rpc("plus_transfer_notice_seen").execute()
    }

    /// Device mirror of `user_profiles.workspace_news_seen_at`: the server value switches it on, it never switches it off.
    static let workspaceNewsKey = "workspaceNewsSeen"

    /// Saves that the "Baru" Workspace sheet was shown. Quiet on failure: the device flag still stops a repeat.
    static func markWorkspaceNewsSeen(profileId: String) async {
        guard let id = UUID(uuidString: profileId) else { return }
        _ = try? await client
            .from("user_profiles")
            .update(["workspace_news_seen_at": AnyJSON.string(ISO8601DateFormatter().string(from: Date()))] as [String: AnyJSON])
            .eq("id", value: id)
            .execute()
    }

    /// The profile decides. If this device agreed but saving failed earlier, the agreement is saved now.
    static func syncSmartTrackerConsent(_ profile: UserProfile) async {
        if let stamp = profile.smartTrackerConsentAt {
            SmartTrackerConsent.isGranted = true
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            SmartTrackerConsent.since = fractional.date(from: stamp) ?? ISO8601DateFormatter().date(from: stamp)
        } else if SmartTrackerConsent.isGranted {
            try? await recordSmartTrackerConsent(profileId: profile.id)
        }
    }

    /// Saves that the user agreed (now) and mirrors it on the device.
    static func recordSmartTrackerConsent(profileId: UUID) async throws {
        try await client
            .from("user_profiles")
            .update(["smart_tracker_consent_at": AnyJSON.string(ISO8601DateFormatter().string(from: Date()))] as [String: AnyJSON])
            .eq("id", value: profileId)
            .execute()
        SmartTrackerConsent.isGranted = true
        SmartTrackerConsent.since = Date()
    }

    /// Withdraws the agreement: saved on the profile first, then mirrored on the device.
    static func revokeSmartTrackerConsent(profileId: UUID) async throws {
        try await client
            .from("user_profiles")
            .update(["smart_tracker_consent_at": AnyJSON.null] as [String: AnyJSON])
            .eq("id", value: profileId)
            .execute()
        SmartTrackerConsent.isGranted = false
    }

    private struct PaydayChangeRow: Decodable {
        let paydayDay: Int
        let effectiveFrom: String
        let extendsFrom: String?
        enum CodingKeys: String, CodingKey { case paydayDay = "payday_day", effectiveFrom = "effective_from", extendsFrom = "extends_from" }
    }

    /// Mirrors `payday_changes` on the device. Keeps the old schedule when offline.
    static func refreshPaydaySchedule() async {
        guard let rows: [PaydayChangeRow] = try? await space
            .from("payday_changes").select().order("effective_from").execute().value else { return }
        let format = DateFormatter()
        format.dateFormat = "yyyy-MM-dd"
        format.locale = Locale(identifier: "en_US_POSIX")
        PaydaySetting.schedule = rows.compactMap { row in
            format.date(from: row.effectiveFrom).map {
                PaydayEntry(day: row.paydayDay, from: $0, extendsFrom: row.extendsFrom.flatMap(format.date(from:)))
            }
        }
    }

    private struct ShiftRow: Decodable {
        let occurredAt: Date
        enum CodingKeys: String, CodingKey { case occurredAt = "occurred_at" }
    }

    /// Mirrors the early-salary dates (live transactions with `starts_period`) on the device. Keeps the old list when offline.
    static func refreshPaydayShifts() async {
        guard let rows: [ShiftRow] = try? await space.from("transactions").select("occurred_at")
            .eq("starts_period", value: true).is("deleted_at", value: nil).order("occurred_at").execute().value else { return }
        PaydaySetting.shifts = rows.map(\.occurredAt)
    }

    /// Asks to delete the signed-in account. It is scheduled 30 days out (the server returns the date); `reason`
    /// and `note` are the optional survey answer and are stored without any link to the user.
    static func requestAccountDeletion(reason: String?, note: String?) async throws -> Date {
        var params: [String: AnyJSON] = [:]
        if let reason { params["p_reason"] = .string(reason) }
        if let note, !note.isEmpty { params["p_note"] = .string(note) }
        let raw: String = try await client.rpc("request_account_deletion", params: params).execute().value
        guard let date = AccountDeletion.parse(raw) else { throw URLError(.cannotParseResponse) }
        return date
    }

    /// Signing in during the wait and choosing "Batalkan".
    static func cancelAccountDeletion() async throws {
        try await client.rpc("cancel_account_deletion").execute()
    }

    /// Saves the payday (1–31). The server decides when it takes effect (now for early corrections,
    /// else the end of the running period) and returns that date.
    @discardableResult
    static func updatePayday(day: Int, from: Date? = nil) async throws -> Date {
        let day = min(max(day, 1), 31)
        var params: [String: AnyJSON] = ["p_day": .integer(day)]
        if let from { params["p_from"] = .string(paydayDateFormat.string(from: from)) }
        let effective: String = try await space.rpc("set_payday", params: params).execute().value
        PaydaySetting.day = day
        await refreshPaydaySchedule()
        await refreshPaydayShifts()
        let format = DateFormatter()
        format.dateFormat = "yyyy-MM-dd"
        format.locale = Locale(identifier: "en_US_POSIX")
        return format.date(from: effective) ?? Date()
    }

    private static var paydayDateFormat: DateFormatter {
        let format = DateFormatter()
        format.dateFormat = "yyyy-MM-dd"
        format.locale = Locale(identifier: "en_US_POSIX")
        return format
    }

    private struct PaydayChoiceRow: Decodable {
        let kind: String
        let effectiveFrom: String
        let extendsFrom: String?
        let isDefault: Bool
        enum CodingKeys: String, CodingKey { case kind, effectiveFrom = "effective_from", extendsFrom = "extends_from", isDefault = "is_default" }
    }

    /// When the picked day could take effect today. Empty: nothing to choose, `updatePayday(day:)` applies it as it always did.
    static func paydayChoices(day: Int) async throws -> [PaydayChoice] {
        let rows: [PaydayChoiceRow] = try await space.rpc("payday_options", params: ["p_day": day]).execute().value
        let format = paydayDateFormat
        return rows.compactMap { row in
            guard let kind = PaydayChoice.Kind(rawValue: row.kind), let from = format.date(from: row.effectiveFrom) else { return nil }
            return PaydayChoice(kind: kind, from: from, extendsFrom: row.extendsFrom.flatMap(format.date(from:)), isDefault: row.isDefault)
        }
    }

    /// Drops a payday change that has not taken effect yet.
    static func cancelPendingPayday() async throws {
        try await space.rpc("cancel_pending_payday").execute()
        await refreshPaydaySchedule()
        await refreshPaydayShifts()
        PaydaySetting.day = PaydayCycle.current.day
    }

    /// Saves what Beranda's "Total saldo" adds up and mirrors it on the device.
    static func updateHomeBalanceMode(profileId: UUID, mode: HomeBalanceMode) async throws {
        try await client
            .from("user_profiles")
            .update(["home_balance_mode": AnyJSON.string(mode.rawValue)] as [String: AnyJSON])
            .eq("id", value: profileId)
            .execute()
        HomeBalanceSetting.mode = mode.rawValue
    }

    /// Uploads the JPEG to `avatars/<auth uid>/avatar.jpg` (overwriting) and returns its public URL.
    /// The `v` query busts the image cache, since the path never changes.
    static func uploadAvatar(authUserId: UUID, jpeg: Data) async throws -> String {
        let path = "\(authUserId.uuidString.lowercased())/avatar.jpg"
        let bucket = client.storage.from("avatars")
        try await bucket.upload(path, data: jpeg, options: FileOptions(contentType: "image/jpeg", upsert: true))
        let url = try bucket.getPublicURL(path: path)
        return "\(url.absoluteString)?v=\(Int(Date().timeIntervalSince1970))"
    }

    /// Workspace picture: `workspace-images/<space id>/image.jpg`, only the Owner may write (storage policy). Same cache-busting `v` as avatars.
    static func uploadWorkspaceImage(spaceId: UUID, jpeg: Data) async throws -> String {
        let path = "\(spaceId.uuidString.lowercased())/image.jpg"
        let bucket = client.storage.from("workspace-images")
        try await bucket.upload(path, data: jpeg, options: FileOptions(contentType: "image/jpeg", upsert: true))
        let url = try bucket.getPublicURL(path: path)
        return "\(url.absoluteString)?v=\(Int(Date().timeIntervalSince1970))"
    }

    static func updateProfile(id: UUID, displayName: String?, avatarURL: String? = nil) async throws {
        var payload: [String: AnyJSON] = [:]
        if let displayName {
            payload["display_name"] = AnyJSON.string(displayName)
        }
        if let avatarURL {
            payload["avatar_url"] = AnyJSON.string(avatarURL)
        }
        guard !payload.isEmpty else { return }
        try await client
            .from("user_profiles")
            .update(payload)
            .eq("id", value: id)
            .execute()
    }

    static func upsertProfile(authUserId: UUID, displayName: String) async throws -> UserProfile {
        let payload: [String: AnyJSON] = [
            "auth_user_id": AnyJSON.string(authUserId.uuidString),
            "display_name": AnyJSON.string(displayName),
            "default_currency_code": AnyJSON.string("IDR"),
            "locale": AnyJSON.string("id"),
            "timezone": AnyJSON.string("Asia/Jakarta"),
        ]
        let profile: UserProfile = try await client
            .from("user_profiles")
            .upsert(payload)
            .select()
            .single()
            .execute()
            .value
        PaydaySetting.day = profile.paydayDay
        HomeBalanceSetting.mode = profile.homeBalanceMode
        return profile
    }
}

struct UserProfile: Codable, Identifiable {
    let id: UUID
    let authUserId: UUID
    let displayName: String?
    let defaultCurrencyCode: String
    let locale: String
    let timezone: String
    /// Payday (1–31); nil until the user sets it.
    var paydayDay: Int? = nil
    var avatarUrl: String? = nil
    /// "cash" or "all"; nil reads as cash.
    var homeBalanceMode: String? = nil
    /// When the user agreed to AI for Smart Tracker; nil until then.
    var smartTrackerConsentAt: String? = nil
    /// When a requested deletion becomes permanent; nil for an account not waiting to be deleted.
    var deletionScheduledFor: String? = nil
    /// Saku Plus: free, trial, active or grace; nil until the server has the columns.
    var plusStatus: String? = nil
    var plusUntil: String? = nil
    var plusPlan: String? = nil
    /// The App Store subscription this account holds, per the server; nil when it holds none. Decides who owns Pro on a device.
    var appleOriginalTransactionId: String? = nil
    /// Tester accounts may use the internal Plus switch.
    var isTester: Bool? = nil
    /// The workspace opened at launch: the person's Workspace Pribadi until shared workspaces exist.
    var defaultSpaceId: UUID? = nil
    /// When the one-time "Baru" Workspace sheet was shown; nil until then (new accounts start with a value).
    var workspaceNewsSeenAt: String? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case authUserId = "auth_user_id"
        case displayName = "display_name"
        case defaultCurrencyCode = "default_currency_code"
        case locale
        case timezone
        case paydayDay = "payday_day"
        case avatarUrl = "avatar_url"
        case homeBalanceMode = "home_balance_mode"
        case smartTrackerConsentAt = "smart_tracker_consent_at"
        case deletionScheduledFor = "deletion_scheduled_for"
        case plusStatus = "plus_status"
        case plusUntil = "plus_until"
        case plusPlan = "plus_plan"
        case appleOriginalTransactionId = "apple_original_transaction_id"
        case isTester = "is_tester"
        case defaultSpaceId = "default_space_id"
        case workspaceNewsSeenAt = "workspace_news_seen_at"
    }
}

extension Notification.Name {
    static let dataDidChange = Notification.Name("com.saku.dataDidChange")
    /// Asked by a screen with no wallet: Beranda opens Dompet with the add form.
    /// Asked after buying Pro: Profil opens Catat otomatis (bank notifications).
    static let openAutoRecord = Notification.Name("com.saku.openAutoRecord")
    static let openAddWallet = Notification.Name("com.saku.openAddWallet")
}
