import Foundation
import Speech
import AVFoundation

/// Mic to text for "Catat cepat" (Speech framework, language follows the app). The text can be edited
/// before it is read; when permission or the language is missing, `message` says so and typing still works.
@MainActor
final class SpeechDictation: ObservableObject {
    @Published private(set) var transcript = ""
    @Published private(set) var isListening = false
    @Published var message: String?
    /// How loud the last moments were, 0...1, oldest first; drives the waveform.
    @Published private(set) var levels: [Double] = []
    private(set) var startedAt = Date()
    private static let levelCount = 60

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func toggle() {
        if isListening { stop() } else { Task { await start() } }
    }

    func start() async {
        message = nil
        guard await Self.authorized() else {
            message = L("Izin mikrofon atau pengenalan suara belum diberikan. Aktifkan di Pengaturan, atau ketik saja.")
            return
        }
        // called off while the permission question was up
        guard !Task.isCancelled else { return }
        let locale = Locale(identifier: AppLanguage.code == "en" ? "en-US" : "id-ID")
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            message = L("Pengenalan suara untuk bahasa ini belum tersedia di perangkat. Ketik saja.")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            self.request = request
            levels = []
            Self.installTap(on: engine.inputNode, request: request) { [weak self] level in
                Task { @MainActor in
                    guard let self, self.isListening else { return }
                    self.levels = Array((self.levels + [level]).suffix(Self.levelCount))
                }
            }
            engine.prepare()
            try engine.start()
            transcript = ""
            startedAt = Date()
            isListening = true
            task = Self.recognize(with: recognizer, request: request) { [weak self] text, finished in
                Task { @MainActor in
                    guard let self else { return }
                    if let text { self.transcript = text }
                    if finished { self.stop() }
                }
            }
        } catch {
            message = L("Mikrofon tidak bisa dipakai sekarang. Ketik saja.")
            stop()
        }
    }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        // music that was turned down or paused for the recording comes back
        if isListening { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        isListening = false
    }

    // These callbacks arrive on audio and system queues. They are built in nonisolated functions on
    // purpose: a closure made inside this @MainActor class would assert main-queue isolation and crash.
    private nonisolated static func installTap(on input: AVAudioInputNode, request: SFSpeechAudioBufferRecognitionRequest,
                                               level: @escaping @Sendable (Double) -> Void) {
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
            request.append(buffer)
            level(loudness(of: buffer))
        }
    }

    /// A quiet room is around -60 dB, close speech around -15.
    private nonisolated static func loudness(of buffer: AVAudioPCMBuffer) -> Double {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
        let decibels = 10 * log10(Double(sum / Float(buffer.frameLength)) + 1e-9)
        return min(max((decibels + 60) / 45, 0), 1)
    }

    private nonisolated static func recognize(with recognizer: SFSpeechRecognizer, request: SFSpeechAudioBufferRecognitionRequest,
                                              update: @escaping @Sendable (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            update(result?.bestTranscription.formattedString, error != nil || result?.isFinal == true)
        }
    }

    private nonisolated static func authorized() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { continuation.resume(returning: $0) }
        }
    }
}
