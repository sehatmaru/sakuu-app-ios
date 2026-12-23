import SwiftUI

/// Diarsipkan: archived wallets standing in their pockets like on the wallet list, each with "Pulihkan".
struct ArchivedWalletsView: View {
    let accounts: [Account]
    let onRestore: (Account) async -> Bool
    @AppStorage("isBalanceVisible") private var isBalanceVisible = true
    @Environment(\.dismiss) private var dismiss
    @State private var restoring: Set<String> = []

    /// Same types and order as the wallet list.
    private static let types: [Account.AccountType] = [.bank, .ewallet, .cash, .credit, .investment]

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                if accounts.isEmpty { emptyState.padding(.top, 24) }
                VStack(spacing: 18) {
                    ForEach(Self.types, id: \.self) { type in
                        let wallets = accounts.filter { $0.type == type }
                        if !wallets.isEmpty { stack(type, wallets) }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .background(Color.appBackground)
        // the page draws its own title: a restored card flies over it
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
        .background { KeepSwipeBack(isOn: true) }
    }

    private var header: some View {
        Text("Diarsipkan").font(.app(17, weight: .semibold)).foregroundStyle(Color.appText)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity).frame(height: 44)
            .overlay(alignment: .leading) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 20)).foregroundStyle(Color.appText)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Kembali"))
                .padding(.leading, 16)
            }
    }

    private func stack(_ type: Account.AccountType, _ wallets: [Account]) -> some View {
        WalletStack(type: type, accounts: wallets, mainID: nil, isBalanceVisible: isBalanceVisible, restore: { account in
            .init(isBusy: restoring.contains(account.id)) { restore(account) }
        })
    }

    private func restore(_ account: Account) {
        restoring.insert(account.id)
        Task {
            _ = await onRestore(account)
            restoring.remove(account.id)
        }
    }

    /// The pocket waiting for its first card.
    private var emptyState: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                ForEach(0..<3) { index in
                    let shape = RoundedRectangle(cornerRadius: WalletStrip.radius)
                    shape.fill(Color.appBackground)
                        .overlay { shape.strokeBorder(Color.appTextTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])) }
                        .frame(height: CGFloat(3 - index) * 56 + 24)
                        .scaleEffect(1 - CGFloat(2 - index) * 0.05, anchor: .top)
                        .offset(y: CGFloat(index) * 56)
                }
                WalletPocket(symbol: "archivebox", title: L("Arsip"), count: 0).offset(y: 168)
            }
            .frame(height: 168 + StackPlace.pocketHeight, alignment: .top)
            .accessibilityHidden(true)
            Text("Belum ada yang diarsipkan").font(.app(20, weight: .semibold)).tracking(-0.2).foregroundStyle(Color.appText)
                .padding(.top, 34)
            Text("Dompet yang diarsipkan disimpan di sini, lengkap dengan riwayatnya.")
                .font(.app(15)).foregroundStyle(Color.appTextSecondary).lineSpacing(3).multilineTextAlignment(.center)
                .padding(.top, 8)
                .padding(.horizontal, 16)
        }
        .padding(.horizontal, 24)
    }
}
