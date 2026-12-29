import Foundation

/// Finds the newest value of a single key in a LevelDB folder, without a LevelDB dependency.
///
/// It never writes or takes LevelDB's lock, so it is safe to use while another app has the folder open.
/// Table files are searched through their index, so only the block that can hold the key is unpacked.
/// Format: https://github.com/google/leveldb/blob/main/doc/table_format.md and log_format.md
@MainActor
final class LevelDBEntry {
    struct Version: Equatable {
        let sequence: UInt64
        /// Nil when the key was deleted.
        let value: [UInt8]?
    }

    enum FormatError: Error {
        case truncated, notATable, unsupportedCompression, corrupt
    }

    private let directory: URL
    private let key: [UInt8]
    /// Table files never change once written.
    private var tables: [String: Version?] = [:]

    init(directory: URL, key: [UInt8]) {
        self.directory = directory
        self.key = key
    }

    /// Throws if any file cannot be understood, because an older value could then look like the newest.
    func newestValue() throws -> [UInt8]? {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        var newest: Version?
        func consider(_ version: Version?) {
            if let version, version.sequence >= newest?.sequence ?? 0 { newest = version }
        }
        var current: [String: Version?] = [:]
        for file in files {
            let name = file.lastPathComponent
            switch file.pathExtension {
            case "ldb", "sst":
                let version = try tables[name] ?? Self.newestInTable([UInt8](Data(contentsOf: file)), key: key)
                current[name] = .some(version)
                consider(version)
            case "log":
                consider(Self.newestInLog(try [UInt8](Data(contentsOf: file)), key: key))
            default:
                continue
            }
        }
        tables = current
        return newest?.value
    }

    // MARK: Tables

    nonisolated static func newestInTable(_ file: [UInt8], key: [UInt8]) throws -> Version? {
        let magic: [UInt8] = [0x57, 0xfb, 0x80, 0x8b, 0x24, 0x75, 0x47, 0xdb]
        guard file.count >= 48, Array(file.suffix(8)) == magic else { throw FormatError.notATable }
        var footer = Reader(file[(file.count - 48)...])
        _ = try (footer.varint(), footer.varint()) // The metaindex, which is not needed.
        let index = try block(in: file, offset: footer.varint(), size: footer.varint())

        var newest: Version?
        // Each index key is at or after the last key in its block.
        try forEachEntry(in: index) { separator, handle in
            guard separator.count >= 8 else { throw FormatError.corrupt }
            let lastKey = separator.dropLast(8)
            guard !lastKey.lexicographicallyPrecedes(key) else { return true }
            var handle = Reader(handle)
            try forEachEntry(in: block(in: file, offset: handle.varint(), size: handle.varint())) { internalKey, value in
                guard internalKey.count >= 8 else { throw FormatError.corrupt }
                guard internalKey.dropLast(8).elementsEqual(key) else { return true }
                var trailer = Reader(internalKey.suffix(8))
                let tag = try trailer.fixed(8)
                if tag >> 8 >= newest?.sequence ?? 0 {
                    newest = Version(sequence: tag >> 8, value: tag & 0xff == 1 ? Array(value) : nil)
                }
                return true
            }
            return lastKey.elementsEqual(key)
        }
        return newest
    }

    private nonisolated static func block(in file: [UInt8], offset: Int, size: Int) throws -> [UInt8] {
        // One byte after the block gives its compression.
        guard offset <= file.count, size < file.count - offset else { throw FormatError.truncated }
        let contents = file[offset..<(offset + size)]
        switch file[offset + size] {
        case 0: return Array(contents)
        case 1: return try unsnappy(contents)
        default: throw FormatError.unsupportedCompression
        }
    }

    /// Calls `body` with each key and value until it returns false. Keys share prefixes with the one before.
    private nonisolated static func forEachEntry(
        in block: [UInt8], _ body: (ArraySlice<UInt8>, ArraySlice<UInt8>) throws -> Bool
    ) throws {
        guard block.count >= 4 else { throw FormatError.truncated }
        var tail = Reader(block.suffix(4))
        let restartsSize = try 4 + 4 * Int(tail.fixed(4))
        guard restartsSize <= block.count else { throw FormatError.corrupt }
        var reader = Reader(block[..<(block.count - restartsSize)])
        var key: [UInt8] = []
        while !reader.isAtEnd {
            let (shared, unshared, valueSize) = try (reader.varint(), reader.varint(), reader.varint())
            guard shared <= key.count else { throw FormatError.corrupt }
            key.removeSubrange(shared...)
            key += try reader.bytes(unshared)
            guard try body(key[...], reader.bytes(valueSize)) else { return }
        }
    }

