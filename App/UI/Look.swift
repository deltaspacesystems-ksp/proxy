import SwiftUI

/// Black and white while Proxy is off. Yellow means it can hear, see or act, and marks every touch.
enum Look {
    static let paper = Color(light: 0xF1F2F4, dark: 0x0F1114)
    static let card = Color(light: 0xFFFFFF, dark: 0x1B1E23)
    static let ink = Color(light: 0x14171C, dark: 0xF4F5F7)
    static let quiet = Color(light: 0x5C6370, dark: 0x9AA1AD)
    static let live = Color(light: 0xFFD21F, dark: 0xFFD21F)
    /// Always dark: text and outlines on yellow.
    static let onLive = Color(light: 0x14171C, dark: 0x14171C)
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

extension Font {
    static let headline1 = Font.system(.largeTitle, weight: .bold).width(.expanded)
    static let request = Font.system(.headline, weight: .semibold)
    static let mark = Font.system(.subheadline, weight: .bold).width(.expanded)
}

/// The one filled button of a setup step.
struct WideButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Look.paper)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Look.ink, in: .capsule)
            .opacity(!enabled ? 0.35 : configuration.isPressed ? 0.7 : 1)
    }
}

/// The logo and the main control: a ring with a point of touch in it.
struct TouchPoint: View {
    let live: Bool
    let working: Bool
    let level: () -> Double
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            if live, !still {
                TimelineView(.periodic(from: .now, by: 0.1)) { time in
                    // Listening follows the voice. Working taps in a steady rhythm.
                    let beat = working ? (Int(time.date.timeIntervalSinceReferenceDate * 10) % 10 < 3 ? 0.8 : 0) : level()
                    ZStack {
                        ForEach(1..<4) { ring in
                            Circle().strokeBorder(Look.live, lineWidth: 2)
                                .opacity(beat * (1 - Double(ring) * 0.22))
                                .scaleEffect(1 + beat * Double(ring) * 0.3)
                        }
                    }
                    .animation(.smooth(duration: 0.3), value: beat)
                }
            }
            Circle().strokeBorder(Look.ink, lineWidth: 5)
            Circle().fill(live ? Look.live : Look.ink).padding(11)
        }
        .frame(width: 92, height: 92)
        .animation(.smooth, value: live)
    }
}
