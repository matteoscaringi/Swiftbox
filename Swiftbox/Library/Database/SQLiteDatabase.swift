import Foundation
import SQLite3

/// Minimal read-only SQLite wrapper.
final class SQLiteDatabase {
    private var handle: OpaquePointer?

    /// Opens the database at `path`, read-only.
    init(path: String) throws {
        if sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY, nil) != SQLITE_OK {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            sqlite3_close(handle)  // already failing: the open's error is the one to report
            handle = nil
            throw SQLiteError(message: message)
        }
    }

    deinit { sqlite3_close(handle) }

    /// Whether the database has a table called `name` (a fixed name, never user input).
    func tableExists(_ name: String) -> Bool {
        var found = false
        // A query that fails means the table can't be read either: count it as missing.
        try? forEachRow("SELECT name FROM sqlite_master WHERE type='table' AND name='\(name)'") { _ in
            found = true
        }
        return found
    }

    /// Runs `sql` and calls `body` for every row.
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

    /// The row a query is on.
    struct Row {
        let statement: OpaquePointer

        /// The text in `column`, or `nil` when it's NULL.
        func string(_ column: Int32) -> String? {
            guard let text = sqlite3_column_text(statement, column) else { return nil }
            return String(cString: text)
        }

        /// The text in `column`, empty when it's NULL.
        func text(_ column: Int32) -> String { string(column) ?? "" }

        /// The integer in `column` (0 when it's NULL).
        func int(_ column: Int32) -> Int { Int(sqlite3_column_int64(statement, column)) }

        /// Whether `column` is NULL.
        func isNull(_ column: Int32) -> Bool { sqlite3_column_type(statement, column) == SQLITE_NULL }
    }
}
