import AgentStatusCore
import AppKit

/// Opens a session in the Claude or Codex desktop app it belongs to.
@MainActor
struct SessionOpener {
    var claudeThreadID: (_ sessionID: String) -> String?
    var isCodexAppThread: (_ sessionID: String) -> Bool
    var openURL: (URL) -> Bool

    /// Returns false for sessions outside the desktop apps, such as those in a terminal.
    func open(_ session: AgentSession) -> Bool {
        link(for: session).map(openURL) ?? false
    }

    /// Any program on this Mac can report a session, so ids are checked before they go into a link.
    func link(for session: AgentSession) -> URL? {
        switch session.tool {
        case .claude:
            guard let thread = claudeThreadID(session.id),
                  thread.wholeMatch(of: /local_[A-Za-z0-9-]+/) != nil else { return nil }
            return URL(string: "claude://claude.ai/epitaxy/\(thread)")
        case .codex:
            guard UUID(uuidString: session.id) != nil, isCodexAppThread(session.id) else { return nil }
            return URL(string: "codex://threads/\(session.id)")
        }
    }
}

extension SessionOpener {
    init() {
        self.init(
            claudeThreadID: { ClaudeThreads.shared.current()[$0]?.id },
            isCodexAppThread: { CodexThreads.startedInApp($0) },
            openURL: { NSWorkspace.shared.open($0) }
        )
    }
}

/// Reads where a Codex thread was started. Codex keeps one file per thread, named after the thread's id,
/// whose first line describes it. The format is not documented, so anything unexpected counts as "not in the app".
enum CodexThreads {
    static let defaultDirectory = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/sessions")

    private struct Header: Decodable {
        struct Payload: Decodable { let originator: String }
        let payload: Payload
    }

    static func startedInApp(_ threadID: String, directory: URL = defaultDirectory) -> Bool {
        let suffix = "-\(threadID.lowercased()).jsonl"
        let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)
        while let file = files?.nextObject() as? URL {
            guard file.lastPathComponent.lowercased().hasSuffix(suffix) else { continue }
            guard let line = firstLine(of: file),
                  let header = try? JSONDecoder().decode(Header.self, from: line) else { return false }
            return header.payload.originator == "Codex Desktop"
        }
        return false
    }

    /// Stops at the first line, because the rest is the conversation and can be very long.
    private static func firstLine(of file: URL, limit: Int = 1_048_576) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        var data = Data()
        while data.count < limit, let chunk = try? handle.read(upToCount: 65_536), !chunk.isEmpty {
            if let newline = chunk.firstIndex(of: UInt8(ascii: "\n")) { return data + chunk[..<newline] }
            data += chunk
        }
        return nil
    }
}
