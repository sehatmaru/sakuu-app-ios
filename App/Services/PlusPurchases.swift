import Foundation
import StoreKit
import Supabase

/// Buying, restoring and keeping Saku Plus in step with the App Store (Epic 11 US3, US4, US7). A purchase is
/// tied to the Saku account (`appAccountToken` = the auth user id), so another account on the same Apple ID
/// does not inherit it. The server copy (`apple-iap` Edge Function) is what limits are checked against; the
/// device copy only keeps Plus working offline.
@MainActor
final class PlusPurchases: ObservableObject {
    static let shared = PlusPurchases()

    enum Outcome: Equatable { case success, cancelled, pending, failed, heldByOtherAccount }

    /// What "Pulihkan pembelian" found (PRD P1, P3, P5). `heldByOther` asks the user to confirm the move; `limited` carries
    /// the day it may move again.
    enum RestoreResult: Equatable { case restored, noSubscription, heldByOther, limited(Date), failed }

    /// What the server said about a subscription this device offered.
    private enum ServerAnswer { case ok, heldByOther, limited(Date), rejected, unreachable }

    @Published private(set) var products: [PlusPlan: Product] = [:]
    @Published private(set) var productsFailed = false
    /// Free days the App Store still offers this Apple ID, per plan: 0 when the trial is used up, missing until it answered.
    @Published private(set) var freeDays: [PlusPlan: Int] = [:]
    /// Why the last purchase came back `.failed`: a short code shown next to the message, so a TestFlight report says where it broke.
    private(set) var failureCode = ""

    /// Whether the App Store renews the subscription by itself; nil until it said so.
    private(set) var willRenew: Bool?

    private var listener: Task<Void, Never>?
    private var isRefreshing = false

    private init() {}

    // MARK: Products

    func loadProducts() async {
        do {
            let found = try await Product.products(for: [Entitlement.yearlyProductID, Entitlement.monthlyProductID])
            products = Dictionary(uniqueKeysWithValues: found.compactMap { p in Entitlement.plan(forProduct: p.id).map { ($0, p) } })
            productsFailed = products.isEmpty
            var days: [PlusPlan: Int] = [:]
            for (plan, product) in products { days[plan] = await Self.freeDays(product) }
            freeDays = days
        } catch {
            productsFailed = true
            freeDays = [:]
        }
    }

    private static func freeDays(_ product: Product) async -> Int {
        guard let subscription = product.subscription, let offer = subscription.introductoryOffer, offer.paymentMode == .freeTrial,
              await subscription.isEligibleForIntroOffer else { return 0 }
        let unit: Calendar.Component? = switch offer.period.unit {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        @unknown default: nil
        }
        return unit.map { PlusOffer.days($0, offer.period.value * offer.periodCount) } ?? 0
    }

    // MARK: Buying

    func purchase(_ plan: PlusPlan) async -> Outcome {
        let name: AnalyticsValue = plan == .yearly ? "yearly" : "monthly"
        Analytics.track(.purchaseStarted, ["plan": name])
        let outcome = await performPurchase(plan)
        switch outcome {
        case .success: Analytics.track(.purchaseSucceeded, ["plan": name, "trial": .bool(lastWasTrial)])
        case .cancelled: Analytics.track(.purchaseFailed, ["kind": "cancelled"])
        case .failed: Analytics.track(.purchaseFailed, ["kind": "other"])
        case .pending, .heldByOtherAccount: break
        }
        return outcome
    }

    private var lastWasTrial = false

