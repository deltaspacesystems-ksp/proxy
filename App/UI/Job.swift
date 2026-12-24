import SwiftUI

/// One request and everything Claude did for it. Pictures of the screen are never written to disk.
struct Job: Identifiable, Codable {
    struct Step: Identifiable, Codable {
        var id = UUID()
        /// JPEG of the screen Claude was looking at when it chose the action.
        var screen: Data?
        let action: ComputerAction
        let note: String?

        private enum CodingKeys: CodingKey { case id, action, note }
    }

    var id = UUID()
    let request: String
    var steps: [Step] = []
    var reply: String?
    var lastScreen: Data?
    var started = Date()
    var seconds: Int?
    /// Web pages the answer comes from.
    var sources: [URL] = []
    /// The Claude Code session that did the work.
    var session: URL?

    private enum CodingKeys: CodingKey { case id, request, steps, reply, started, seconds, sources, session }

    init(request: String) { self.request = request }

    mutating func dropPictures() {
        lastScreen = nil
        for index in steps.indices { steps[index].screen = nil }
    }

    var summary: String {
        let count = steps.count
        let few = (2...4).contains(count % 10) && !(12...14).contains(count % 100)
        var parts = [count == 1 ? "1 ruch" : "\(count) \(few ? "ruchy" : "ruchów")"]
        if let seconds { parts.append(seconds < 60 ? "\(seconds) s" : "\(seconds / 60) min \(seconds % 60) s") }
        return parts.joined(separator: " · ")
    }
}

extension ComputerAction {
    /// What the user reads under a step.
    var caption: String {
        switch self {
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
            if let screen, let image = UIImage(data: screen) { Image(uiImage: image).resizable() } else { Color(.secondarySystemFill) }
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
        .overlay { shape.strokeBorder(Color.primary.opacity(0.18), lineWidth: 1) }
        .accessibilityHidden(true)
    }
}

/// Every move of one request, so the user can check what really happened.
struct JobView: View {
    let job: Job
    let isReady: Bool
    let act: (Command) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(job.request).font(.title.bold())
                    if let reply = job.reply { Text(reply).font(.title3).textSelection(.enabled) }
                    Text(job.summary).font(.subheadline).foregroundStyle(.secondary)
                    if let session = job.session {
                        Link(destination: session) { Label("Otwórz sesję w Claude", systemImage: "arrow.up.right.square") }
                            .font(.subheadline.weight(.medium))
                            .tint(Look.accent)
                    }
                }
                .padding(.horizontal, 20)
                if !job.sources.isEmpty { sources }
                if job.steps.contains(where: { $0.screen != nil }) { pictures } else if !job.steps.isEmpty { list }
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background { Backdrop(live: false) }
        .navigationTitle("Zadanie")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .bottomBar) {
                Button("Powtórz", systemImage: "arrow.clockwise") { act(.send(job.request)); dismiss() }.disabled(!isReady)
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Dodaj do skrótów", systemImage: "plus.square.on.square") {
                    act(.keep(Shortcut(title: job.request, command: job.request, symbol: "bolt")))
                    dismiss()
                }
                if let reply = job.reply {
                    Button("Kopiuj odpowiedź", systemImage: "doc.on.doc") { UIPasteboard.general.string = reply }
                }
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                Button("Usuń", systemImage: "trash", role: .destructive) { act(.delete(job.id)); dismiss() }.disabled(!isReady)
            }
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Źródła").font(.headline)
            ForEach(job.sources, id: \.self) { source in
                Link(destination: source) { Label(source.host() ?? source.absoluteString, systemImage: "link") }
            }
            .tint(Look.accent)
        }
        .padding(.horizontal, 20)
    }

    private var pictures: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 20) {
                ForEach(Array(job.steps.enumerated()), id: \.element.id) { index, step in
                    picture(step.screen, step.action, title: "\(index + 1). \(step.action.caption)", note: step.note)
                }
                if job.lastScreen != nil { picture(job.lastScreen, nil, title: "Na końcu", note: nil) }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, 20)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }

    /// Pictures are gone after a restart, the words stay.
    private var list: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Ruchy").font(.headline)
            ForEach(Array(job.steps.enumerated()), id: \.element.id) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(index + 1)").monospacedDigit().foregroundStyle(.secondary).frame(minWidth: 22, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.action.caption)
                        if let note = step.note { Text(note).font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 20)
    }

    private func picture(_ screen: Data?, _ action: ComputerAction?, title: String, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PhoneFrame(screen: screen, action: action, width: 216).padding(.bottom, 8)
            Text(title).font(.headline)
            if let note { Text(note).font(.subheadline).foregroundStyle(.secondary) }
        }
        .frame(width: 216, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
