import Foundation

/// Peak meters as on a DJ mixer: they jump up at once and fall back at a steady
/// rate, 20 dB in 1.7 s as a peak programme meter (IEC 60268-10), so the level
/// holds steady between beats instead of bouncing.
enum MeterBallistics {
    /// The quietest level a meter shows, in dBFS.
    static let floor: Float = -60
    /// dB per second the meter falls.
    static let fallRate: Float = 20 / 1.7

    /// The meter's next reading in dB: up at once to a louder `peak` (linear),
    /// otherwise down at `fallRate`, never below `floor`.
    static func next(current: Float, peak: Float, seconds: Float) -> Float {
        let decibels = peak > 0 ? max(floor, 20 * log10(peak)) : floor
        return decibels >= current ? decibels : max(decibels, current - fallRate * seconds, floor)
    }
}
