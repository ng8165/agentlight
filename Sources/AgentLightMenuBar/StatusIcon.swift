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
    @MainActor
    func image(layout: LightsLayout) -> NSImage {
        let states = lights.map(\.state)
        let image = NSImage(size: layout.imageSize(count: states.count), flipped: false) { _ in
            if states.isEmpty {
                NSColor.secondaryLabelColor.setStroke()
                let outline = NSBezierPath(ovalIn: layout.lightRects(count: 1)[0].insetBy(dx: 0.75, dy: 0.75))
                outline.lineWidth = 1.5
                outline.stroke()
            }
            for (state, rect) in zip(states, layout.lightRects(count: states.count)) {
                state.lightColor.setFill()
                NSBezierPath(ovalIn: rect).fill()
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}
