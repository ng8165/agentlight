import AgentStatusCore
import AppKit

extension AgentState {
    var lightColor: NSColor {
        switch self {
        case .awaitingInput: .systemRed
        case .running: .systemYellow
        case .finished, .idle: .systemGreen
        }
    }
}

extension MenuBarLights {
    /// The colours are part of the image, because menu bar tinting applies one colour to everything.
    /// Unseen lights are drawn with `unseenOpacity`, which the pulse varies over time.
    @MainActor
    func image(layout: LightsLayout, unseenOpacity: CGFloat = 1) -> NSImage {
        let lights = lights
        let image = NSImage(size: layout.imageSize(count: lights.count), flipped: false) { _ in
            if lights.isEmpty {
                NSColor.secondaryLabelColor.setStroke()
                let outline = NSBezierPath(ovalIn: layout.lightRects(count: 1)[0].insetBy(dx: 0.75, dy: 0.75))
                outline.lineWidth = 1.5
                outline.stroke()
            }
            for (light, rect) in zip(lights, layout.lightRects(count: lights.count)) {
                light.state.lightColor.withAlphaComponent(light.isUnseen ? unseenOpacity : 1).setFill()
                NSBezierPath(ovalIn: rect).fill()
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}
