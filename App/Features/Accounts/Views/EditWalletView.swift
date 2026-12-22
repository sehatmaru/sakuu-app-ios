import SwiftUI

/// What the user changed on the Ubah dompet page.
struct WalletEdit {
    var name: String
    var icon: String?          // provider id, e.g. "bca" (same ids WalletIcon uses)
    var color: String?         // hex without #, cash wallets (and fallback)
    var cardNetwork: String?   // visa/mastercard/jcb/amex/gpn, credit only
    var balance: Double        // saldo; for a credit card this is the DEBT ("Tagihan saat ini")
    var creditLimit: Double?
    var dueDay: Int?
    var statementDay: Int?     // cut-off, credit only
    var isDefault: Bool
    /// Card only: how much the printed bill and the running bill each changed (0 = untouched).
    var billedDelta: Double = 0
    var runningDelta: Double = 0
}

/// Ubah dompet (design "Edit Dompet" 1a–1c): the same card-as-form as Tambah dompet, every change
/// shows on the card straight away. The type is locked; saldo is adjusted, not overwritten. Simpan
/// lights up once something changed; Arsipkan and Hapus always ask first.
struct EditWalletView: View {
    @Environment(\.dismiss) private var dismiss

    private let account: Account
    private let transactionCount: Int
    /// Credit cards: the printed bill still owed, and the running bill after it.
    private let statementBilled: Int
    private let statementRunning: Int
    private let nameTaken: (String) -> Bool
    private let onSave: (WalletEdit) async -> Bool
    private let onArchive: () async -> Bool
    private let onUnarchive: () async -> Bool
    private let onDelete: () async -> Bool
    /// Investment wallets: the capital put in, the totals for the archive/delete warning, and Perbarui nilai.
    private let capital: Double
    private let wealth: WealthSummary?
    private let onUpdateValue: (() -> Void)?

    init(account: Account, transactionCount: Int, billed: Double? = nil, running: Double? = nil,
         capital: Double = 0, wealth: WealthSummary? = nil, onUpdateValue: (() -> Void)? = nil,
         nameTaken: @escaping (String) -> Bool = { _ in false },
         onSave: @escaping (WalletEdit) async -> Bool,
         onArchive: @escaping () async -> Bool,
         onUnarchive: @escaping () async -> Bool,
         onDelete: @escaping () async -> Bool) {
        self.account = account
        self.transactionCount = transactionCount
        self.capital = capital
        self.wealth = wealth
        self.onUpdateValue = onUpdateValue
        self.nameTaken = nameTaken
        self.onSave = onSave
        self.onArchive = onArchive
        self.onUnarchive = onUnarchive
        self.onDelete = onDelete
        var draft = Draft(account)
        // Without a statement the whole debt counts as the printed bill.
        draft.billed = Int((billed ?? account.balance).rounded())
        draft.running = Int((running ?? 0).rounded())
        statementBilled = draft.billed
        statementRunning = draft.running
        _orig = State(initialValue: draft)
        _cur = State(initialValue: draft)
        _isArchived = State(initialValue: account.isArchived)
    }

    /// The editable values; Simpan is live while `cur` differs from `orig`.
    private struct Draft: Equatable {
        var name: String
        var icon: String?
        var color: String?
        var network: String?
        /// Saldo, or the current bill for a card.
        var balance: Int
        /// Card: the two parts of `balance`, edited separately.
        var billed = 0
        var running = 0
        var limit: Int
        var dueDay: Int?
        var statementDay: Int?
        var isDefault: Bool

        init(_ a: Account) {
            name = a.name
            icon = a.icon
            color = a.color
            network = a.networkId
            balance = Int(a.balance.rounded())
            limit = Int((a.creditLimit ?? 0).rounded())
            dueDay = a.dueDay
            statementDay = a.statementDay
            isDefault = a.isDefault
        }
    }

    private enum Field { case balance, limit, billed, running }

    private enum Sheet: Identifiable {
        case provider, network, due, statement, amount(Field), archive
        var id: String { "\(self)" }
    }

    @State private var orig: Draft
    @State private var cur: Draft
    @State private var isArchived: Bool
    /// Total aset just before archiving, since `wealth` is recomputed once the wallet is out of it.
    @State private var assetsBeforeArchive: Double?
    @State private var sheet: Sheet?
    @State private var isSaving = false
    @State private var isBusy = false
    /// Save feedback: check badge + card pop, then the toast.
    @State private var saved = false
    @State private var pop = false
    // Number pad
    // End screen after archive
    @State private var endShown = false
    // Delete: ask, then a few seconds to undo before it really happens (like a transaction).
    @State private var isConfirmingDelete = false
    @State private var pendingDelete: Task<Void, Never>?
    @State private var failMessage: String?
    @FocusState private var nameFocused: Bool

