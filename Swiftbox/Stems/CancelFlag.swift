import Foundation

/// Tells a running separation to stop (any thread).
final class CancelFlag: @unchecked Sendable {
    private let lock = UnfairLock()
    private var value = false
    var isCancelled: Bool { lock.withLock { value } }
    /// Asks the separation to stop.
    func cancel() { lock.withLock { value = true } }
}
