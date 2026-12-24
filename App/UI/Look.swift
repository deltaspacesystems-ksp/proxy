import SwiftUI

/// System colours, type and Liquid Glass. The only colour of its own is yellow: Proxy can hear, see or act.
enum Look {
    static let live = Color(light: 0xFFD21F, dark: 0xFFD21F)
    /// Always dark: text, symbols and outlines on yellow.
    static let onLive = Color(light: 0x14171C, dark: 0x14171C)
    /// The same yellow, darkened for light mode until text in it is readable.
    static let accent = Color(light: 0x8A5F00, dark: 0xFFD21F)
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

/// Soft colour behind the glass. It warms up and drifts while Proxy is on.
struct Backdrop: View {
    let live: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    private static let calm: [Color] = [
        Color(light: 0xF4F6FA, dark: 0x0B0D12), Color(light: 0xE6ECF7, dark: 0x11151E), Color(light: 0xF4F6FA, dark: 0x0B0D12),
        Color(light: 0xE9EDF6, dark: 0x10131B), Color(light: 0xD3DFF3, dark: 0x1D2740), Color(light: 0xF3EFE4, dark: 0x14141A),
        Color(light: 0xF7F7F9, dark: 0x08090D), Color(light: 0xEEF0F6, dark: 0x0E1017), Color(light: 0xF7F7F9, dark: 0x08090D)
    ]
    private static let warm: [Color] = [
        Color(light: 0xFFF8E1, dark: 0x14100A), Color(light: 0xFFEFB8, dark: 0x2A2008), Color(light: 0xFFF8E1, dark: 0x14100A),
        Color(light: 0xFFF1C4, dark: 0x241A08), Color(light: 0xFFDD66, dark: 0x5C4406), Color(light: 0xFFE6B0, dark: 0x33200A),
        Color(light: 0xFBF9F4, dark: 0x0B0A08), Color(light: 0xFFF6DC, dark: 0x171208), Color(light: 0xFBF9F4, dark: 0x0B0A08)
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !live || still)) { time in
            MeshGradient(width: 3, height: 3, points: points(at: time.date), colors: live ? Self.warm : Self.calm)
        }
        .animation(.smooth(duration: 1), value: live)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func points(at date: Date) -> [SIMD2<Float>] {
        let turn = live && !still ? date.timeIntervalSinceReferenceDate * 0.7 : 0
        let centre = SIMD2<Float>(Float(0.5 + 0.18 * sin(turn)), Float(0.32 + 0.1 * cos(turn * 1.3)))
        return [[0, 0], [0.5, 0], [1, 0], [0, 0.4], centre, [1, 0.45], [0, 1], [0.5, 1], [1, 1]]
    }
}

/// The state of Proxy as one glass disc. Its rings follow the voice, or beat steadily while Claude works.
struct Orb: View {
    let symbol: String
    let live: Bool
    let working: Bool
    let level: () -> Double
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 40, weight: .semibold))
            .foregroundStyle(live ? Look.onLive : Color.primary)
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.variableColor.iterative, isActive: live && !still)
            .frame(width: 112, height: 112)
            .glassEffect(live ? .regular.tint(Look.live) : .regular, in: .circle)
            .background { if live { rings } }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var rings: some View {
        if still { rings(0.6) } else {
            TimelineView(.periodic(from: .now, by: 0.1)) { time in
                let beat = working ? pulse(at: time.date) : level()
                rings(beat).animation(.smooth(duration: 0.3), value: beat)
            }
        }
    }

    private func rings(_ beat: Double) -> some View {
        ZStack {
            ForEach(1..<4) { ring in
                Circle().fill(Look.live)
                    .opacity(beat * (0.34 - Double(ring) * 0.09))
                    .scaleEffect(1 + beat * Double(ring) * 0.22)
            }
        }
    }

    private func pulse(at date: Date) -> Double {
        Int(date.timeIntervalSinceReferenceDate * 10) % 10 < 3 ? 0.8 : 0
    }
}

/// The one main button of a setup step.
struct MainButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Text(title).fontWeight(.semibold).foregroundStyle(enabled ? Look.onLive : Color.secondary).frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.extraLarge)
        .tint(Look.live)
    }
}
