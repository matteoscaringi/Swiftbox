import Foundation
import SQLite3

struct SQLiteError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Minimal read-only SQLite wrapper.
final class SQLiteDatabase {
    private var handle: OpaquePointer?

    init(path: String) throws {
        if sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY, nil) != SQLITE_OK {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            sqlite3_close(handle)
            handle = nil
            throw SQLiteError(message: message)
        }
    }

    deinit { sqlite3_close(handle) }

    func tableExists(_ name: String) -> Bool {
        var found = false
        try? forEachRow("SELECT name FROM sqlite_master WHERE type='table' AND name='\(name)'") { _ in found = true }
        return found
    }

    func forEachRow(_ sql: String, _ body: (Row) throws -> Void) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw SQLiteError(message: String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW {
            try body(Row(statement: statement))
        }
    }

    struct Row {
        let statement: OpaquePointer

        func string(_ column: Int32) -> String? {
            guard let text = sqlite3_column_text(statement, column) else { return nil }
            return String(cString: text)
        }

        func text(_ column: Int32) -> String { string(column) ?? "" }

        func int(_ column: Int32) -> Int { Int(sqlite3_column_int64(statement, column)) }

        func isNull(_ column: Int32) -> Bool { sqlite3_column_type(statement, column) == SQLITE_NULL }
    }
}
