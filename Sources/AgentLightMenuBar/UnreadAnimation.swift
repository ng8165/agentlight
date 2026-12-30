import SwiftUI

/// How an unread light stands out.
enum UnreadAnimation: String, CaseIterable, Identifiable {
    case doubleBlink
    case slowBlink
    case pop
    case pulse
    case hollow
    case steady

    static let defaultsKey = "unreadAnimation"
    static let standard = UnreadAnimation.doubleBlink

    static func saved(in defaults: UserDefaults = .standard) -> UnreadAnimation {
        defaults.string(forKey: defaultsKey).flatMap(UnreadAnimation.init) ?? standard
    }

    var id: Self { self }

    var displayName: String {
        switch self {
        case .doubleBlink: "Double blink"
        case .slowBlink: "Slow blink"
        case .pop: "Pop"
        case .pulse: "Pulse"
        case .hollow: "Hollow"
        case .steady: "Off"
        }
    }

    var summary: String {
        switch self {
        case .doubleBlink: "Two quick blinks every 3 seconds"
        case .slowBlink: "Bright for a second, then dim for a second"
        case .pop: "Shrinks and springs back every 3 seconds"
        case .pulse: "Fades in and out all the time"
        case .hollow: "An outline that does not move"
        case .steady: "Unread lights look like any other"
        }
    }

    /// Roughly how much of one CPU core the app uses while a light is unread, in percent.
    /// Measured on one Apple silicon Mac, so only good for comparing the choices.
    var typicalCPUUse: Double {
        switch self {
        case .doubleBlink: 2.2
        case .slowBlink: 2.0
        case .pop: 2.0
        case .pulse: 6.2
        case .hollow: 0.9
        case .steady: 0.8
        }
    }

    /// - Parameter isSmooth: Draws the pulse with more steps. macOS redraws the menu bar icon for every
    ///   menu bar on each change, which is costly, so only windows can afford it.
    func motion(isSmooth: Bool = false, reduceMotion: Bool = false) -> LightMotion {
        let motion = switch self {
        case .doubleBlink:
            LightMotion(period: 3, frames: [
                (0, LightLook(opacity: 0.2)), (0.15, LightLook()), (0.3, LightLook(opacity: 0.2)), (0.45, LightLook())
            ])
        case .slowBlink:
            LightMotion(period: 2, frames: [(0, LightLook()), (1, LightLook(opacity: 0.3))])
        // Growing instead would touch the neighbouring lights and the edge of the menu bar.
        case .pop:
            LightMotion(period: 3, frames: [
                (0, LightLook(scale: 0.7)), (0.08, LightLook(scale: 0.45)), (0.22, LightLook(scale: 0.75)), (0.3, LightLook())
            ])
        case .pulse:
            LightMotion.fade(period: 2, steps: isSmooth ? 40 : 12)
        case .hollow:
            LightMotion(still: LightLook(isHollow: true))
        case .steady:
            LightMotion(still: LightLook())
        }
        return reduceMotion && motion.isMoving ? LightMotion(still: LightLook(opacity: 0.45)) : motion
    }
}

/// How a light is drawn at one moment.
struct LightLook: Equatable {
    var opacity: Double = 1
    var scale: Double = 1
    var isHollow = false

    /// Outline width as a share of the light's diameter.
    static let outlineShare = 0.25
}

/// A repeating series of looks. It follows the clock, so every light is in step wherever it is shown.
struct LightMotion: Equatable {
    private let period: TimeInterval
    /// When each look starts within the period. The first starts at zero.
    private let starts: [TimeInterval]
    private let looks: [LightLook]

    init(period: TimeInterval, frames: [(start: TimeInterval, look: LightLook)]) {
        self.period = period
        starts = frames.map(\.start)
        looks = frames.map(\.look)
    }

    init(still look: LightLook) {
        self.init(period: 1, frames: [(0, look)])
    }

    static func fade(period: TimeInterval, steps: Int) -> LightMotion {
        LightMotion(period: period, frames: (0..<steps).map { step in
            let wave = (1 + cos(2 * .pi * Double(step) / Double(steps))) / 2
            return (period * Double(step) / Double(steps), LightLook(opacity: 0.2 + 0.8 * wave))
        })
    }

    var isMoving: Bool { looks.count > 1 }

    /// Rounding can put the moment of a change just before it.
    private static let rounding: TimeInterval = 0.001

