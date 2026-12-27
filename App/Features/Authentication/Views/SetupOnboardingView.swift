import SwiftUI

/// Setup for every new user: a short opening with their name, then wallets, rough starting balances, payday and, for real
/// accounts, the Sakuu Pro offer. Guests run it before their account exists (`onBack` returns to sign-in), type their
/// name in the opening and skip the offer; Google/Apple users run it right after signing up, with the name prefilled.
struct SetupOnboardingView: View {
    /// Where the saving of the setup stands: the steps, the wait, or a failure with a retry.
    private enum Phase { case steps, saving, failed }

    var initialName = ""
    /// Nil after sign-in: there's nothing to go back to.
    var onBack: (() -> Void)?
    /// Applies the setup; the view shows `authViewModel.errorMessage` if it fails.
    let onFinish: (OnboardingSetup) async -> Void

    @EnvironmentObject var authViewModel: AuthViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 1 wallets, 2 balances, 3 payday, 4 Sakuu Pro.
    @State private var step = 1
    @State private var isForward = true
    @State private var opener = SetupOpener()
    @State private var openerDone = false
    @State private var name = ""
    /// The name was skipped: the card only says "Hai!".
    @State private var isNameless = false
    @State private var payday: Int?
    /// Wallet ids left on, in the order they are offered. Every wallet offered starts on.
    @State private var picked: [String] = SetupBank.all.map(\.id)
    /// Went on without wallets; the ones left on stay marked for when they come back.
    @State private var walletsSkipped = false
    @State private var amounts: [String: Double] = [:]
    /// The wallet whose balance is on screen, or was last.
    @State private var card: String?
    /// A friend's code was used, real accounts only (Fitur 2 K6: guests take no part).
    @State private var referralAccepted = false
    @State private var showsCode = false
    @State private var joinsPlus = false
    @State private var phase: Phase = .steps
    @State private var didRestore = false
    @FocusState private var isNameFocused: Bool
    @AccessibilityFocusState private var isTitleFocused: Bool

    /// Whose answers are kept on this phone: the signed-in account, or the guest-to-be.
    private var draftOwner: String { isGuest ? "guest" : (authViewModel.currentUser?.id ?? "account") }
    private var draft: SetupDraft {
        SetupDraft(step: step, name: name, payday: payday, picked: picked, amounts: amounts, referralAccepted: referralAccepted,
                   version: SetupDraft.currentVersion, openerDone: openerDone, walletsSkipped: walletsSkipped, card: card)
    }

