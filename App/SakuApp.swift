import SwiftUI

@main
struct SakuApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var authViewModel = AuthViewModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // A static let is created on first use; touch it now so cold_start measures from launch, not from the first Beranda.
        _ = Analytics.launchedAt
    }

    var body: some Scene {
        // Keep this closure free of state reads: SwiftUI may re-run it on its async
        // render thread during animations, which trips Swift 6's main-actor check.
        WindowGroup {
            RootView()
                .environmentObject(authViewModel)
                .opensLegalLinksInApp()
                .onChange(of: scenePhase) { _, phase in
                    Analytics.scenePhaseChanged(active: phase == .active)
                    guard phase == .active else { return }
                    DraftStore.shared.ingestSharedText()
                    PlusPurchases.shared.startListening()
                    Task { await PlusPurchases.shared.refresh() }
                }
        }
    }
}

/// Picks the top-level screen: splash, dashboard, onboarding, or sign-in.
struct RootView: View {
    /// The welcome screen's colour fills the screen and nothing moves any more.
    @State private var welcomeCovers = false
    /// Its animation is over: only now Beranda loads behind it, which would make it stutter.
    @State private var loadsHome = false
    @EnvironmentObject var authViewModel: AuthViewModel
    @ObservedObject private var workspaceStore = WorkspaceStore.shared
    @Environment(\.scenePhase) private var scenePhase
    /// A new account or a switch of Workspace starts Beranda over.
    private var dashboardIdentity: String {
        let user: String = authViewModel.currentUser?.id ?? ""
        return user + "-" + String(workspaceStore.epoch)
    }
    @AppStorage("appTheme") private var appTheme: ThemeOption = .system
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @AppStorage("appLanguage") private var appLanguage = "id"

    enum ThemeOption: String {
        case light = "Terang"
        case dark = "Gelap"
        case system = "Sistem"

        var colorScheme: ColorScheme? {
            switch self {
            case .light: return .light
            case .dark: return .dark
            case .system: return nil
            }
        }
    }

    /// First name from the Google/Apple account, unless the profile only has an email.
    private var prefilledName: String {
        guard let name = authViewModel.currentUser?.displayName, !name.contains("@") else { return "" }
        return name.split(separator: " ").first.map(String.init) ?? ""
    }

    var body: some View {
        ZStack {
            if authViewModel.showSplash {
                if AppLock.shared.lockedAtLaunch {
                    // the lock screen is the splash then; a second pocket behind it would show while it fades
                    Color.appBrand.ignoresSafeArea()
                        .onAppear { authViewModel.splashAnimationFinished() }
                        .transition(.opacity)
                } else {
                    SplashView { authViewModel.splashAnimationFinished() }
                        .transition(.opacity)
                }
            } else if let date = authViewModel.pendingDeletion {
                PendingDeletionView(date: date, authViewModel: authViewModel)
                    .transition(.opacity)
            } else if authViewModel.isAuthenticated, authViewModel.needsSetup {
                SetupOnboardingView(initialName: prefilledName) { setup in
                    await authViewModel.completeSetup(setup)
                }
                .transition(.opacity)
            } else if authViewModel.isAuthenticated, authViewModel.welcome != nil, !loadsHome {
                Color.appBackground.ignoresSafeArea()
            } else if authViewModel.isAuthenticated {
                // another account (switched from a guest) starts Beranda over
                DashboardView()
                    .id(dashboardIdentity)
                    .appUpdateHost()
                    .transition(.opacity)
            } else if !hasSeenOnboarding {
                // the intro melts away while the sign-in screen rises
                OnboardingView { hasSeenOnboarding = true }
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .offset(y: -70))))
            } else {
                SignInView()
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.4), value: authViewModel.isAuthenticated)
        .animation(.easeInOut(duration: 0.5), value: authViewModel.showSplash)
        .animation(.settle(0.6), value: hasSeenOnboarding)
        .animation(.easeInOut(duration: 0.4), value: authViewModel.needsSetup)
        .animation(.easeInOut(duration: 0.4), value: authViewModel.pendingDeletion)
        .overlay {
            // setup was just saved: the welcome screen sits over Beranda until a button lets it slide away
            if let welcome = authViewModel.welcome {
                SetupWelcomeView(welcome: welcome, onSettled: { welcomeCovers = true }) { next in
                    welcomeCovers = false
                    loadsHome = false
                    authViewModel.afterWelcome = next
                    withAnimation(.settle(0.4)) { authViewModel.welcome = nil }
                }
                .transition(.asymmetric(insertion: .identity, removal: .opacity.combined(with: .offset(y: -24))))
                .zIndex(10)
                .task {
                    try? await Task.sleep(for: .seconds(welcome.joinedPlus ? 10 : 3))
                    if !Task.isCancelled { loadsHome = true }
                }
            }
        }
        .draftsDoneHost()
        .toastHost()
        .guestLinkDialogs()
        .workspaceHost()
        // someone may have removed this person from a Workspace, or handed it over, while the app was away
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, authViewModel.currentUser != nil { Task { await workspaceStore.load(); await PushRegistration.refresh(); await NotificationManager.shared.resyncDailyReminder() } }
        }
        .task(id: authViewModel.currentUser?.id) {
            if authViewModel.currentUser != nil { await workspaceStore.load(); await PushRegistration.refresh() } else { workspaceStore.reset() }
        }
        // a guest who saved their account is no longer a guest: AI and the rest open up
        .onChange(of: authViewModel.currentUser?.isGuest) { _, isGuest in DraftStore.shared.isGuest = isGuest == true }
        .task { await authViewModel.checkSession() }
        // a white clock over the welcome screen's green or black
        .preferredColorScheme(welcomeCovers ? .dark : appTheme.colorScheme)
        .environment(\.locale, AppLanguage.locale)
        .id(appLanguage)
        .onChange(of: appLanguage) { _, _ in Task { await PushRegistration.refresh(); await NotificationManager.shared.resyncDailyReminder() } }
        // the daily reminder drops today's once something is recorded; this also covers the app being opened
        .onReceive(TransactionStore.shared.$transactions.debounce(for: .seconds(1), scheduler: RunLoop.main)) { _ in
            guard authViewModel.currentUser != nil else { return }
            Task { await NotificationManager.shared.resyncDailyReminder() }
        }
    }
}
