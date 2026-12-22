import SwiftUI

/// Profil > Pengaturan > Kunci aplikasi.
struct AppLockSettingsView: View {
    @ObservedObject private var lock = AppLock.shared
    @State private var needsPasscode = false
    private let method = AppLock.method

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    Image(systemName: method.icon).font(.system(size: 20)).foregroundStyle(Color.appTextSecondary).frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.app(17)).foregroundStyle(Color.appText)
                        Text(L("Diminta saat kamu membuka Sakuu")).font(.app(13)).foregroundStyle(Color.appTextSecondary)
                    }
                    Spacer(minLength: 8)
                    Toggle(title, isOn: Binding(get: { lock.isOn }, set: toggle))
                        .labelsHidden().tint(Color.appPrimary).frame(minWidth: 51, minHeight: 44)
                }
                .padding(.vertical, 12).frame(minHeight: 64)

                if lock.isOn {
                    delayRow.transition(.opacity)
                }
                if method != .passcode {
                    Text(L("Kalau %@ tidak berhasil, kamu bisa memakai kode sandi iPhone.", method.name))
                        .font(.app(13)).lineSpacing(2).foregroundStyle(Color.appTextSecondary)
                        .padding(.top, 8)
                }
            }
            .animation(.settle(0.3), value: lock.isOn)
            .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(Color.appBackground)
        .navigationTitle(L("Kunci aplikasi"))
        .navigationBarTitleDisplayMode(.inline)
        .hidesSmartButton()
        .confirmDialog(isPresented: $needsPasscode, icon: "lock", title: L("iPhone ini belum punya kode sandi"),
                       message: L("Pasang kode sandi di Pengaturan iPhone, lalu nyalakan kunci ini."),
                       confirmTitle: nil, cancelTitle: L("Tutup"))
    }

    private var title: String { L("Kunci dengan %@", method.name) }

    private var delayRow: some View {
        HStack(spacing: 14) {
            Image(systemName: "clock").font(.system(size: 20)).foregroundStyle(Color.appTextSecondary).frame(width: 24)
            Text(L("Kunci setelah")).font(.app(17)).foregroundStyle(Color.appText)
            Spacer(minLength: 8)
            Menu {
                Picker(L("Kunci setelah"), selection: $lock.delay) {
                    ForEach(AppLock.delays, id: \.self) { Text(label($0)).tag($0) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(label(lock.delay)).font(.app(15))
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(Color.appTextSecondary).frame(minHeight: 44)
            }
        }
        .frame(minHeight: 60)
    }

    private func label(_ minutes: Int) -> String {
        switch minutes {
        case 0: L("Langsung")
        case 1: L("1 menit")
        default: L("5 menit")
        }
    }

    private func toggle(_ on: Bool) {
        guard AppLock.isAvailable || !on else { needsPasscode = true; return }
        Task {
            guard await lock.set(on) else { return }
            Analytics.track(.settingChanged, ["setting": "app_lock", "value": on ? "on" : "off"])
        }
    }
}

/// The locked app: one closed pocket on Sakuu green, every card tucked inside. Recognised, the cards come out and the
/// app appears. The same closed pocket, without words, covers the app switcher.
struct AppLockScreen: View {
    @ObservedObject private var lock = AppLock.shared
    @State private var shakeX: CGFloat = 0
    private let logoSize: CGFloat = 124

    private var isOpening: Bool { if case .opening = lock.phase { true } else { false } }
    private var isLocked: Bool { if case .locked = lock.phase { true } else { false } }
    private var hasFailed: Bool { if case .locked(true) = lock.phase { true } else { false } }
    private var showsWords: Bool { isLocked && !lock.isAsking && !lock.asksByItself }

    var body: some View {
        let method = AppLock.method
        ZStack {
            Color.appBrand.ignoresSafeArea()

            PocketLogo(isOpen: isOpening && !UIAccessibility.isReduceMotionEnabled, stagger: 0.05, duration: 0.5,
                       motion: { .timingCurve(0.34, 1.45, 0.5, 1, duration: $0) })
                .overlay {
                    // the middle of the pocket below its seam, on the logo's 180pt grid
                    Image(systemName: method.icon)
                        .font(.system(size: 27, weight: .regular))
                        .foregroundStyle(Color.appBrand)
                        .offset(y: 45 * logoSize / 180)
                        .opacity(isLocked ? 1 : 0)
                        .animation(.easeOut(duration: 0.2), value: isLocked)
                        .accessibilityHidden(true)
                }
                .frame(width: logoSize, height: logoSize)
                .offset(x: shakeX, y: -40)

            VStack(spacing: 4) {
                Spacer()
                Text(prompt(method)).font(.app(16, weight: .medium)).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { Task { await lock.unlock() } }
                if method != .passcode {
                    Button { Task { await lock.unlock(withPasscode: true) } } label: {
                        Text(L("Pakai kode sandi iPhone")).font(.app(15)).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 32).padding(.bottom, 20)
            .opacity(showsWords ? 1 : 0)
            .animation(.easeInOut(duration: 0.2), value: showsWords)
            .accessibilityHidden(!showsWords)
        }
        .contentShape(Rectangle())
        .onTapGesture { Task { await lock.unlock() } }
        .onChange(of: hasFailed) { _, failed in if failed { shake() } }
        // light status bar on the green, in either theme
        .preferredColorScheme(.dark)
    }

    private func prompt(_ method: AppLock.Method) -> String {
        guard hasFailed else { return L("Ketuk untuk membuka") }
        return switch method {
        case .face: L("Wajah tidak dikenali. Ketuk untuk coba lagi")
        case .touch: L("Sidik jari tidak dikenali. Ketuk untuk coba lagi")
        case .passcode: L("Ketuk untuk membuka")
        }
    }

    private func shake() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        Task {
            for x in [-10, 9, -6, 4, 0] as [CGFloat] {
                withAnimation(.easeOut(duration: 0.07)) { shakeX = x }
                try? await Task.sleep(for: .milliseconds(70))
            }
        }
    }
}
