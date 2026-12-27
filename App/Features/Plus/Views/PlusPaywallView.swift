import SwiftUI
import StoreKit

/// Why the paywall is shown. The offer reads the same for every reason.
enum PlusReason: Identifiable, Equatable {
    case moneyWallets, investmentWallets, categories(CategoryType), budgets, workspaces, notifications, receiptPhoto, pdfReport, aiHelp, general

    var id: String {
        switch self {
        case .categories(let type): "categories-\(type.rawValue)"
        default: "\(self)"
        }
    }
}

/// The legal pages the App Store asks for, in the language of the app. One base address, so moving the site is one edit.
enum LegalLinks {
    static let base = "https://sakuu.app"
    /// The web dashboard, for laptops and tablets only: it turns phones away.
    static let dashboard = "https://dashboard.sakuu.app"
    private static var english: Bool { AppLanguage.code == "en" }
    static var terms: URL { URL(string: base + (english ? "/en/terms" : "/syarat"))! }
    static var privacy: URL { URL(string: base + (english ? "/en/privacy" : "/privasi"))! }
}

extension Decimal {
    /// 179000 is whole; 9.99 is not. Prices keep their cents so a $9.99 price never reads $10.
    var isWholeNumber: Bool { self == self.rounded(0, .plain) }
    fileprivate func rounded(_ scale: Int, _ mode: NSDecimalNumber.RoundingMode) -> Decimal {
        var value = self, result = Decimal()
        NSDecimalRound(&result, &value, scale, mode)
        return result
    }
}

/// Prices come from the App Store only. nil until the products loaded: nothing here is ever a sample number.
enum PlusPricing {
    @MainActor static func price(_ plan: PlusPlan) -> String? {
        guard let product = PlusPurchases.shared.products[plan] else { return nil }
        // the paywall's writing: Rp179,000 in English, Rp179.000 in Indonesian
        let locale = Locale(identifier: AppLanguage.code == "en" ? "en_ID" : "id_ID")
        return product.price.formatted(.currency(code: product.priceFormatStyle.currencyCode).presentation(.narrow)
            .precision(.fractionLength(product.price.isWholeNumber ? 0 : 2)).locale(locale))
    }
}

/// What setup does with the last step's paywall.
struct SetupOffer {
    let done: () -> Void
    let skip: () -> Void
}

/// The paywall on one screen: what Pro gives, the two plans and when the first payment is. The same from every door; setup
/// shows it inside its own page, without the X. Buying goes through StoreKit 2 (`PlusPurchases`).
struct PlusPaywallView: View {
    let reason: PlusReason
    /// The last step of setup: a purchase or "Nanti saja" hands control back to setup.
    var setup: SetupOffer?
    @Environment(\.dismiss) private var dismiss
    @State private var yearly = true
    /// The purchase went through.
    @State private var purchased = false
    @State private var isBuying = false
    @State private var purchaseError: String?
    /// Counts plan changes: the chosen price pulses once on each.
    @State private var pulse = 0
    /// The App Store answered since this paywall opened; an earlier answer about the trial may be out of date.
    @State private var checked = false
    @Namespace private var stitch
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var purchases = PlusPurchases.shared
    @StateObject private var restoreFlow = PlusRestoreFlow()

    /// The App Store's prices, written the same way in both languages: Rp179,000 in English, Rp179.000 in Indonesian.
    private func money(_ price: Decimal, _ product: Product) -> String {
        let locale = Locale(identifier: AppLanguage.code == "en" ? "en_ID" : "id_ID")
        return price.formatted(.currency(code: product.priceFormatStyle.currencyCode).presentation(.narrow)
            .precision(.fractionLength(price.isWholeNumber ? 0 : 2)).locale(locale))
    }
    private var yearlyPrice: String? { purchases.products[.yearly].map { money($0.price, $0) } }
    private var monthlyPrice: String? { purchases.products[.monthly].map { money($0.price, $0) } }
    private var chosenPrice: String? { yearly ? yearlyPrice : monthlyPrice }
    /// The prices are still coming from the App Store: the price lines show a placeholder instead of an empty space.
    private var loadingPrices: Bool { chosenPrice == nil && !purchases.productsFailed }
    private var saving: Int? {
        PlusOffer.saving(yearly: purchases.products[.yearly]?.price, monthly: purchases.products[.monthly]?.price)
    }
    /// Twelve monthly payments, struck through next to the yearly price.
    private var regularPrice: String? {
        guard saving != nil, let monthly = purchases.products[.monthly] else { return nil }
        return money(monthly.price * 12, monthly)
    }
    private var freeDays: Int? { checked ? purchases.freeDays[yearly ? .yearly : .monthly] : nil }
    /// Whether the trial is still there is not known yet. Prices that failed to load are not waited for.
    private var loadingOffer: Bool { freeDays == nil && !(checked && purchases.productsFailed) }