    nonisolated static func unsnappy(_ input: ArraySlice<UInt8>) throws -> [UInt8] {
        var reader = Reader(input)
        let size = try reader.varint()
        guard size <= 64 << 20 else { throw FormatError.corrupt }
        var output: [UInt8] = []
        output.reserveCapacity(size)
        while !reader.isAtEnd {
            let tag = try Int(reader.fixed(1))
            var length = tag >> 2 + 1
            let distance: Int
            switch tag & 3 {
            case 0:
                if length > 60 { length = try Int(reader.fixed(length - 60)) + 1 }
                output += try reader.bytes(length)
                continue
            case 1:
                length = (tag >> 2) & 7 + 4
                distance = try (tag >> 5) << 8 | Int(reader.fixed(1))
            case 2: distance = try Int(reader.fixed(2))
            default: distance = try Int(reader.fixed(4))
            }
            guard distance > 0, distance <= output.count, output.count + length <= size else { throw FormatError.corrupt }
            // A copy may overlap what it is writing, so it goes byte by byte.
            for _ in 0..<length { output.append(output[output.count - distance]) }
        }
        guard output.count == size else { throw FormatError.corrupt }
        return output
    }

    // MARK: Logs

    /// The end of a log may be half written, so reading stops quietly at anything incomplete.
    nonisolated static func newestInLog(_ file: [UInt8], key: [UInt8]) -> Version? {
        let blockSize = 32_768
        var newest: Version?
        var record: [UInt8] = []
        var position = 0
        while position + 7 <= file.count {
            let leftInBlock = blockSize - position % blockSize
            if leftInBlock < 7 { position += leftInBlock; continue }
            let length = Int(file[position + 4]) | Int(file[position + 5]) << 8
            let type = file[position + 6]
            let end = position + 7 + length
            guard (1...4).contains(type), end <= file.count else { break }
            // 1 is a whole record; 2, 3 and 4 are the first, middle and last parts of one.
            if type <= 2 { record = [] }
            record += file[(position + 7)..<end]
            position = end
            if type == 1 || type == 4 {
                guard let version = try? newestInBatch(record, key: key) else { continue }
                if version.sequence >= newest?.sequence ?? 0 { newest = version }
            }
        }
        return newest
    }

    private nonisolated static func newestInBatch(_ batch: [UInt8], key: [UInt8]) throws -> Version? {
        var reader = Reader(batch[...])
        let sequence = try reader.fixed(8)
        let count = try reader.fixed(4)
        var newest: Version?
        for index in 0..<count {
            let isValue = try reader.fixed(1) == 1
            let matches = try reader.bytes(reader.varint()).elementsEqual(key)
            let value = isValue ? try reader.bytes(reader.varint()) : nil
            if matches { newest = Version(sequence: sequence &+ index, value: value.map(Array.init)) }
        }
        return newest
    }

    /// Reads little-endian numbers and bytes, throwing instead of running past the end.
    private struct Reader {
        private var rest: ArraySlice<UInt8>
        init(_ bytes: ArraySlice<UInt8>) { rest = bytes }
        var isAtEnd: Bool { rest.isEmpty }

        mutating func bytes(_ count: Int) throws -> ArraySlice<UInt8> {
            guard count >= 0, count <= rest.count else { throw FormatError.truncated }
            defer { rest = rest.dropFirst(count) }
            return rest.prefix(count)
        }

        mutating func fixed(_ size: Int) throws -> UInt64 {
            try bytes(size).reversed().reduce(0) { $0 << 8 | UInt64($1) }
        }

        /// No size or offset here comes near 2^35, so five bytes are enough.
        mutating func varint() throws -> Int {
            var result = 0
            for shift in stride(from: 0, through: 28, by: 7) {
                let byte = try Int(fixed(1))
                result |= (byte & 0x7f) << shift
                if byte < 0x80 { return result }
            }
            throw FormatError.corrupt
        }
    }
}
