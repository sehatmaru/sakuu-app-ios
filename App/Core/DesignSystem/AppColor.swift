import SwiftUI

extension Color {
    /// Light/dark pair; light values come from the "Quiet Minimal" design.
    /// `darkSheet` is the dark value inside a sheet, for colours that must lift off the page behind it.
    init(light: UInt32, dark: UInt32, darkSheet: UInt32? = nil) {
        self.init(uiColor: UIColor { traits in
            let v = traits.userInterfaceStyle != .dark ? light
                : traits.userInterfaceLevel == .elevated ? darkSheet ?? dark : dark
            return UIColor(red: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        })
    }

    static let appPrimary = Color(light: 0x16875A, dark: 0x2FB57C)
    /// Small green text on a tinted green chip: darker in light mode to reach 4.5:1 (appPrimary gives 3.5:1 there).
    static let appPrimaryText = Color(light: 0x0F6B47, dark: 0x2FB57C)
    /// Fixed brand green behind the splash, login, and logo pockets.
    static let appBrand = Color(light: 0x16875A, dark: 0x16875A)
    /// On a white button over the brand green.
    static let appBrandInk = Color(light: 0x0F6B47, dark: 0x0F6B47)
    /// Sakuu Pro's own page: black, what lies on it, and the small line in it. Its accent is `appCardYellow`.
    static let appNight = Color(light: 0x111111, dark: 0x111111)
    static let appNightRaised = Color(light: 0x2C2C2E, dark: 0x2C2C2E)
    static let appNightQuiet = Color(light: 0xB9B9BE, dark: 0xB9B9BE)
    /// The pocket drawings: the seam, and the note that sticks out of it with its lines. The same in light and dark.
    static let appStitch = Color(light: 0x9CCBB6, dark: 0x9CCBB6)
    /// The cards in the type drawings: money that leaves, and money that comes in.
    static let appCardYellow = Color(light: 0xE9AE2B, dark: 0xE9AE2B)
    /// The other two logo cards. Navy is lost on a dark page, so there it becomes the blue one.
    static let appCardPurple = Color(light: 0x472B91, dark: 0x472B91)
    static let appCardNavy = Color(light: 0x1A1F71, dark: 0x2A5DB0)
    static let appCardBlue = Color(light: 0x2A5DB0, dark: 0x2A5DB0)
    static let appPaper = Color(light: 0xF3D48A, dark: 0xF3D48A)
    static let appPaperLine = Color(light: 0xA9781B, dark: 0xA9781B)
    /// The wallet pockets: green in light, dark grey in dark, where only the seam, the icon and the star stay green.
    static let appPocket = Color(light: 0x16875A, dark: 0x2A2A2A)
    static let appPocketStitch = Color(light: 0x9CCBB6, dark: 0x2FB57C)
    static let appPocketIcon = Color(light: 0xFFFFFF, dark: 0x2FB57C)
    static let appPocketText = Color(light: 0xFFFFFF, dark: 0xEFEFEF)
    /// On the white buttons inside a pocket.
    static let appPocketInk = Color(light: 0x0F6B47, dark: 0x111111)
    static let appSecondary = Color(light: 0x1FA06B, dark: 0x3FC98C)
    /// The page. A sheet over it is one step lighter in dark, the way the system's own background behaves.
    static let appBackground = Color(light: 0xFFFFFF, dark: 0x191919, darkSheet: 0x2A2A2A)
    static let appCardBackground = Color(light: 0xFFFFFF, dark: 0x2A2A2A, darkSheet: 0x363636)
    /// The cards behind the front one in a stack: the further back, the greener.
    static let appCardBehind = Color(light: 0xE7F2ED, dark: 0x24392F)
    static let appCardFarBehind = Color(light: 0xCFE5DA, dark: 0x1F4635)
    static let appSuccess = appPrimary
    static let appWarning = Color(light: 0xC4610A, dark: 0xF0913A)
    static let appError = Color(light: 0xD93636, dark: 0xFF5C5C)
    static let appText = Color(light: 0x111111, dark: 0xEFEFEF)
    static let appTextSecondary = Color(light: 0x6E6E73, dark: 0xA3A3A3)
    static let appTextTertiary = Color(light: 0xA1A1A6, dark: 0x787878)
    /// Words on a stitched button.
    static let appQuietAction = Color(light: 0x55555A, dark: 0xD0D0D0)
    static let appBody = Color(light: 0x3A3A3C, dark: 0xD1D1D6)
    /// Row separator inside lists.
    static let appSeparator = Color(light: 0xF2F2F4, dark: 0x363636)
    /// Section divider and progress track.
    static let appDivider = Color(light: 0xEDEDF0, dark: 0x404040)
    static let appBorder = Color(light: 0xD2D2D7, dark: 0x505050)
    /// Search fields, round action buttons.
    static let appFill = Color(light: 0xF2F2F4, dark: 0x2A2A2A)
    /// Boxes inside a sheet (invite code, info rows): grey on the white light sheet, lighter than the dark sheet.
    static let appSheetField = Color(light: 0xF2F2F4, dark: 0x363636)
    /// Investment wallets: old gold on light, a brighter gold on dark.
    static let appInvestment = Color(light: 0x946200, dark: 0xE0A93B)
    static let appInvestmentTint = Color(light: 0xFBF3E2, dark: 0x2A2415)
    static let appIncome = appPrimary
    /// Expenses stay neutral: only income is colored.
    static let appExpense = appText
}
