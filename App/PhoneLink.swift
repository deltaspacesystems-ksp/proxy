import CellUse
import CellUseRuntime
import CoreGraphics
import DeviceHubClient
import DeviceHubCore
import DeviceHubDiagnostics
import DeviceHubLive
import DeviceHubPersistence
import DeviceHubTransport
import Foundation
import Observation
import PhoneProbeCore

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// Pairing, screen and touch of this iPhone, reached through LocalDevVPN.
/// Condensed from CellUseConnection in cell-use, without its embedded tunnel, which LiveContainer cannot run.
@MainActor @Observable
final class PhoneLink {
    enum State: Equatable { case idle, needsPairing, pairing(code: String?), connecting, ready }

    private(set) var state = State.idle
    @ObservationIgnored private var client: DeviceHubClient?
    @ObservationIgnored private var discovery: Task<Void, Never>?
    @ObservationIgnored private var devices: [DeviceSummary] = []
    @ObservationIgnored private var session: DeviceSession?
    @ObservationIgnored private var events: Task<Void, Never>?
    @ObservationIgnored private var frames: Task<Void, Never>?
    @ObservationIgnored private var frame: RemoteDisplayFrame?
    @ObservationIgnored private var inputReady = false
    @ObservationIgnored private var sessionError: Error?
    @ObservationIgnored private var lastInput = Date.distantPast

    // MARK: Connection

    func connect() async throws {
        if state == .ready { return }
        guard state == .idle || state == .needsPairing else { throw Failure("Łączenie lub parowanie już trwa.") }
        state = .connecting
        sessionError = nil
        do {
            let client = try makeClient()
            guard try await !client.pairedDevices().isEmpty else {
                state = .needsPairing
                throw Failure("Najpierw sparuj ten iPhone.")
            }
            discover(client)
            // shortcut: takes the first reachable paired iPhone, add a choice when someone pairs more than one
            try await waitUntil(20, "Nie widzę iPhone’a. Włącz Wi-Fi i LocalDevVPN, potem spróbuj ponownie.") {
                self.devices.contains { $0.reachability == .reachable }
            }
            guard let phone = devices.first(where: { $0.reachability == .reachable }) else { throw Failure("iPhone zniknął z sieci.") }
            let opened = try await client.connect(phone.id)
            session = opened
            watch(opened)
            try await waitUntil(20, "Ekran lub dotyk nie odpowiada. Odblokuj telefon i połącz obraz dewelopera w StikDebug.") {
                self.inputReady && self.frame != nil
            }
            state = .ready
        } catch {
            await disconnect()
            throw Self.explain(error)
        }
    }

    func disconnect() async {
        events?.cancel(); frames?.cancel()
        let old = session
        session = nil; frame = nil; inputReady = false
        if state != .needsPairing { state = .idle }
        await old?.disconnect()
    }

    /// The caller keeps the app alive while the user types the code in Settings.
    func pair() async throws {
        await disconnect()
        state = .pairing(code: nil)
        defer { state = .idle }
        do {
            for try await event in try makeClient().pair(PairingRequest()) {
                switch event {
                case .waitingForCodeEntry(let code): state = .pairing(code: code.displayValue)
                case .paired: return
                default: break
                }
            }
            try Task.checkCancellation()
            throw Failure("Parowanie nie zostało dokończone. Spróbuj ponownie z nowym kodem.")
        } catch { throw Self.explain(error) }
    }

    private func makeClient() throws -> DeviceHubClient {
        if let client { return client }
        let route = try ConnectionRoute(mode: .localVPN, peer: "10.7.0.1") // LocalDevVPN's default Device IP
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
        // Screenshots only: the live display stream was seen to cut off the microphone on iOS.
        let native = RoutedNativeClient.wrap(try NativeSessionClient.deviceHubLive(probeScreenshots: true),
                                             route: route, diagnostics: RouteDiagnostics(mode: route.mode))
        let made = DeviceHubClient.live(
            nativeSessions: native,
            configuration: try DeviceHubTransportConfiguration(controllerDisplayName: "Proxy", controllerModel: "Mac17,7",
                                                               remoteTargetPolicy: .authenticatedDevices),
            diagnostics: try DeviceHubDiagnosticsRuntime.live(applicationSupportDirectory: support).recorder,
            pairingPersistence: PairingPersistenceClient.live(descriptor: .pairingVault(service: "proxy.pairing")))
        client = made
        return made
    }

    private func discover(_ client: DeviceHubClient) {
        guard discovery == nil else { return }
        discovery = Task { [weak self] in
            for await devices in client.availability() { self?.devices = devices }
            self?.devices = []
            self?.discovery = nil
        }
    }

    private func watch(_ opened: DeviceSession) {
        events = Task { [weak self] in
            do {
                for try await update in opened.events {
                    guard !Task.isCancelled else { return }
                    if case .hidReadinessChanged(let readiness) = update.event { self?.inputReady = readiness == .ready }
                    if case .ended(let error) = update.event { self?.sessionError = error; break }
                }
            } catch { self?.sessionError = error }
            guard !Task.isCancelled, let self else { return }
            if sessionError == nil { sessionError = Failure("Telefon zakończył połączenie.") }
            await disconnect()
        }
        frames = Task { [weak self] in
            for await frame in opened.frames {
                guard !Task.isCancelled else { return }
                self?.frame = frame
            }
        }
    }

