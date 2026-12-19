import Foundation

/// Delay-line pitch shifter: two read taps sweep through a short window at the
/// rate that gives the wanted pitch, crossfaded with sine windows (constant
/// power). Cheap and click-free; the classic "DJ mixer" pitch sound.
final class PitchShifter {
    private let line: DelayLine
    /// Where the first tap is in its sweep (0…1); the second is half a sweep on.
    private var phase: Float = 0
    /// The taps' sweep window, in samples.
    var window: Float

    /// A pitch shifter whose taps sweep through `windowSeconds` (60 ms by default).
    init(sampleRate: Double, windowSeconds: Double = 0.06) {
        line = DelayLine(maximumSeconds: 0.25, sampleRate: sampleRate)
        window = Float(windowSeconds * sampleRate)
    }

    /// Silences the shifter.
    func clear() {
        line.clear()
        phase = 0
    }

    /// Shifts one stereo sample; `ratio` = 2^(semitones/12). Returns the shifted (wet) signal.
    @inline(__always)
    func tick(_ inputLeft: Float, _ inputRight: Float, ratio: Float) -> (Float, Float) {
        phase += (1 - ratio) / window
        phase -= floorf(phase)
        var otherPhase = phase + 0.5
        if otherPhase >= 1 { otherPhase -= 1 }
        // Two samples' margin keeps the taps clear of the write position.
        let (tapALeft, tapARight) = line.read(2 + phase * window)
        let (tapBLeft, tapBRight) = line.read(2 + otherPhase * window)
        let gainA = sinf(.pi * phase)
        let gainB = sinf(.pi * otherPhase)
        line.push(inputLeft, inputRight)
        return (tapALeft * gainA + tapBLeft * gainB, tapARight * gainA + tapBRight * gainB)
    }
}