    private static let faint = Color(light: 0xC7C7CC, dark: 0x505050)

    private var isCredit: Bool { account.type == .credit }
    private var isCash: Bool { account.type == .cash }
    private var isInvestment: Bool { account.isInvestment }
    private var trimmedName: String { cur.name.trimmingCharacters(in: .whitespaces) }
    private var isDirty: Bool { cur != orig }
    private var canSave: Bool { isDirty && !trimmedName.isEmpty && !isSaving }
    private var isDeleting: Bool { pendingDelete != nil }

    /// The account as it would look saved, so the card pieces from the Dompet page resolve colour and logos.
    private var preview: Account {
        Account(id: account.id, name: cur.name, type: account.type, icon: cur.icon, isArchived: isArchived,
                isDefault: cur.isDefault, openingBalance: Double(cur.balance), currentBalance: Double(cur.balance),
                creditLimit: isCredit ? Double(cur.limit) : nil, dueDate: cur.dueDay.map(String.init),
                statementDay: cur.statementDay, color: cur.color, cardNetwork: cur.network)
    }

    private var providers: [WalletIcon] {
        switch account.type {
        case .bank: WalletIcon.icons(for: .bank)
        case .ewallet: WalletIcon.icons(for: .ewallet)
        case .credit: AddWalletView.issuers.compactMap { issuer in WalletIcon.allIcons.first { $0.id == issuer.id } }
        case .cash, .investment: []
        }
    }

    /// The bank or e-wallet the wallet belongs to, if it's one we know.
    private var currentProvider: WalletIcon? {
        WalletIcon.allIcons.first { $0.id == cur.icon && ($0.category == .bank || $0.category == .ewallet) }
    }

    private func networkLabel(_ id: String?) -> String? {
        AddWalletView.networks.first { $0.id == id }?.label
    }

    private var typeLabel: String {
        switch account.type {
        case .bank: L("Bank")
        case .ewallet: L("E-wallet")
        case .cash: L("Tunai")
        case .credit: L("Kartu kredit")
        case .investment: L("Investasi")
        }
    }

    private var providerLabel: String { isCredit ? L("Bank penerbit") : account.type == .bank ? L("Bank") : L("E-wallet") }

    private static func rp(_ value: Int) -> String { Double(value).formattedAsCurrency() }

