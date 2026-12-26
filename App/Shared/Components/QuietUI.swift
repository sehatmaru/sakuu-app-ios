import SwiftUI

/// Masked value used wherever balances are hidden.
let hiddenAmount = "••••••"

/// Large light-weight amount with a small "Rp" prefix; a negative value gets "−Rp".
struct HeroAmount: View {
    /// `hero` is the Beranda total (58pt, extra light); `fitted` gets smaller from 7 and from 8 digits, to leave room beside it.
    enum Size { case hero, large, category, medium, fitted }

    let value: Double
    var size: Size = .large
    var prefix: String = "Rp"
    var color: Color = .appText
    var prefixColor: Color = .appTextSecondary
    var isVisible: Bool = true
    var weight: Font.Weight = .light
    /// "50 jt" instead of every digit.
    var isShort = false

    var body: some View {
        let (number, symbol, top, tracking, spacing): (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat) = switch size {
        case .hero: (58, 24, 9, -2.6, 4)
        case .large: (52, 22, 8, -2, 4)
        case .category: (46, 20, 7, -1.7, 4)
        case .medium: (40, 17, 5, -1.4, 3)
        case .fitted: !isVisible || abs(value) >= 10_000_000 ? (43, 21, 5.5, -1.7, 4)
            : abs(value) >= 1_000_000 ? (47, 21, 6.5, -1.9, 4) : (54, 21, 8.5, -2.2, 4)
        }
        HStack(alignment: .top, spacing: spacing) {
            Text(value < 0 && prefix == "Rp" && isVisible ? "−Rp" : prefix)
                .font(.app(symbol))
                .foregroundStyle(prefixColor)
                .padding(.top, top)
            // The mask's bullets have a different line height than digits; a hidden "0" keeps the
            // row the same height so the layout below doesn't jump when the eye is toggled.
            ZStack(alignment: .leading) {
                Text("0").font(.app(number, weight: weight)).hidden()
                Text(isVisible ? (isShort ? value.abbreviatedRupiah() : value.formattedAsDigits()) : hiddenAmount)
                    .font(.app(number, weight: weight))
                    .tracking(tracking)
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
            }
        }
        .monospacedDigit()
    }
}

/// One bar as long as the total (the period's income, or all budgets): what is spent dark, what is left green. All dark
/// once spending reaches the total.
struct SpentBar: View {
    let total: Double
    let spent: Double

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 3) {
                if total <= 0, spent <= 0 {
                    RoundedRectangle(cornerRadius: 3).fill(Color.appDivider)
                } else {
                    if spent > 0 {
                        RoundedRectangle(cornerRadius: 3).fill(Color.appExpense)
                            .frame(width: spent >= total ? nil : max(3, (geo.size.width - 3) * spent / total))
                    }
                    if spent < total {
                        RoundedRectangle(cornerRadius: 3).fill(Color.appPrimary)
                    }
                }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// Two or more icons in a grey capsule, to show the same thing another way (chart or calendar, pockets or list).
struct IconSwitch<Value: Hashable, Icon: View>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    @ViewBuilder let icon: (Value) -> Icon

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let isOn = selection == option.value
                Button { selection = option.value } label: {
                    icon(option.value)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isOn ? Color.appText : Color.appTextSecondary)
                        .frame(width: 44, height: 44)
                        .background { if isOn { Capsule().fill(Color.appBackground).frame(width: 38, height: 30) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .background { Capsule().fill(Color.appFill).frame(height: 36) }
    }
}

/// The grey capsule that opens the rest of a list in place, and closes it again.
struct ExpandButton: View {
    let title: String
    let isOpen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
            }
            .font(.app(15, weight: .medium))
            .foregroundStyle(Color.appText)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(Color.appFill, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// 20pt section title with an optional trailing label or link.
struct SectionHeader: View {
    let title: String
    var trailing: String?
    var trailingColor: Color = .appTextSecondary
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.app(20, weight: .semibold))
                .tracking(-0.2)
                .foregroundStyle(Color.appText)
            Spacer()
            if let trailing {
                if let action {
                    Button(trailing, action: action)
                        .font(.app(15))
                        .foregroundStyle(trailingColor)
                } else {
                    Text(trailing)
                        .font(.app(15))
                        .foregroundStyle(trailingColor)
                        .monospacedDigit()
                }
            }
        }
    }
}

