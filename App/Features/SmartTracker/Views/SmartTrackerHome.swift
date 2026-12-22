import PhotosUI
import SwiftUI

/// Smart Tracker's capture bar: one Liquid Glass capsule that always sits over the tab bar, on every tab. A picture, one
/// sentence, the microphone, and the way to Konfirmasi transaksi with the number of drafts. It rises over the keyboard while
/// typing and says what it is doing while a sentence or a picture is read (X stops that).
struct SmartTrackerHomeOverlay: View {
    let userId: String
    /// Nothing recorded yet (design 3a): a tip points at the capsule.
    var isFresh = false
    var onOpenQueue: () -> Void
    @ObservedObject private var store = DraftStore.shared
    /// The tip over the capsule is shown until it is first used, then never again.
    @AppStorage("smartTrackerTipSeen") private var tipSeen = false
    /// The sentence or picture being read, so X can stop it.
    @State private var reading: Task<Void, Never>?
    /// Another field owns the keyboard (Transaksi's search): the capsule would ride up on top of it, so it steps aside.
    @State private var keyboardIsUp = false
    @State private var text = ""
    /// Recording happens in the capsule itself; the words go straight to a draft.
    @StateObject private var voice = SpeechDictation()
    /// Six seconds went by without a word: listening stopped and the microphone offers another try.
    @State private var heardNothing = false
    @State private var listening: Task<Void, Never>?
    /// False once the person stopped the recording with X or the arrow.
    @State private var endedByItself = true
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsCamera = false
    @State private var showsLibrary = false
    @State private var plusReason: PlusReason?
@State private var afterOffer: QuickInput?
    @ObservedObject private var plus = PlusStore.shared
    @State private var pickedPhoto: PhotosPickerItem?
    /// The picture being read, shown small in the bar. Memory only; dropped when reading ends.
    @State private var thumbnail: UIImage?
    @State private var notice: ImageNotice?
    @State private var result: QuickInput?
    /// Rows read from a long history, waiting for "Mengerti" on the warning card.
    @State private var pendingResult: QuickInput?
    /// "Ulang": the sentence is back in the bar, waiting to be retyped.
    @State private var retryHint = false
    @State private var isThinking = false
    @FocusState private var focused: Bool

    /// A tap outside puts the keyboard and a picture notice away.
    private var catchesTaps: Bool { focused || notice != nil || heardNothing || voice.message != nil }

