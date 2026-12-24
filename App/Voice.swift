import AVFoundation
import Observation
import Speech

/// Turns speech into commands and reads answers aloud.
/// The open microphone is also what keeps iOS from suspending the app while Claude works in other apps.
@MainActor @Observable
final class Voice {
    /// The microphone is open.
    private(set) var on = false
    /// Speech is being turned into commands.
    var listens: Bool { listening != nil }
    private(set) var heard = ""
    /// Why speech recognition keeps failing.
    private(set) var problem: String?
    /// Loudness of the microphone, 0...1.
    var level: Double { feed.level }
    /// Called with every partial transcript, then once with `true` after a pause in speech.
    @ObservationIgnored var onHeard: (String, Bool) -> Void = { _, _ in }
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let speaker = AVSpeechSynthesizer()
    @ObservationIgnored private let feed = MicrophoneFeed()
    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pl-PL"))
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    private var listening: Task<Void, Never>?
    @ObservationIgnored private var watchers: [Task<Void, Never>] = []
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var serverOnly = false

    /// Opens the microphone. Nothing is transcribed until `listen()`.
    func start() async throws {
        guard !on else { return }
        guard await AVAudioApplication.requestRecordPermission() else {
            throw Failure("Włącz mikrofon w Ustawieniach. Bez niego iOS usypia Proxy, gdy tylko wyjdziesz z aplikacji.")
        }
        try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default,
                                                        options: [.defaultToSpeaker, .mixWithOthers, .allowBluetoothHFP])
        try openMicrophone()
        on = true
        // Headphones, calls and Siri stop the engine; open it again when they are done.
        watchers = [Notification.Name.AVAudioEngineConfigurationChange, AVAudioSession.interruptionNotification].map { name in
            Task { @MainActor [weak self] in
                for await _ in NotificationCenter.default.notifications(named: name).map({ _ in () }) { try? self?.openMicrophone() }
            }
        }
    }

    func listen() async throws {
        guard on, listening == nil else { return }
        let recognizer = try await readyRecognizer()
        listening = Task { [weak self] in
            while !Task.isCancelled {
                await self?.hearOne(recognizer)
                try? await Task.sleep(for: .milliseconds(300 + 500 * min(self?.failures ?? 0, 10)))
            }
        }
    }

    func readyRecognizer() async throws -> SFSpeechRecognizer {
        guard await speechAllowed(), let recognizer else {
            throw Failure("Włącz rozpoznawanie mowy w Ustawieniach. Polecenia możesz też wpisywać.")
        }
        guard recognizer.isAvailable else { throw Failure("Rozpoznawanie polskiej mowy jest teraz niedostępne. Sprawdź internet.") }
        return recognizer
    }

    func stop() {
        listening?.cancel(); listening = nil
        watchers.forEach { $0.cancel() }; watchers = []
        failures = 0; problem = nil
        discard()
        speaker.stopSpeaking(at: .immediate)
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        on = false
    }

    func say(_ text: String) {
        if on, Prefs.speaks.value { speak(text) }
    }

    func sample() {
        speaker.stopSpeaking(at: .immediate)
        speak("Tak będę do Ciebie mówić.")
    }

    private func speak(_ text: String) {
        discard() // otherwise Proxy would hear itself
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(identifier: Prefs.voice.value) ?? AVSpeechSynthesisVoice(language: "pl-PL")
        utterance.rate = Float(Prefs.rate.value)
        speaker.speak(utterance)
    }

    private func discard() {
        let old = request
        request = nil
        feed.request = nil
        old?.endAudio()
    }

    private func openMicrophone() throws {
        try AVAudioSession.sharedInstance().setActive(true)
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        tap(engine.inputNode, into: feed)
        engine.prepare()
        try engine.start()
    }

    private func hearOne(_ recognizer: SFSpeechRecognizer) async {
        while speaker.isSpeaking, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
        guard !Task.isCancelled else { return }
        let current = SFSpeechAudioBufferRecognitionRequest()
        // iOS may claim on-device support without having the Polish model, so a failure switches to Apple's servers.
        current.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition && !serverOnly
        current.contextualStrings = ["Proxy"]
        request = current
        feed.request = current
        var text = ""
        var silence: Task<Void, Never>?
        do {
            for try await partial in transcripts(recognizer, current) {
                guard request === current else { break }
                failures = 0; problem = nil
                text = partial
                heard = partial
                onHeard(partial, false)
                silence?.cancel()
                silence = Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    if !Task.isCancelled { current.endAudio() }
                }
            }
        } catch {
            // 1110 only means that nobody spoke.
            if request === current, text.isEmpty, (error as NSError).code != 1110 {
                serverOnly = true
                failures += 1
            }
            if failures >= 3 {
                problem = "Nie rozpoznaję mowy: \(error.localizedDescription) Sprawdź internet i włącz Dyktowanie: Ustawienia → Ogólne → Klawiatura."
            }
        }
        silence?.cancel()
        heard = ""
        guard request === current else { return }
        request = nil
        feed.request = nil
        if !text.isEmpty { onHeard(text, true) }
    }
}

/// Shared with the audio thread, which must never wait for the main actor.
private final class MicrophoneFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var current: SFSpeechAudioBufferRecognitionRequest?
    private var loudness = 0.0
    var request: SFSpeechAudioBufferRecognitionRequest? {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
    var level: Double {
        get { lock.withLock { loudness } }
        set { lock.withLock { loudness = newValue } }
    }
}

// The callbacks below run on system threads. Outside the class they do not inherit the main actor,
// which would crash the app at the first callback.

private func tap(_ node: AVAudioInputNode, into feed: MicrophoneFeed) {
    node.installTap(onBus: 0, bufferSize: 4096, format: nil) { buffer, _ in
        feed.request?.append(buffer)
        feed.level = loudness(buffer)
    }
}

/// -50 dB is a quiet room, -10 dB is loud speech.
private func loudness(_ buffer: AVAudioPCMBuffer) -> Double {
    guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
    var sum: Float = 0
    for index in 0..<Int(buffer.frameLength) { sum += samples[index] * samples[index] }
    let decibels = 10 * log10(Double(sum) / Double(buffer.frameLength) + 1e-9)
    return min(max((decibels + 50) / 40, 0), 1)
}

private func speechAllowed() async -> Bool {
    await withCheckedContinuation { continuation in
        SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
    }
}

private func transcripts(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest) -> AsyncThrowingStream<String, Error> {
    AsyncThrowingStream { continuation in
        nonisolated(unsafe) let task = recognizer.recognitionTask(with: request) { result, error in
            if let text = result?.bestTranscription.formattedString, !text.isEmpty { continuation.yield(text) }
            if let error { continuation.finish(throwing: error) } else if result?.isFinal == true { continuation.finish() }
        }
        continuation.onTermination = { _ in task.cancel() }
    }
}
