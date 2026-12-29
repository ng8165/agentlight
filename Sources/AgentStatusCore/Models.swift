import Foundation

public enum AgentTool: String, Codable, CaseIterable, Sendable {
    case claude
    case codex

    public var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        }
    }
}

public enum AgentState: String, Codable, CaseIterable, Sendable {
    case running
    case awaitingInput = "awaiting_input"
    case finished
    case idle

    public var displayName: String {
        switch self {
        case .running: "Running"
        case .awaitingInput: "Awaiting input"
        case .finished: "Finished"
        case .idle: "Idle"
        }
    }
}

public struct AgentSession: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public var tool: AgentTool
    public var cwd: String
    public var label: String
    public var state: AgentState
    /// When the first event arrived. It gives lights and rows a steady order.
    public var startedAt: Date
    public var lastUpdated: Date
    public var processID: Int32?
    public var isStaleHeuristic: Bool

    private enum CodingKeys: String, CodingKey {
        case id, tool, cwd, label, state
        case startedAt = "started_at"
        case lastUpdated = "last_updated"
        case processID = "process_id"
        case isStaleHeuristic = "is_stale_heuristic"
    }

    public init(
        id: String,
        tool: AgentTool,
        cwd: String,
        label: String? = nil,
        state: AgentState,
        startedAt: Date? = nil,
        lastUpdated: Date = Date(),
        processID: Int32? = nil,
        isStaleHeuristic: Bool = false
    ) {
        self.id = id
        self.tool = tool
        self.cwd = cwd
        self.label = label ?? URL(fileURLWithPath: cwd).lastPathComponent
        self.state = state
        self.startedAt = startedAt ?? lastUpdated
        self.lastUpdated = lastUpdated
        self.processID = processID
        self.isStaleHeuristic = isStaleHeuristic
    }

    /// Text copied to the clipboard when the session is clicked.
    public var clipboardDetails: String {
        "\(tool.displayName)\nSession: \(id)\nDirectory: \(cwd)"
    }
}

public struct AgentEvent: Codable, Sendable {
    public var sessionID: String
    public var tool: AgentTool
    public var cwd: String
    public var state: AgentState
    public var timestamp: Date?
    public var label: String?
    public var processID: Int32?
    public var event: String?

    private enum CodingKeys: String, CodingKey {
        case tool, cwd, state, timestamp, label, event
        case sessionID = "session_id"
        case processID = "process_id"
    }

    public init(
        sessionID: String,
        tool: AgentTool,
        cwd: String,
        state: AgentState,
        timestamp: Date? = nil,
        label: String? = nil,
        processID: Int32? = nil,
        event: String? = nil
    ) {
        self.sessionID = sessionID
        self.tool = tool
        self.cwd = cwd
        self.state = state
        self.timestamp = timestamp
        self.label = label
        self.processID = processID
        self.event = event
    }
}

/// The wire format shared by the daemon and its clients: timestamps are Unix seconds.
/// Snake case keys are spelled out in each model's `CodingKeys`, because the automatic
/// key strategies cannot round-trip names such as `sessionID`.
public enum AgentStatusJSON {
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}

public enum AgentStatusPolicy {
    public static let defaultSessionTimeout: TimeInterval = 60 * 60
    public static let defaultCodexStaleThreshold: TimeInterval = 45
}
