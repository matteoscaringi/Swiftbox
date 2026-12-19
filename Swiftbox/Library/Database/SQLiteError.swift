import Foundation
import SQLite3

/// An SQLite call that failed, with SQLite's message.
struct SQLiteError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