    var body: some View {
        ZStack(alignment: .bottom) {
            if catchesTaps {
                Color.black.opacity(0.001).ignoresSafeArea()
                    .onTapGesture { close() }
                    .gesture(DragGesture(minimumDistance: 20).onEnded { if $0.translation.height > 0 { close() } })
                    .accessibilityHidden(true)
            }
            // over the keyboard the page's own fade is out of reach
            if focused {
                LinearGradient(colors: [.appBackground.opacity(0), .appBackground.opacity(0.85)], startPoint: .top, endPoint: .init(x: 0.5, y: 0.55))
                    .frame(height: 120)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
            VStack(spacing: 10) {
                if voice.isListening, !voice.transcript.isEmpty {
                    // the words as they are heard, so a wrong one is seen before it is sent
                    Text(voice.transcript).font(.app(16, weight: .medium)).foregroundStyle(Color.appText).lineSpacing(2)
                        .lineLimit(3).truncationMode(.head)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .background(Color.stBar, in: RoundedRectangle(cornerRadius: 20))
                        .transition(.opacity)
                } else if let message = voice.message {
                    Text(message).font(.app(15)).foregroundStyle(Color.appText).lineSpacing(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 14)
                        .background(Color.stBar, in: RoundedRectangle(cornerRadius: 24))
                        .transition(.opacity)
                } else if let notice {
                    noticeCard(notice).transition(.opacity.combined(with: .offset(y: 8)))
                } else if isFresh, !tipSeen, !isThinking {
                    tip.transition(.opacity)
                }
                if retryHint {
                    Text("Ketik ulang kalimatmu, lalu kirim").font(.app(13)).foregroundStyle(Color.appTextSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 14)
                }
                capsule
            }
            .padding(.horizontal, 20)
            .padding(.bottom, focused ? 8 : Self.floorGap)
            .opacity(keyboardIsUp && !focused ? 0 : 1)
            .allowsHitTesting(!keyboardIsUp || focused)
        }
        // fill the screen so the capsule sits at the bottom; empty areas let touches through
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(.settle(0.35), value: focused)
        .animation(.settle(0.3), value: notice)
        .animation(.settle(0.3), value: isThinking)
        .animation(.settle(0.3), value: voice.isListening)
        .animation(.settle(0.3), value: voice.transcript.isEmpty)
        .animation(.settle(0.3), value: heardNothing)
        .animation(.settle(0.3), value: text.isEmpty)
        .animation(.settle(0.3), value: store.drafts.isEmpty)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardIsUp = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardIsUp = false }
        .onReceive(NotificationCenter.default.publisher(for: .openSmartTrackerBar)) { _ in open() }
        .onChange(of: focused) { _, isFocused in
            guard isFocused else { return }
            if WorkspaceStore.shared.allowsWriting() { tipSeen = true } else { focused = false }
        }
        .onAppear {
            if SmartButtonGate.shared.opensBarOnShow {
                SmartButtonGate.shared.opensBarOnShow = false
                open()
            }
        }
        .fullScreenCover(isPresented: $showsCamera) { CameraPicker { read(imageData: $0) }.ignoresSafeArea() }
        .plusOffer($plusReason)
        .onChange(of: plusReason) { _, new in
            // the draft to fill in by hand opens once the Plus offer is closed
            guard new == nil, let input = afterOffer else { return }
            afterOffer = nil
            present(input)
        }
        .photosPicker(isPresented: $showsLibrary, selection: $pickedPhoto, matching: .images)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            pickedPhoto = nil
            Task { if let data = try? await item.loadTransferable(type: Data.self) { read(imageData: data) } }
        }
        .onChange(of: voice.isListening) { _, isListening in
            // the system ends a long dictation by itself: what it caught waits in the field
            if !isListening, !isThinking, !heardNothing, !voice.transcript.isEmpty, text.isEmpty, endedByItself { text = voice.transcript }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .background { stopVoice() } }
        .onDisappear { stopVoice() }
        .sheet(item: $result, onDismiss: { store.pruneImages(after: 65) }) { input in
            QuickResultSheet(sentence: input.sentence, source: input.source, drafts: input.drafts, userId: userId,
                             onSaved: { ToastCenter.shared.show($0) }, onSaveLater: { store.add($0) },
                             onRedo: { sentence in
                                 text = sentence
                                 retryHint = true
                                 focused = true
                             })
        }
        .task {
            await NotificationManager.shared.requestPermissionIfNeeded()
            await store.refreshReferenceData(userId: userId)
        }
        .trackScreen("smart_tracker")
    }

    /// Every reading goes straight to Draf with a toast; the quick result sheet no longer opens.
    private func present(_ input: QuickInput) {
        // the words stay with the draft so Draf can show them and read them again with AI (a photo has no words)
        let words = input.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        store.add(input.drafts.map { var d = $0; if d.rawText == nil, input.source != .photo, !words.isEmpty { d.rawText = words }; return d })
        Haptics.add()
        ToastCenter.shared.show(L("%lld draf masuk ke Draf", input.drafts.count))
    }

    /// Distance from the safe area to the capsule. The tab bar floats higher on phones with a home indicator; with
    /// none (iPhone SE) it sits lower, so the capsule stays clear of it with the same gap.
    private static var floorGap: CGFloat {
        let safe = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first?.keyWindow?.safeAreaInsets.bottom ?? 0
        return safe > 0 ? 54 : 86
    }

    // MARK: Capsule

    /// The speech bubble over the capsule in the empty Beranda (design 3a).
    private var tip: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Catat pakai satu kalimat")).font(.app(15, weight: .semibold))
            Text(L("Tulis “kopi 25rb gopay”. Sakuu yang menyusun transaksinya."))
                .font(.app(13)).lineSpacing(2).opacity(0.75)
        }
        .foregroundStyle(Color.stInkText)
        .padding(.horizontal, 16).padding(.vertical, 14).frame(width: 260, alignment: .leading)
        .background(Color.stInk, in: RoundedRectangle(cornerRadius: 18))
        .overlay(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 2).fill(Color.stInk).frame(width: 12, height: 12)
                .rotationEffect(.degrees(45)).offset(x: 64, y: 5)
        }
        .stFloat()
        .frame(maxWidth: .infinity, alignment: .leading)
        .allowsHitTesting(false)
        .stEnter(2)
    }

    private var capsule: some View {
        HStack(spacing: 8) {
            leading
            middle.frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.horizontal, 8)
        .frame(height: 56)
        .glassCapsule()
        .overlay { if retryHint { Capsule().strokeBorder(Color.stGreen, lineWidth: 1.5) } }
    }

    /// The picture menu; while something is read or went wrong, what it is about.
    @ViewBuilder private var leading: some View {
        if voice.isListening || heardNothing {
            Button { stopVoice() } label: { Image(systemName: "xmark").captureCircle() }
                .accessibilityLabel(L("Batalkan"))
        } else if let thumbnail {
            Image(uiImage: thumbnail).resizable().scaledToFill()
                .frame(width: 40, height: 40)
                .clipShape(Circle())
                .opacity(notice == .unreadable ? 0.5 : 1)
                .accessibilityHidden(true)
        } else if isThinking {
            ProgressView().frame(width: 40, height: 40)
        } else if notice == .cameraOff {
            Image(systemName: "camera.slash").captureCircle().accessibilityHidden(true)
        } else {
            Menu {
                Button { startImage(camera: true) } label: { Label("Kamera", systemImage: "camera") }
                Button { startImage(camera: false) } label: { Label("Galeri", systemImage: "photo.on.rectangle") }
            } label: {
                Image(systemName: "photo").captureCircle()
                    // a Plus feature stays visible, with a small green dot instead of a lock (design 7a)
                    .overlay(alignment: .topTrailing) {
                        if !plus.isPlus { Circle().fill(Color.appPrimary).frame(width: 9, height: 9).offset(x: -1, y: 1) }
                    }
            }
            .accessibilityLabel(L("Catat dari gambar"))
        }
    }

    @ViewBuilder private var middle: some View {
        if voice.isListening {
            HStack(spacing: 10) {
                TimelineView(.periodic(from: voice.startedAt, by: 1)) { context in
                    let seconds = max(0, Int(context.date.timeIntervalSince(voice.startedAt)))
                    Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                        .font(.app(15, weight: .medium)).monospacedDigit().foregroundStyle(Color.appText)
                }
                VoiceWave(levels: voice.levels)
            }
            .padding(.leading, 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("Mendengarkan"))
        } else if heardNothing {
            status(L("Belum terdengar apa-apa"), L("Coba lagi, lebih dekat ke mikrofon"))
        } else if isThinking {
            if thumbnail != nil {
                status(L("Membaca gambar…"), L("Gambar tidak disimpan"), isActive: true)
            } else {
                status(text, L("Tunggu sebentar…"))
            }
        } else if let notice {
            switch notice {
            // while the warning is up the capsule keeps its reading look, with how far it got
            case .tooLong(let shown, let total): status(L("Membaca gambar…"), L("%lld dari %lld baris", shown, total), isActive: true)
            case .unreadable: status(L("Belum ada hasil"), L("Tidak ada yang tersimpan"))
            case .cameraOff: status(L("Kamera belum diizinkan"), L("Ubah di Pengaturan iPhone"))
            }
        } else {
            TextField("", text: $text, prompt: Text(L("Catat, kopi 25rb gopay")).foregroundStyle(Color.appTextSecondary))
                .font(.app(16))
                .foregroundStyle(Color.appText)
                .tint(Color.stGreen)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit { submit(text, source: .typed) }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: text) { retryHint = false }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { focused = true }
                .accessibilityLabel(L("Catat cepat"))
                .accessibilityIdentifier("smartTrackerField")
        }
    }

    @ViewBuilder private var trailing: some View {
        if voice.isListening {
            Button { sendVoice() } label: { Self.sendMark }
                .accessibilityLabel(L("Buat draf"))
        } else if isThinking || isTooLong {
            Button { cancel() } label: { Image(systemName: "xmark").captureCircle() }
                .accessibilityLabel(L("Batalkan"))
        } else if notice == .unreadable {
            EmptyView()
        } else if notice == nil, !text.trimmingCharacters(in: .whitespaces).isEmpty {
            Button { submit(text, source: .typed) } label: { Self.sendMark }
            .accessibilityLabel(L("Buat draf"))
        } else {
            // with the camera off, voice is still a way to record (design 4)
            Button { startVoice() } label: { Image(systemName: "mic").captureCircle() }
                .accessibilityLabel(L("Catat dengan suara"))
            if notice == nil, !heardNothing, !store.drafts.isEmpty {
                DraftFab(count: store.drafts.count, action: onOpenQueue)
                    .transition(.scale(scale: 0.45).combined(with: .opacity))
            }
        }
    }

    private static var sendMark: some View {
        Image(systemName: "arrow.up").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
            .frame(width: 40, height: 40).background(Color.stGreen, in: Circle())
    }

    private var isTooLong: Bool { if case .tooLong = notice { true } else { false } }

    private func status(_ title: String, _ detail: String, isActive: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.app(15, weight: .medium)).foregroundStyle(isActive ? Color.appPrimary : Color.appText)
            Text(detail).font(.app(12)).foregroundStyle(Color.appTextSecondary)
        }
        .lineLimit(1)
        .padding(.leading, 2)
    }

    /// What went wrong with a picture, above the bar with the next step.
    private func noticeCard(_ n: ImageNotice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: n.icon).font(.system(size: 19))
                    .foregroundStyle(n.isWarning ? Color.stWarn : Color.appTextSecondary).frame(width: 22)
                Text(L(n.message)).font(.app(15)).lineSpacing(2)
                    .foregroundStyle(n.isWarning ? Color.stWarn : Color.appBody)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button { primary(n) } label: {
                    Text(L(n.primaryTitle)).font(.app(15, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 16).frame(height: 36).background(Color.stGreen, in: Capsule())
                }
                Button { secondary(n) } label: {
                    Text(L(n.secondaryTitle)).font(.app(15, weight: .medium)).foregroundStyle(Color.appText)
                        .padding(.horizontal, 16).frame(height: 36)
                        .overlay(Capsule().strokeBorder(Color(light: 0xD2D2D7, dark: 0x48484A), lineWidth: 1))
                }
            }
            .padding(.leading, 34)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.stBar, in: RoundedRectangle(cornerRadius: 24))
        .shadow(color: .black.opacity(0.1), radius: 14, y: 4)
    }

    /// The green button on a picture notice.
    private func primary(_ n: ImageNotice) {
        notice = nil
        thumbnail = nil
        switch n {
        case .unreadable: startImage(camera: true)
        case .cameraOff: startImage(camera: false)
        case .tooLong: openPendingResult()
        }
    }

    /// The quiet button on a picture notice.
    private func secondary(_ n: ImageNotice) {
        notice = nil
        thumbnail = nil
        switch n {
        case .unreadable, .cameraOff: focused = true
        case .tooLong: startImage(camera: false)
        }
    }

    // MARK: Actions

    private func open() {
        guard WorkspaceStore.shared.allowsWriting() else { return }
        focused = true
    }

    /// X while something is read: the sentence comes back to the field, a picture is dropped. Nothing is saved.
    private func cancel() {
        reading?.cancel()
        reading = nil
        isThinking = false
        thumbnail = nil
        notice = nil
        pendingResult = nil
    }

    private func close() {
        notice = nil
        thumbnail = nil
        retryHint = false
        heardNothing = false
        voice.message = nil
        focused = false
        // BUG-32: reopening starts on an empty form, never with the last sentence still in it.
        text = ""
        pendingResult = nil
    }

    /// "Mengerti" on the too-long warning: the rows that were read open as usual (design 4).
    private func openPendingResult() {
        let pending = pendingResult
        thumbnail = nil
        close()
        if let pending { present(pending) }
    }

    private func startVoice() {
        guard WorkspaceStore.shared.allowsWriting() else { return }
        Analytics.track(.smartInputStarted, ["way": "voice"])
        tipSeen = true
        focused = false
        notice = nil
        thumbnail = nil
        heardNothing = false
        endedByItself = true
        Haptics.add()
        listening?.cancel()
        listening = Task {
            await voice.start()
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, voice.isListening, voice.transcript.isEmpty else { return }
            voice.stop()
            heardNothing = true
        }
    }

    private func stopVoice() {
        listening?.cancel()
        endedByItself = false
        heardNothing = false
        if voice.isListening { voice.stop() }
    }

    /// The arrow while recording: the words are read like a typed sentence.
    private func sendVoice() {
        let spoken = voice.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        stopVoice()
        if spoken.isEmpty { heardNothing = true } else { submit(spoken, source: .voice) }
    }

    /// Camera or gallery; the picture is read on the device.
    private func startImage(camera: Bool) {
        guard WorkspaceStore.shared.allowsWriting() else { return }
        tipSeen = true
        // Reading a photo is a Saku Plus feature (US9).
        guard plus.isPlus else { plusReason = .receiptPhoto; return }
        guard !camera || CameraPicker.isAllowed else {
            notice = .cameraOff
            return
        }
        focused = false
        Analytics.track(.smartInputStarted, ["way": "photo"])
        if camera { showsCamera = true } else { showsLibrary = true }
    }

    /// Reads the picture on the device, then lands in the same result sheet as a sentence. The picture is kept on the phone with its drafts.
    private func read(imageData data: Data) {
        text = ""
        focused = false
        notice = nil
        thumbnail = ImageReader.downscaled(data, maxSide: 120).map { UIImage(cgImage: $0) }
        isThinking = true
        reading = Task {
            let lines = ImageReader.downscaled(data) == nil ? [] : await ImageReader.lines(in: ImageReader.downscaled(data)!)
            var outOfQuota = false
            var reading = ImageParser.parse(lines: lines, context: store.context)
            for i in reading.drafts.indices { reading.drafts[i].reader = .rules }
            // AI first, with only the text from the picture; a bank history too long for one screenshot stays with the rules
            if !reading.truncated, !lines.isEmpty, RemoteSmartParser.isAvailable {
                switch await store.aiRead(lines.joined(separator: "\n"), source: .photo) {
                case .drafts(let remote): reading.drafts = remote
                case .outOfQuota:
                    // the AI help is used up: the rules' reading stays, or an empty draft to fill in by hand
                    outOfQuota = true
                    if reading.drafts.isEmpty {
                        var manual = Draft()
                        manual.source = .photo
                        manual.note = RemoteSmartParser.outOfQuotaNote
                        reading.drafts = [manual]
                    }
                    DraftStore.markFallback(&reading.drafts, .quota)
                case .unavailable(let why): DraftStore.markFallback(&reading.drafts, why)
                }
            }
            guard !Task.isCancelled else { return }
            // the text read from the picture stays with each draft (the picture itself is dropped), so AI can read it again later
            if !reading.truncated, !lines.isEmpty {
                let words = lines.joined(separator: "\n")
                for i in reading.drafts.indices { reading.drafts[i].rawText = words }
            }
            // the picture stays on the phone too, so the draft card can open it again
            if let cg = ImageReader.downscaled(data), let imageId = DraftImageStore.save(cg) {
                for i in reading.drafts.indices { reading.drafts[i].imageId = imageId }
            }
            isThinking = false
            guard !reading.drafts.isEmpty else {
                notice = .unreadable
                return
            }
            if reading.truncated {
                // "Mutasi terlalu panjang": a warning card first, the rows open on "Mengerti" (design 4)
                pendingResult = QuickInput(sentence: "", source: .photo, drafts: reading.drafts)
                notice = .tooLong(shown: reading.drafts.count, total: reading.totalRows)
                return
            }
            thumbnail = nil
            close()
            let input = QuickInput(sentence: "", source: .photo, drafts: reading.drafts)
            if outOfQuota { afterOffer = input; plusReason = .aiHelp } else { present(input) }
        }
    }

    /// Every sentence ends in the quick result sheet: one transaction, several, or one that could not be read.
    private func submit(_ raw: String, source: Draft.Source) {
        let sentence = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty else { return }
        if source == .typed { Analytics.track(.smartInputStarted, ["way": "type"]) }
        text = sentence
        retryHint = false
        focused = false
        Haptics.add()
        isThinking = true
        reading = Task {
            var final = SmartTrackerHomeOverlay.parse(sentence, source: source, store: store)
            for i in final.indices { final[i].reader = .rules }
            var outOfQuota = false
            // AI first (8 s at most); the rules' reading is the fallback and says so
            if RemoteSmartParser.isAvailable {
                switch await store.aiRead(sentence, source: source) {
                case .drafts(let remote): final = remote
                case .outOfQuota:
                    outOfQuota = true
                    if final.count == 1, final[0].isUnreadable || final[0].amount == nil { final[0].note = RemoteSmartParser.outOfQuotaNote }
                    DraftStore.markFallback(&final, .quota)
                case .unavailable(let why): DraftStore.markFallback(&final, why)
                }
            }
            guard !Task.isCancelled else { return }
            isThinking = false
            text = ""
            guard !final.isEmpty else { return }
            close()
            let input = QuickInput(sentence: sentence, source: source, drafts: final)
            if outOfQuota { afterOffer = input; plusReason = .aiHelp } else { present(input) }
        }
    }

    private static func parse(_ text: String, source: Draft.Source, store: DraftStore) -> [Draft] {
        SmartParser.parse(text, source: source, context: store.context)
    }
}

