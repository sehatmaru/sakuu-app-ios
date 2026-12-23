import SwiftUI

/// Short taps of feedback for the moments that matter.
@MainActor
enum Haptics {
    /// Opening the add-transaction form.
    static func add() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    /// Landing on Beranda after the app opens.
    static func welcome() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    /// A pull passes the point where letting go acts.
    static func snap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    /// Signing out.
    static func logout() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

// MARK: - Detail pages

/// Lets a detail page hide the floating + while something covers the bottom of the screen.
struct HidesDetailAddButton: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

extension View {
    /// A page pushed over the tabs: the tabs and the capture bar slide away. With `onAdd`, a lone glass + takes its place at the bottom right.
    func detailPage(addLabel: String = "Tambah", onAdd: (() -> Void)? = nil) -> some View {
        modifier(DetailPageChrome(addLabel: addLabel, onAdd: onAdd))
    }

    /// Hides the detail page's + while `hidden` is true.
    func hidesDetailAddButton(_ hidden: Bool) -> some View {
        preference(key: HidesDetailAddButton.self, value: hidden)
    }
}

private struct DetailPageChrome: ViewModifier {
    let addLabel: String
    let onAdd: (() -> Void)?
    @State private var isShown = false
    @State private var isHiddenByPage = false

    func body(content: Content) -> some View {
        content
            .hidesTabBarWhilePushed()
            .onPreferenceChange(HidesDetailAddButton.self) { hidden in
                withAnimation(.spring(duration: 0.3)) { isHiddenByPage = hidden }
            }
            .overlay(alignment: .bottomTrailing) {
                if let onAdd, isShown && !isHiddenByPage {
                    Button(action: onAdd) {
                        Image(systemName: "plus")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(Color.appText)
                            .frame(width: 56, height: 56)
                            .contentShape(Circle())
                            .glassCircle()
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 20)
                    .padding(.bottom, 8)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
                    .accessibilityLabel(Text(LocalizedStringKey(addLabel)))
                }
            }
            // Appears as the tab bar slides away, so the + reads as what's left of it.
            .onAppear { withAnimation(.spring(duration: 0.4, bounce: 0.25).delay(0.12)) { isShown = true } }
            .onDisappear { isShown = false }
    }
}

extension View {
    /// Liquid Glass circle on iOS 26, material before.
    @ViewBuilder
    func glassCircle() -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.interactive(), in: Circle())
        } else {
            background(.regularMaterial, in: Circle())
                .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
        }
    }
}

extension View {
    /// Liquid Glass capsule on iOS 26, material before, a solid one with Reduce Transparency.
    func glassCapsule() -> some View { modifier(GlassCapsule()) }
}

private struct GlassCapsule: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var isSolid

    func body(content: Content) -> some View {
        if isSolid {
            content.background(Color.appBackground, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.appBorder, lineWidth: 1))
        } else if #available(iOS 26, *) {
            // a lighter grey than the page, so the capsule stands off it in dark instead of sinking into it
            content.glassEffect(.regular.tint(Color(light: 0xFFFFFF, dark: 0x404040).opacity(0.6)).interactive(), in: Capsule())
        } else {
            content.background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                .shadow(color: .black.opacity(0.12), radius: 12, y: 5)
        }
    }
}

extension View {
    /// On the root page of a tab: leaves room for the capture bar and the tabs, and what scrolls under them blurs and
    /// fades into the page. It belongs to the page, below the bar.
    func fadesUnderBars() -> some View { modifier(UnderBars()).fillsBehindKeyboard() }

    /// Scrolls to the top when the tab this page belongs to is tapped again.
    func scrollsToTopOnTabTap() -> some View { modifier(ScrollsToTopOnTabTap()) }

    /// `.background(Color)` stops where the keyboard starts, and the system's black shows at the keyboard's round corners.
    func fillsBehindKeyboard() -> some View { background { Color.appBackground.ignoresSafeArea() } }
}

extension EnvironmentValues {
    /// Taps on this page's tab while it is already showing.
    @Entry var tabTopRequests = 0
}

private struct ScrollsToTopOnTabTap: ViewModifier {
    @Environment(\.tabTopRequests) private var requests
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position = ScrollPosition()

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onChange(of: requests) {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { position.scrollTo(edge: .top) }
            }
    }
}

