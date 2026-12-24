// Shows every state of the interface with made-up data. Never part of the app; gallery.sh photographs it.
import SwiftUI

@main
struct Gallery: App {
    private let state = ProcessInfo.processInfo.environment["STATE"] ?? "off"

    init() { UserDefaults.standard.set(state.hasPrefix("write"), forKey: "writing") }

    var body: some Scene {
        WindowGroup {
            switch state {
            case "key": home(.needsKey)
            case "pair": home(.needsPairing)
            case "code": home(.pairing(code: "482913"))
            case "problem": home(.off, problem: "Brakuje obrazu dewelopera. Otwórz StikDebug i połącz się, potem wróć tutaj.")
            case "connecting": home(.connecting)
            case "listening": home(.listening(heard: ""), level: 0.7)
            case "heard": home(.listening(heard: "Proxy, włącz budzik na siódmą"), jobs: Self.jobs, level: 0.9)
            case "working": home(.working("Włącz budzik na siódmą"), jobs: Self.jobs)
            case "asking": home(.asking("Wysłać do Ani „Spóźnię się 10 minut”?", aloud: true), jobs: Self.jobs, level: 0.3)
            case "write-asking": home(.asking("Wysłać do Ani „Spóźnię się 10 minut”?", aloud: false), jobs: Self.jobs)
            case "write-working": home(.working("Włącz budzik na siódmą"), jobs: Self.jobs)
            case "job": NavigationStack { JobView(job: Self.jobs[0]) }
            default: home(.off)
            }
        }
    }

    private func home(_ mode: Mode, jobs: [Job] = [], problem: String? = nil, level: Double = 0) -> some View {
        HomeView(mode: mode, jobs: jobs, problem: problem, level: { level }, act: { _ in })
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
        var message = Job(request: "Napisz do Ani, że się spóźnię 10 minut")
        message.steps = [.init(screen: icons, action: .type("Spóźnię się 10 minut"), note: nil)]
        message.reply = "Wysłać do Ani „Spóźnię się 10 minut”?"
        message.lastScreen = screen("Ania", dark: false)
        message.seconds = 74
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
            tile.setFill()
            if title.isEmpty {
                for row in 0..<6 { for column in 0..<4 {
                    UIBezierPath(roundedRect: CGRect(x: 54 + column * 150, y: 150 + row * 180, width: 114, height: 114), cornerRadius: 28).fill()
                } }
            } else {
                (title as NSString).draw(at: CGPoint(x: 44, y: 170), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 64, weight: .bold), .foregroundColor: dark ? UIColor.white : UIColor.black])
                for row in 0..<4 {
                    UIBezierPath(roundedRect: CGRect(x: 44, y: 310 + row * 170, width: 584, height: 140), cornerRadius: 24).fill()
                }
            }
        }
    }
}
