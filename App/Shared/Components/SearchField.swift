import SwiftUI

/// The grey search field of the category and wallet sheets: a magnifier, the text, and a clear button once something is typed.
/// `fill` is the field's own colour; on a sheet that is already 1C1C1E in dark it needs the lighter 2C2C2E.
struct SearchField: View {
    let prompt: String
    @Binding var text: String
    var fill: Color = Color.appFill
    /// Opens the keyboard as soon as the field appears.
    var autofocus = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 16))
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Color.appTextTertiary))
                .font(.app(16))
                .foregroundStyle(Color.appText)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .focused($isFocused)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .accessibilityLabel(L("Hapus pencarian"))
            }
        }
        .foregroundStyle(Color.appTextSecondary)
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(fill, in: RoundedRectangle(cornerRadius: 10))
        .onAppear { if autofocus { isFocused = true } }
    }
}
