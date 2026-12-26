import SwiftUI

/// A category's icon in the 24 wide icon column of a row, grey like the other icons there.
struct CategorySwatch: View {
    let category: Category?

    var body: some View {
        Image(systemName: category?.icon ?? "tag")
            .font(.system(size: 18))
            .foregroundStyle(Color.appTextSecondary)
            .frame(width: 24)
            .accessibilityHidden(true)
    }
}

/// A category to pick: a grey pocket with its name, green, raised and stitched under the name once picked.
struct CategoryChoice: View {
    let name: String
    let icon: String
    let isOn: Bool
    var width: CGFloat = 54
    var nameSize: CGFloat = 12.5
    var fill = Color.appSheetField

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 7) {
            BudgetPocket(icon: icon, left: 1, color: .appPrimary, width: width, isPlain: !isOn, plainFill: fill)
                .offset(y: isOn ? -4 : 0)
            Text(name)
                .font(.app(nameSize, weight: isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? Color.appText : .appTextSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .stitched(isOn)
                .padding(.horizontal, 3)
        }
        .animation(reduceMotion ? nil : .timingCurve(0.3, 1.6, 0.5, 1, duration: 0.3), value: isOn)
    }
}
