import LocalAuthentication
import SwiftUI

/// Kunci aplikasi (Profil > Pengaturan): Face ID, Touch ID or the iPhone passcode before Sakuu opens, and a cover that
/// hides the numbers in the app switcher. The choice lives on this device. The lock is its own window above everything,
/// because an overlay on the root view would sit under open sheets.
@MainActor
final class AppLock: NSObject, ObservableObject {
    static let shared = AppLock()

    enum Phase {
        /// Only hides the content (app switcher, Control Center); goes away by itself.
        case cover
        /// Waiting for Face ID; `failed` when it did not recognise the person.
        case locked(failed: Bool)
        /// Recognised: the cards come out of the pocket, then the window fades.
        case opening
    }

    static let delays = [0, 1, 5]

    @Published private(set) var isOn: Bool
    /// Minutes away before Sakuu asks again; 0 = every time.
    @Published var delay: Int { didSet { defaults.set(delay, forKey: Self.delayKey) } }
    @Published private(set) var phase = Phase.cover
    @Published private(set) var isAsking = false

    /// The app started locked, so the lock screen takes the place of the splash.
    private(set) var lockedAtLaunch = false

    private static let onKey = "appLockOn"
    private static let delayKey = "appLockDelay"
    private let defaults = UserDefaults.standard
    private var window: UIWindow?
    /// Continuous, so neither sleep nor a changed clock shortens the time away. nil after a cold start, which always locks.
    private var leftAt: ContinuousClock.Instant?
    /// Face ID starts by itself once per return, not again after a cancel (its own prompt also makes the app inactive).
    @Published private(set) var asksByItself = true
    var isLocked: Bool { if case .locked = phase { true } else { false } }

    /// The lock or the cover is still in front of the app, its fade included.
    var isCovering: Bool { window.map { !$0.isHidden } ?? false }

    private override init() {
        isOn = defaults.bool(forKey: Self.onKey)
        delay = defaults.object(forKey: Self.delayKey) as? Int ?? 1
        super.init()
    }

    /// Called once at launch, before the first scene connects.
    func start() {
        if isOn {
            phase = .locked(failed: false)
            lockedAtLaunch = true
        }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(sceneConnected), name: UIScene.willConnectNotification, object: nil)
        center.addObserver(self, selector: #selector(resigned), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(leftApp), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(cameBack), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardShows), name: UIResponder.keyboardWillShowNotification, object: nil)
    }

    /// `away` nil = the app was not running.
    static func shouldLock(away: Duration?, delayMinutes: Int) -> Bool {
        guard let away else { return true }
        return away >= .seconds(delayMinutes * 60)
    }

    // MARK: - Leaving and coming back

    @objc private func sceneConnected(_ note: Notification) {
        if isOn { show(in: note.object as? UIWindowScene) }
    }

    @objc private func resigned() {
        // Face ID's own prompt makes the app inactive too: nothing to hide then
        guard isOn, !isAsking, !isLocked else { return }
        phase = .cover
        show()
    }

    @objc private func leftApp() {
        guard isOn else { return }
        asksByItself = true
        guard !isLocked else { return }
        leftAt = .now
        phase = .cover
        show()
    }

    @objc private func cameBack() {
        guard isOn else { return }
        if !isLocked, let leftAt, Self.shouldLock(away: leftAt.duration(to: .now), delayMinutes: delay) {
            phase = .locked(failed: false)
        }
        leftAt = nil
        guard isLocked else {
            if case .cover = phase { hide() }
            return
        }
        show()
        closeKeyboard()
        if asksByItself { Task { await unlock() } }
    }

    @objc private func keyboardShows() { if isLocked { closeKeyboard() } }

    /// The keyboard draws above every window, the lock included.
    private func closeKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: - Asking

    func unlock(withPasscode: Bool = false) async {
        guard isLocked, !isAsking else { return }
        asksByItself = false
        phase = .locked(failed: false)
        switch await ask(withPasscode: withPasscode) {
        case .yes:
            phase = .opening
            if !UIAccessibility.isReduceMotionEnabled { try? await Task.sleep(for: .milliseconds(620)) }
            // sent away again while the cards were coming out: the cover stays
            if case .opening = phase { hide() }
        case .notRecognised:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            phase = .locked(failed: true)
        case .cancelled:
            break
        }
    }

    /// Both ways ask first, so nobody else can switch the lock on or off. False when the person was not recognised.
    func set(_ on: Bool) async -> Bool {
        guard on != isOn, !isAsking, await ask(withPasscode: false) == .yes else { return false }
        if on { store(true) } else { turnOff() }
        return true
    }

    /// Also at sign-out: the next account on this phone chooses for itself.
    func turnOff() {
        store(false)
        phase = .cover
        window?.isHidden = true
        window = nil
    }

    private func store(_ on: Bool) {
        isOn = on
        defaults.set(on, forKey: Self.onKey)
    }

    private enum Answer { case yes, notRecognised, cancelled }

    private func ask(withPasscode: Bool) async -> Answer {
        isAsking = true
        defer { isAsking = false }
        let context = LAContext()
        // the lock screen has its own passcode button
        context.localizedFallbackTitle = ""
        let biometrics = !withPasscode && context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        do {
            let ok = try await context.evaluatePolicy(biometrics ? .deviceOwnerAuthenticationWithBiometrics : .deviceOwnerAuthentication,
                                                      localizedReason: L("Buka Sakuu"))
            return ok ? .yes : .notRecognised
        } catch let error as LAError {
            switch error.code {
            case .authenticationFailed, .biometryLockout: return .notRecognised
            // the iPhone itself no longer has a passcode, so there is nothing left to ask for
            case .passcodeNotSet: return .yes
            default: return .cancelled
            }
        } catch {
            return .cancelled
        }
    }

    /// False when the iPhone has no passcode: there is nothing to lock with.
    static var isAvailable: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    // MARK: - What this iPhone uses

    enum Method {
        case face, touch, passcode

        var name: String {
            switch self {
            case .face: "Face ID"
            case .touch: "Touch ID"
            case .passcode: L("kode sandi iPhone")
            }
        }
        var icon: String {
            switch self {
            case .face: "faceid"
            case .touch: "touchid"
            case .passcode: "lock"
            }
        }
    }

    static var method: Method {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return .passcode }
        return context.biometryType == .touchID ? .touch : .face
    }

    // MARK: - Window

    private func show(in scene: UIWindowScene? = nil) {
        if window == nil {
            guard let scene = scene ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
            let new = UIWindow(windowScene: scene)
            new.windowLevel = .alert + 1
            let host = UIHostingController(rootView: AppLockScreen())
            // green from the very first frame, before SwiftUI has drawn anything
            host.view.backgroundColor = UIColor(Color.appBrand)
            new.rootViewController = host
            new.accessibilityViewIsModal = true
            window = new
        }
        window?.layer.removeAllAnimations()
        window?.alpha = 1
        window?.isHidden = false
    }

    private func hide() {
        guard let window else { return }
        UIView.animate(withDuration: 0.25) { window.alpha = 0 } completion: { finished in
            if finished { window.isHidden = true }
        }
    }
}
