import SwiftUI

/// The ways of recording that have a switch in Profil › Smart Tracker.
enum SmartWay: CaseIterable {
    case ai, reminder, siri

    var title: String {
        switch self {
        case .ai: return "AI"
        case .reminder: return L("Pengingat draf")
        case .siri: return "Siri"
        }
    }

    var icon: String {
        switch self {
        case .ai: return "sparkles"
        case .reminder: return "bell"
        case .siri: return "phone"
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // report the proposed width: placing in a narrower bounds wraps a row the height was not counted for
        let width = proposal.width ?? 320
        let size = arrange(width, subviews).size
        return CGSize(width: proposal.width == nil ? size.width : width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, origin) in arrange(bounds.width, subviews).origins.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (CGSize(width: maxX, height: y + rowHeight), origins)
    }
}

/// The one AI agreement: what it does, what is sent, then the choice; the rest waits under "Rincian data".
/// "Setuju dan aktifkan AI" saves it on the account (and on the device right away); "Nanti saja" leaves AI off,
/// and the sheet opens again from the AI switch. The rows must stay true to `RemoteSmartParser` and `SmartTextScrubber`.
struct SmartTrackerConsentSheet: View {
    /// Whose agreement this is; it is saved on the profile so it follows the account to every device.
    let profileId: UUID?
    var onAgree: () -> Void
    /// Menu uji: shows the sheet without saving an agreement.
    var isPreview = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsDetails = false
    @State private var detailsHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Aktifkan AI?")).scaledFont(24, weight: .bold).tracking(-0.4).accessibilityAddTraits(.isHeader)
            Text(L("Tulis bebas, AI yang mengisi nominal, kategori, dan dompetnya."))
                .scaledFont(17).lineSpacing(3).padding(.top, 8)
            // the agreement itself: always on screen, never inside the details
            Text(L("Teks catatan, nama dompet, dan kategorimu dikirim ke layanan AI pihak ketiga. Saldo tidak ikut."))
                .scaledFont(15).lineSpacing(4).foregroundStyle(Color.appTextSecondary).padding(.top, 14)
            detailsButton
            details
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { detailsHeight = $0 }
                .modifier(Unfold(height: showsDetails ? detailsHeight : 0))
                .allowsHitTesting(showsDetails)
                .accessibilityHidden(!showsDetails)
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(Color.appText)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 8)
        .filterSheet(isSnug: true) {
            SmartSheetFooter(primary: L("Setuju dan aktifkan AI"), secondary: L("Nanti saja"), onPrimary: agree, onSecondary: decline)
        }
        .background(Color.appBackground)
    }

    private var detailsButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .timingCurve(0.2, 0.9, 0.25, 1, duration: 0.36)) { showsDetails.toggle() }
        } label: {
            HStack(spacing: 6) {
                Text(L("Rincian data"))
                Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(showsDetails ? 180 : 0))
            }
            .scaledFont(15, weight: .semibold).foregroundStyle(Color.appPrimaryText)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Rincian data"))
        .accessibilityValue(showsDetails ? L("Terbuka") : L("Tertutup"))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            row(L("Dikirim")) { Text(L("Teks dari catatan dan foto, nama dompet, nama kategori")) }
            row(L("Tidak dikirim")) { Text(L("Saldo, gambar fotonya, nomor rekening dan kartu, kode OTP")) }
            row(L("Disimpan")) { Text(L("Paling lama 30 hari untuk keamanan, tidak dipakai melatih model")) }
            row(L("Tanpa AI")) { Text(L("Smart Tracker tetap jalan. Bisa diubah di Profil")) }
            row(L("Penyedia AI")) {
                Link(destination: LegalLinks.privacy) {
                    Text(L("Lihat di Kebijakan privasi")).fontWeight(.semibold).foregroundStyle(Color.appPrimaryText)
                        .padding(.vertical, 13).contentShape(Rectangle())
                }
                .padding(.vertical, -13)
            }
        }
    }

    /// Label left of its text; above it when the system text is very large.
    private func row<Value: View>(_ label: String, @ViewBuilder value: () -> Value) -> some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            Text(label).foregroundStyle(Color.appTextSecondary).frame(width: stacked ? nil : 92, alignment: .leading)
            value().lineSpacing(2)
        }
        .scaledFont(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 11)
        .overlay(alignment: .top) { Rectangle().fill(Color.appBorder).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private func agree() {
        if isPreview { dismiss(); onAgree(); return }
        // agree now (works offline); the profile is updated in the background and retried at next launch
        Analytics.track(.aiConsent, ["granted": true])
        SmartTrackerConsent.isGranted = true
        SmartTrackerConsent.since = Date()
        SmartTrackerConsent.markPromptSeen(for: profileId?.uuidString)
        if let profileId {
            Task { try? await SupabaseSDK.recordSmartTrackerConsent(profileId: profileId) }
        }
        onAgree()
    }

    private func decline() {
        if !isPreview {
            Analytics.track(.aiConsent, ["granted": false])
            SmartTrackerConsent.markPromptSeen(for: profileId?.uuidString)
            if SmartTrackerConsent.isGranted {
                SmartTrackerConsent.isGranted = false
                if let profileId { Task { try? await SupabaseSDK.revokeSmartTrackerConsent(profileId: profileId) } }
            }
        }
        dismiss()
    }
}

/// Shows the top `height` points. It lays out again at every step of the animation, so a sheet that fits its content
/// grows along; a plain animated `frame` reports only its final height and the sheet jumps.
private struct Unfold: ViewModifier, Animatable {
    var height: CGFloat
    nonisolated var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        content.frame(height: max(height, 0), alignment: .top).clipped()
    }
}
