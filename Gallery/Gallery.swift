// Shows every state of the interface with made-up data. Never part of the app; gallery.sh photographs it.
import SwiftUI

@main
struct GalleryApp: App {
    var body: some Scene { WindowGroup { Gallery() } }
}

/// Starting an app takes minutes on the build machine, so it starts once and follows the name in a file.
/// Simulator apps may read and write the Mac's files.
struct Gallery: View {
    @State private var state = "text"
    private let file = ProcessInfo.processInfo.environment["STATE_FILE"] ?? "/tmp/gallery-state"

    var body: some View {
        // Glass over moving colours is too much for a machine without a real graphics card.
        content.id(state).environment(\._accessibilityReduceMotion, true).task {
            while !Task.isCancelled {
                if let wanted = try? String(contentsOfFile: file, encoding: .utf8), wanted != state { state = wanted }
                try? await Task.sleep(for: .seconds(1))
                try? state.write(toFile: file + ".shown", atomically: true, encoding: .utf8)
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case "text": Text(verbatim: "Proxy")
        case "claude": home(.needsClaude)
        case "connect": page { ConnectView(link: .passed, page: nil, act: { _ in }) }
        case "pair": home(.needsPairing)
        case "code": home(.pairing(code: "482913"))
        case "problem": home(.off, problem: "Brakuje obrazu dewelopera. Otwórz StikDebug i połącz się, potem wróć tutaj.")
        case "connecting": home(.connecting)
        case "listening": home(.listening(heard: ""), level: 0.7)
        case "heard": home(.listening(heard: "Proxy, włącz budzik na siódmą"), jobs: Self.jobs, level: 0.9)
        case "working": home(.working("Włącz budzik na siódmą"), jobs: Self.jobs)
        case "asking": home(.asking("Wysłać do Ani „Spóźnię się 10 minut”?", aloud: true), jobs: Self.jobs, level: 0.3)
        case "asking-silent": home(.asking("Wysłać do Ani „Spóźnię się 10 minut”?", aloud: false), jobs: Self.jobs)
        case "job": page { JobView(job: Self.jobs[0], isReady: true, act: { _ in }) }
        case "job-text": page { JobView(job: Self.withoutPictures, isReady: true, act: { _ in }) }
        case "history": page { HistoryView(jobs: Self.jobs, act: { _ in }) }
        case "settings": SettingsView(checks: [], link: .passed, page: nil, isReady: true, act: { _ in })
        case "check": page { CheckView(checks: Self.checks, isReady: true, act: { _ in }) }
        case "shortcut": ShortcutEditor(shortcut: Shortcut.starters[2], isNew: false, act: { _ in })
        case "off-used": home(.off, jobs: Self.jobs)
        default: home(.off)
        }
    }

    private func home(_ mode: Mode, jobs: [Job] = [], problem: String? = nil, level: Double = 0) -> some View {
        HomeView(mode: mode, jobs: jobs, shortcuts: Shortcut.starters, doing: "Ustawiam godzinę.", problem: problem,
                 level: { level }, act: { _ in })
    }

    private func page(@ViewBuilder _ content: () -> some View) -> some View {
        NavigationStack(root: content).tint(.primary)
    }

    private static let checks = [
        Check(id: "Adres iPhone’a w internecie", state: .passed),
        Check(id: "Zadanie Claude Code", state: .passed),
        Check(id: "Ekran i dotyk telefonu", state: .failed("Brakuje obrazu dewelopera. Otwórz StikDebug i połącz się, potem wróć tutaj.")),
        Check(id: "Mikrofon", state: .running),
        Check(id: "Rozpoznawanie polskiej mowy", state: .waiting),
        Check(id: "Dynamic Island", state: .waiting)
    ]

    private static var withoutPictures: Job {
        var job = jobs[0]
        job.dropPictures()
        job.sources = [URL(string: "https://www.imgw.pl")!]
        return job
    }

    private static let jobs: [Job] = {
        let icons = screen("", dark: true), clock = screen("Alarmy", dark: true), edit = screen("Dodaj alarm", dark: true)
        var alarm = Job(request: "Włącz budzik na siódmą")
        alarm.steps = [
            .init(screen: icons, action: .tap(CGPoint(x: 0.62, y: 0.31), count: 1), note: "Otwieram Zegar."),
            .init(screen: clock, action: .tap(CGPoint(x: 0.9, y: 0.09), count: 1), note: nil),
            .init(screen: edit, action: .swipe(from: CGPoint(x: 0.4, y: 0.42), to: CGPoint(x: 0.4, y: 0.24)), note: "Ustawiam godzinę."),
            .init(screen: edit, action: .tap(CGPoint(x: 0.88, y: 0.09), count: 1), note: nil)
        ]
        alarm.reply = "Budzik na 7:00 jest włączony."
        alarm.lastScreen = clock
        alarm.seconds = 32
        alarm.session = URL(string: "https://claude.ai/code")
        alarm.started = .now - 7200
        var message = Job(request: "Napisz do Ani, że się spóźnię 10 minut")
        message.steps = [.init(screen: icons, action: .type("Spóźnię się 10 minut"), note: nil)]
        message.reply = "Wysłać do Ani „Spóźnię się 10 minut”?"
        message.lastScreen = screen("Ania", dark: false)
        message.seconds = 74
        message.started = .now - 300
        return [alarm, message]
    }()

    private static func screen(_ title: String, dark: Bool) -> Data {
        let size = CGSize(width: 672, height: 1456)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { context in
            (dark ? UIColor.black : UIColor.white).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let tile = dark ? UIColor(white: 0.2, alpha: 1) : UIColor(white: 0.9, alpha: 1)
            if title.isEmpty {
                tile.setFill()
                for row in 0..<6 { for column in 0..<4 {
                    UIBezierPath(roundedRect: CGRect(x: 54 + column * 150, y: 150 + row * 180, width: 114, height: 114), cornerRadius: 28).fill()
                } }
            } else {
                (title as NSString).draw(at: CGPoint(x: 44, y: 170), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 64, weight: .bold), .foregroundColor: dark ? UIColor.white : UIColor.black])
                tile.setFill() // drawing text changes the fill colour
                for row in 0..<4 {
                    UIBezierPath(roundedRect: CGRect(x: 44, y: 310 + row * 170, width: 584, height: 140), cornerRadius: 24).fill()
                }
            }
        }
    }
}
