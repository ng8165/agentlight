import AppKit
import SwiftUI

/// How far apart the lights are.
enum LightSpacing: String, CaseIterable, Identifiable {
    case tight
    case normal
    case wide

    static let defaultsKey = "lightSpacing"

    static func saved(in defaults: UserDefaults = .standard) -> LightSpacing {
        defaults.string(forKey: defaultsKey).flatMap(LightSpacing.init) ?? .normal
    }

    var id: Self { self }

    var displayName: String {
        switch self {
        case .tight: "Tight"
        case .normal: "Normal"
        case .wide: "Wide"
        }
    }

    fileprivate var rowGap: CGFloat {
        switch self {
        case .tight: 5
        case .normal: 7
        case .wide: 10
        }
    }

    /// The ring keeps its size, so wider gaps make its lights smaller.
    fileprivate var ringGap: CGFloat {
        switch self {
        case .tight: 1
        case .normal: 2.5
        case .wide: 3.5
        }
    }
}

/// How the session lights are arranged in the menu bar.
enum LightsLayout: String, CaseIterable, Identifiable {
    case row
    case ring

    static let defaultsKey = "lightsLayout"

    static func saved(in defaults: UserDefaults = .standard) -> LightsLayout {
        defaults.string(forKey: defaultsKey).flatMap(LightsLayout.init) ?? .row
    }

    var id: Self { self }

    var displayName: String {
        switch self {
        case .row: "Row"
        case .ring: "Ring"
        }
    }

    /// The most lights shown before the rest become a count. More than this in a ring would be too small to read.
    var limit: Int {
        switch self {
        case .row: 5
        case .ring: 8
        }
    }

    private static let diameter: CGFloat = 11
    private static let height: CGFloat = 22

    func imageSize(count: Int, spacing: LightSpacing = .normal) -> NSSize {
        switch self {
        case .row: NSSize(width: lightRects(count: max(count, 1), spacing: spacing).last!.maxX, height: Self.height)
        case .ring: NSSize(width: Self.height, height: Self.height)
        }
    }

    /// Where each light is drawn inside the image, in session order.
    func lightRects(count: Int, spacing: LightSpacing = .normal) -> [NSRect] {
        switch self {
        case .row:
            return (0..<count).map { index in
                NSRect(x: CGFloat(index) * (Self.diameter + spacing.rowGap), y: (Self.height - Self.diameter) / 2,
                       width: Self.diameter, height: Self.diameter)
            }
        case .ring:
            let middle = Self.height / 2
            guard count > 1 else {
                let edge = middle - Self.diameter / 2
                return Array(repeating: NSRect(x: edge, y: edge, width: Self.diameter, height: Self.diameter), count: count)
            }
            // The largest lights that fill the height while staying the gap apart.
            let spread = sin(.pi / CGFloat(count))
            let radius = (Self.height + spacing.ringGap) / (2 + 2 * spread)
            let diameter = 2 * radius * spread - spacing.ringGap
            // Clockwise from the top like a clock, except that a pair sits side by side.
            let start: CGFloat = count == 2 ? .pi : .pi / 2
            return (0..<count).map { index in
                let angle = start - 2 * .pi * CGFloat(index) / CGFloat(count)
                return NSRect(x: middle + radius * cos(angle) - diameter / 2, y: middle + radius * sin(angle) - diameter / 2,
                              width: diameter, height: diameter)
            }
        }
    }

    /// The areas that show each light's own tooltip, or nil when the lights are too small to point at
    /// and one tooltip should list them all.
    func hoverRects(count: Int, spacing: LightSpacing = .normal, imageRect: NSRect) -> [NSRect]? {
        guard self == .row else { return nil }
        return lightRects(count: count, spacing: spacing).map { light in
            NSRect(x: imageRect.minX + light.minX - spacing.rowGap / 2, y: 0,
                   width: light.width + spacing.rowGap, height: imageRect.maxY)
        }
    }
}

/// The layout choice, for the settings window. The menu bar picks up a change within a second.
struct LightsLayoutPicker: View {
    @AppStorage(LightsLayout.defaultsKey) private var layout = LightsLayout.row

    var body: some View {
        Picker("Arrange lights in a", selection: $layout) {
            ForEach(LightsLayout.allCases) { Text($0.displayName).tag($0) }
        }
        .pickerStyle(.segmented)
    }
}

/// The spacing choice, for the settings window. The menu bar picks up a change within a second.
struct LightSpacingPicker: View {
    @AppStorage(LightSpacing.defaultsKey) private var spacing = LightSpacing.normal

    var body: some View {
        Picker("Space between lights", selection: $spacing) {
            ForEach(LightSpacing.allCases) { Text($0.displayName).tag($0) }
        }
        .pickerStyle(.segmented)
    }
}
