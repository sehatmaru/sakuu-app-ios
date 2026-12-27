import SwiftUI

/// The animated opening of setup: a green card says hello, turns over, and comes back as the five bank cards that drop
/// into the pocket. Everything on screen is a function of one clock, so a tap can end it at any moment.
struct SetupOpener: Equatable {
    /// `asking` waits on the card for a name to be typed.
    enum Stage { case asking, running, done }

    var stage = Stage.done
    var start = Date.distantPast
    /// The card has come in and stands still, waiting for the name.
    var isSettled = false
    /// Went on after a name was typed (or skipped): the card is already there.
    var isResumed = false

    /// Where the card waits for a name, where it goes on from, and the end of the last check mark.
    static let rest = 1.0, resume = 0.9, end = 3.4

    var isPaused: Bool { stage == .done || stage == .asking && isSettled }

    /// Seconds into the animation; infinity once it is over, which is where everything stands in its own place.
    func time(at date: Date) -> Double {
        let elapsed = date.timeIntervalSince(start)
        return switch stage {
        case .done: .infinity
        case .asking: isSettled ? Self.rest : min(max(elapsed, 0), Self.rest)
        case .running: max(elapsed, isResumed ? Self.resume : 0)
        }
    }

    /// The value at `time` between the marks around it; `curve` shapes the way to its mark.
    static func track(_ time: Double, from: Double, at: Double, _ marks: [(at: Double, to: Double, curve: UnitCurve)]) -> Double {
        var (value, moment) = (from, at)
        guard time > at else { return from }
        for mark in marks {
            if time < mark.at { return value + (mark.to - value) * mark.curve.value(at: (time - moment) / (mark.at - moment)) }
            (value, moment) = (mark.to, mark.at)
        }
        return value
    }

    /// From 0 to 1.
    static func ramp(_ time: Double, _ from: Double, _ to: Double) -> Double {
        track(time, from: 0, at: from, [(to, 1, .easeOut)])
    }
}

private func bezier(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> UnitCurve {
    .bezier(startControlPoint: UnitPoint(x: x1, y: y1), endControlPoint: UnitPoint(x: x2, y: y2))
}

// MARK: - The green card

/// "Hai, Dimas!" on green cloth. While the name is not known it is typed right on the card.
struct SetupGreetingCard: View {
    let time: Double
    let isResumed: Bool
    let isAsking: Bool
    @Binding var name: String
    /// "Lewati": the card only says "Hai!".
    let isNameless: Bool
    let focus: FocusState<Bool>.Binding
    let onSubmit: () -> Void

    static let height: CGFloat = 184

    private var turn: Double {
        let entry = SetupOpener.track(time, from: -100, at: 0.1, [(0.55, 16, .easeOut), (0.8, -6, .easeInOut), (1, 0, .easeInOut)])
        return (isResumed ? 0 : entry) + SetupOpener.track(time, from: 0, at: 1.28, [(1.6, 90, bezier(0.6, 0, 0.9, 0.6))])
    }
    private var size: Double {
        isResumed ? SetupOpener.track(time, from: 1, at: 0.9, [(1.07, 1.05, .easeOut), (1.28, 1, .easeInOut)])
            : SetupOpener.track(time, from: 0.7, at: 0.1, [(0.55, 1.03, .easeOut), (0.8, 1, .easeInOut)])
    }
    private var rise: Double { isResumed ? 0 : SetupOpener.track(time, from: 60, at: 0.1, [(0.55, -6, .easeOut), (0.8, 0, .easeInOut)]) }
    private var fade: Double { time >= 1.6 ? 0 : isResumed ? 1 : SetupOpener.ramp(time, 0.1, 0.4) }

    /// 38, or whatever fits the longest line on one line; a text field cannot shrink by itself.
    private static func fontSize(for text: String) -> CGFloat {
        let width = (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 38, weight: .bold)]).width
        return min(38, 38 * 246 / max(width, 1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(isNameless ? L("Hai!") : L("Hai,")).font(.app(38, weight: .bold))
            if !isNameless {
                let prompt = L("siapa namamu?")
                let size = Self.fontSize(for: name.isEmpty ? prompt : name + "!")
                Group {
                    if isAsking {
                        TextField("", text: $name, prompt: Text(prompt).foregroundStyle(.white.opacity(0.62)))
                            .focused(focus)
                            .tint(.white)
                            .textContentType(.givenName)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.words)
                            .submitLabel(.continue)
                            .onSubmit(onSubmit)
                            .onChange(of: name) { _, value in if value.count > 12 { name = String(value.prefix(12)) } }
                            .accessibilityLabel("Nama panggilan")
                    } else {
                        Text(verbatim: name + "!")
                    }
                }
                .font(.app(size, weight: .bold)).lineLimit(1)
                .frame(height: 44)
            }
        }
        .tracking(-0.8)
        .foregroundStyle(.white)
        .padding(.horizontal, 28).padding(.bottom, 24)
        .frame(width: 310, height: Self.height, alignment: .bottomLeading)
        .background {
            RoundedRectangle(cornerRadius: 22).fill(Color.appBrand)
                .overlay {
                    LinearGradient(stops: [.init(color: .white.opacity(0.14), location: 0), .init(color: .clear, location: 0.55)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(.white.opacity(0.55), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 5])).padding(10)
                }
                .shadow(color: Color.appBrand.opacity(0.25), radius: 20, y: 18)
        }
        .contentShape(RoundedRectangle(cornerRadius: 22))
        .onTapGesture { focus.wrappedValue = true }
        .rotation3DEffect(.degrees(turn), axis: (0, 1, 0), perspective: 0.35)
        .scaleEffect(size)
        .offset(y: rise)
        .opacity(fade)
        .accessibilityHidden(!isAsking)
    }
}

// MARK: - The cards and the pocket

/// Where the opening has a bank card: standing over the green card's place first, then on its way down.
struct SetupCardFlight {
    var turn = 0.0
    var scale: CGFloat = 1
    var y: CGFloat = 0
    var opacity = 1.0
    var check: CGFloat = 1

    /// `index` of the five, `place` and `height` where the card belongs, `center` the middle of the green card.
    init(time: Double, index: Int, place: CGFloat, height: CGFloat, center: CGFloat, scale small: CGFloat) {
        guard time.isFinite else { return }
        let begin = 1.6 + Double(4 - index) * 0.045
        let away = Double(center - place - height / 2), stacked = away + Double(index - 2) * 13
        turn = SetupOpener.track(time, from: -90, at: begin, [(begin + 0.375, 0, bezier(0.1, 0.6, 0.3, 1))])
        y = SetupOpener.track(time, from: away, at: begin, [
            (begin + 0.375, stacked, bezier(0.1, 0.6, 0.3, 1)), (begin + 0.6, stacked, .linear),
            (begin + 1.07, 10, bezier(0.5, 0, 0.2, 1)), (begin + 1.25, 0, .easeOut),
        ])
        scale = SetupOpener.track(time, from: small, at: begin + 0.6, [(begin + 1.07, 1, bezier(0.5, 0, 0.2, 1))])
        opacity = time < begin ? 0 : 1
        let tick = 2.75 + Double(index) * 0.07
        check = SetupOpener.track(time, from: 0, at: tick, [(tick + 0.19, 1.25, .easeOut), (tick + 0.32, 1, .easeInOut)])
    }
}

extension SetupOpener {
    /// How far the pocket still is below its place.
    static func pocketDrop(_ time: Double) -> CGFloat {
        track(time, from: 260, at: 1.45, [(1.83, -16, bezier(0.2, 0.8, 0.3, 1)), (2.07, 0, .easeInOut)])
    }
}
