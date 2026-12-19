/// A stereo buffer of samples: its left and right channels. It only points at
/// the samples; whoever allocates them frees them.
struct StereoBuffer {
    /// The left channel's samples.
    let left: UnsafeMutablePointer<Float>
    /// The right channel's samples.
    let right: UnsafeMutablePointer<Float>

    /// New zeroed channels of `frames` samples each, to free with `deallocate()`.
    static func allocate(frames: Int) -> StereoBuffer {
        let buffer = StereoBuffer(left: .allocate(capacity: frames), right: .allocate(capacity: frames))
        buffer.clear(count: frames)
        return buffer
    }

    /// Frees channels made by `allocate(frames:)`.
    func deallocate() {
        left.deallocate()
        right.deallocate()
    }

    /// Zeroes the first `count` samples of both channels.
    func clear(count: Int) {
        left.update(repeating: 0, count: count)
        right.update(repeating: 0, count: count)
    }
}
