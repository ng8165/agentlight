import AgentStatusCore
import AppKit

/// Keeps the menu bar button's lights, overflow count and tooltips in step with the sessions.
@MainActor
final class StatusLightsController: NSObject {
    private let button: NSStatusBarButton
    private var current: MenuBarLights?
    private var layout = LightsLayout.row
    /// AppKit does not retain tooltip owners.
    private var tooltips: [NSString] = []

    init(button: NSStatusBarButton) {
        self.button = button
        super.init()
        button.imagePosition = .imageLeading
        // The button is resized after its image changes, which moves the lights.
        button.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(updateTooltips), name: NSView.frameDidChangeNotification, object: button
        )
        show([], layout: .saved())
    }

    func show(_ sessions: [AgentSession], layout: LightsLayout) {
        let lights = MenuBarLights(sessions: sessions, limit: layout.limit)
        // Sessions are polled every second, and resetting a tooltip would stop it from ever appearing.
        guard lights != current || layout != self.layout else { return }
        current = lights
        self.layout = layout
        button.image = lights.image(layout: layout)
        button.title = lights.overflowText
        button.setAccessibilityLabel(lights.accessibilityLabel)
        updateTooltips()
    }

    @objc private func updateTooltips() {
        button.removeAllToolTips()
        tooltips = []
        guard let current, !current.lights.isEmpty, let cell = button.cell as? NSButtonCell else {
            button.toolTip = "AgentLight"
            return
        }
        let imageRect = cell.imageRect(forBounds: button.bounds)
        guard let areas = layout.hoverRects(count: current.lights.count, imageRect: imageRect) else {
            button.toolTip = current.lights.map(\.summary).joined(separator: "\n")
            return
        }
        for (light, area) in zip(current.lights, areas) {
            let text = light.summary as NSString
            tooltips.append(text)
            button.addToolTip(area, owner: text, userData: nil)
        }
    }
}
