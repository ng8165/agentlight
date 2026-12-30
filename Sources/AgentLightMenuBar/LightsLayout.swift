import AppKit
import SwiftUI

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
    private static let rowGap: CGFloat = 7
    private static let ringGap: CGFloat = 2.5
    private static let height: CGFloat = 22

    func imageSize(count: Int) -> NSSize {
        switch self {
        case .row: NSSize(width: lightRects(count: max(count, 1)).last!.maxX, height: Self.height)
        case .ring: NSSize(width: Self.height, height: Self.height)
        }
    }

    /// Where each light is drawn inside the image, in session order.
    func lightRects(count: Int) -> [NSRect] {
        switch self {
        case .row:
            return (0..<count).map { index in
                NSRect(x: CGFloat(index) * (Self.diameter + Self.rowGap), y: (Self.height - Self.diameter) / 2,
                       width: Self.diameter, height: Self.diameter)
            }
        case .ring:
            let middle = Self.height / 2
            guard count > 1 else {
                let edge = middle - Self.diameter / 2
                return Array(repeating: NSRect(x: edge, y: edge, width: Self.diameter, height: Self.diameter), count: count)
            }
            // The largest lights that fill the height while staying `ringGap` apart.
            let spread = sin(.pi / CGFloat(count))
            let radius = (Self.height + Self.ringGap) / (2 + 2 * spread)
            let diameter = 2 * radius * spread - Self.ringGap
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
    func hoverRects(count: Int, imageRect: NSRect) -> [NSRect]? {
        guard self == .row else { return nil }
        return lightRects(count: count).map { light in
            NSRect(x: imageRect.minX + light.minX - Self.rowGap / 2, y: 0,
                   width: light.width + Self.rowGap, height: imageRect.maxY)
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