/// Segmented progress bar in the "Kesehatan finansial" style; segments fill in one by one
/// each time the bar appears, starting after `delay`.
struct SegmentBar: View {
    let value: Double
    var color: Color = .appPrimary
    var count = 30
    var height: CGFloat = 8
    var spacing: CGFloat = 2
    var delay: Double = 0
    /// For bars that stay mounted while hidden: fills only while true.
    var isActive = true
    /// False for bars that fill once and then stay full when the screen is left and re-entered.
    var replays = true
    /// 0...1 position of a thin tick over the bar, e.g. how far the period has gone.
    var marker: Double?
    @State private var isShown = false

    var body: some View {
        let filled = isShown && isActive ? Int((min(max(value, 0), 1) * Double(count)).rounded()) : 0
        HStack(spacing: spacing) {
            ForEach(0..<count, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < filled ? color : Color.appDivider)
                    .animation(.easeOut(duration: 0.24).delay(delay + Double(i) * 0.014), value: filled)
            }
        }
        .frame(height: height)
        .overlay {
            if let marker {
                GeometryReader { geo in
                    Capsule()
                        .fill(Color.appText)
                        .overlay(Capsule().stroke(Color.appBackground, lineWidth: 1.5))
                        .frame(width: 4, height: height + 16)
                        .offset(x: geo.size.width * min(max(marker, 0), 1) - 2, y: -8)
                }
                .allowsHitTesting(false)
            }
        }
        // Fill on the next frame so the first render is empty and the change animates.
        .task { isShown = true }
        .onDisappear {
            guard replays else { return }
            var reset = SwiftUI.Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) { isShown = false }
        }
        .accessibilityElement()
        .accessibilityValue("\(Int((min(max(value, 0), 1) * 100).rounded())) persen")
    }
}

/// Large 34pt screen title with trailing controls, replacing the nav bar title.
struct ScreenHeader<Trailing: View>: View {
    let title: String
    /// Shows a green back chevron before the title when set.
    var onBack: (() -> Void)?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 6) {
            if let onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Color.appPrimary)
                        .frame(width: 32, height: 32)
                }
                .padding(.leading, -8)
                .accessibilityLabel("Kembali")
            }
            Text(title)
                .font(.app(34, weight: .bold))
                .tracking(0.2)
                .foregroundStyle(Color.appText)
            Spacer()
            HStack(spacing: 18) { trailing }
                .font(.system(size: 20))
                .foregroundStyle(Color.appText)
        }
        .padding(.horizontal, 24)
        .padding(.top, 10)
    }
}

extension View {
    /// Row bottom hairline used by every list in the Quiet Minimal style.
    func rowSeparator() -> some View {
        overlay(alignment: .bottom) {
            Rectangle().fill(Color.appSeparator).frame(height: 1)
        }
    }
}

/// 1pt divider between home sections.
struct SectionDivider: View {
    var body: some View {
        Rectangle().fill(Color.appDivider).frame(height: 1).padding(.horizontal, 24)
    }
}

/// Text that counts up (or down) when `value` changes inside an animation.
struct CountingText: View, @MainActor Animatable {
    var value: Double
    let format: (Double) -> String

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(format(value))
    }
}

/// Horizontal line through the middle of its frame; stroke it with a dash for guides.
struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

extension View {
    /// The short stitched line under the name of the picked category. It hangs 9 below the text without taking room.
    func stitched(_ isOn: Bool) -> some View {
        overlay(alignment: .bottom) {
            DashedLine().stroke(Color.appPrimary, style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
                .frame(width: 30, height: 2.5)
                .offset(y: 8.5)
                .opacity(isOn ? 1 : 0)
        }
    }
}

/// Grey placeholder for a number or row while data loads; labels stay real text.
struct SkeletonBlock: View {
    var width: CGFloat?
    var height: CGFloat
    var radius: CGFloat = 5

    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(Color.appFill)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .shimmer()
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .accessibilityHidden(true)
    }
}

