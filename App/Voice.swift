import AVFoundation
import Observation
import Speech

/// Turns speech into commands and reads answers aloud.
/// The open microphone is also what keeps iOS from suspending the app while Claude works in other apps.
@MainActor @Observable
final class Voice {
    private(set) var on = false
    private(set) var heard = ""
    /// Called with every partial transcript, then once with `true` after a pause in speech.
    @ObservationIgnored var onHeard: (String, Bool) -> Void = { _, _ in }
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let speaker = AVSpeechSynthesizer()
    @ObservationIgnored private let feed = MicrophoneFeed()
    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pl-PL"))
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var watchers: [Task<Void, Never>] = []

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
        guard await speechAllowed(), let recognizer else {
            throw Failure("Włącz rozpoznawanie mowy w Ustawieniach. Polecenia możesz też wpisywać.")
        }
        guard recognizer.isAvailable else { throw Failure("Rozpoznawanie polskiej mowy jest teraz niedostępne. Sprawdź internet.") }
        listening = Task { [weak self] in
            while !Task.isCancelled {
                await self?.hearOne(recognizer)
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }

    func stop() {
        listening?.cancel(); listening = nil
        watchers.forEach { $0.cancel() }; watchers = []
        discard()
        speaker.stopSpeaking(at: .immediate)
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        on = false
    }

    func say(_ text: String) {
        guard on else { return }
        discard() // otherwise Proxy would hear itself
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "pl-PL")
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
        current.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request = current
        feed.request = current
        var text = ""
        var silence: Task<Void, Never>?
        for await partial in transcripts(recognizer, current) {
            guard request === current else { break }
            text = partial
            heard = partial
            onHeard(partial, false)
            silence?.cancel()
            silence = Task {
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { current.endAudio() }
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
    var request: SFSpeechAudioBufferRecognitionRequest? {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
}

// The callbacks below run on system threads. Outside the class they do not inherit the main actor,
// which would crash the app at the first callback.

private func tap(_ node: AVAudioInputNode, into feed: MicrophoneFeed) {
    node.installTap(onBus: 0, bufferSize: 4096, format: nil) { buffer, _ in feed.request?.append(buffer) }
}

private func speechAllowed() async -> Bool {
    await withCheckedContinuation { continuation in
        SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
    }
}

private func transcripts(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest) -> AsyncStream<String> {
    AsyncStream { continuation in
        nonisolated(unsafe) let task = recognizer.recognitionTask(with: request) { result, error in
            if let text = result?.bestTranscription.formattedString, !text.isEmpty { continuation.yield(text) }
            if error != nil || result?.isFinal == true { continuation.finish() }
        }
        continuation.onTermination = { _ in task.cancel() }
    }
}