private struct UnderBars: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var isSolid

    func body(content: Content) -> some View {
        if isSolid {
            content
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Color.appBackground.frame(height: BottomBar.room)
                        .background { Color.appBackground.ignoresSafeArea(edges: .bottom) }
                }
        } else if #available(iOS 26, *) {
            content
                .scrollEdgeEffectStyle(.soft, for: .bottom)
                .safeAreaBar(edge: .bottom, spacing: 0) { blurShape }
                .modifier(BarFade())
        } else {
            content
                .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: BottomBar.room) }
                .overlay(alignment: .bottom) {
                    Rectangle().fill(.ultraThinMaterial)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.45)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(height: 180)
                        .ignoresSafeArea(edges: .bottom)
                        .allowsHitTesting(false)
                }
                .modifier(BarFade())
        }
    }

    /// The system blurs only behind text, controls and glass in a safe area bar, never behind an empty one. The real
    /// bar floats over the tab view, so the page holds its place with rows of clear text.
    private var blurShape: some View {
        VStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { _ in
                Text(verbatim: String(repeating: "M", count: 40)).font(.system(size: 20)).lineLimit(1)
                    .foregroundStyle(.clear).frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity).frame(height: BottomBar.room)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct BarFade: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        // white hides more than black at the same strength, so light mode uses less of it
        let isDark = colorScheme == .dark
        content.overlay(alignment: .bottom) {
            LinearGradient(stops: [.init(color: .appBackground.opacity(0), location: 0),
                                   .init(color: .appBackground.opacity(isDark ? 0.8 : 0.5), location: 0.4),
                                   .init(color: .appBackground.opacity(isDark ? 0.92 : 0.7), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 180)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Bottom bar

/// The capture bar and the tabs under it, measured from the bottom of the screen.
@MainActor
enum BottomBar {
    static let tabHeight: CGFloat = 52
    /// From one tab to the next; narrower only when four do not fit.
    static let tabWidth: CGFloat = 78
    static let gap: CGFloat = 8
    static let captureHeight: CGFloat = 56

    private static var safeArea: CGFloat {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.keyWindow?.safeAreaInsets.bottom ?? 0
    }
    /// From the tabs to the edge of the screen; less on phones without a home indicator.
    static var floor: CGFloat { safeArea > 0 ? 22 : 6 }
    /// From the safe area to the capture bar.
    static var captureFloor: CGFloat { floor + tabHeight + gap - safeArea }
    /// What both take from a page, above the safe area.
    static var room: CGFloat { captureFloor + captureHeight }
}

/// Moves the capture bar and the tabs as one: down and out while a page is open, back the moment it starts to close.
/// They stay in place in the view tree, so a swipe back that is let go halfway turns them around where they are.
/// It watches the gate itself, so the screen that holds it is not re-evaluated each time a page opens or closes.
struct BottomBarGated<Content: View>: View {
    @ObservedObject private var gate = SmartButtonGate.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder let content: (_ isShown: Bool) -> Content

    var body: some View {
        let isShown = gate.hiders == 0
        content(isShown)
            .offset(y: isShown || reduceMotion ? 0 : 150)
            .opacity(isShown ? 1 : 0)
            .animation(.settle(0.4), value: isShown)
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
    }
}

/// The tabs, without a container: icon and name, with a soft oval behind the one that is showing. The keyboard covers
/// them; it does not push them up.
struct TabRow<Tab: Hashable>: View {
    struct Item: Identifiable {
        let id: Tab
        let title: String
        let icon: TabIcon.Kind
        /// Takes the icon's place, cut to the budget pocket.
        var photo: UIImage?
    }

    let items: [Item]
    let selection: Tab
    let onTap: (Tab) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                let isActive = item.id == selection
                Button { onTap(item.id) } label: {
                    VStack(spacing: 3) {
                        icon(item, isActive: isActive)
                            .keyframeAnimator(initialValue: 1.0, trigger: isActive) { view, scale in
                                view.scaleEffect(scale)
                            } keyframes: { _ in
                                MoveKeyframe(isActive && !reduceMotion ? 0.82 : 1)
                                SpringKeyframe(1, duration: 0.42, spring: .init(duration: 0.3, bounce: 0.45))
                            }
                        Text(item.title).font(.system(size: 11, weight: isActive ? .semibold : .medium)).lineLimit(1)
                            .fixedSize()
                    }
                    .foregroundStyle(isActive ? Color.appPrimaryText : Color.appTextSecondary)
                    .frame(maxWidth: .infinity).frame(height: BottomBar.tabHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(isActive ? .isSelected : [])
                // the names keep their size, so holding a tab shows it large, the way the system's own tabs do
                .accessibilityShowsLargeContentViewer {
                    if typeSize.isAccessibilitySize { Label { Text(item.title) } icon: { largeIcon(item) } }
                }
            }
        }
        .background { oval }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
        .accessibilityIdentifier("tabRow")
        .frame(maxWidth: BottomBar.tabWidth * CGFloat(items.count))
        .padding(.horizontal, 16)
        .padding(.bottom, BottomBar.floor)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(.all, edges: .bottom)
    }

    @ViewBuilder private func icon(_ item: Item, isActive: Bool) -> some View {
        if let photo = item.photo {
            TabPhoto(image: photo, isActive: isActive)
        } else {
            TabIcon(kind: item.icon, isActive: isActive)
        }
    }

    /// The large content viewer takes pictures, not shapes.
    private func largeIcon(_ item: Item) -> Image {
        let renderer = ImageRenderer(content: TabIcon(kind: item.icon, isActive: true, size: 60))
        renderer.scale = 3
        return Image(uiImage: renderer.uiImage ?? UIImage()).renderingMode(.template)
    }

    /// Wide enough for the name to clear the round ends.
    private func ovalWidth(_ title: String) -> CGFloat {
        let name = (title as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 11, weight: .semibold)]).width
        return max(74, name.rounded(.up) + 24)
    }

    /// One oval that slides, so only the tabs move when the page behind them changes.
    private var oval: some View {
        GeometryReader { geo in
            let column = geo.size.width / CGFloat(max(items.count, 1))
            let index = items.firstIndex { $0.id == selection } ?? 0
            Capsule()
                .fill(colorScheme == .dark ? Color.white.opacity(0.1) : Color(light: 0x787880, dark: 0x787880).opacity(0.13))
                .frame(width: ovalWidth(items[index].title), height: BottomBar.tabHeight)
                .frame(width: column)
                .offset(x: column * CGFloat(index))
                .animation(reduceMotion ? nil : .settle(0.32), value: index)
        }
    }
}

extension View {
    /// The capture bar and the tabs leave while this page is open. The system's own tab bar is never shown.
    func hidesTabBarWhilePushed() -> some View {
        fillsBehindKeyboard().toolbar(.hidden, for: .tabBar).hidesSmartButton()
    }
}

extension Notification.Name {
    /// A page starts to be popped back to the root of its stack (object: its view controller).
    static let pagePopBegins = Notification.Name("sakuPagePopBegins")
    /// A swipe back was let go halfway and the page stays.
    static let pagePopCancelled = Notification.Name("sakuPagePopCancelled")
}

extension UIViewController {
    /// Installed once at launch. UIKit calls `viewWillDisappear` on a page the moment its pop begins; SwiftUI's own
    /// `onDisappear` (and the SwiftUI side of the page) only hears about it when the pop is over.
    static let sakuWatchesPops: Void = {
        guard let original = class_getInstanceMethod(UIViewController.self, #selector(UIViewController.viewWillDisappear(_:))),
              let replacement = class_getInstanceMethod(UIViewController.self, #selector(UIViewController.saku_viewWillDisappear(_:))) else { return }
        method_exchangeImplementations(original, replacement)
    }()

    // After the exchange this name runs UIKit's own implementation.
    @objc fileprivate func saku_viewWillDisappear(_ animated: Bool) {
        saku_viewWillDisappear(animated)
        // only a pop that lands on the tab's own page: between two pushed pages the bar must stay away
        guard animated, isMovingFromParent, let stack = parent as? UINavigationController,
              stack.topViewController === stack.viewControllers.first else { return }
        NotificationCenter.default.post(name: .pagePopBegins, object: self)
        transitionCoordinator?.notifyWhenInteractionChanges { [weak self] context in
            if context.isCancelled { NotificationCenter.default.post(name: .pagePopCancelled, object: self) }
        }
    }
}

/// Tells when the page it sits in starts to be popped back to the root of its tab.
struct PopWatcher: UIViewControllerRepresentable {
    let onPopBegins: () -> Void
    let onPopCancelled: () -> Void

    func makeUIViewController(context: Context) -> PopWatcherController {
        let controller = PopWatcherController()
        controller.onPopBegins = onPopBegins
        controller.onPopCancelled = onPopCancelled
        return controller
    }

    func updateUIViewController(_ controller: PopWatcherController, context: Context) {
        controller.onPopBegins = onPopBegins
        controller.onPopCancelled = onPopCancelled
    }
}

final class PopWatcherController: UIViewController {
    var onPopBegins: (() -> Void)?
    var onPopCancelled: (() -> Void)?
    private var tokens: [NSObjectProtocol] = []

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // the page's own controller is the one sitting directly in the navigation stack
        var page: UIViewController = self
        while let parent = page.parent, !(parent is UINavigationController) { page = parent }
        guard page.parent is UINavigationController else { return }
        tokens.forEach(NotificationCenter.default.removeObserver)
        tokens = [
            NotificationCenter.default.addObserver(forName: .pagePopBegins, object: page, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onPopBegins?() }
            },
            NotificationCenter.default.addObserver(forName: .pagePopCancelled, object: page, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onPopCancelled?() }
            },
        ]
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        tokens.forEach(NotificationCenter.default.removeObserver)
        tokens = []
    }
}

// Keeps the edge swipe-back working on pages that hide the system back button
// (e.g. Ubah dompet, which puts "Batal" there instead).
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // Never start a swipe-back while this stack is still pushing or popping: a second pop on top of a running
        // transition leaves the stack half-popped (tab bar gone, navigation stuck).
        viewControllers.count > 1 && transitionCoordinator == nil
    }
}