    /// Brings back the answers of a setup that was interrupted (app killed), once.
    private func restoreDraft() {
        guard !didRestore else { return }
        didRestore = true
        guard let saved = SetupDraftStore.load(owner: draftOwner) else { return }
        name = saved.name
        openerDone = saved.isPastOpener
        payday = saved.payday
        picked = saved.wallets(from: SetupBank.all.map(\.id))
        amounts = saved.amounts.filter { picked.contains($0.key) }
        card = saved.card
        walletsSkipped = saved.walletsSkipped == true
        referralAccepted = saved.referralAccepted
        step = min(max(saved.currentStep, 1), stepCount)
        if step == 2, picked.isEmpty { step = 1 }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var wallets: [SetupBank] { walletsSkipped ? [] : SetupBank.all.filter { picked.contains($0.id) } }
    private var total: Double { wallets.reduce(0) { $0 + (amounts[$1.id] ?? 0) } }
    private var cardIndex: Int { picked.firstIndex { $0 == card } ?? 0 }
    private var isLastCard: Bool { cardIndex >= picked.count - 1 }

    private var isGuest: Bool { onBack != nil }
    private var stepCount: Int { isGuest ? 3 : 4 }

    private var setup: OnboardingSetup {
        OnboardingSetup(
            name: trimmedName.isEmpty ? L("Tamu") : trimmedName,
            wallets: wallets.map { .init(name: $0.name, type: $0.type, icon: $0.id, balance: amounts[$0.id] ?? 0) },
            hiddenCategoryKeys: [],
            paydayDay: payday,
            joinsPlus: joinsPlus && !isGuest
        )
    }

    var body: some View {
        GeometryReader { screen in
            let isShort = screen.size.height + screen.safeAreaInsets.top + screen.safeAreaInsets.bottom < 700
            ZStack {
                TimelineView(.animation(paused: opener.isPaused)) { context in
                    steps(time: opener.time(at: context.date), isShort: isShort)
                }
                if phase == .saving { savingScreen.transition(.opacity).zIndex(2) }
                if phase == .failed { failedScreen.transition(.opacity).zIndex(3) }
            }
            .animation(.easeOut(duration: 0.2), value: phase)
        }
        .background(Color.appBackground)
        .sheet(isPresented: $showsCode) { SetupCodeSheet(isAccepted: $referralAccepted) }
        .onAppear {
            AppUpdateStore.shared.markInstallFresh()
            authViewModel.errorMessage = nil
            guard !didRestore else { return }
            restoreDraft()
            if name.isEmpty { name = initialName }
            open()
            trackStep()
        }
        .task(id: opener) { await followOpener() }
        .onChange(of: step) { _, _ in trackStep() }
        .onChange(of: opener.stage) { old, _ in if old == .asking { trackStep() } }
        .onChange(of: draft) { _, value in
            if didRestore, phase == .steps { SetupDraftStore.save(value, owner: draftOwner) }
        }
    }

    private func steps(time: Double, isShort: Bool) -> some View {
        VStack(spacing: 0) {
            topBar(shown: SetupOpener.ramp(time, 2.6, 2.95))
            ZStack {
                switch step {
                case 1, 2:
                    SetupWalletScene(time: time, opener: opener, name: $name, isNameless: isNameless, nameFocus: $isNameFocused,
                                     titleFocus: $isTitleFocused, onName: submitName, isBalance: step == 2, picked: $picked,
                                     amounts: $amounts, current: card, isShort: isShort, onWallets: leaveWallets, onBalance: nextCard)
                case 3: SetupPaydayStep(payday: $payday, total: total, isShort: isShort)
                default: PlusPaywallView(reason: .general, setup: SetupOffer(done: { finish(joiningPlus: true) }, skip: { finish() }))
                }
            }
            // wallets and balances are one picture that changes, not two pages
            .id(max(step, 2))
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .offset(x: isForward ? 36 : -36)),
                removal: .opacity.combined(with: .offset(x: isForward ? -24 : 24))
            ))
            .frame(maxHeight: .infinity, alignment: .top)

