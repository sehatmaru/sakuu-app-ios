import SwiftUI

/// Setup for every new user: name, wallets, rough starting balances, categories, payday and, for real accounts, the Saku Plus trial offer (Enhancement 2).
/// Guests run it before their account exists (`onBack` returns to sign-in) and skip the Plus offer; Google/Apple
/// users run it right after signing up, with the name prefilled.
struct SetupOnboardingView: View {
    /// Where the saving of the setup stands: the steps, the wait, or a failure with a retry.
    private enum Phase { case steps, saving, failed }

    var initialName = ""
    /// Nil after sign-in: there's nothing to go back to.
    var onBack: (() -> Void)?
    /// Applies the setup; the view shows `authViewModel.errorMessage` if it fails.
    let onFinish: (OnboardingSetup) async -> Void

    @EnvironmentObject var authViewModel: AuthViewModel
    @State private var step = 1
    @State private var isForward = true
    @State private var name = ""
    /// Categories left selected; the built-in ones start all on.
    @State private var selectedCategories = Set(OnboardingCategory.all.map(\.key))
    @State private var payday: Int?
    /// Tiles rise in one after another when step 4 opens.
    @State private var categoriesEntered = false
    /// Picked wallet ids, oldest first; the last three sit on top of the pocket. Every wallet offered starts on.
    @State private var picked: [String] = GuestWallet.all.map(\.id)
    @State private var amounts: [String: Double] = [:]
    @State private var focusedCard: String?
    @FocusState private var isNameFocused: Bool
    /// Referral code of a friend, real accounts only (Fitur 2 K6: guests take no part).
    @State private var referralCode = ""
    @State private var referralAccepted = false
    /// The code the "Cek" button found valid; typing anything else clears it.
    @State private var referralChecked: String?
    @State private var isTestingCode = false
    @State private var referralMessage: String?
    @State private var isCheckingCode = false
    @State private var joinsPlus = false
    @State private var phase: Phase = .steps
    @State private var didRestore = false

    /// Whose answers are kept on this phone: the signed-in account, or the guest-to-be.
    private var draftOwner: String { isGuest ? "guest" : (authViewModel.currentUser?.id ?? "account") }
    private var draft: SetupDraft {
        SetupDraft(step: step, name: name, selectedCategories: selectedCategories.sorted(), payday: payday, picked: picked,
                   amounts: amounts, referralCode: referralCode, referralAccepted: referralAccepted,
                   referralChecked: referralChecked, version: SetupDraft.currentVersion)
    }

