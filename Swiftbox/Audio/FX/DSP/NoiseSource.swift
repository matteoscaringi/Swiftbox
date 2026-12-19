import Foundation

/// Fast white noise (xorshift32), −1…1.
struct NoiseSource {
    /// The generator's state. Any non-zero seed works; this one is the golden ratio's
    /// 32-bit fraction, a common choice.
    private var state: UInt32 = 0x9E37_79B9

    /// The next noise sample.
    @inline(__always) mutating func next() -> Float {
        state ^= state << 13
        state ^= state >> 17
        state ^= state << 5
        return Float(Int32(bitPattern: state)) / Float(Int32.max)
    }
}
