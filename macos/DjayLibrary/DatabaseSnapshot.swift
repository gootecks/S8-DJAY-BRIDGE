import Foundation
import SQLite3

struct CollectionRow {
    let rowid: Int64
    let key: String
    let value: DjayValue
}

final class DatabaseSnapshot {
    private let directory: URL
    private var handle: OpaquePointer?

    init(copying source: URL) throws {
        let manager = FileManager.default
        guard manager.fileExists(atPath: source.path) else {
            throw DjayDecodeError.database("not found: \(source.path)")
        }
        directory = manager.temporaryDirectory
            .appendingPathComponent("djay-snap-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = source.lastPathComponent
        do {
            for suffix in ["", "-wal", "-shm"] {
                let side = source.deletingLastPathComponent().appendingPathComponent(name + suffix)
                if manager.fileExists(atPath: side.path) {
                    try manager.copyItem(at: side, to: directory.appendingPathComponent(name + suffix))
                }
            }
        } catch {
            try? manager.removeItem(at: directory)
            throw error
        }
        let copy = directory.appendingPathComponent(name)
        guard sqlite3_open_v2(copy.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            let reason = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            sqlite3_close(handle)
            try? manager.removeItem(at: directory)
            throw DjayDecodeError.database(reason)
        }
    }

    deinit {
        sqlite3_close(handle)
        try? FileManager.default.removeItem(at: directory)
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw DjayDecodeError.database(String(cString: sqlite3_errmsg(handle)))
        }
        return statement
    }

    func collection(_ name: String) throws -> [CollectionRow] {
        var rows: [CollectionRow] = []
        try forEachRow(in: name) { rows.append($0) }
        return rows
    }

    func forEachRow(in name: String, _ visit: (CollectionRow) throws -> Void) throws {
        let statement = try prepare("SELECT rowid, key, data FROM database2 WHERE collection = ? ORDER BY rowid")
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_bind_text(statement, 1, name, -1, transient) == SQLITE_OK else {
            throw DjayDecodeError.database(String(cString: sqlite3_errmsg(handle)))
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return
            case SQLITE_ROW:
                guard let key = sqlite3_column_text(statement, 1), let value = Self.value(from: statement, at: 2)
                else { continue }
                try visit(CollectionRow(
                    rowid: sqlite3_column_int64(statement, 0), key: String(cString: key), value: value
                ))
            default: throw DjayDecodeError.database(String(cString: sqlite3_errmsg(handle)))
            }
        }
    }

    func values(in name: String, matchingKeys keys: some Sequence<String>) throws -> [String: DjayValue] {
        let statement = try prepare(
            "SELECT data FROM database2 WHERE collection = ? AND key = ? COLLATE BINARY ORDER BY rowid"
        )
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_bind_text(statement, 1, name, -1, transient) == SQLITE_OK else {
            throw DjayDecodeError.database(String(cString: sqlite3_errmsg(handle)))
        }

        var values: [String: DjayValue] = [:]
        for key in keys {
            sqlite3_reset(statement)
            guard sqlite3_bind_text(statement, 2, key, -1, transient) == SQLITE_OK else {
                throw DjayDecodeError.database(String(cString: sqlite3_errmsg(handle)))
            }
            var status = sqlite3_step(statement)
            while status == SQLITE_ROW {
                if let value = Self.value(from: statement, at: 0) {
                    values[key] = value
                    break
                }
                status = sqlite3_step(statement)
            }
            guard status == SQLITE_ROW || status == SQLITE_DONE else {
                throw DjayDecodeError.database(String(cString: sqlite3_errmsg(handle)))
            }
        }
        return values
    }

    private static func value(from statement: OpaquePointer, at column: Int32) -> DjayValue? {
        guard let bytes = sqlite3_column_blob(statement, column) else { return nil }
        let blob = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
        guard let value = try? DjayBlob.decode(blob), value.fields != nil else { return nil }
        return value
    }
}