/// A picture that could not be used, with what to do next.
enum ImageNotice: Equatable {
    case unreadable, cameraOff
    /// A bank history with more rows than `ImageParser.limit` (design "Mutasi terlalu panjang").
    case tooLong(shown: Int, total: Int)

    var icon: String {
        switch self {
        case .unreadable: "photo.badge.exclamationmark"
        case .cameraOff: "camera.fill"
        case .tooLong: "info.circle"
        }
    }
    var message: String {
        switch self {
        case .unreadable: "Gambarnya tidak terbaca. Coba foto ulang atau pilih gambar yang lebih jelas."
        case .cameraOff: "Sakuu belum boleh memakai kamera. Kamu masih bisa pilih gambar dari Galeri atau ketik transaksinya."
        case .tooLong(let shown, _): L("Hanya %lld transaksi pertama yang dibaca, bagi screenshot-nya.", shown)
        }
    }
    var primaryTitle: String {
        switch self {
        case .unreadable: "Foto ulang"
        case .cameraOff: "Pilih dari galeri"
        case .tooLong: "Mengerti"
        }
    }
    var secondaryTitle: String {
        if case .tooLong = self { return L("Pilih gambar lain") }
        return "Ketik saja"
    }
    /// The too-long warning is a note, not a failure: amber instead of the quiet grey.
    var isWarning: Bool { if case .tooLong = self { return true }; return false }
}

