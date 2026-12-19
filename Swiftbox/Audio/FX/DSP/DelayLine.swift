import Foundation

/// Stereo delay line with fractional (linearly interpolated) reads.
final class DelayLine {
    /// The line's length in samples (a power of two, so indexes wrap with a mask).
    let capacity: Int
    private let indexMask: Int
    private let left: UnsafeMutablePointer<Float>
    private let right: UnsafeMutablePointer<Float>
    private var writeIndex = 0

    /// A delay line that can delay by up to `maximumSeconds`.
    init(maximumSeconds: Double, sampleRate: Double) {
        var size = 1
        while size < Int(maximumSeconds * sampleRate) + 4 { size <<= 1 }
        capacity = size
        indexMask = size - 1
        left = .allocate(capacity: size)
        right = .allocate(capacity: size)
        left.initialize(repeating: 0, count: size)
        right.initialize(repeating: 0, count: size)
    }

    deinit {
        left.deallocate()
        right.deallocate()
    }

    /// The longest delay that can be read, in samples (room left for interpolation).
    var maximumDelay: Float { Float(capacity - 4) }

    /// Silences everything in the line.
    func clear() {
        left.update(repeating: 0, count: capacity)
        right.update(repeating: 0, count: capacity)
    }

    /// The stereo sample `delay` samples ago (fractional delays interpolated).
    @inline(__always)
    func read(_ delay: Float) -> (Float, Float) {
        let limitedDelay = clamp(delay, 1, maximumDelay)
        let wholeSamples = Int(limitedDelay)
        let fraction = limitedDelay - Float(wholeSamples)
        let newer = (writeIndex - wholeSamples) & indexMask
        let older = (newer - 1) & indexMask
        return (
            left[newer] + (left[older] - left[newer]) * fraction,
            right[newer] + (right[older] - right[newer]) * fraction,
        )
    }

    /// Writes one frame and advances. Call after reading for this frame.
    @inline(__always)
    func push(_ leftSample: Float, _ rightSample: Float) {
        writeIndex = (writeIndex + 1) & indexMask
        left[writeIndex] = leftSample
        right[writeIndex] = rightSample
    }
}
