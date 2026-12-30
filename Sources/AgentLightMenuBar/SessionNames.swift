import AgentStatusCore
import Foundation

/// Labels sessions with the name of their thread in Claude or Codex, so that sessions in the same folder can be told apart.
/// Sessions without a name, such as Claude Code in a terminal, keep the label they came with.
@MainActor
final class SessionNames {
    private let claudeThreads: () -> [String: ClaudeThreads.Thread]
    private let codexNames: () -> [String: String]

    init(claudeThreads: @escaping () -> [String: ClaudeThreads.Thread], codexNames: @escaping () -> [String: String]) {
        self.claudeThreads = claudeThreads
        self.codexNames = codexNames
    }

    convenience init() {
        let codex = CodexThreadNames()
        self.init(claudeThreads: ClaudeThreads.shared.current, codexNames: codex.current)
    }

    func label(_ sessions: [AgentSession]) -> [AgentSession] {
        // Each app's files are only read when it has a session to name.
        let claude = sessions.contains { $0.tool == .claude } ? claudeThreads() : [:]
        let codex = sessions.contains { $0.tool == .codex } ? codexNames() : [:]
        return sessions.map { session in
            let name = switch session.tool {
            case .claude: claude[session.id]?.title
            case .codex: codex[session.id]
            }
            let words = name?.split(whereSeparator: \.isWhitespace) ?? []
            guard !words.isEmpty else { return session }
            var named = session
            named.label = words.joined(separator: " ")
            return named
        }
    }
}

/// Reads thread names from Codex's index, which has one JSON object per line. A renamed thread is added again,
/// so the last line for a thread wins. The format is not documented, so anything unexpected is skipped.
@MainActor
final class CodexThreadNames {
    static let defaultFile = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/session_index.jsonl")

    private struct Entry: Decodable {
        let id: String
        let name: String

        private enum CodingKeys: String, CodingKey {
            case id
            case name = "thread_name"
        }
    }

    private let file: URL
    private var modified: Date?
    private var names: [String: String] = [:]

    init(file: URL = CodexThreadNames.defaultFile) {
        self.file = file
    }

    /// Names by thread id. The file is only read again when it changes.
    func current() -> [String: String] {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        guard let date = attributes?[.modificationDate] as? Date, date != modified,
              let data = try? Data(contentsOf: file) else { return names }
        modified = date
        let decoder = JSONDecoder()
        for line in data.split(separator: UInt8(ascii: "\n")) {
            if let entry = try? decoder.decode(Entry.self, from: line) { names[entry.id] = entry.name }
        }
        return names
    }
}