    func look(at date: Date) -> LightLook {
        let position = position(at: date)
        return looks[(starts.lastIndex { $0 <= position }) ?? 0]
    }

    /// Nothing needs drawing before this, or ever again if it is nil.
    func nextChange(after date: Date) -> Date? {
        guard isMoving else { return nil }
        let position = position(at: date)
        let next = starts.first { $0 > position } ?? period
        return date.addingTimeInterval(next - position + Self.rounding)
    }

    private func position(at date: Date) -> TimeInterval {
        let position = (date.timeIntervalSinceReferenceDate + Self.rounding).truncatingRemainder(dividingBy: period)
        return position < 0 ? position + period : position
    }
}

/// A session's light outside the menu bar, in step with it. A nil motion is an ordinary light.
struct StatusLight: View {
    let color: Color
    let motion: LightMotion?
    private let diameter: CGFloat = 9
    @State private var look = LightLook()

    var body: some View {
        light(look)
            .frame(width: diameter, height: diameter)
            // Sleeps between changes, and ends when the view goes away.
            .task(id: motion) {
                look = motion?.look(at: .now) ?? LightLook()
                while let next = motion?.nextChange(after: .now) {
                    do { try await Task.sleep(for: .seconds(next.timeIntervalSinceNow)) } catch { return }
                    look = motion?.look(at: .now) ?? LightLook()
                }
            }
    }

    @ViewBuilder
    private func light(_ look: LightLook) -> some View {
        if look.isHollow {
            Circle().strokeBorder(color, lineWidth: diameter * LightLook.outlineShare)
        } else {
            Circle().fill(color).opacity(look.opacity).scaleEffect(look.scale)
        }
    }
}

/// The animation choices, for the settings window. The menu bar picks up a change within a second.
struct UnreadAnimationPicker: View {
    @AppStorage(UnreadAnimation.defaultsKey) private var selection = UnreadAnimation.standard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// SwiftUI keeps animating a closed window, so the previews stop with it.
    @State private var isOnScreen = false

    var body: some View {
        ForEach(UnreadAnimation.allCases) { animation in
            Button { selection = animation } label: { row(animation) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(animation == selection ? .isSelected : [])
        }
        .background(WindowVisibility(isOnScreen: $isOnScreen))
    }

    private func row(_ animation: UnreadAnimation) -> some View {
        HStack(spacing: 10) {
            Image(systemName: animation == selection ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(animation == selection ? Color.accentColor : .secondary)
                .accessibilityHidden(true)
            StatusLight(
                color: Color(nsColor: .systemGreen),
                motion: isOnScreen ? animation.motion(isSmooth: true, reduceMotion: reduceMotion) : nil
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(animation.displayName)
                Text(animation.summary).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            CPUUseBar(use: animation.typicalCPUUse)
        }
        .contentShape(Rectangle())
    }
}

private struct CPUUseBar: View {
    let use: Double
    private let width: CGFloat = 48
    private static let highest = UnreadAnimation.allCases.map(\.typicalCPUUse).max() ?? 1

    var body: some View {
        HStack(spacing: 8) {
            Capsule().fill(.quaternary).frame(width: width, height: 4)
                .overlay(alignment: .leading) {
                    Capsule().fill(.secondary).frame(width: width * use / max(Self.highest, 0.1), height: 4)
                }
                .accessibilityHidden(true)
            Text("\(use.formatted(.number.precision(.fractionLength(1))))%")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
                .accessibilityLabel("about \(use.formatted(.number.precision(.fractionLength(1)))) percent CPU")
        }
    }
}

/// Reports whether the window holding this view can be seen.
struct WindowVisibility: NSViewRepresentable {
    @Binding var isOnScreen: Bool

    func makeNSView(context: Context) -> TrackingView { TrackingView() }

    func updateNSView(_ view: TrackingView, context: Context) {
        view.onChange = { if isOnScreen != $0 { isOnScreen = $0 } }
    }

    final class TrackingView: NSView {
        var onChange: ((Bool) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let window {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(report), name: NSWindow.didChangeOcclusionStateNotification, object: window
                )
            }
            // State cannot change while SwiftUI is still placing the view.
            DispatchQueue.main.async { [weak self] in self?.report() }
        }

        @objc private func report() {
            onChange?(window?.occlusionState.contains(.visible) == true)
        }
    }
}