    /// Brings back the answers of a setup that was interrupted (app killed), once.
    private func restoreDraft() {
        guard !didRestore else { return }
        didRestore = true
        guard let saved = SetupDraftStore.load(owner: draftOwner) else { return }
        step = min(max(saved.currentStep, 1), stepCount)
        name = saved.name
        if !saved.selectedCategories.isEmpty { selectedCategories = Set(saved.selectedCategories) }
        payday = saved.payday
        let offered = saved.picked.filter { id in GuestWallet.all.contains { $0.id == id } }
        picked = offered.isEmpty ? GuestWallet.all.map(\.id) : offered
        amounts = saved.amounts.filter { picked.contains($0.key) }
        referralCode = saved.referralCode
        referralAccepted = saved.referralAccepted
        referralChecked = saved.referralChecked
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var pickedWallets: [GuestWallet] { picked.compactMap { id in GuestWallet.all.first { $0.id == id } } }
    private var balanceWallets: [GuestWallet] { pickedWallets }
    private var total: Double { balanceWallets.reduce(0) { $0 + (amounts[$1.id] ?? 0) } }

    private var isGuest: Bool { onBack != nil }
    private var stepCount: Int { isGuest ? 5 : 6 }

    private var setup: OnboardingSetup {
        OnboardingSetup(
            name: trimmedName,
            wallets: pickedWallets.map { .init(name: $0.name, type: $0.type, icon: $0.iconId, balance: amounts[$0.id] ?? 0) },
            hiddenCategoryKeys: Set(OnboardingCategory.all.map(\.key)).subtracting(selectedCategories),
            paydayDay: payday,
            joinsPlus: joinsPlus && !isGuest
        )
    }

    private var selectedExpenseCount: Int { OnboardingCategory.expense.filter { selectedCategories.contains($0.key) }.count }
    private var selectedIncomeCount: Int { OnboardingCategory.income.filter { selectedCategories.contains($0.key) }.count }
    /// Recording needs at least one category of each kind to pick from.
    private var categoriesValid: Bool { selectedExpenseCount > 0 && selectedIncomeCount > 0 }
    private var categoryCTA: String {
        if selectedExpenseCount == 0 { return L("Pilih minimal 1 pengeluaran") }
        if selectedIncomeCount == 0 { return L("Pilih minimal 1 pemasukan") }
        return L("Lanjut · %lld dipilih", selectedExpenseCount + selectedIncomeCount)
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                topBar

                ZStack {
                    switch step {
                    case 1: nameStep
                    case 2: walletStep
                    case 3: balanceStep
                    case 4: categoryStep
                    case 5: SetupPaydayStep(payday: $payday)
                    default: PlusPaywallView(reason: .general, setup: SetupOffer(done: { finish(joiningPlus: true) }, skip: { finish() }))
                    }
                }
                .id(step)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(x: isForward ? 36 : -36)),
                    removal: .opacity.combined(with: .offset(x: isForward ? -24 : 24))
                ))
                .frame(maxHeight: .infinity, alignment: .top)
                .clipped()

                if step < 6 { cta }
            }
            .background(Color.appBackground)

            if phase == .saving { savingScreen.transition(.opacity).zIndex(2) }
            if phase == .failed { failedScreen.transition(.opacity).zIndex(3) }
        }
        .animation(.easeOut(duration: 0.2), value: phase)
        .onAppear {
            AppUpdateStore.shared.markInstallFresh()
            authViewModel.errorMessage = nil
            restoreDraft()
            if name.isEmpty { name = initialName }
            trackStep()
        }
        .onChange(of: step) { _, _ in trackStep() }
        .onChange(of: draft) { _, value in
            if didRestore, phase == .steps { SetupDraftStore.save(value, owner: draftOwner) }
        }
    }

    private func trackStep() {
        Analytics.track(.setupStepViewed, ["step": .int(step), "flow": isGuest ? "guest" : "account"])
    }

    private func move(to newStep: Int) {
        if newStep < step { Analytics.track(.setupStepBack, ["step": .int(step), "flow": isGuest ? "guest" : "account"]) }
        isForward = newStep > step
        isNameFocused = false
        withAnimation(.settle(0.5)) { step = newStep }
    }

    // MARK: - Chrome

    private var topBar: some View {
        HStack(spacing: 0) {
            Button {
                if step == 4, balanceWallets.isEmpty { move(to: 2) } else if step > 1 { move(to: step - 1) } else { onBack?() }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.appPrimary)
                    .frame(width: 44, height: 44)
            }
            .opacity(step == 1 && onBack == nil ? 0 : 1)
            .disabled(step == 1 && onBack == nil)
            .accessibilityLabel("Kembali")

            HStack(spacing: 6) {
                ForEach(1...stepCount, id: \.self) { index in
                    Button { if index < step { move(to: index) } } label: {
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
            .frame(maxWidth: .infinity)

            Text("\(step)/\(stepCount)")
                .font(.app(13))
                .foregroundStyle(Color.appTextSecondary)
                .monospacedDigit()
                .frame(width: 44, alignment: .trailing)
                .padding(.trailing, 12)
        }
        .frame(height: 44)
        .padding(.leading, 12)
        .padding(.trailing, 4)
    }

    private var cta: some View {
        VStack(spacing: 4) {
            switch step {
            case 1:
                PrimaryButton(title: L("Lanjut"), isLoading: isCheckingCode, isEnabled: !trimmedName.isEmpty) { continueFromName() }
            case 2:
                PrimaryButton(title: picked.isEmpty ? L("Pilih minimal 1") : L("Lanjut · %lld dipilih", picked.count),
                              isEnabled: !picked.isEmpty) { move(to: balanceWallets.isEmpty ? 4 : 3) }
            case 3:
                PrimaryButton(title: L("Lanjut")) { move(to: 4) }
            case 4:
                PrimaryButton(title: categoryCTA, isEnabled: categoriesValid) { move(to: 5) }
            case 5:
                if isGuest {
                    SmartSheetFooter(primary: L("Masuk ke Sakuu"), onPrimary: { finish() })
                } else {
                    SmartSheetFooter(primary: L("Lanjut"), secondary: L("Lewati"),
                                     onPrimary: { move(to: 6) }, onSecondary: { finish() })
                }
            default:
                EmptyView()
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 10)
        .background(alignment: .top) {
            // Content scrolls under a short fade above the button.
            LinearGradient(colors: [Color.appBackground.opacity(0), Color.appBackground], startPoint: .top, endPoint: .bottom)
                .frame(height: 32)
                .offset(y: -32)
                .allowsHitTesting(false)
        }
    }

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
        SetupSummaryRow.rows(wallets: setup.wallets.map(\.name), expense: selectedExpenseCount,
                             income: selectedIncomeCount, paydayDay: payday)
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

    private func heading(_ title: String, _ subtitle: String?, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: size == 34 ? 12 : 10) {
            Text(title)
                .font(.app(size, weight: .bold))
                .tracking(0.2)
                .foregroundStyle(Color.appText)
            if let subtitle {
                Text(subtitle)
                    .font(.app(size == 34 ? 17 : 16))
                    .lineSpacing(2.6)
                    .foregroundStyle(Color.appTextSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }

    // MARK: - 1 · Name

    private var referralState: SetupCodeState {
        if referralAccepted || referralChecked != nil { return .ok }
        return referralMessage != nil ? .bad : .idle
    }

    private var nameStep: some View {
        SetupNameStep(name: $name, referralCode: $referralCode, isGuest: isGuest, codeState: referralState,
                      message: referralMessage, isFocused: $isNameFocused,
                      onCodeComplete: { checkReferralCode() },
                      onBadCodeShown: { referralCode = "" })
            .onChange(of: referralCode) { _, value in
                referralMessage = nil
                if referralChecked != value { referralChecked = nil }
            }
            .onAppear { Task { try? await Task.sleep(for: .milliseconds(450)); isNameFocused = true } }
    }

    /// Finds out whether the code works, without using it or leaving the step.
    private func checkReferralCode() {
        let code = referralCode.trimmingCharacters(in: .whitespaces)
        guard code.count == 6, !isTestingCode else { return }
        isTestingCode = true
        referralMessage = nil
        Task {
            defer { isTestingCode = false }
            do {
                try await SupabaseSDK.checkReferralCode(code)
                referralChecked = code
            } catch {
                referralMessage = ReferralFailure.message(for: error)
            }
        }
    }

    /// Goes to step 2; a typed code is checked first and a wrong one keeps the user here with the reason.
    private func continueFromName() {
        guard !isCheckingCode else { return }
        let code = referralCode.trimmingCharacters(in: .whitespaces)
        guard onBack == nil, !code.isEmpty, !referralAccepted else { move(to: 2); return }
        isCheckingCode = true
        Task {
            defer { isCheckingCode = false }
            do {
                try await SupabaseSDK.redeemReferralCode(code)
                Analytics.track(.referralCodeApplied, ["ok": true])
                referralAccepted = true
                move(to: 2)
            } catch {
                // The account already holds a code (used before the app was killed): nothing left to enter, carry on.
                if "\(error)".contains("referral_already_used") {
                    referralAccepted = true
                    move(to: 2)
                } else {
                    Analytics.track(.referralCodeApplied, ["ok": false])
                    referralMessage = ReferralFailure.message(for: error)
                }
            }
        }
    }

    // MARK: - 2 · Wallets

    /// iPhone SE and mini: smaller illustration so the wallet list shows.
    private static var shortScreen: Bool { UIScreen.main.bounds.height < 700 }

    private var walletStep: some View {
        ScrollView {
            VStack(spacing: 0) {
                heading(L("Dompet apa yang kamu pakai?"), nil, size: 30)
                    .padding(.top, 20)

                pocketPreview
                    .scaleEffect(Self.shortScreen ? 0.6 : 1)
                    .frame(width: Self.shortScreen ? 138 : 230, height: Self.shortScreen ? 138 : 230)
                    .padding(.top, Self.shortScreen ? 10 : 22)

                Text(picked.isEmpty ? L("Belum ada dompet dipilih") : L("%lld dompet dipilih", picked.count))
                    .font(.app(14))
                    .foregroundStyle(Color.appTextSecondary)
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.2), value: picked.count)
                    .padding(.top, 12)

                Text("Lepas yang tidak perlu. Dompet lain bisa ditambah nanti di menu Dompet.")
                    .font(.app(13))
                    .foregroundStyle(Color.appTextTertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(GuestWallet.groups, id: \.name) { walletGroup($0.name, $0.items) }
                }
                .padding(.horizontal, 24)
            }
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
    }

    private func walletGroup(_ title: String, _ items: [GuestWallet]) -> some View {
        let count = items.filter { picked.contains($0.id) }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L(title))
                    .font(.app(13))
                    .tracking(0.2)
                    .foregroundStyle(Color.appTextSecondary)
                Spacer()
                Text("\(count) dari \(items.count)")
                    .font(.app(13))
                    .foregroundStyle(count == 0 ? Color.appError : Color.appTextSecondary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.2), value: count)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(items) { walletTile($0) }
            }
        }
        .padding(.top, 22)
    }

    /// The three latest picks fan out of a green pocket; the rest fade away inside it.
    private var pocketPreview: some View {
        let top3 = Array(picked.suffix(3).reversed())
        let slots: [(width: CGFloat, top: CGFloat, angle: Double, x: CGFloat)] = [(209, 60, 0, 0), (189, 30, 4, 9), (168, 0, -7, -12)]
        return ZStack(alignment: .topLeading) {
            ForEach(GuestWallet.all) { w in
                let rank = top3.firstIndex(of: w.id)
                let slot = rank.map { slots[$0] } ?? (168, 110, 0, 0)
                RoundedRectangle(cornerRadius: 12)
                    .fill(w.color)
                    .overlay(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color(hex: "F3D48A"))
                            .frame(width: 18, height: 13)
                            .padding(10)
                    }
                    .overlay(alignment: .topTrailing) {
                        Text(w.short)
                            .font(.app(10, weight: .heavy))
                            .tracking(0.5)
                            .foregroundStyle(w.ink)
                            .padding(10)
                    }
                    .frame(width: slot.width, height: 115)
                    .shadow(color: .black.opacity(0.16), radius: 5, y: -3)
                    .opacity(rank == nil ? 0 : 1)
                    .animation(.easeInOut(duration: 0.3), value: rank)
                    .rotationEffect(.degrees(slot.angle))
                    .offset(x: (230 - slot.width) / 2 + slot.x, y: slot.top)
                    .zIndex(Double(rank.map { 3 - $0 } ?? 0))
                    .animation(.settle(0.62), value: rank)
            }

            PocketShape(curve: 97 / 131)
                .fill(Color.appBrand)
                .overlay(alignment: .top) {
                    DashedLine()
                        .stroke(.white.opacity(0.55), style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
                        .frame(height: 2.5)
                        .padding(.horizontal, 26)
                        .padding(.top, 18)
                }
                .frame(width: 230, height: 131)
                .offset(y: 99)
                .zIndex(5)
        }
        .frame(width: 230, height: 230, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func walletTile(_ w: GuestWallet) -> some View {
        let on = picked.contains(w.id)
        return Button { toggle(w.id) } label: {
            VStack(alignment: .leading, spacing: 0) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(on ? w.ink.opacity(0.35) : w.color)
                    .frame(width: 22, height: 14)
                Spacer(minLength: 0)
                Text(w.name)
                    .font(.app(14, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 78)
            .foregroundStyle(on ? w.ink : Color.appText)
            .background(on ? w.color : Color.appFill, in: RoundedRectangle(cornerRadius: 14))
            .overlay(alignment: .topTrailing) {
                Circle()
                    .fill(w.ink)
                    .frame(width: 20, height: 20)
                    .overlay {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(w.color)
                    }
                    .padding(10)
                    .opacity(on ? 1 : 0)
                    .animation(.easeInOut(duration: 0.2), value: on)
                    .scaleEffect(on ? 1 : 0.3)
                    .animation(.timingCurve(0.3, 1.5, 0.5, 1, duration: 0.32), value: on)
            }
            .shadow(color: on ? w.color.opacity(0.32) : .clear, radius: 9, y: 8)
            .animation(.easeInOut(duration: 0.26), value: on)
            .offset(y: on ? -2 : 0)
            .animation(.timingCurve(0.3, 1.3, 0.5, 1, duration: 0.32), value: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func toggle(_ id: String) {
        if let i = picked.firstIndex(of: id) {
            picked.remove(at: i)
            if focusedCard == id { focusedCard = nil }
        } else {
            picked.append(id)
            focusedCard = id
        }
    }

    // MARK: - 3 · Balances

    private var balanceStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                heading(L("Berapa saldonya sekarang?"), L("Kira-kira saja, nanti bisa disesuaikan."), size: 30)
                    .padding(.top, 20)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Total saldo · \(balanceWallets.count) akun")
                        .font(.app(15))
                        .foregroundStyle(Color.appTextSecondary)
                    HStack(alignment: .top, spacing: 4) {
                        Text("Rp")
                            .font(.app(22))
                            .foregroundStyle(Color.appTextSecondary)
                            .padding(.top, 8)
                        CountingText(value: total) { $0.formattedAsDigits() }
                            .font(.app(52, weight: .light))
                            .tracking(-2)
                            .foregroundStyle(Color.appText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .animation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.6), value: total)
                    }
                    .monospacedDigit()
                }
                .padding(.horizontal, 24)
                .padding(.top, 26)

                VStack(spacing: 0) {
                    ForEach(Array(balanceWallets.enumerated()), id: \.element.id) { i, w in
                        balanceCard(w)
                            .padding(.top, i == 0 ? 0 : -10)
                            .zIndex(Double(i))
                    }
                    Text("Ketuk kartu untuk mengubah saldo")
                        .font(.app(13))
                        .foregroundStyle(Color.appTextTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 16)
                }
                .padding(.horizontal, 24)
                .padding(.top, 24)
            }
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
    }

    private static let chips: [(label: String, value: Double)] = [("+50 rb", 50_000), ("+100 rb", 100_000), ("+1 jt", 1_000_000), ("Reset", 0)]

    private func balanceCard(_ w: GuestWallet) -> some View {
        let isOpen = focusedCard == w.id
        let amount = amounts[w.id] ?? 0
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(w.name).font(.app(15, weight: .bold))
                    Text(w.type.rawValue).font(.app(12)).opacity(0.78)
                }
                Spacer()
                Text("Rp" + amount.formattedAsDigits())
                    .font(.app(17, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .opacity(isOpen ? 0 : 1)
                    .animation(.easeInOut(duration: 0.2), value: isOpen)
            }
            .frame(height: 64)

            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 3) {
                    Text("Rp").font(.app(17)).opacity(0.8).padding(.top, 5)
                    Text(amount.formattedAsDigits())
                        .font(.app(36, weight: .light))
                        .tracking(-1.2)
                        .contentTransition(.numericText())
                }
                .monospacedDigit()

                HStack(spacing: 6) {
                    ForEach(Self.chips, id: \.label) { chip in
                        Button {
                            withAnimation(.snappy) {
                                focusedCard = w.id
                                amounts[w.id] = chip.value == 0 ? 0 : amount + chip.value
                            }
                        } label: {
                            Text(L(chip.label))
                                .font(.app(13, weight: .semibold))
                                .padding(.horizontal, 12)
                                .frame(height: 32)
                                .background(w.ink.opacity(0.2), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .opacity(isOpen ? 1 : 0)
            .animation(.easeInOut(duration: 0.28).delay(0.14), value: isOpen)
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: isOpen ? 172 : 64, alignment: .top)
        .foregroundStyle(w.ink)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(w.color)
                .overlay(alignment: .topTrailing) {
                    Circle().stroke(w.ink.opacity(0.12), lineWidth: 1)
                        .frame(width: 220, height: 220)
                        .offset(x: 50, y: -70)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.14), radius: 6, y: -3)
        .animation(.settle(0.48), value: isOpen)
        .contentShape(Rectangle())
        .onTapGesture { focusedCard = isOpen ? nil : w.id }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(w.name), Rp\(amount.formattedAsDigits())")
    }
}

// MARK: - 4 · Categories, 5 · Payday

extension SetupOnboardingView {
    /// Same idea as picking wallets: a pocket the first picks fan out of, then small pockets to toggle.
    /// Everything starts selected; unselect what you won't use.
    fileprivate var categoryStep: some View {
        ScrollView {
            VStack(spacing: 0) {
                heading(L("Kategori apa yang kamu pakai?"), nil, size: 30)
                    .padding(.top, 20)

                categoryPocket
                    .padding(.top, 22)

                Text("\(selectedCategories.count) kategori dipilih")
                    .font(.app(14))
                    .foregroundStyle(Color.appTextSecondary)
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.2), value: selectedCategories.count)
                    .padding(.top, 12)
                Text("Lepas yang tidak perlu. Bisa diubah lagi di Profil › Kategori.")
                    .font(.app(13))
                    .foregroundStyle(Color.appTextTertiary)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 0) {
                    categoryGroup(L("Pengeluaran"), OnboardingCategory.expense, count: selectedExpenseCount, offset: 0)
                    categoryGroup(L("Pemasukan"), OnboardingCategory.income, count: selectedIncomeCount,
                                  offset: OnboardingCategory.expense.count)
                }
                .padding(.horizontal, 24)
            }
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .onAppear { categoriesEntered = true }
        .onDisappear { categoriesEntered = false }
    }

    /// The first three selected categories rise out of the pocket; unselecting one drops it in
    /// and the next takes its place.
    private var categoryPocket: some View {
        let top3 = OnboardingCategory.all.filter { selectedCategories.contains($0.key) }.prefix(3).map(\.key)
        let slots: [(width: CGFloat, top: CGFloat, angle: Double, x: CGFloat)] = [(209, 60, 0, 0), (189, 30, 4, 9), (168, 0, -7, -12)]
        return ZStack(alignment: .topLeading) {
            ForEach(OnboardingCategory.all) { c in
                let rank = top3.firstIndex(of: c.key)
                let slot = rank.map { slots[$0] } ?? (168, 110, 0, 0)
                RoundedRectangle(cornerRadius: 12)
                    .fill(c.color)
                    .overlay(alignment: .topLeading) {
                        Image(systemName: c.icon)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(10)
                    }
                    .overlay(alignment: .topTrailing) {
                        Text(c.name.uppercased())
                            .font(.app(10, weight: .heavy))
                            .tracking(0.5)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(10)
                            .padding(.leading, 30)
                    }
                    .frame(width: slot.width, height: 115)
                    .shadow(color: .black.opacity(0.16), radius: 5, y: -3)
                    .opacity(rank == nil ? 0 : 1)
                    .animation(.easeInOut(duration: 0.3), value: rank)
                    .rotationEffect(.degrees(slot.angle))
                    .offset(x: (230 - slot.width) / 2 + slot.x, y: slot.top)
                    .zIndex(Double(rank.map { 3 - $0 } ?? 0))
                    .animation(.settle(0.62), value: rank)
            }

            PocketShape(curve: 97 / 131)
                .fill(Color.appBrand)
                .overlay(alignment: .top) {
                    DashedLine()
                        .stroke(.white.opacity(0.55), style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
                        .frame(height: 2.5)
                        .padding(.horizontal, 26)
                        .padding(.top, 18)
                }
                .frame(width: 230, height: 131)
                .offset(y: 99)
                .zIndex(5)
        }
        .frame(width: 230, height: 230, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func categoryGroup(_ title: String, _ items: [OnboardingCategory], count: Int, offset: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.app(13))
                    .tracking(0.2)
                    .foregroundStyle(Color.appTextSecondary)
                Spacer()
                Text("\(count) dari \(items.count)")
                    .font(.app(13))
                    .foregroundStyle(count == 0 ? Color.appError : Color.appTextSecondary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.2), value: count)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0, alignment: .top), count: 3), spacing: 24) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    categoryTile(item)
                        .opacity(categoriesEntered ? 1 : 0)
                        .offset(y: categoriesEntered ? 0 : 16)
                        .animation(.settle(0.5).delay(Double(offset + index) * 0.03), value: categoriesEntered)
                }
            }
        }
        .padding(.top, 22)
    }

    private func categoryTile(_ c: OnboardingCategory) -> some View {
        let on = selectedCategories.contains(c.key)
        return Button {
            if on { selectedCategories.remove(c.key) } else { selectedCategories.insert(c.key) }
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            CategoryChoice(name: c.name, icon: c.icon, isOn: on, width: 64, nameSize: 14, fill: .appFill)
                .frame(maxWidth: .infinity, alignment: .top)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Wallet offered in guest setup; `iconId` maps onto `WalletIcon` so the saved
/// account shows the same logo elsewhere in the app.
private struct GuestWallet: Identifiable {
    let id: String
    let name: String
    let type: Account.AccountType

    /// The brand colour the wallet has everywhere else in the app (`WalletIcon`).
    var color: Color { WalletIcon.resolve(id)?.color ?? Color.appBrand }
    /// Text and marks on top of the colour: dark on light brands (Jago's yellow), white on the rest.
    var ink: Color { color.isLight ? Color(hex: "1C1C1E") : .white }
    var short: String { name.uppercased() }
    var iconId: String { id }

    /// The five banks of the Free plan's wallet limit, all on from the start; other wallets are added later under Dompet.
    static let groups: [(name: String, items: [GuestWallet])] = [
        ("Bank", [
            GuestWallet(id: "bca", name: "BCA", type: .bank),
            GuestWallet(id: "mandiri", name: "Mandiri", type: .bank),
            GuestWallet(id: "bri", name: "BRI", type: .bank),
            GuestWallet(id: "bni", name: "BNI", type: .bank),
            GuestWallet(id: "jago", name: "Jago", type: .bank),
        ]),
    ]

    static let all = groups.flatMap(\.items)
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
