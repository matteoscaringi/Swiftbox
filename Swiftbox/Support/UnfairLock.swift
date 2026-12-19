import Foundation
import os

/// A lock that is cheap enough for the audio thread: `os_unfair_lock`, kept at a
/// fixed address as Apple's documentation requires (never inside a Swift property).
final class UnfairLock: @unchecked Sendable {
    private let pointer: UnsafeMutablePointer<os_unfair_lock>
    /// A new, unlocked lock.
    init() {
        pointer = .allocate(capacity: 1)
        pointer.initialize(to: os_unfair_lock())
    }
    deinit {
        pointer.deinitialize(count: 1)
        pointer.deallocate()
    }
    /// Waits for the lock and takes it.
    @inline(__always) func lock() { os_unfair_lock_lock(pointer) }
    /// Gives the lock back.
    @inline(__always) func unlock() { os_unfair_lock_unlock(pointer) }
    /// Runs `body` holding the lock.
    @inline(__always) func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
