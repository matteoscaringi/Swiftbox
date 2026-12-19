import Foundation

/// Why stems couldn't be separated.
struct StemSeparationError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
