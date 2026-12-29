import Foundation
import Testing
@testable import AgentLightMenuBar

private let key = ClaudeUnreadList.key

private func stored(_ unread: [String], explicit: [String] = []) -> [UInt8] {
    let quoted = { (ids: [String]) in ids.map { "\"\($0)\"" }.joined(separator: ",") }
    return [1] + Array(#"{"state":{"unreadIds":[\#(quoted(unread))],"explicitUnreadIds":[\#(quoted(explicit))]},"version":0}"#.utf8)
}

@MainActor
@Test func newestListWinsAcrossTablesAndLog() throws {
    let folder = try LevelDBFolder()
    let list = ClaudeUnreadList(directory: folder.url)
    try folder.write("000001.ldb", LevelDBFolder.table([(key, 10, stored(["local_old"]))]))
    #expect(list.current()?.threadIDs == ["local_old"])
    // A newer table, with keys either side of the one that is wanted.
    try folder.write("000002.ldb", LevelDBFolder.table([
        ([95], 30, [1]), (key, 21, stored(["local_a"], explicit: ["local_b"])), (key, 20, stored([])), (key + [0], 40, [1])
    ]))
    #expect(list.current()?.threadIDs == ["local_a", "local_b"])
    try folder.write("000003.log", LevelDBFolder.log([(50, [([1], [9]), (key, stored(["local_c"]))]), (60, [([2], [9])])]))
    #expect(list.current()?.threadIDs == ["local_c"])
    try folder.write("000003.log", LevelDBFolder.log([(50, [(key, stored(["local_c"]))]), (60, [(key, nil)])]))
    #expect(list.current()?.threadIDs == nil)
}

@MainActor
@Test func compressedTablesAndRecordsSpanningBlocksAreRead() throws {
    let folder = try LevelDBFolder()
    try folder.write("000001.ldb", LevelDBFolder.table([(key, 10, stored(["local_a"]))], compressed: true))
    #expect(ClaudeUnreadList(directory: folder.url).current()?.threadIDs == ["local_a"])
    let many = (0..<2_000).map { "local_\($0)-0123456789012345678901234567890" }
    try folder.write("000002.log", LevelDBFolder.log([(20, [(key, stored(many))])]))
    #expect(ClaudeUnreadList(directory: folder.url).current()?.threadIDs == Set(many))
}

@Test func snappyCopiesAreExpanded() throws {
    // "abcd", then 8 bytes copied from 4 back (which overlaps itself), then "!".
    let packed: [UInt8] = [13, 3 << 2, 97, 98, 99, 100, (8 - 4) << 2 | 1, 4, 0, 33]
    #expect(try LevelDBEntry.unsnappy(packed[...]) == Array("abcdabcdabcd!".utf8))
    let long: [UInt8] = [12, 3 << 2, 97, 98, 99, 100, (8 - 1) << 2 | 2, 4, 0]
    #expect(try LevelDBEntry.unsnappy(long[...]) == Array("abcdabcdabcd".utf8))
    #expect(throws: LevelDBEntry.FormatError.self) { try LevelDBEntry.unsnappy([4, 1 << 2 | 2, 9, 0]) }
}

@MainActor
@Test func utf16ListsAreDecoded() throws {
    let text = #"{"state":{"unreadIds":["local_é"]}}"#
    #expect(try ClaudeUnreadList.decode([0] + text.utf16.flatMap { [UInt8($0 & 0xff), UInt8($0 >> 8)] }) == ["local_é"])
}

@MainActor
@Test func unreadableFilesGiveUpOnlyAfterSeveralTries() throws {
    let folder = try LevelDBFolder()
    let list = ClaudeUnreadList(directory: folder.url)
    try folder.write("000001.ldb", LevelDBFolder.table([(key, 10, stored(["local_a"]))]))
    #expect(list.current()?.threadIDs == ["local_a"])
    try folder.write("000002.ldb", [1, 2, 3])
    #expect(list.current()?.threadIDs == ["local_a"])
    for _ in 0..<10 { _ = list.current()?.threadIDs }
    #expect(list.current()?.threadIDs == nil)
    #expect(ClaudeUnreadList(directory: folder.url.appending(path: "missing")).current()?.threadIDs == nil)
}

@Test func damagedFilesNeverCrash() throws {
    let table = LevelDBFolder.table([([95], 5, [1, 2, 3]), (key, 10, stored(["local_a"]))], compressed: true)
    let log = LevelDBFolder.log([(1, [(key, stored(["local_a"]))])])
    for file in [table, log] {
        for index in file.indices {
            var damaged = file
            damaged[index] ^= 0xff
            _ = try? LevelDBEntry.newestInTable(damaged, key: key)
            _ = LevelDBEntry.newestInLog(damaged, key: key)
            _ = try? LevelDBEntry.newestInTable(Array(file[..<index]), key: key)
            _ = LevelDBEntry.newestInLog(Array(file[..<index]), key: key)
        }
    }
}

// MARK: - Helpers

/// Writes small LevelDB files, following the same published format the reader does.
private final class LevelDBFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "AgentLightTests-\(UUID().uuidString)")

    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    func write(_ name: String, _ bytes: [UInt8]) throws { try Data(bytes).write(to: url.appending(path: name)) }

    static func log(_ batches: [(sequence: UInt64, entries: [(key: [UInt8], value: [UInt8]?)])]) -> [UInt8] {
        var file: [UInt8] = []
        for batch in batches {
            var rest = fixed(batch.sequence, 8) + fixed(UInt64(batch.entries.count), 4)
            for entry in batch.entries {
                rest += [entry.value == nil ? 0 : 1] + varint(entry.key.count) + entry.key
                if let value = entry.value { rest += varint(value.count) + value }
            }
            var isFirst = true
            repeat {
                let left = 32_768 - file.count % 32_768
                if left < 7 { file += [UInt8](repeating: 0, count: left); continue }
                let part = Array(rest.prefix(left - 7))
                rest.removeFirst(part.count)
                let type: UInt8 = isFirst ? (rest.isEmpty ? 1 : 2) : (rest.isEmpty ? 4 : 3)
                file += [0, 0, 0, 0] + fixed(UInt64(part.count), 2) + [type] + part
                isFirst = false
            } while !rest.isEmpty
        }
        return file
    }

    /// One block per entry, so the index has to be used.
    static func table(_ entries: [(key: [UInt8], sequence: UInt64, value: [UInt8])], compressed: Bool = false) -> [UInt8] {
        var file: [UInt8] = []
        func append(_ block: [UInt8]) -> [UInt8] {
            // Snappy allows storing everything as one literal with a two-byte length.
            let contents = compressed ? varint(block.count) + [61 << 2] + fixed(UInt64(block.count - 1), 2) + block : block
            let handle = varint(file.count) + varint(contents.count)
            file += contents + [compressed ? 1 : 0, 0, 0, 0, 0]
            return handle
        }
        func block(_ entries: [(key: [UInt8], value: [UInt8])]) -> [UInt8] {
            var bytes: [UInt8] = []
            var previous: [UInt8] = []
            for entry in entries {
                let shared = zip(previous, entry.key).prefix { $0 == $1 }.count
                bytes += varint(shared) + varint(entry.key.count - shared) + varint(entry.value.count)
                bytes += entry.key[shared...] + entry.value
                previous = entry.key
            }
            return bytes + fixed(0, 4) + fixed(1, 4)
        }
        let index = entries.map { entry in
            let internalKey = entry.key + fixed(entry.sequence << 8 | 1, 8)
            return (key: internalKey, value: append(block([(internalKey, entry.value)])))
        }
        let meta = append(block([]))
        let handles = meta + append(block(index))
        file += handles + [UInt8](repeating: 0, count: 40 - handles.count)
        return file + [0x57, 0xfb, 0x80, 0x8b, 0x24, 0x75, 0x47, 0xdb]
    }

    private static func fixed(_ value: UInt64, _ size: Int) -> [UInt8] {
        (0..<size).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
    }

    private static func varint(_ value: Int) -> [UInt8] {
        value < 128 ? [UInt8(value)] : [UInt8(value & 0x7f | 0x80)] + varint(value >> 7)
    }
}
