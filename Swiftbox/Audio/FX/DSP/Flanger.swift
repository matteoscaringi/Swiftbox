import Foundation

/// A stereo flanger: a 0.4–4.9 ms delay swept by an LFO, the right channel a
/// quarter turn behind the left for width. Used by FLANGER and ENIGMA JET.
final class Flanger {
    private let delay: DelayLine
    private let sampleRate: Float

    /// A flanger at this sample rate.
    init(sampleRate: Double) {
        delay = DelayLine(maximumSeconds: 0.05, sampleRate: sampleRate)
        self.sampleRate = Float(sampleRate)
    }

    /// Silences the flanger.
    func clear() {
        delay.clear()
    }

    /// One stereo sample through the flanger; `phase` is the LFO's position in
    /// turns. Returns the flanged (wet) signal.
    @inline(__always)
    func tick(_ inputLeft: Float, _ inputRight: Float, phase: Double, feedback: Float) -> (Float, Float) {
        let sweepLeft = Float(sin(2 * .pi * phase))
        let sweepRight = Float(sin(2 * .pi * (phase + 0.25)))
        let delayLeft = (0.0004 + 0.0045 * (0.5 + 0.5 * sweepLeft)) * sampleRate
        let delayRight = (0.0004 + 0.0045 * (0.5 + 0.5 * sweepRight)) * sampleRate
        let (flangedLeft, _) = delay.read(delayLeft)
        let (_, flangedRight) = delay.read(delayRight)
        delay.push(
            softClip(inputLeft + flangedLeft * feedback),
            softClip(inputRight + flangedRight * feedback),
        )
        return ((inputLeft + flangedLeft) * 0.55, (inputRight + flangedRight) * 0.55)
    }
}
