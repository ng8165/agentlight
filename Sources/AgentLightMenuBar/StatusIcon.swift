import AgentStatusCore
import AppKit

extension AggregateState {
    var color: NSColor {
        switch self {
        case .noAgents: .secondaryLabelColor
        case .healthy: .systemGreen
        case .running: .systemYellow
        case .needsAttention: .systemRed
        }
    }

    /// The colour is part of the image: `contentTintColor` has no effect on non-template images.
    var menuBarImage: NSImage? {
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Agent status")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [color]))
        image?.isTemplate = false
        return image
    }
}