            if step == 3 { paydayButtons(isShort: isShort) }
        }
        .overlay(alignment: .bottom) {
            if opener.stage == .asking {
                PrimaryButton(title: L("Lanjut"), isEnabled: !trimmedName.isEmpty, action: submitName)
                    .padding(.horizontal, 24).padding(.bottom, 12)
                    .opacity(SetupOpener.ramp(time, 0.7, 1))
            }
        }
        .overlay {
            // a tap anywhere ends the opening, and does nothing else
            if opener.stage == .running {
                Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture { endOpener() }.accessibilityHidden(true)
            }
        }
    }

    /// The step in the numbers analytics has always used.
    private var trackedStep: Int { SetupDraft.analyticsStep(step, isAskingName: opener.stage == .asking) }

    private func trackStep() {
        Analytics.track(.setupStepViewed, ["step": .int(trackedStep), "flow": isGuest ? "guest" : "account"])
    }

    // MARK: - Opening

    /// Plays once: a name that is known goes by itself, without one the card waits for it.
    private func open() {
        guard !openerDone else { return }
        if isGuest || initialName.isEmpty {
            opener = SetupOpener(stage: .asking, start: .now, isSettled: reduceMotion)
        } else if reduceMotion {
            openerDone = true
        } else {
            opener = SetupOpener(stage: .running, start: .now)
            AccessibilityNotification.Announcement(greeting).post()
        }
    }

    private var greeting: String { isNameless ? L("Hai!") : L("Hai,") + " " + trimmedName + "!" }

    private func followOpener() async {
        switch opener.stage {
        case .asking where opener.isSettled:
            isNameFocused = true
        case .asking:
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled else { return }
            isNameFocused = true
            try? await Task.sleep(for: .seconds(0.5))
            if !Task.isCancelled { opener.isSettled = true }
        case .running:
            try? await Task.sleep(for: .seconds(SetupOpener.end - (opener.isResumed ? SetupOpener.resume : 0)))
            if !Task.isCancelled { endOpener() }
        case .done: break
        }
    }

    private func endOpener() {
        opener = SetupOpener()
        openerDone = true
        isTitleFocused = true
    }

    private func submitName() {
        guard opener.stage == .asking, !trimmedName.isEmpty else { return }
        name = trimmedName
        leaveName()
    }

    private func leaveName() {
        isNameFocused = false
        guard !reduceMotion else { endOpener(); return }
        opener = SetupOpener(stage: .running, start: .now.addingTimeInterval(-SetupOpener.resume), isResumed: true)
        AccessibilityNotification.Announcement(greeting).post()
    }

    // MARK: - Moving

    private func move(to newStep: Int) {
        if newStep < step { Analytics.track(.setupStepBack, ["step": .int(trackedStep), "flow": isGuest ? "guest" : "account"]) }
        isForward = newStep > step
        withAnimation(.settle(0.5)) {
            // back at the wallets: they count again
            if newStep < 3 { walletsSkipped = false }
            step = newStep
        }
    }

    private func leaveWallets() {
        guard !picked.isEmpty else { skipWallets(); return }
        card = picked.first
        move(to: 2)
    }

    private func skipWallets() {
        move(to: 3)
        walletsSkipped = true
    }

    private func nextCard() {
        if isLastCard { move(to: 3) } else { card = picked[cardIndex + 1] }
    }

    /// The balances, on the card that was there last, or the wallets when there are none to fill in.
    private var beforePayday: Int { walletsSkipped || picked.isEmpty ? 1 : 2 }

    private func goBack() {
        switch step {
        case 1: onBack?()
        case 2 where cardIndex > 0: card = picked[cardIndex - 1]
        case 3: move(to: beforePayday)
        default: move(to: step - 1)
        }
    }

    // MARK: - Chrome

    private func topBar(shown: Double) -> some View {
        ZStack {
            HStack(spacing: 6) {
                ForEach(1...stepCount, id: \.self) { index in
                    Button { move(to: index == 2 && picked.isEmpty ? 1 : index) } label: {
                        Capsule()
                            .fill(index <= step ? Color.appPrimary : Color.appBorder.opacity(0.5))
                            .frame(width: index == step ? 26 : 8, height: 8)
                            .animation(.settle(0.45), value: step)
                            .frame(height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(index >= step)
                    .accessibilityLabel(L("Langkah %lld", index))
                }
            }
            HStack(spacing: 0) {
                if step > 1 || isGuest {
                    Button(action: goBack) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 22))
                            .foregroundStyle(Color.appPrimary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Kembali")
                    .padding(.leading, 12)
                } else if opener.stage != .asking {
                    textButton(referralAccepted ? L("Kode terpakai") : L("Kode ajak")) { showsCode = true }
                        .disabled(referralAccepted)
                        .padding(.leading, 16)
                        .opacity(shown)
                }
                Spacer(minLength: 0)
                Group {
                    if opener.stage == .asking {
                        textButton(L("Lewati")) { name = L("Tamu"); isNameless = true; leaveName() }
                    } else if step == 1 {
                        textButton(L("Lewati"), action: skipWallets).opacity(shown)
                    } else if step == 2, !isLastCard {
                        textButton(L("Lewati semua")) { move(to: 3) }
                    } else {
                        Text(verbatim: "\(step)/\(stepCount)")
                            .font(.app(13)).foregroundStyle(Color.appTextSecondary).monospacedDigit()
                            .padding(.trailing, 8)
                    }
                }
                .padding(.trailing, 8)
            }
        }
        .frame(height: 44)
    }

    private func textButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.app(16, weight: .medium)).foregroundStyle(Color.appTextSecondary)
                .padding(.horizontal, 8).frame(minWidth: 44).frame(height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func paydayButtons(isShort: Bool) -> some View {
        VStack(spacing: isShort ? 8 : 14) {
            if isGuest {
                Text("Data akun tamu hilang kalau kamu keluar, app dihapus, atau 90 hari tidak dibuka.")
                    .font(.app(14)).foregroundStyle(Color.appTextSecondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                SmartSheetFooter(primary: L("Masuk ke Sakuu"), onPrimary: { finish() })
            } else {
                SmartSheetFooter(primary: L("Lanjut"), isEnabled: payday != nil, secondary: L("Lewati"),
                                 onPrimary: { move(to: 4) }, onSecondary: { payday = nil; move(to: 4) })
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, isShort ? 8 : 16)
        .padding(.bottom, 10)
        .background(alignment: .top) {
            // Content scrolls under a short fade above the button.
            LinearGradient(colors: [Color.appBackground.opacity(0), Color.appBackground], startPoint: .top, endPoint: .bottom)
                .frame(height: isShort ? 8 : 32)
                .offset(y: isShort ? -8 : -32)
                .allowsHitTesting(false)
        }
    }

    // MARK: - Saving

    /// Saves everything; success replaces this view (the welcome screen takes over), failure shows the retry screen.
    private func finish(joiningPlus: Bool = false) {
        joinsPlus = joiningPlus
        authViewModel.errorMessage = nil
        phase = .saving
        Task {
            await onFinish(setup)
            if authViewModel.errorMessage != nil { phase = .failed } else { SetupDraftStore.clear(owner: draftOwner) }
        }
    }

    private var savingScreen: some View {
        // Same layout as the top of SetupWelcomeView, which continues from here.
        VStack(spacing: 0) {
            SetupSavingHeader(saved: false)
                .padding(.horizontal, 24).padding(.top, 64)
            SetupSummaryList(rows: savingRows)
                .padding(.horizontal, 24).padding(.top, 28)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground)
    }

    private var savingRows: [SetupSummaryRow] {
        SetupSummaryRow.rows(wallets: setup.wallets.map(\.name), expense: OnboardingCategory.expense.count,
                             income: OnboardingCategory.income.count, paydayDay: payday)
    }

    private var failedScreen: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            ShakingBadge()
                .padding(.bottom, 24)
            Text("Setup belum tersimpan")
                .font(.app(28, weight: .bold)).tracking(-0.3)
                .rise(true, y: 16, delay: 0)
            Text("Koneksi terputus. Jawabanmu masih ada di iPhone ini, jadi tidak perlu mengisi ulang.")
                .font(.app(15)).foregroundStyle(Color.appTextSecondary).lineSpacing(3)
                .padding(.top, 10)
                .rise(true, y: 16, delay: 0.08)
            Spacer()
            PrimaryButton(title: L("Coba lagi")) { finish(joiningPlus: joinsPlus) }
            Button {
                authViewModel.errorMessage = nil
                phase = .steps
            } label: {
                Text("Kembali ke setup").font(.app(15, weight: .medium)).foregroundStyle(Color.appTextSecondary)
                    .frame(maxWidth: .infinity).frame(height: 48)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground)
    }
}

/// The red cross on the failure screen, shaking once.
private struct ShakingBadge: View {
    @State private var shakes = 0

    var body: some View {
        Image(systemName: "xmark")
            .font(.system(size: 30, weight: .semibold))
            .foregroundStyle(Color.appError)
            .frame(width: 72, height: 72)
            .background(Color.appError.opacity(0.12), in: Circle())
            .modifier(ShakeEffect(shakes: CGFloat(shakes)))
            .onAppear { withAnimation(.settle(0.5).delay(0.15)) { shakes = 1 } }
    }
}