/// The one action an empty state offers: a green pill, or grey when `isSecondary`.
struct EmptyStateButton: View {
    let title: String
    var icon: String? = "plus"
    var isFullWidth = false
    var isSecondary = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 15, weight: .bold))
                }
                Text(title).font(.app(isSecondary ? 15 : 16, weight: isSecondary ? .medium : .semibold))
            }
            .foregroundStyle(isSecondary ? Color.appText : .white)
            .padding(.horizontal, isSecondary ? 20 : 24)
            .frame(maxWidth: isFullWidth ? .infinity : nil)
            .frame(height: isSecondary ? 44 : 48)
            .background(isSecondary ? Color.appFill : Color.appPrimary, in: Capsule())
        }
        .buttonStyle(PressScaleStyle())
    }
}

/// Centered icon, title and message for a screen with nothing to list.
struct EmptyMessage: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: icon)
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Color.appTextTertiary)
            Text(title)
                .font(.app(17, weight: .semibold))
                .foregroundStyle(Color.appText)
                .padding(.top, 14)
            Text(message)
                .font(.app(15))
                .foregroundStyle(Color.appTextSecondary)
                .lineSpacing(3)
                .padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}

/// Digits that roll up into place like an odometer. Each digit spins through two full turns;
/// the right-most starts first and the left ones settle last. Flip `isOn` from false to true
/// (with animations disabled for the reset) to replay.
struct OdometerText: View {
    let text: String
    /// Line height of one digit; the font should fit it.
    let digitHeight: CGFloat
    let font: Font
    /// Seconds before the last digit starts.
    var delay: Double = 0
    var isOn: Bool

    var body: some View {
        let chars = Array(text)
        let digitCount = chars.filter(\.isNumber).count
        let digitIndex: [Int?] = {
            var k = 0
            return chars.map { c in c.isNumber ? { defer { k += 1 }; return k }() : nil }
        }()
        HStack(spacing: 0) {
            ForEach(Array(chars.enumerated()), id: \.offset) { position, char in
                if let i = digitIndex[position], let value = char.wholeNumberValue {
                    VStack(spacing: 0) {
                        ForEach(0..<30, id: \.self) { n in
                            Text("\(n % 10)").frame(height: digitHeight)
                        }
                    }
                    .offset(y: -CGFloat(isOn ? 20 + value : 0) * digitHeight)
                    .frame(height: digitHeight, alignment: .top)
                    .clipped()
                    .animation(.timingCurve(0.16, 1, 0.3, 1, duration: 1.3 + Double(i) * 0.09)
                        .delay(delay + Double(digitCount - 1 - i) * 0.04), value: isOn)
                } else {
                    Text(String(char)).frame(height: digitHeight)
                }
            }
        }
        .font(font)
        .monospacedDigit()
        .accessibilityElement()
        .accessibilityLabel(text)
    }
}

/// The blinking green cursor after an amount being typed on the keypad.
struct AmountCursor: View {
    var color = Color.appPrimary
    var height: CGFloat = 44
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.55)) { context in
            RoundedRectangle(cornerRadius: 1).fill(color)
                .frame(width: 2, height: height)
                .opacity(reduceMotion || Int(context.date.timeIntervalSinceReferenceDate / 0.55).isMultiple(of: 2) ? 1 : 0)
        }
        .accessibilityHidden(true)
    }
}

extension Binding<CGFloat> {
    /// Shakes what is offset by it, to point at what is missing or too much. Still with Reduce Motion.
    @MainActor func wobble() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        Task {
            for x in [-10, 9, -6, 4, 0] as [CGFloat] {
                wrappedValue = x
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
    }
}

extension Text {
    /// `format` with its %1$@, %2$@ … filled in; the strong ones stand out. A translation may put them in another order.
    static func filling(_ format: String, _ parts: (text: String, isStrong: Bool)..., strong: Color = .appText) -> Text {
        filling(format, parts.map { $0.isStrong ? Text(verbatim: $0.text).fontWeight(.semibold).foregroundStyle(strong) : Text(verbatim: $0.text) })
    }

    static func filling(_ format: String, _ parts: [Text]) -> Text {
        let slots = parts.enumerated()
            .compactMap { index, part in format.range(of: "%\(index + 1)$@").map { (range: $0, part: part) } }
            .sorted { $0.range.lowerBound < $1.range.lowerBound }
        var result = Text(verbatim: "")
        var rest = format[...]
        for (range, part) in slots {
            result = result + Text(verbatim: String(format[rest.startIndex..<range.lowerBound])) + part
            rest = format[range.upperBound...]
        }
        return result + Text(verbatim: String(rest))
    }
}
