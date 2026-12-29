import SwiftUI

/// A slow, smooth fade between full and low opacity.
enum Pulse {
    static let defaultsKey = "pulseUnread"

    /// On unless it has been turned off in Settings.
    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: defaultsKey) as? Bool ?? true
    }

    static let period: TimeInterval = 2
    static let frameInterval: TimeInterval = 1.0 / 15
    /// macOS redraws the icon for every menu bar on each change, which is costly, so it changes less often.
    static let menuBarFrameInterval: TimeInterval = 1.0 / 6
    static let lowestOpacity = 0.2
    /// Used instead of fading when Reduce Motion is on.
    static let stillOpacity = 0.45

    /// Follows the clock, so every pulsing light is in step wherever it is shown.
    static func opacity(at date: Date) -> Double {
        opacity(at: date.timeIntervalSinceReferenceDate)
    }

    static func opacity(at time: TimeInterval) -> Double {
        let wave = (1 + cos(2 * .pi * time / period)) / 2
        return lowestOpacity + (1 - lowestOpacity) * wave
    }
}

/// Pulses a view in step with the menu bar.
struct PulseModifier: ViewModifier {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if isActive && !reduceMotion {
            TimelineView(.periodic(from: .now, by: Pulse.frameInterval)) { context in
                content.opacity(Pulse.opacity(at: context.date))
            }
        } else {
            content.opacity(isActive ? Pulse.stillOpacity : 1)
        }
    }
}

/// The pulse switch, for the settings window. The menu bar picks up a change within a second.
struct PulseToggle: View {
    @AppStorage(Pulse.defaultsKey) private var isEnabled = true

    var body: some View {
        Toggle("Pulse unread sessions", isOn: $isEnabled).toggleStyle(.switch)
    }
}