    private func performPurchase(_ plan: PlusPlan) async -> Outcome {
        failureCode = ""
        lastWasTrial = false
        if products[plan] == nil { await loadProducts() }
        guard let product = products[plan] else { return fail("no-product") }
        guard let userId = try? await SupabaseSDK.client.auth.session.user.id else { return fail("no-session") }
        do {
            switch try await product.purchase(options: [.appAccountToken(userId)]) {
            case .success(let verification):
                guard case .verified(let tx) = verification else { return fail("unverified") }
                // Apple answers with the subscription this Apple ID already has: it must be this account's (P3 otherwise)
                guard PlusOwnership.mayOffer(token: tx.appAccountToken, userId: userId, originalID: String(tx.originalID),
                                             held: PlusStore.shared.heldOriginalTx) else { return .heldByOtherAccount }
                PlusStore.shared.useAppStore()
                lastWasTrial = tx.offerType == .introductory
                let answer = await offer(tx, jws: verification.jwsRepresentation, userId: userId, transfer: false, trustWhenUnreachable: true)
                await tx.finish()
                switch answer {
                case .ok, .unreachable: return PlusStore.shared.isPlus ? .success : fail("not-plus")
                case .heldByOther, .limited: return .heldByOtherAccount
                case .rejected: return fail("rejected")
                }
            case .userCancelled: return .cancelled
            case .pending: return .pending
            @unknown default: return fail("unknown-result")
            }
        } catch {
            return fail("error-\((error as NSError).domain.suffix(12))-\((error as NSError).code)")
        }
    }

    private func fail(_ code: String) -> Outcome { failureCode = code; return .failed }

    /// US7: asks the App Store for this Apple ID's subscription and offers it to the server for this account. Without
    /// `transfer`, a subscription another account holds comes back as `.heldByOther` and nothing changes; with it (the user
    /// confirmed), the server moves it here and the other account goes back to Gratis.
    func restore(transfer: Bool = false) async -> RestoreResult {
        let result = await performRestore(transfer: transfer)
        Analytics.track(.purchaseRestored, ["ok": .bool(result == .restored)])
        return result
    }