/// What the quick result sheet shows: the sentence and the drafts read from it.
struct QuickInput: Identifiable {
    let id = UUID()
    let sentence: String
    let source: Draft.Source
    let drafts: [Draft]
}

/// The last seconds of sound as thin bars, the newest at the right; quiet moments are dots.
private struct VoiceWave: View {
    let levels: [Double]

    var body: some View {
        GeometryReader { geo in
            let count = max(Int(geo.size.width / 5), 1)
            let shown = Array(repeating: 0.0, count: max(count - levels.count, 0)) + levels.suffix(count)
            HStack(spacing: 2.5) {
                ForEach(shown.indices, id: \.self) { i in
                    Capsule().fill(shown[i] > 0.05 ? Color.appText : Color.appTextTertiary)
                        .frame(width: 2.5, height: 3 + 25 * shown[i])
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .trailing)
            .animation(.linear(duration: 0.1), value: levels)
        }
        .frame(height: 30)
        .clipped()
    }
}

private extension Image {
    /// One of the capsule's round buttons: 40 pt, a faint fill that lets the glass show through.
    func captureCircle() -> some View {
        font(.system(size: 18)).foregroundStyle(Color.appText)
            .frame(width: 40, height: 40)
            .background(Color.primary.opacity(0.1), in: Circle())
            .contentShape(Circle())
    }
}

extension Notification.Name {
    /// Asks the capture bar to open the Catat cepat bar ("Catat sekarang" in an empty Konfirmasi transaksi).
    static let openSmartTrackerBar = Notification.Name("openSmartTrackerBar")
}

/// Pages that cover the bottom of the screen (Konfirmasi transaksi, its sheets, Smart Tracker settings) hide the
/// capture bar while they are open, so it never sits on top of their buttons.
@MainActor
final class SmartButtonGate: ObservableObject {
    static let shared = SmartButtonGate()
    @Published private(set) var hiders = 0
    /// Set by "Buka Smart Tracker" on an empty queue: the bar opens as soon as the button is back on Beranda.
    var opensBarOnShow = false
    func hide() { hiders += 1 }
    func show() { hiders = max(0, hiders - 1) }
}

/// Shows its content only while no page hides the button. It watches the gate itself, so the screen that holds it is
/// not re-evaluated each time a page opens or closes.
struct SmartButtonGated<Content: View>: View {
    @ObservedObject private var gate = SmartButtonGate.shared
    @ViewBuilder let content: () -> Content

    var body: some View {
        if gate.hiders == 0 { content() }
    }
}

/// One page's hold on the button. Idempotent, so releasing early (when the pop begins) and again when the page is
/// gone does not count twice.
@MainActor
final class SmartButtonHold {
    private var holding = false
    func hold() { guard !holding else { return }; holding = true; SmartButtonGate.shared.hide() }
    func release() { guard holding else { return }; holding = false; SmartButtonGate.shared.show() }
}

private struct HidesSmartButton: ViewModifier {
    @State private var hold = SmartButtonHold()

    func body(content: Content) -> some View {
        content
            .onAppear { hold.hold() }
            .onDisappear { hold.release() }
            // a pushed page lets go as soon as the pop begins, so the button comes back with the tab bar
            .background(PopWatcher(onPopBegins: { hold.release() }, onPopCancelled: { hold.hold() }))
    }
}

extension View {
    func hidesSmartButton() -> some View { modifier(HidesSmartButton()) }
}
