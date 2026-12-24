import SwiftUI

/// One request and everything Claude did for it. Kept in memory only: closing Proxy erases the pictures.
struct Job: Identifiable {
    struct Step: Identifiable {
        let id = UUID()
        /// JPEG of the screen Claude was looking at when it chose the action.
        let screen: Data?
        let action: ComputerAction
        let note: String?
    }

    let id = UUID()
    let request: String
    var steps: [Step] = []
    var reply: String?
    var lastScreen: Data?
    let started = Date()
    var seconds: Int?

    var summary: String {
        let count = steps.count
        let few = (2...4).contains(count % 10) && !(12...14).contains(count % 100)
        let moves = count == 1 ? "1 ruch" : "\(count) \(few ? "ruchy" : "ruchów")"
        guard let seconds else { return moves }
        return seconds < 60 ? "\(moves) · \(seconds) s" : "\(moves) · \(seconds / 60) min \(seconds % 60) s"
    }
}

extension ComputerAction {
    /// What the user reads under a step.
    var caption: String {
        switch self {
        case .screenshot, .zoom: "Patrzy na ekran"
        case .tap(_, let count): count == 1 ? "Stuka" : "Stuka dwa razy"
        case .longPress: "Przytrzymuje"
        case .swipe: "Przesuwa"
        case .type(let text): "Pisze „\(text)”"
        case .key(let name, let modifiers, _): "Klawisz \((modifiers.sorted() + [name]).joined(separator: " + "))"
        case .home: "Wraca na ekran początkowy"
        case .wait: "Czeka"
        }
    }
}

/// A picture of the phone with Claude's touch drawn on it.
struct PhoneFrame: View {
    let screen: Data?
    var action: ComputerAction?
    let width: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: width * 0.13, style: .continuous)
        Group {
            if let screen, let image = UIImage(data: screen) { Image(uiImage: image).resizable() } else { Look.card }
        }
        .frame(width: width, height: width * 2.167)
        .overlay {
            Canvas { canvas, size in
                func at(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * size.width, y: point.y * size.height) }
                func dot(_ point: CGPoint, _ radius: CGFloat) {
                    let circle = Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                    canvas.fill(circle, with: .color(Look.live))
                    canvas.stroke(circle, with: .color(Look.onLive), lineWidth: 2.5)
                }
                let radius = width * 0.07
                switch action {
                case .tap(let point, _), .longPress(let point):
                    let centre = at(point), halo = radius * 1.9
                    canvas.stroke(Path(ellipseIn: CGRect(x: centre.x - halo, y: centre.y - halo, width: halo * 2, height: halo * 2)),
                                  with: .color(Look.live), lineWidth: 3)
                    dot(centre, radius)
                case let .swipe(from, to):
                    var line = Path()
                    line.move(to: at(from)); line.addLine(to: at(to))
                    canvas.stroke(line, with: .color(Look.onLive), style: StrokeStyle(lineWidth: 11, lineCap: .round))
                    canvas.stroke(line, with: .color(Look.live), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    dot(at(to), radius)
                default: break
                }
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(Look.ink.opacity(0.18), lineWidth: 1) }
        .accessibilityHidden(true)
    }
}

/// Every move of one request, so the user can check what really happened.
struct JobView: View {
    let job: Job

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(job.request).font(.headline1)
                    if let reply = job.reply { Text(reply).font(.title3) }
                    Text(job.summary).font(.subheadline).foregroundStyle(Look.quiet)
                }
                .padding(.horizontal, 24)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 20) {
                        ForEach(Array(job.steps.enumerated()), id: \.element.id) { index, step in
                            picture(step.screen, step.action, title: "\(index + 1). \(step.action.caption)", note: step.note)
                        }
                        if job.lastScreen != nil { picture(job.lastScreen, nil, title: "Na końcu", note: nil) }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, 24)
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Look.paper)
        .foregroundStyle(Look.ink)
        .toolbarTitleDisplayMode(.inline)
    }

    private func picture(_ screen: Data?, _ action: ComputerAction?, title: String, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PhoneFrame(screen: screen, action: action, width: 216).padding(.bottom, 8)
            Text(title).font(.request)
            if let note { Text(note).font(.subheadline).foregroundStyle(Look.quiet) }
        }
        .frame(width: 216, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
