import SwiftUI
import AppKit

/// What Checkup's round button says and does. Checkup keeps it up to date; the button only draws it.
@MainActor @Observable
final class OrbState {
    var title = "Scan"
    /// 0...1 while a scan runs: the ring around the button fills.
    var progress: Double?
    /// A clean is running: a spinner instead of a word.
    var busy = false
    var enabled = true
    var visible = false
    var help = ""
    var tint: Color = .accentColor
    @ObservationIgnored var action: () -> Void = {}
}

/// The button and its progress ring share the main window's transparent lower margin.
struct OrbButton: View {
    var state: OrbState
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    static let diameter: CGFloat = 92
    // Space for half the sphere, the progress ring and its soft edge.
    static let clearance: CGFloat = diameter / 2 + 18
    private let d = Self.diameter

    var body: some View {
        let a = state.tint
        ZStack {
            if state.progress != nil || state.busy {
                LiquidRing(tint: a, d: d, progress: state.busy ? nil : state.progress)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }

            Button(action: { state.action() }) {
                label.frame(width: d, height: d).contentShape(Circle())
            }
            .buttonStyle(OrbStyle(tint: a, d: d, busy: state.busy))
            .allowsWindowActivationEvents()
            .disabled(!state.enabled)
            .help(state.help)
            .accessibilityLabel(state.busy ? "Cleaning" : state.title)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: state.progress == nil && !state.busy)
    }

    @ViewBuilder var label: some View {
        if state.busy {
            // The ring around the orb shows the work; inside, just the word.
            Text("Cleaning").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.92))
                .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
        } else {
            Text(state.title)
                .font(.system(size: state.title.count > 5 ? 15 : 17, weight: .medium, design: state.progress == nil ? .default : .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.22), radius: 1.5, y: 1)
                .contentTransition(.numericText())
                .animation(.snappy, value: state.title)
        }
    }
}

/// A still pool of coloured light on the surface behind the button.
struct OrbGlow: View {
    var state: OrbState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let radius = OrbButton.diameter * 2
        RadialGradient(colors: [state.tint.opacity(0.48), state.tint.opacity(0.17), .clear],
                       center: .center, startRadius: 0, endRadius: radius)
            .frame(width: radius * 2, height: radius * 2)
            .blendMode(scheme == .dark ? .plusLighter : .normal)
            .opacity(state.enabled || state.busy ? 1 : 0.35)
            .offset(y: radius)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The orb's glass: lit from inside near the top, deepening to the edge, with light gathered in its lower half, a soft
/// highlight, a thin bright rim and a fine dark line outside it for definition. It swells under the pointer and gives
/// when pressed.
struct OrbStyle: ButtonStyle {
    var tint: Color
    var d: CGFloat
    /// Working: not clickable, but never greyed out.
    var busy = false
    @State private var hover = false
    @Environment(\.isEnabled) var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                ZStack {
                    // Liquid rather than sculpted: an even, gently lit fill, light pooling softly at the bottom, a
                    // diffuse sheen instead of a hard highlight, and a hairline rim.
                    Circle().fill(RadialGradient(colors: [tint.mix(with: .white, by: 0.22), tint, tint.mix(with: .black, by: 0.18)],
                                                 center: UnitPoint(x: 0.5, y: 0.35), startRadius: 0, endRadius: d * 0.7))
                    Circle().fill(RadialGradient(colors: [tint.hueShifted(16).mix(with: .white, by: 0.45).opacity(0.5), .clear],
                                                 center: UnitPoint(x: 0.5, y: 1.0), startRadius: 0, endRadius: d * 0.6))
                        .blendMode(.screen)
                    Ellipse().fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0)], startPoint: .top, endPoint: .bottom))
                        .frame(width: d * 0.78, height: d * 0.42).offset(y: -d * 0.22).blur(radius: 6)
                    Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.1), .white.opacity(0.3)],
                                                         startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
                }
                .shadow(color: tint.mix(with: .black, by: 0.4).opacity(0.28), radius: 10, y: 3)
            }
            .saturation(enabled || busy ? 1 : 0.3)
            .opacity(enabled || busy ? 1 : 0.72)
            .scaleEffect(configuration.isPressed ? 0.93 : hover && enabled ? 1.04 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.55), value: configuration.isPressed)
            .animation(.spring(response: 0.35, dampingFraction: 0.65), value: hover)
            .onHover { hover = $0 }
    }
}

/// A ring of liquid light around the orb. With a fraction it fills from the top (a scan's progress); without one it
/// flows round, its arc stretching and easing as it turns (a clean that's running). A blurred copy underneath gives it
/// the soft, wet edge; reduced motion keeps it still.
struct LiquidRing: View {
    var tint: Color
    var d: CGFloat
    var progress: Double?
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: progress != nil || reduceMotion)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let length = progress.map { max(0.02, min(1, $0)) } ?? (reduceMotion ? 0.32 : 0.3 + 0.16 * sin(t * 2.1))
            let turn = progress == nil && !reduceMotion ? (t.truncatingRemainder(dividingBy: 1.8) / 1.8) * 360 : 0
            // Flowing: a tail that fades in. Progress: visible from its very start, so the fill reads true.
            let tail = progress == nil ? tint.mix(with: .white, by: 0.2).opacity(0) : tint.mix(with: .white, by: 0.3).opacity(0.75)
            let light = AngularGradient(colors: [tail, tint.mix(with: .white, by: 0.35), .white.opacity(0.95)],
                                        center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * length))
            ZStack {
                Circle().stroke(tint.mix(with: .white, by: 0.3).opacity(0.14), lineWidth: 4)
                Circle().trim(from: 0, to: length).stroke(light, style: StrokeStyle(lineWidth: 10, lineCap: .round)).blur(radius: 7).opacity(0.55)
                Circle().trim(from: 0, to: length).stroke(light, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            }
            .rotationEffect(.degrees(turn - 90))
            .animation(progress == nil ? nil : .smooth(duration: 0.6), value: length)
        }
        .frame(width: d + 20, height: d + 20)
        .allowsHitTesting(false)
    }
}