    // MARK: Body

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                card
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                formRows
                    .overlay(alignment: .top) { Rectangle().fill(Color.appSeparator).frame(height: 1) }
                    .padding(.top, 24)
                Text("\(transactionCount) transaksi")
                    .font(.app(13))
                    .foregroundStyle(Color.appTextTertiary)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, 14)
                    .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .pinnedFooter { if !nameFocused { saveBar } }
        .opacity(isDeleting ? 0.3 : 1)
        .allowsHitTesting(!isDeleting)
        .animation(.easeInOut(duration: 0.4), value: isDeleting)
        .background(Color.appBackground.ignoresSafeArea())
        .foregroundStyle(Color.appText)
        .sheet(isPresented: $isConfirmingDelete) { deleteDialog }
        .overlay { endScreen }
        .onDisappear {
            // Leaving during the undo window still deletes.
            if pendingDelete != nil { finishDelete(dismissAfter: false) }
        }
        .navigationBarTitleDisplayMode(.inline)
        // hiding the system back button drops the swipe-back gesture; the chevron in the toolbar is the way back.
        .navigationBarBackButtonHidden(true)
        .toolbar(endShown ? .hidden : .visible, for: .navigationBar)
        .toolbar { toolbar }
        .sheet(item: $sheet) { sheetView($0) }
        .onChange(of: sheet?.id) { _, _ in nameFocused = false }
        .alert(failMessage ?? "", isPresented: Binding(get: { failMessage != nil }, set: { if !$0 { failMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            // a taken name is not a connection problem
            if failMessage != L("Nama dompet ini sudah dipakai. Pakai nama lain.") {
                Text("Periksa koneksi lalu coba lagi.")
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { dismiss() } label: { Image(systemName: "chevron.left") }
                .foregroundStyle(Color.appText)
                .accessibilityLabel(L("Kembali"))
        }
        ToolbarItem(placement: .principal) {
            Text("Ubah dompet").font(.app(17, weight: .semibold))
        }
    }

    // MARK: Card

    private var card: some View {
        let a = preview
        return ZStack {
            CardSurface(color: a.walletColor, symbol: a.typeSymbol, symbolTilted: true)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    CardLogoBox(logo: a.brandLogo, symbol: a.typeSymbol, color: a.walletColor)
                        .scaleEffect(pop ? 0.6 : 1)
                        .animation(pop ? .easeOut(duration: 0.08) : .spring(duration: 0.46, bounce: 0.55), value: pop)
                    TextField("", text: $cur.name, prompt: Text("Nama dompet").foregroundStyle(.white.opacity(0.6)))
                        .font(.app(17, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(.white)
                        .tint(.white)
                        .focused($nameFocused)
                        .submitLabel(.done)
                        .onChange(of: cur.name) { _, value in if value.count > 28 { cur.name = String(value.prefix(28)) } }
                        .padding(.trailing, saved ? 34 : 0)
                    Image(systemName: "pencil")
                        .font(.system(size: 16))
                        .opacity(saved ? 0 : 0.7)
                        .animation(.easeInOut(duration: 0.2), value: saved)
                        .accessibilityHidden(true)
                }
                .overlay(alignment: .trailing) {
                    Circle()
                        .fill(.white)
                        .frame(width: 28, height: 28)
                        .overlay(Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(a.walletColor))
                        .scaleEffect(saved ? 1 : 0)
                        .animation(.spring(duration: 0.52, bounce: 0.6), value: saved)
                        .offset(x: 4)
                        .accessibilityHidden(true)
                }

                Spacer(minLength: 0)

                VStack(spacing: 10) {
                    if isCredit, cur.limit > 0 {
                        CardUsageBar(usedText: Self.rp(cur.balance), share: Double(cur.balance) / Double(cur.limit))
                            .animation(.settle(0.6), value: cur.balance)
                            .transition(.opacity)
                    }
                    HStack(alignment: .bottom, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isCredit ? L("Sisa limit") : L("Saldo")).font(.app(12)).foregroundStyle(.white.opacity(0.8))
                            Text(Self.rp(isCredit ? max(cur.limit - cur.balance, 0) : cur.balance))
                                .font(.app(32))
                                .tracking(-0.8)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .contentTransition(.numericText())
                        }
                        Spacer(minLength: 0)
                        if isCredit {
                            VStack(alignment: .trailing, spacing: 2) {
                                if let network = cur.network {
                                    CardNetworkBadge(network: network)
                                        .padding(.bottom, 6)
                                        .transition(.scale(scale: 0.8, anchor: .trailing).combined(with: .opacity))
                                }
                                Text("Jatuh tempo").font(.app(12)).foregroundStyle(.white.opacity(0.8))
                                Text(cur.dueDay.map { L("Tgl %lld", $0) } ?? "—")
                                    .font(.app(15, weight: .semibold))
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                            }
                            .padding(.bottom, 3)
                            .animation(.spring(duration: 0.46, bounce: 0.5), value: cur.network)
                        } else {
                            HStack(spacing: 5) {
                                Image(systemName: "star.fill").font(.system(size: 11))
                                Text("Default").font(.app(12))
                            }
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.bottom, 5)
                            .opacity(cur.isDefault ? 1 : 0)
                            .animation(.easeInOut(duration: 0.26), value: cur.isDefault)
                            .accessibilityHidden(!cur.isDefault)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
        }
        .frame(height: 216)
        .foregroundStyle(.white)
        .scaleEffect(saved ? 1.02 : 1)
        .animation(.spring(duration: 0.42, bounce: 0.5), value: saved)
        .animation(.easeInOut(duration: 0.48), value: a.walletColor)
    }

    // MARK: Rows

    private var formRows: some View {
        VStack(spacing: 0) {
            rowContent(L("Tipe")) {
                HStack(spacing: 8) {
                    Image(systemName: account.type.cardSymbol)
                        .font(.system(size: 17))
                        .foregroundStyle(Color.appTextSecondary)
                    Text(typeLabel).font(.app(16, weight: .medium))
                }
            } trailing: {
                Image(systemName: "lock")
                    .font(.system(size: 14))
                    .foregroundStyle(Self.faint)
                    .accessibilityLabel("Terkunci")
            }

            if !isCash && !isInvestment {
                tapRow(providerLabel, open: .provider) {
                    HStack(spacing: 10) {
                        logoChip {
                            if let logo = currentProvider?.id {
                                Image(logo).resizable().scaledToFit().frame(width: 24, height: 14)
                            } else {
                                Image(systemName: account.type.cardSymbol).font(.system(size: 11)).foregroundStyle(Color.appTextSecondary)
                            }
                        }
                        Text(currentProvider?.name ?? L("Lainnya")).font(.app(16, weight: .medium))
                    }
                } trailing: { chevron }
            }

            if isCredit {
                tapRow(L("Jenis kartu"), open: .network) {
                    HStack(spacing: 10) {
                        logoChip { networkLogo(cur.network, width: 24, height: 14, gpnSize: 9) }
                        Text(networkLabel(cur.network) ?? L("Pilih")).font(.app(16, weight: .medium))
                    }
                } trailing: { chevron }
            }

            if isInvestment {
                // The icon and the capital are shown, not edited (no screens for them in the design).
                rowContent(L("Ikon")) {
                    HStack(spacing: 8) {
                        Image(systemName: account.typeSymbol).font(.system(size: 17)).foregroundStyle(Color.appInvestment)
                        Text(account.icon == "emas" ? L("Koin") : L("Grafik naik")).font(.app(16, weight: .medium))
                    }
                } trailing: { EmptyView() }
            }

            if isCash || isInvestment {
                rowContent(L("Warna"), height: 60) {
                    HStack(spacing: 10) {
                        ForEach(isInvestment ? AddWalletView.investmentSwatches : AddWalletView.swatches, id: \.self) { hex in
                            let on = cur.color == hex
                            Button { withAnimation(.easeInOut(duration: 0.3)) { cur.color = hex } } label: {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 28, height: 28)
                                    .background(Circle().stroke(Color(hex: hex), lineWidth: on ? 2 : 0).padding(-4))
                                    .scaleEffect(on ? 1.08 : 1)
                                    .animation(.spring(duration: 0.38, bounce: 0.5), value: on)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Warna \(hex)")
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                } trailing: { EmptyView() }
            }

            if isCredit {
                amountRow(L("Limit kredit"), value: cur.limit, action: L("Ubah"), field: .limit)
                amountRow(L("Tagihan terbit"), value: cur.billed, action: L("Sesuaikan"), field: .billed)
                amountRow(L("Tagihan berjalan"), value: cur.running, action: L("Sesuaikan"), field: .running)
                tapRow(L("Jatuh tempo"), open: .due) {
                    Text(cur.dueDay.map { L("Tanggal %lld", $0) } ?? "—").font(.app(16, weight: .medium)).monospacedDigit()
                } trailing: { chevron }
                tapRow(L("Cetak tagihan"), open: .statement) {
                    Text(cur.statementDay.map { L("Tanggal %lld", $0) } ?? "—").font(.app(16, weight: .medium)).monospacedDigit()
                } trailing: { chevron }
            } else if isInvestment {
                Button { onUpdateValue?() } label: {
                    rowContent(L("Nilai saat ini")) {
                        Text(Self.rp(Int(account.balance.rounded()))).font(.app(16, weight: .medium)).monospacedDigit()
                    } trailing: {
                        Text("Perbarui nilai").font(.app(15)).foregroundStyle(Color.appPrimary)
                    }
                }
                .buttonStyle(RowHighlightStyle())
                rowContent(L("Modal disetor")) {
                    Text(Self.rp(Int(capital.rounded()))).font(.app(16, weight: .medium)).monospacedDigit()
                } trailing: { EmptyView() }
            } else {
                amountRow(L("Saldo saat ini"), value: cur.balance, action: L("Sesuaikan"), field: .balance)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Dompet default").font(.app(16))
                        Text("Dipilih otomatis saat mencatat transaksi").font(.app(13)).foregroundStyle(Color.appTextSecondary)
                    }
                    Spacer(minLength: 0)
                    Toggle("Dompet default", isOn: $cur.isDefault)
                        .labelsHidden()
                        .tint(Color.appPrimary)
                }
                .padding(.horizontal, 24)
                .frame(height: 64)
                .rowSeparator()
            }
        }
    }

    /// Batal and Simpan pinned at the bottom. Arsipkan and Hapus live on the wallet's detail page.
    private var saveBar: some View {
        SmartSheetFooter(primary: L("Simpan"), isBusy: isSaving, isEnabled: canSave, secondary: L("Batal"),
                         onPrimary: save) { cancelEdit() }
    }

    private func cancelEdit() {
        if isDirty {
            nameFocused = false
            withAnimation(.settle(0.42)) { cur = orig }
        } else {
            dismiss()
        }
    }

    private func rowContent<V: View, T: View>(_ label: String, height: CGFloat = 52,
                                              @ViewBuilder value: () -> V, @ViewBuilder trailing: () -> T) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.app(15))
                .foregroundStyle(Color.appTextSecondary)
                .lineLimit(1)
                .frame(width: 124, alignment: .leading)
            value().frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.leading, 24)
        .padding(.trailing, 20)
        .frame(height: height)
        .contentShape(Rectangle())
        .rowSeparator()
    }

    private func tapRow<V: View, T: View>(_ label: String, open: Sheet,
                                          @ViewBuilder value: () -> V, @ViewBuilder trailing: () -> T) -> some View {
        Button { sheet = open } label: {
            rowContent(label, value: value, trailing: trailing)
        }
        .buttonStyle(RowHighlightStyle())
    }

    private func amountRow(_ label: String, value: Int, action: String, field: Field) -> some View {
        Button { openNumpad(field) } label: {
            rowContent(label) {
                Text(Self.rp(value))
                    .font(.app(16, weight: .medium))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            } trailing: {
                Text(action).font(.app(15)).foregroundStyle(Color.appPrimary)
            }
        }
        .buttonStyle(RowHighlightStyle())
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Self.faint)
    }

    /// 32×22 outlined box holding a small logo.
    private func logoChip<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(.white)
            .frame(width: 32, height: 22)
            .overlay(content())
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color(light: 0xE5E5EA, dark: 0x404040)))
    }

    @ViewBuilder
    private func networkLogo(_ id: String?, width: CGFloat, height: CGFloat, gpnSize: CGFloat) -> some View {
        if id == "gpn" {
            Text("GPN").font(.app(gpnSize, weight: .heavy)).tracking(0.5).foregroundStyle(Color(hex: "C8102E"))
        } else if let id {
            Image(id).resizable().scaledToFit().frame(width: width, height: height)
        }
    }

    // MARK: Sheets

    @ViewBuilder
    private func sheetView(_ s: Sheet) -> some View {
        switch s {
        case .provider:
            PickerSheet(title: isCredit ? L("Bank penerbit") : account.type == .bank ? L("Pilih bank") : L("Pilih e-wallet"),
                        actionTitle: nil, onDone: closeSheet) { providerGrid }
        case .network:
            PickerSheet(title: L("Jenis kartu"), actionTitle: nil, onDone: closeSheet) { networkList }
        case .due:
            PickerSheet(title: L("Jatuh tempo"), actionTitle: nil, onDone: closeSheet) {
                dayGrid(\.dueDay, note: L("Tagihan dicatat sebagai utang dan tidak mengurangi total saldo."))
            }
        case .statement:
            PickerSheet(title: L("Tanggal cetak tagihan"), actionTitle: nil, onDone: closeSheet) {
                dayGrid(\.statementDay, note: L("Belanja setelah tanggal ini masuk ke tagihan bulan berikutnya."))
            }
        case .amount(let field):
            AdjustAmountView(account: account, kind: adjustKind(field), current: adjustValue(field),
                             limit: cur.limit, total: cur.balance) { value in
                withAnimation(.settle(0.42)) {
                    switch field {
                    case .limit: cur.limit = value
                    case .balance: cur.balance = value
                    case .billed: cur.billed = value; cur.balance = cur.billed + cur.running
                    case .running: cur.running = value; cur.balance = cur.billed + cur.running
                    }
                }
            }
        case .archive:
            SmartSheet(tone: .neutral, icon: "archivebox", title: L("Arsipkan %@?", orig.name),
                       message: L("Dompet disembunyikan dari daftar dan total saldo. Riwayat transaksi tetap tersimpan dan bisa dipulihkan kapan saja."),
                       extra: { assetWarning(destructive: false).padding(.top, 12) }) {
                SmartSheetFooter(primary: L("Arsipkan"), isBusy: isBusy, secondary: L("Batal"),
                                 onPrimary: { Task { await archive() } }) { closeSheet() }
            }
        }
    }

    private var providerGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 18) {
            ForEach(providers) { p in
                let on = cur.icon == p.id
                let ring = isCredit ? AddWalletView.issuers.first { $0.id == p.id }.map { Color(hex: $0.color) } ?? p.color : p.color
                Button { pickProvider(p) } label: {
                    VStack(spacing: 8) {
                        Circle()
                            .fill(.white)
                            .frame(width: 62, height: 62)
                            .overlay(Image(p.id).resizable().scaledToFit().frame(width: 42, height: 24))
                            .overlay(Circle().strokeBorder(Color(light: 0xE5E5EA, dark: 0x404040), lineWidth: on ? 0 : 1))
                            .background(Circle().stroke(ring, lineWidth: on ? 2 : 0).padding(-3))
                            .scaleEffect(on ? 1.06 : 1)
                            .animation(.spring(duration: 0.42, bounce: 0.5), value: on)
                        Text(p.name)
                            .font(.app(13, weight: on ? .semibold : .regular))
                            .foregroundStyle(Color.appText)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var networkList: some View {
        VStack(spacing: 0) {
            ForEach(AddWalletView.networks, id: \.id) { net in
                let on = cur.network == net.id
                Button { pickNetwork(net.id) } label: {
                    HStack(spacing: 14) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(light: 0xF7F7F8, dark: 0x363636))
                            .frame(width: 48, height: 32)
                            .overlay(networkLogo(net.id, width: 36, height: 20, gpnSize: 12))
                        Text(net.label).font(.app(16, weight: on ? .semibold : .regular))
                        Spacer(minLength: 0)
                        Image(systemName: "checkmark")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Color.appPrimary)
                            .opacity(on ? 1 : 0)
                            .scaleEffect(on ? 1 : 0.4)
                            .animation(.spring(duration: 0.38, bounce: 0.6), value: on)
                    }
                    .padding(.horizontal, 24)
                    .frame(height: 56)
                    .contentShape(Rectangle())
                    .rowSeparator()
                }
                .buttonStyle(RowHighlightStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.bottom, 4)
    }

    private func dayGrid(_ key: WritableKeyPath<Draft, Int?>, note: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
                ForEach(1...31, id: \.self) { day in
                    let on = cur[keyPath: key] == day
                    Button {
                        withAnimation(.settle(0.4)) { cur[keyPath: key] = day }
                        closeSoon()
                    } label: {
                        Text("\(day)")
                            .font(.app(16, weight: on ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(on ? .white : Color.appText)
                            .frame(width: 38, height: 38)
                            .background(on ? Color.appPrimary : .clear, in: Circle())
                            .scaleEffect(on ? 1.06 : 1)
                            .animation(.spring(duration: 0.38, bounce: 0.5), value: on)
                            .frame(height: 44)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tanggal \(day)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Text(note)
                .font(.app(13))
                .foregroundStyle(Color.appTextSecondary)
                .lineSpacing(3)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }


    /// "Total aset akan berkurang Rp…" with the totals before and after, for an investment wallet worth something.
    @ViewBuilder
    private func assetWarning(destructive: Bool) -> some View {
        if isInvestment, orig.balance > 0, let wealth {
            let value = Double(orig.balance)
            let ink = destructive ? Color.appError : Color(light: 0xC2410C, dark: 0xFFB340)
            let fill = destructive ? Color(light: 0xFDECEA, dark: 0x3A1C1A) : Color(light: 0xFFF1E8, dark: 0x3A2316)
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 18)).foregroundStyle(ink).padding(.top, 1)
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Total aset akan berkurang %@", Self.rp(orig.balance)))
                        .font(.app(16, weight: .semibold))
                        .foregroundStyle(ink)
                    warningLine(L("Total aset"), wealth.assets, wealth.assets - value)
                    warningLine(L("Total kekayaan"), wealth.total, wealth.total - value)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(fill, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func warningLine(_ title: String, _ from: Double, _ to: Double) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.app(12)).foregroundStyle(Color.appBody).opacity(0.8)
            (Text(Double(from).formattedAsCurrency() + " → ").foregroundStyle(Color.appBody)
             + Text(Double(to).formattedAsCurrency()).fontWeight(.semibold).foregroundStyle(Color.appText))
                .font(.app(14))
                .monospacedDigit()
                .lineLimit(1)
        }
    }

    private func confirm(text: String, button: String?, icon: String, destructive: Bool,
                         action: @escaping () async -> Void) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(text)
                .font(.app(15))
                .foregroundStyle(Color.appBody)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            assetWarning(destructive: false)
            if let button {
                Button { Task { await action() } } label: {
                    HStack(spacing: 8) {
                        if isBusy {
                            ProgressView().tint(destructive ? .white : Color.appBackground)
                        } else {
                            Image(systemName: icon).font(.system(size: 16, weight: .bold))
                        }
                        Text(button).font(.app(17, weight: .semibold))
                    }
                    .foregroundStyle(destructive ? .white : Color.appBackground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(destructive ? Color.appError : Color.appText, in: Capsule())
                }
                .buttonStyle(PressScaleStyle())
                .disabled(isBusy)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    // MARK: Delete


    /// What deleting does, in the same voice as the transaction dialog.
    private var deleteSubtitle: String {
        let balance = Double(orig.balance)
        if isCredit {
            return balance > 0
                ? L("%@ dan utang %@ akan dihapus dari daftar dan total.", orig.name, Self.rp(orig.balance))
                : L("%@ akan dihapus dari daftar dompet.", orig.name)
        }
        return balance != 0
            ? L("%@ dan saldonya (%@) akan keluar dari total saldo.", orig.name, Self.rp(orig.balance))
            : L("%@ akan dihapus dari daftar dompet.", orig.name)
    }

    /// The delete sheet: trash badge, title, what happens, a red Hapus and Batal. A wallet with
    /// transactions can't be deleted, so it offers Arsipkan saja instead.
    private var deleteDialog: some View {
        let blocked = transactionCount > 0
        let message = blocked
            ? L("%@ punya %lld transaksi.", orig.name, transactionCount) + " "
                + (isArchived ? L("Dompet ini sudah diarsipkan, riwayatnya tetap tersimpan.")
                   : L("Arsipkan saja: dompet disembunyikan dari daftar dan total saldo, riwayatnya tetap tersimpan."))
            : deleteSubtitle
        return SmartSheet(tone: blocked ? .neutral : .destructive, icon: blocked ? "archivebox" : "trash",
                          title: blocked ? L("Dompet ini tidak bisa dihapus") : L("Hapus dompet ini?"), message: message,
                          extra: { if !blocked { assetWarning(destructive: true).padding(.top, 12) } }) {
            if !blocked {
                SmartSheetFooter(primary: L("Hapus"), destructive: true, secondary: L("Batal"), onPrimary: { startDelete() }) { isConfirmingDelete = false }
            } else if !isArchived {
                SmartSheetFooter(primary: L("Arsipkan saja"), secondary: L("Batal"), onPrimary: {
                    isConfirmingDelete = false
                    Task { await archive() }
                }) { isConfirmingDelete = false }
            } else {
                SmartSheetFooter(primary: nil, secondary: L("Tutup")) { isConfirmingDelete = false }
            }
        }
    }

    // MARK: End screen

    private var endScreen: some View {
        VStack(spacing: 8) {
            Circle()
                .fill(Color.appFill)
                .frame(width: 72, height: 72)
                .overlay(Image(systemName: "archivebox").font(.system(size: 30)))
                .foregroundStyle(Color.appText)
                .scaleEffect(endShown ? 1 : 0.4)
                .animation(.spring(duration: 0.56, bounce: 0.5).delay(endShown ? 0.12 : 0), value: endShown)
            Text(L("%@ diarsipkan", orig.name))
                .font(.app(20, weight: .semibold))
                .tracking(-0.2)
                .padding(.top, 10)
            Text(isInvestment && wealth != nil
                 ? L("Total aset sekarang %@. Pulihkan dari Dompet › Diarsipkan.", Self.rp(Int(max((assetsBeforeArchive ?? wealth?.assets ?? 0) - Double(orig.balance), 0))))
                 : L("Kamu bisa memulihkannya dari Dompet › Diarsipkan."))
                .font(.app(15))
                .foregroundStyle(Color.appTextSecondary)
                .lineSpacing(3)
            Button {
                Task { await unarchive(fromEnd: true) }
            } label: {
                HStack(spacing: 8) {
                    if isBusy {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.counterclockwise").font(.system(size: 15, weight: .bold))
                    }
                    Text("Urungkan").font(.app(16, weight: .semibold))
                }
                .foregroundStyle(Color.appText)
                .padding(.horizontal, 24)
                .frame(height: 48)
                .background(Color.appFill, in: Capsule())
            }
            .buttonStyle(PressScaleStyle())
            .disabled(isBusy)
            .padding(.top, 18)
            // Not in the design: without it the only way off this screen would be Urungkan.
            Button("Kembali ke Dompet") { dismiss() }
                .font(.app(15))
                .foregroundStyle(Color.appPrimary)
                .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground.ignoresSafeArea())
        .opacity(endShown ? 1 : 0)
        .animation(.easeOut(duration: 0.32), value: endShown)
        .allowsHitTesting(endShown)
    }

    // MARK: Actions

    private func closeSheet() { sheet = nil }

    /// Closes a picker just after the pick lands, so the ring/check spring shows first.
    private func closeSoon() {
        Task { try? await Task.sleep(for: .seconds(0.26)); sheet = nil }
    }

    private func pickProvider(_ p: WalletIcon) {
        let net = networkLabel(cur.network)
        withAnimation(.settle(0.42)) {
            // Rename only while the name is still the old provider's default.
            if let old = currentProvider {
                let defaults = [old.name, "Kartu Kredit \(old.name)"] + (net.map { ["\(old.name) \($0)"] } ?? [])
                if defaults.contains(cur.name) {
                    cur.name = isCredit ? net.map { "\(p.name) \($0)" } ?? "Kartu Kredit \(p.name)" : p.name
                }
            }
            cur.icon = p.id
            // Brand colour comes with the logo; cards take the issuer's colour (as in Tambah dompet).
            cur.color = isCredit ? AddWalletView.issuers.first { $0.id == p.id }?.color : nil
        }
        pop = true
        Task { try? await Task.sleep(for: .seconds(0.09)); pop = false }
        closeSoon()
    }

    private func pickNetwork(_ id: String) {
        withAnimation(.settle(0.42)) {
            if let p = currentProvider, let label = networkLabel(id) {
                let defaults = ["Kartu Kredit \(p.name)"] + (networkLabel(cur.network).map { ["\(p.name) \($0)"] } ?? [])
                if defaults.contains(cur.name) { cur.name = "\(p.name) \(label)" }
            }
            cur.network = id
        }
        closeSoon()
    }

    private func adjustKind(_ field: Field) -> AdjustAmountView.Kind {
        switch field {
        case .limit: .limit
        case .balance: .balance
        case .billed: .billed
        case .running: .running
        }
    }

    private func adjustValue(_ field: Field) -> Int {
        switch field {
        case .limit: cur.limit
        case .balance: cur.balance
        case .billed: cur.billed
        case .running: cur.running
        }
    }

    private func openNumpad(_ field: Field) {
        sheet = .amount(field)
    }

    private func save() {
        guard canSave else { return }
        nameFocused = false
        if nameTaken(trimmedName) {
            failMessage = L("Nama dompet ini sudah dipakai. Pakai nama lain.")
            return
        }
        isSaving = true
        let edit = WalletEdit(
            name: trimmedName,
            icon: cur.icon,
            color: cur.color,
            cardNetwork: isCredit ? cur.network : nil,
            balance: Double(cur.balance),
            creditLimit: isCredit ? Double(cur.limit) : nil,
            dueDay: isCredit ? cur.dueDay : nil,
            statementDay: isCredit ? cur.statementDay : nil,
            isDefault: cur.isDefault,
            billedDelta: isCredit ? Double(cur.billed - orig.billed) : 0,
            runningDelta: isCredit ? Double(cur.running - orig.running) : 0
        )
        Task {
            let ok = await onSave(edit)
            isSaving = false
            guard ok else { failMessage = L("Gagal menyimpan perubahan"); return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            cur.name = trimmedName
            orig = cur
            saved = true
            ToastCenter.shared.show(L("Perubahan disimpan"))
            try? await Task.sleep(for: .seconds(1.4))
            saved = false
        }
    }

    private func archive() async {
        isBusy = true
        assetsBeforeArchive = wealth?.assets
        let ok = await onArchive()
        isBusy = false
        guard ok else { failMessage = L("Gagal mengarsipkan dompet"); return }
        isArchived = true
        await showEnd()
    }

    /// Hides the wallet's page and offers Urungkan; the real delete runs when the toast ends.
    private func startDelete() {
        isConfirmingDelete = false
        ToastCenter.shared.show(L("Dompet dihapus"), icon: .trash, undo: .init(run: undoDelete), duration: Self.undoSeconds)
        pendingDelete = Task {
            try? await Task.sleep(for: .seconds(Self.undoSeconds))
            guard !Task.isCancelled else { return }
            finishDelete(dismissAfter: true)
        }
    }

    private func undoDelete() {
        pendingDelete?.cancel()
        pendingDelete = nil
    }

    private func finishDelete(dismissAfter: Bool) {
        pendingDelete?.cancel()
        Task {
            let ok = await onDelete()
            pendingDelete = nil
            if ok {
                if dismissAfter { dismiss() }
            } else {
                failMessage = L("Gagal menghapus dompet")
            }
        }
    }

    private static let undoSeconds = 3.8

    private func showEnd() async {
        sheet = nil
        nameFocused = false
        try? await Task.sleep(for: .seconds(0.28))
        endShown = true
    }

    private func unarchive(fromEnd: Bool) async {
        isBusy = true
        let ok = await onUnarchive()
        isBusy = false
        guard ok else { failMessage = L("Gagal memulihkan dompet"); return }
        isArchived = false
        if fromEnd {
            endShown = false
        } else {
            ToastCenter.shared.show(L("Dompet dipulihkan"))
        }
    }
}

/// Full-width row that greys in while pressed (the design's :active fill).
private struct RowHighlightStyle: ButtonStyle {
    var tint = Color(light: 0xF7F7F8, dark: 0x2A2A2A)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? tint : .clear)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