    var body: some View {
        withPurchaseUI(offer)
            .task {
                await purchases.loadProducts()
                checked = true
            }
            // buying or restoring can use up the trial
            .onChange(of: isBuying || restoreFlow.isRestoring) { _, busy in
                if !busy { Task { await purchases.loadProducts() } }
            }
            .onAppear { Analytics.track(.paywallViewed, ["source": reason == .general ? "settings" : "limit_reached"]) }
    }

    /// The success screen, the error alert and the dismiss guard that both forms share.
    private func withPurchaseUI<V: View>(_ content: V) -> some View {
        content
            .overlay {
                if purchased {
                    PlusSuccessView(reason: reason, onDone: { dismiss() }, onFirstStep: {
                        dismiss()
                        NotificationCenter.default.post(name: .openAutoRecord, object: nil)
                    })
                        .transition(.opacity)
                }
            }
            .interactiveDismissDisabled(purchased || isBuying)
            .plusRestoreDialog(restoreFlow, done: restored, say: { purchaseError = $0 })
            .alert(purchaseError ?? "", isPresented: Binding(get: { purchaseError != nil }, set: { if !$0 { purchaseError = nil } })) {
                Button("OK", role: .cancel) {}
            }
    }

    // MARK: Layout

    /// What Pro gives fills the space above the plans, which stay at the bottom. It scrolls only when the text is too large to fit.
    private var offer: some View {
        GeometryReader { screen in
            let small = screen.size.height < 700
            VStack(spacing: 0) {
                if setup == nil { closeButton }
                GeometryReader { space in
                    ScrollView {
                        benefits(small).padding(.horizontal, 24).frame(minHeight: space.size.height)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                }
                plans(small).padding(.horizontal, 24)
            }
        }
        .foregroundStyle(Color.appText)
        .background(Color.appBackground)
        .presentationDetents([.large])
    }

    private var closeButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.appText)
                .frame(width: 44, height: 44).glassCircle()
        }
        .buttonStyle(.plain)
        .disabled(isBuying)
        .accessibilityLabel(L("Tutup"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.top, reason == .general ? 4 : 16)
    }

    private func benefits(_ small: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "Sakuu Pro").font(.app(small ? 27 : 34, weight: .bold)).tracking(-0.7).accessibilityAddTraits(.isHeader)
                .padding(.top, small ? 4 : 12)
            Spacer(minLength: 8)
            InfinitySign(width: small ? 150 : 270).offset(x: small ? -4 : -7)
            Spacer(minLength: 8)
            (Text(L("Dompet, kategori, budget, dan AI.")).font(.app(small ? 19 : 24, weight: .semibold))
                + Text(verbatim: " ")
                + Text(L("Tanpa batas.")).font(.app(small ? 19 : 24)).foregroundStyle(Color.appTextSecondary))
                .tracking(-0.4).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            ProFeatureRow(small: small, isPaused: scenePhase != .active || purchased)
            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func plans(_ small: Bool) -> some View {
        let lines = PlusOffer.lines(yearly: yearly, freeDays: freeDays)
        return VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Color.appDivider).frame(height: 1)
            planTabs.padding(.top, small ? 4 : 12)
            price(small).padding(.top, small ? 0 : 4)
            VStack(alignment: .leading, spacing: 0) {
                Text(lines.info).font(.app(small ? 16 : 17, weight: .semibold))
                Text(lines.detail).font(.app(small ? 14 : 15)).foregroundStyle(Color.appTextSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .redacted(reason: loadingOffer ? .placeholder : [])
            PrimaryButton(title: lines.button, isLoading: isBuying, height: small ? 50 : 52) { startTrial() }
                .padding(.top, small ? 8 : 16)
            // keeps its place while the answer is on its way, so the button does not move
            if lines.renewal != nil || loadingOffer {
                Text(lines.renewal ?? " ").font(.app(13)).foregroundStyle(Color.appTextSecondary)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, small ? 5 : 8)
            }
            if let setup {
                Button(action: setup.skip) {
                    Text(L("Nanti saja")).font(.app(17, weight: .medium)).foregroundStyle(Color.appTextSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(isBuying)
            }
            links
        }
    }

    private var links: some View {
        HStack(spacing: 18) {
            Button { restore() } label: { linkLabel(restoreFlow.isRestoring ? L("Memeriksa...") : L("Pulihkan pembelian")) }
                .disabled(restoreFlow.isRestoring || isBuying)
            Link(destination: LegalLinks.terms) { linkLabel(L("Syarat")) }
            Link(destination: LegalLinks.privacy) { linkLabel(L("Privasi")) }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    private func linkLabel(_ title: String) -> some View {
        Text(title).font(.app(12)).foregroundStyle(Color.appTextSecondary).lineLimit(1)
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }

    /// US3: the purchase goes through the App Store. Cancelling or failing leaves the user where they were; a
    /// pending purchase (Ask to Buy) says so. Internal builds with no products fall back to the test switch.
    private func startTrial() {
        isBuying = true
        Task {
            defer { isBuying = false }
            await purchases.loadProducts()
            if purchases.products.isEmpty, PlusStore.isInternalBuild { await startTestTrial(); return }
            switch await purchases.purchase(yearly ? .yearly : .monthly) {
            case .success: if let setup { setup.done() } else { withAnimation(.easeOut(duration: 0.3)) { purchased = true } }
            case .cancelled: break
            case .pending: purchaseError = L("Pembelian menunggu persetujuan. Sakuu Pro terbuka begitu disetujui.")
            case .heldByOtherAccount: purchaseError = L("Apple ID ini sudah berlangganan Sakuu Pro lewat akun lain. Pakai Pulihkan pembelian untuk memindahkannya ke akun ini.")
            case .failed: purchaseError = purchases.productsFailed
                ? L("Sakuu Pro belum bisa dibeli. Kami kabari saat sudah dibuka.")
                : L("Pembelian belum berhasil. Kamu belum ditagih apa pun. Coba lagi sebentar lagi.") + " (\(purchases.failureCode))"
            }
        }
    }

    private func restore() { restoreFlow.start(done: restored, say: { purchaseError = $0 }) }

    private func restored() {
        if let setup { setup.done() } else { withAnimation(.easeOut(duration: 0.3)) { purchased = true } }
    }

    private func startTestTrial() async {
        do {
            try await SupabaseSDK.setTestPlusState("trial7")
            let session = try await SupabaseSDK.client.auth.session
            _ = try await SupabaseSDK.fetchProfile(authUserId: session.user.id)
            if let setup { setup.done() } else { withAnimation(.easeOut(duration: 0.3)) { purchased = true } }
        } catch {
            purchaseError = "\(error)".contains("test_plus_off")
                ? L("Sakuu Pro belum bisa dibeli. Kami kabari saat sudah dibuka.")
                : L("Pembelian belum berhasil. Kamu belum ditagih apa pun. Coba lagi sebentar lagi.")
        }
    }

    // MARK: Plans

    private func pick(yearly new: Bool) {
        guard new != yearly else { return }
        yearly = new
        pulse += 1
    }

    private var planTabs: some View {
        HStack(spacing: 9) {
            tab(L("Tahunan"), selected: yearly) { pick(yearly: true) }
            if let saving {
                Button { pick(yearly: true) } label: {
                    Text(verbatim: "−\(saving)%").font(.app(14, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 10).frame(height: 26).background(Color.appPrimary, in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Hemat %@", "\(saving)%"))
            }
            tab(L("Bulanan"), selected: !yearly) { pick(yearly: false) }.padding(.leading, 17)
        }
        .animation(reduceMotion ? nil : .settle(0.3), value: yearly)
    }

    /// The same stitched line as `TransactionTypeTabs`.
    private func tab(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.app(17, weight: selected ? .semibold : .medium)).lineLimit(1)
                .foregroundStyle(selected ? Color.appText : .appTextSecondary)
                .overlay(alignment: .bottom) {
                    if selected {
                        DashedLine().stroke(Color.appPrimary, style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
                            .frame(height: 2.5).matchedGeometryEffect(id: "stitch", in: stitch).offset(y: 6)
                    }
                }
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func price(_ small: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            // the chosen price pulses once each time the plan changes
            Text(chosenPrice ?? (loadingPrices ? "Rp000.000" : "–")).font(.app(small ? 40 : 50, weight: .ultraLight)).tracking(-1.5).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
                .redacted(reason: loadingPrices ? .placeholder : [])
                .accessibilityHidden(chosenPrice == nil)
                .keyframeAnimator(initialValue: 1.0, trigger: pulse) { content, scale in
                    content.scaleEffect(scale, anchor: .leading)
                } keyframes: { _ in
                    CubicKeyframe(1.04, duration: 0.21)
                    CubicKeyframe(1.0, duration: 0.21)
                }
            if yearly, let regularPrice {
                Text(regularPrice).strikethrough().font(.app(16)).foregroundStyle(Color.appTextSecondary).lineLimit(1)
                    .accessibilityLabel(L("Harga normal %@", regularPrice))
            } else if !loadingPrices {
                Text("/ " + (yearly ? L("tahun") : L("bulan"))).font(.app(16)).foregroundStyle(Color.appTextSecondary)
            }
        }
        .animation(.easeOut(duration: 0.2), value: yearly)
    }
}

// MARK: - After buying

/// The page after a purchase: the same black and gold welcome as the setup's Pro finish, with the one step worth doing next.
private struct PlusSuccessView: View {
    let reason: PlusReason
    let onDone: () -> Void
    let onFirstStep: () -> Void
    @EnvironmentObject private var authViewModel: AuthViewModel
    @ObservedObject private var plus = PlusStore.shared
    @State private var shown = false

    private let gold = Color(hex: "E3B34F")
    private var isTrial: Bool { plus.entitlement.status == .trial }
    private var firstName: String? {
        authViewModel.currentUser?.displayName?.split(separator: " ").first.map(String.init)
    }

    private var cta: String {
        switch reason {
        case .moneyWallets, .investmentWallets: L("Lanjut tambah dompet")
        case .categories: L("Lanjut tambah kategori")
        case .budgets: L("Lanjut tambah budget")
        default: L("Mulai")
        }
    }

    var body: some View {
        ZStack {
            Color(hex: "0B0B0C").ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                PlusTrialHero(days: isTrial ? 7 : nil).padding(.top, 40)
                Text(firstName.map { L("Selamat datang di Sakuu Pro, %@", $0) } ?? L("Selamat datang di Sakuu Pro"))
                    .font(.app(34, weight: .bold)).tracking(-0.5).foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .rise(shown, y: 16, delay: 0.3, fade: 0.7, move: 0.7)
                if isTrial, let until = plus.entitlement.until {
                    Text(L("Uji coba Sakuu Pro aktif sampai %@. Batalkan kapan saja.", PaydayCycle.dayMonth.string(from: until)))
                        .font(.app(14)).foregroundStyle(Color(hex: "A1A1A6")).lineSpacing(2)
                        .padding(.top, 10).rise(shown, y: 16, delay: 0.5, fade: 0.6, move: 0.6)
                }
                Button(action: onFirstStep) {
                    HStack(spacing: 12) {
                        Image(systemName: "bell.badge").font(.system(size: 18)).foregroundStyle(gold)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Langkah pertama yang disarankan").font(.app(14, weight: .semibold)).foregroundStyle(.white)
                            Text("Aktifkan catat dari notifikasi bank").font(.app(13)).foregroundStyle(Color(hex: "A1A1A6"))
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(hex: "6E6E73"))
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(hex: "2A2A2D"), lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle())
                .padding(.top, 24).rise(shown, y: 16, delay: 0.7, fade: 0.6, move: 0.6)
                Spacer(minLength: 0)
                Button(action: onDone) {
                    Text(cta).font(.app(17, weight: .semibold)).foregroundStyle(Color(hex: "111111"))
                        .frame(maxWidth: .infinity).frame(height: 52).background(gold, in: Capsule())
                }
                .buttonStyle(PressScaleStyle())
                .padding(.top, 12).rise(shown, y: 16, delay: 0.9, fade: 0.6, move: 0.6)
            }
            .padding(.horizontal, 24).padding(.bottom, 24)
        }
        .onAppear { shown = true; UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }
}

extension View {
    /// Presents the Plus paywall for `reason` (nil = closed): full screen from Profil, a sheet over the
    /// screen the user came from when a limit or a Plus feature opened it (design 1g and 1h).
    /// A guest cannot buy: the link-account sheet opens instead.
    func plusOffer(_ reason: Binding<PlusReason?>) -> some View { modifier(PlusOfferModifier(reason: reason)) }
}

private struct PlusOfferModifier: ViewModifier {
    @Binding var reason: PlusReason?
    @EnvironmentObject private var authViewModel: AuthViewModel

    func body(content: Content) -> some View {
        let guest = authViewModel.currentUser?.isGuest == true
        let full = Binding<PlusReason?>(get: { !guest && reason == .general ? .general : nil }, set: { reason = $0 })
        let sheet = Binding<PlusReason?>(get: { guest || reason == .general ? nil : reason }, set: { reason = $0 })
        return content
            .fullScreenCover(item: full) { PlusPaywallView(reason: $0) }
            .sheet(item: sheet) { PlusPaywallView(reason: $0) }
            .onChange(of: reason) { _, new in
                guard new != nil, guest else { return }
                reason = nil
                authViewModel.startGuestLink(reason: .plus)
            }
    }
}
