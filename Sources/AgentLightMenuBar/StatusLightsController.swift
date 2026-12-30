import AgentStatusCore
import AppKit

/// Keeps the menu bar button's lights, overflow count and tooltips in step with the sessions.
@MainActor
final class StatusLightsController: NSObject {
    private let button: NSStatusBarButton
    private var current: MenuBarLights?
    private var layout = LightsLayout.row
    private var spacing = LightSpacing.normal
    private var motion = UnreadAnimation.standard.motion()
    private var animationTimer: Timer?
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

    func show(_ sessions: [AgentSession], unseen: Set<String> = [], layout: LightsLayout,
              spacing: LightSpacing = .normal, animation: UnreadAnimation = .standard) {
        let lights = MenuBarLights(sessions: sessions, limit: layout.limit, unseen: unseen)
        // Sessions are polled every second, and resetting a tooltip would stop it from ever appearing.
        let motion = animation.motion(reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        guard lights != current || layout != self.layout || spacing != self.spacing || motion != self.motion else { return }
        current = lights
        self.layout = layout
        self.spacing = spacing
        self.motion = motion
        drawLights()
        button.title = lights.overflowText
        button.setAccessibilityLabel(lights.accessibilityLabel)
        updateTooltips()
    }

    /// Draws the lights, then waits until an unread one next changes.
    private func drawLights() {
        animationTimer?.invalidate()
        animationTimer = nil
        guard let current else { return }
        let now = Date()
        button.image = current.image(layout: layout, spacing: spacing, unseenLook: motion.look(at: now))
        guard current.lights.contains(where: \.isUnseen), let next = motion.nextChange(after: now) else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            // Scheduled on the main run loop, so it always fires on the main actor.
            MainActor.assumeIsolated { self?.drawLights() }
        }
        // Common modes keep it going while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }

    @objc private func updateTooltips() {
        button.removeAllToolTips()
        tooltips = []
        guard let current, !current.lights.isEmpty, let cell = button.cell as? NSButtonCell else {
            button.toolTip = "AgentLight"
            return
        }
        let imageRect = cell.imageRect(forBounds: button.bounds)
        guard let areas = layout.hoverRects(count: current.lights.count, spacing: spacing, imageRect: imageRect) else {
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
