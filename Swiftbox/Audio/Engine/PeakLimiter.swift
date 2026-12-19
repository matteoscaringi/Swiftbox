import Foundation

/// A safety limiter for an output: peaks above -0.3 dBFS are turned down at
/// once (so nothing clips) and the gain comes back over about 150 ms. Below
/// the threshold the signal passes untouched.
struct PeakLimiter {
    /// −0.3 dBFS, as a linear level.
    static let threshold: Float = 0.966
    /// The gain in use now (1 = untouched).
    private var gain: Float = 1
    /// How far the gain recovers toward 1 each sample (a 150 ms time constant).
    private let release: Float

    /// A limiter at this sample rate.
    init(sampleRate: Double) {
        release = Float(1 - exp(-1 / (0.15 * sampleRate)))
    }

    /// Limits a stereo buffer in place.
    mutating func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int)
    {
        let threshold = Self.threshold
        var currentGain = gain
        for frame in 0..<frames {
            let peak = max(abs(left[frame]), abs(right[frame]))
            let target: Float = peak > threshold ? threshold / peak : 1
            if target < currentGain {
                currentGain = target  // turn down at once
            } else {
                currentGain += (target - currentGain) * release
            }
            left[frame] *= currentGain
            right[frame] *= currentGain
        }
        gain = currentGain
    }
}
