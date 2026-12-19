import Foundation

/// A call to a C framework (Core Audio, CoreMIDI, IOKit) that returned an
/// error status, with what it was doing.
struct SystemStatusError: LocalizedError {
    /// What the failed call was for, as the user would put it ("Opening the MIDI input").
    let operation: String
    /// The status the call returned (an `OSStatus` or `IOReturn`).
    let status: Int32

    var errorDescription: String? { "\(operation) failed (error \(status))." }

    /// Throws when `status` isn't 0 (`noErr`, `kIOReturnSuccess`).
    static func check(_ status: Int32, _ operation: String) throws {
        if status != 0 { throw SystemStatusError(operation: operation, status: status) }
    }
}
