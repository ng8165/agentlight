import Foundation

/// Reads which Claude Code threads the Claude desktop app has, what they are called, and when each was last opened.
///
/// The app keeps one JSON file per thread. The format is not documented, so anything unexpected is
/// skipped, and threads that cannot be found are treated like sessions from outside the app.
@MainActor
final class ClaudeThreads {
    /// Shared so that everything that needs the threads uses the same cache.
    static let shared = ClaudeThreads()
    static let defaultDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/Claude/claude-code-sessions")

    struct Thread: Equatable {
        /// The app's own id for the thread.
        let id: String
        let lastOpened: Date
        var title: String?
    }

    /// Only these fields are read.
    private struct Record: Decodable {
        let sessionId: String
        let cliSessionId: String
        let lastFocusedAt: Double? // Unix milliseconds
        let title: String?
    }

    private let directory: URL
    private var cache: [URL: (modified: Date, record: Record?)] = [:]

    init(directory: URL = ClaudeThreads.defaultDirectory) {
        self.directory = directory
    }

    /// Threads by Claude Code session id. Only files that changed are read again.
    func current() -> [String: Thread] {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: keys)?
            .compactMap { $0 as? URL } ?? []
        var updated: [URL: (modified: Date, record: Record?)] = [:]
        for file in files where file.pathExtension == "json" && file.lastPathComponent.hasPrefix("local_") {
            guard let modified = try? file.resourceValues(forKeys: Set(keys)).contentModificationDate else { continue }
            if let cached = cache[file], cached.modified == modified {
                updated[file] = cached
            } else {
                let record = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Record.self, from: $0) }
                // The file may have been caught mid-write, so keep what was known before.
                updated[file] = (modified, record ?? cache[file]?.record)
            }
        }
        cache = updated

        var threads: [String: Thread] = [:]
        for record in updated.values.compactMap(\.record) {
            let opened = record.lastFocusedAt.map { Date(timeIntervalSince1970: $0 / 1000) } ?? .distantPast
            if let existing = threads[record.cliSessionId], existing.lastOpened > opened { continue }
            threads[record.cliSessionId] = Thread(id: record.sessionId, lastOpened: opened, title: record.title)
        }
        return threads
    }
}
