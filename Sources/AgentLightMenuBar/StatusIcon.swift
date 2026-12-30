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
    /// Unseen lights are drawn with `unseenLook`, which the animation varies over time.
    @MainActor
    func image(layout: LightsLayout, spacing: LightSpacing = .normal, unseenLook: LightLook = LightLook()) -> NSImage {
        let lights = lights
        let image = NSImage(size: layout.imageSize(count: lights.count, spacing: spacing), flipped: false) { _ in
            if lights.isEmpty {
                NSColor.secondaryLabelColor.setStroke()
                let outline = NSBezierPath(ovalIn: layout.lightRects(count: 1)[0].insetBy(dx: 0.75, dy: 0.75))
                outline.lineWidth = 1.5
                outline.stroke()
            }
            for (light, rect) in zip(lights, layout.lightRects(count: lights.count, spacing: spacing)) {
                let look = light.isUnseen ? unseenLook : LightLook()
                let color = light.state.lightColor.withAlphaComponent(look.opacity)
                if look.isHollow {
                    let width = rect.width * LightLook.outlineShare
                    let outline = NSBezierPath(ovalIn: rect.insetBy(dx: width / 2, dy: width / 2))
                    outline.lineWidth = width
                    color.setStroke()
                    outline.stroke()
                } else {
                    let inset = rect.width * (1 - look.scale) / 2
                    color.setFill()
                    NSBezierPath(ovalIn: rect.insetBy(dx: inset, dy: inset)).fill()
                }
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}
