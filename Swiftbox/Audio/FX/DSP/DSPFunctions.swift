import Foundation

// Real-time DSP building blocks for Color FX and Beat FX (this folder).
//
// Everything here runs on the audio thread: buffers are allocated up front,
// nothing allocates, locks or calls into Objective-C while processing.

/// `value` limited to `lower…upper`.
@inline(__always) func clamp<T: Comparable>(_ value: T, _ lower: T, _ upper: T) -> T {
    min(upper, max(lower, value))
}

/// Soft clip that keeps feedback loops bounded.
@inline(__always) func softClip(_ x: Float) -> Float {
    if x > 1.5 { return 1 }
    if x < -1.5 { return -1 }
    return x - x * x * x * (4.0 / 27.0)
}
