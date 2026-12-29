import Foundation

/// Reads the Claude desktop app's list of unread threads, including those marked unread by hand.
///
/// The list is one entry in the app's local storage. Nothing else in there is used. The format is not
/// documented, so the result is nil whenever it cannot be read, and callers need another way to decide.
@MainActor
final class ClaudeUnreadList {
    static let defaultDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/Claude/Local Storage/leveldb")
    nonisolated static let key = Array("_https://claude.ai\u{0}\u{1}epitaxy-unread-v1".utf8)

    struct Snapshot: Equatable {
        /// The app's own thread ids, which differ from Claude Code session ids.
        let threadIDs: Set<String>
        /// When the app last saved. It saves in batches, so recent changes may be missing for several seconds.
        let savedAt: Date
    }

    private struct Stored: Decodable {
        struct State: Decodable {
            let unreadIds: Set<String>
            let explicitUnreadIds: Set<String>?
        }
        let state: State
    }

    private struct FileStamp: Equatable {
        let name: String
        let size: Int?
        let modified: Date?
    }

    /// The app may be rewriting its files, so one failed read is not a reason to give up.
    private static let toleratedFailures = 5

    private let directory: URL
    private let entry: LevelDBEntry
    private var stamps: [FileStamp] = []
    private var snapshot: Snapshot?
    private var failures = 0

    init(directory: URL = ClaudeUnreadList.defaultDirectory) {
        self.directory = directory
        entry = LevelDBEntry(directory: directory, key: Self.key)
    }

    func current() -> Snapshot? {
        let current = readStamps()
        guard current != stamps || failures > 0 else { return snapshot }
        do {
            // New changes always go to a log; tables are only rewritten copies.
            let savedAt = current.filter { $0.name.hasSuffix(".log") }.compactMap(\.modified).max() ?? .distantPast
            snapshot = try entry.newestValue().map { Snapshot(threadIDs: try Self.decode($0), savedAt: savedAt) }
            stamps = current
            failures = 0
        } catch {
            failures += 1
            if failures > Self.toleratedFailures { snapshot = nil }
        }
        return snapshot
    }

    private func readStamps() -> [FileStamp] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)) ?? []
        return files.filter { ["ldb", "sst", "log"].contains($0.pathExtension) }.map { file in
            let values = try? file.resourceValues(forKeys: Set(keys))
            return FileStamp(name: file.lastPathComponent, size: values?.fileSize, modified: values?.contentModificationDate)
        }.sorted { $0.name < $1.name }
    }

    /// The first byte gives the text encoding: 0 for UTF-16, 1 for Latin-1.
    static func decode(_ value: [UInt8]) throws -> Set<String> {
        let encoding: String.Encoding = value.first == 0 ? .utf16LittleEndian : .isoLatin1
        guard let text = String(bytes: value.dropFirst(), encoding: encoding) else { throw CocoaError(.fileReadCorruptFile) }
        let state = try JSONDecoder().decode(Stored.self, from: Data(text.utf8)).state
        return state.unreadIds.union(state.explicitUnreadIds ?? [])
    }
}
