import Foundation

/// The lights in the menu bar: one per session, oldest session first.
public struct MenuBarLights: Equatable, Sendable {
    public struct Light: Equatable, Sendable {
        public let sessionID: String
        public let label: String
        public let state: AgentState

        public var summary: String { "\(label): \(state.displayName)" }
    }

    public let lights: [Light]
    public let hiddenCount: Int

    /// macOS hides menu bar items that run out of room, so only `limit` lights are shown.
    /// Sessions awaiting input are always shown, then running ones are preferred over finished ones.
    public init(sessions: [AgentSession], limit: Int) {
        let ordered = sessions.sorted { ($0.startedAt, $0.id) < ($1.startedAt, $1.id) }
        let waiting = ordered.filter { $0.state == .awaitingInput }
        let running = ordered.filter { $0.state == .running }
        let others = ordered.filter { $0.state != .awaitingInput && $0.state != .running }
        let shownIDs = Set((waiting + running + others).prefix(max(limit, waiting.count)).map(\.id))

        lights = ordered.filter { shownIDs.contains($0.id) }.map {
            Light(sessionID: $0.id, label: $0.label, state: $0.state)
        }
        hiddenCount = ordered.count - lights.count
    }

    /// Text beside the lights: how many sessions are not shown, or nothing.
    public var overflowText: String { hiddenCount == 0 ? "" : " +\(hiddenCount)" }

    public var accessibilityLabel: String {
        guard !lights.isEmpty else { return "AgentLight: no agents connected" }
        let hidden = hiddenCount == 0 ? [] : ["\(hiddenCount) more"]
        return "AgentLight: " + (lights.map(\.summary) + hidden).joined(separator: ", ")
    }
}