    private func waitUntil(_ seconds: Double, _ failure: String, _ done: @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        while !done() {
            if let sessionError { throw Self.explain(sessionError) }
            guard ContinuousClock.now < deadline else { throw Failure(failure) }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    // MARK: Screen and touch

    /// A frame taken after the last input had time to change the screen.
    func screenshot() async throws -> CGImage {
        let settled = lastInput.addingTimeInterval(0.8)
        try await waitUntil(8, "Ekran przestał odpowiadać. Sprawdź, czy telefon jest odblokowany.") {
            guard self.session != nil else { return false }
            let taken = self.frame?.metadata.receivedAt ?? .distantPast
            return taken > max(settled, Date().addingTimeInterval(-2))
        }
        return try portraitFrame().image
    }

    func perform(_ action: ComputerAction) async throws {
        try Task.checkCancellation()
        guard let session, inputReady else { throw Failure("Straciłem połączenie z telefonem.") }
        let screen = try portraitFrame().image
        func send(_ event: PhoneInputEvent) async throws {
            try await session.command(CellUseRuntime.nativeCommand(event, width: screen.width, height: screen.height))
        }
        defer { lastInput = Date() }
        switch action {
        case .screenshot, .zoom:
            break
        case .home:
            try await session.command(.buttonTap(.home))
        case let .tap(point, count):
            for _ in 0..<count {
                try await send(.tap(x: point.x, y: point.y))
                try await Task.sleep(for: .milliseconds(80))
            }
        case let .longPress(point):
            try await send(.touch(x: point.x, y: point.y, phase: .began))
            do { try await Task.sleep(for: .milliseconds(900)) } catch {
                try? await send(.releaseAll)
                throw error
            }
            try await send(.touch(x: point.x, y: point.y, phase: .ended))
        case let .swipe(from, to):
            try await PhoneInputDelivery.deliver(
                .swipe(fromX: from.x, fromY: from.y, toX: to.x, toY: to.y, duration: 0.35),
                settleVertical: true, contextIsValid: { self.session != nil }, send: send)
        case let .type(text):
            for key in text.compactMap(ComputerAction.keystroke) {
                let native: DeviceKey = key.base == "\n" ? .return : key.base == "\t" ? .tab : .character(key.base)
                try await session.command(.keyTap(native, modifiers: key.option ? .option : []))
                try await Task.sleep(for: .milliseconds(50))
            }
        case let .key(name, modifiers, count):
            var native: KeyModifiers = []
            if modifiers.contains("command") { native.insert(.command) }
            if modifiers.contains("control") { native.insert(.control) }
            if modifiers.contains("option") { native.insert(.option) }
            if modifiers.contains("shift") { native.insert(.shift) }
            for _ in 0..<count {
                try await session.command(.keyTap(Self.key(name), modifiers: native))
                try await Task.sleep(for: .milliseconds(50))
            }
        case .wait(let seconds):
            try await Task.sleep(for: .seconds(seconds))
        }
    }

    private func portraitFrame() throws -> RemoteDisplayFrame {
        guard let frame else { throw Failure("Nie mam obrazu ekranu.") }
        guard frame.metadata.orientation == .portrait else { throw Failure("Obróć telefon do pionu.") }
        return frame
    }

    private static func key(_ name: String) -> DeviceKey {
        switch name {
        case "return", "enter": .return
        case "backspace", "delete": .delete
        case "tab": .tab
        case "escape": .escape
        case "space": .space
        case "up": .upArrow
        case "down": .downArrow
        case "left": .leftArrow
        case "right": .rightArrow
        default: .character(Character(name)) // ComputerAction lets only single characters through
        }
    }

    private static func explain(_ error: Error) -> Error {
        guard let error = error as? DeviceHubError else { return error }
        return switch error {
        case .localNetworkDenied: Failure("Włącz dostęp do sieci lokalnej w Ustawieniach (dla LiveContainer, jeśli tam działa Proxy).")
        case .developerModeDisabled: Failure("Włącz Tryb programisty: Ustawienia → Prywatność i ochrona → Tryb programisty.")
        case .developerImageUnavailable, .developerImageIncompatible:
            Failure("Brakuje obrazu dewelopera. Otwórz StikDebug i połącz się, potem wróć tutaj. Po restarcie telefonu trzeba to powtórzyć.")
        case .deviceLocked: Failure("Odblokuj telefon i spróbuj ponownie.")
        case .deviceBusy: Failure("Inna aplikacja steruje teraz telefonem. Zamknij ją i spróbuj ponownie.")
        case .needsPairing, .pairingTimedOut, .pairingRejected, .incorrectPairingCode, .corruptPairingRecord, .peerAuthenticationFailed:
            Failure("Parowanie nie działa. Sparuj telefon ponownie.")
        case .deviceOffline, .connectionLost, .secureConnectionFailed:
            Failure("Brak połączenia z telefonem. Sprawdź Wi-Fi i LocalDevVPN.")
        default: Failure("Błąd połączenia: \(error).")
        }
    }
}