    private func performRestore(transfer: Bool) async -> RestoreResult {
        try? await AppStore.sync()
        guard let userId = try? await SupabaseSDK.client.auth.session.user.id else { return .failed }
        var found = false
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let tx) = result, Entitlement.plan(forProduct: tx.productID) != nil, tx.revocationDate == nil else { continue }
            found = true
            switch await offer(tx, jws: result.jwsRepresentation, userId: userId, transfer: transfer, trustWhenUnreachable: false) {
            case .ok: return .restored
            case .heldByOther: return .heldByOther
            case .limited(let date): return .limited(date)
            case .rejected, .unreachable: return .failed
            }
        }
        return found ? .failed : .noSubscription
    }

    // MARK: Staying in step

    /// Starts once at launch: renewals, refunds and purchases made elsewhere arrive here.
    func startListening() {
        guard listener == nil else { return }
        listener = Task { [weak self] in
            for await update in StoreKit.Transaction.updates {
                guard case .verified(let tx) = update, let self,
                      let userId = try? await SupabaseSDK.client.auth.session.user.id else { continue }
                await self.sync(tx, jws: update.jwsRepresentation, userId: userId)
                await tx.finish()
            }
        }
    }

    /// Reads the current subscription from the App Store and makes the device and the server agree with it.
    /// Called after the profile is read, so a purchase the server has not heard of yet is not lost offline.
    func refresh() async {
        // `offer` tells the server and reads the profile again, and reading the profile calls `refresh`: without this it loops
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        guard let userId = try? await SupabaseSDK.client.auth.session.user.id else { return }
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let tx) = result { await sync(tx, jws: result.jwsRepresentation, userId: userId) }
        }
    }

    // MARK: Applying

    /// A change the App Store pushed or a launch-time read: offered only when this account bought it or the server says it
    /// holds it (P6), and never to take over another account's subscription (no `transfer`).
    private func sync(_ tx: StoreKit.Transaction, jws: String, userId: UUID) async {
        guard PlusOwnership.mayOffer(token: tx.appAccountToken, userId: userId, originalID: String(tx.originalID),
                                     held: PlusStore.shared.heldOriginalTx) else { return }
        _ = await offer(tx, jws: jws, userId: userId, transfer: false, trustWhenUnreachable: false)
    }

    /// Sends the subscription to the server first and turns Pro on here only once the server agrees. Offline, the device
    /// trusts it when the last profile read said this account holds it, or when `trustWhenUnreachable` (a purchase just made).
    private func offer(_ tx: StoreKit.Transaction, jws: String, userId: UUID, transfer: Bool, trustWhenUnreachable: Bool) async -> ServerAnswer {
        guard !PlusStore.shared.testSwitchOverrides, Entitlement.plan(forProduct: tx.productID) != nil else { return .rejected }
        let status = await subscriptionStatus(for: tx.productID)
        let renewal = status?.renewalInfo
        var grace: Date?
        willRenew = nil
        if case .verified(let info)? = renewal {
            grace = info.gracePeriodExpirationDate
            willRenew = info.willAutoRenew
        }
        let entitlement = Entitlement.fromStore(
            productID: tx.productID, expiresAt: tx.expirationDate,
            isFreeTrial: tx.offer?.type == .introductory && tx.offer?.paymentMode == .freeTrial,
            isRevoked: tx.revocationDate != nil, graceUntil: grace)
        let answer = await sendToServer(jws: jws, renewalJws: renewal?.jwsRepresentation, transfer: transfer)
        let held = PlusStore.shared.heldOriginalTx == String(tx.originalID)
        switch answer {
        case .ok: applyLocally(entitlement)
        case .unreachable: if held || trustWhenUnreachable { applyLocally(entitlement) }
        case .heldByOther, .limited, .rejected: break
        }
        return answer
    }

    /// The device keeps working offline; a revoked or ended subscription takes the store's Plus away again.
    private func applyLocally(_ entitlement: Entitlement) {
        PlusStore.shared.storeUntil = entitlement.isPlus() ? entitlement.until : nil
        if entitlement.isPlus() || PlusStore.shared.entitlement.status != .free {
            PlusStore.shared.apply(entitlement, isTester: PlusStore.shared.isTester)
        }
    }

    private func subscriptionStatus(for productID: String) async -> Product.SubscriptionInfo.Status? {
        var product = products.values.first { $0.id == productID }
        if product == nil { product = try? await Product.products(for: [productID]).first }
        return try? await product?.subscription?.status.first
    }

    private struct ServerError: Decodable { let error: String?; let retryAt: String? }

    private func sendToServer(jws: String, renewalJws: String?, transfer: Bool) async -> ServerAnswer {
        var body: [String: AnyJSON] = ["signedTransaction": .string(jws)]
        if let renewalJws { body["signedRenewalInfo"] = .string(renewalJws) }
        if transfer { body["transfer"] = .bool(true) }
        do {
            try await SupabaseSDK.client.functions.invoke("apple-iap", options: FunctionInvokeOptions(body: body))
            if let session = try? await SupabaseSDK.client.auth.session {
                _ = try? await SupabaseSDK.fetchProfile(authUserId: session.user.id)
            }
            return .ok
        } catch FunctionsError.httpError(let code, let data) {
            let reply = try? JSONDecoder().decode(ServerError.self, from: data)
            if code == 403, reply?.error == "other_account" { return .heldByOther }
            if code == 429, reply?.error == "transfer_limited" {
                return .limited(reply?.retryAt.flatMap(AccountDeletion.parse) ?? Date().addingTimeInterval(7 * 86400))
            }
            return code >= 500 ? .unreachable : .rejected
        } catch {
            return .unreachable
        }
    }
}

/// Who may offer a subscription to the server for an account (P6). The transaction's appAccountToken stays the first
/// buyer's for good, so it proves ownership only until a move: after one, the server's record decides.
enum PlusOwnership {
    nonisolated static func mayOffer(token: UUID?, userId: UUID, originalID: String, held: String?) -> Bool {
        token == userId || held == originalID
    }
}
