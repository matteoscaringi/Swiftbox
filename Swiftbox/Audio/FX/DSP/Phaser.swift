import Foundation

/// A stereo phaser: up to six first-order all-pass stages swept from 300 Hz to
/// 6 kHz (300 × 20) by an LFO, with feedback. Used by PHASER and ENIGMA JET.
final class Phaser {
    /// The most stages a phaser can run.
    static let maximumStages = 6
    private let sampleRate: Float
    private let statesLeft = UnsafeMutablePointer<Float>.allocate(capacity: maximumStages)
    private let statesRight = UnsafeMutablePointer<Float>.allocate(capacity: maximumStages)
    private var feedbackLeft: Float = 0
    private var feedbackRight: Float = 0

    /// A phaser at this sample rate.
    init(sampleRate: Double) {
        self.sampleRate = Float(sampleRate)
        statesLeft.initialize(repeating: 0, count: Self.maximumStages)
        statesRight.initialize(repeating: 0, count: Self.maximumStages)
    }

    deinit {
        statesLeft.deallocate()
        statesRight.deallocate()
    }

    /// Silences the phaser.
    func clear() {
        for stage in 0..<Self.maximumStages {
            statesLeft[stage] = 0
            statesRight[stage] = 0
        }
        feedbackLeft = 0
        feedbackRight = 0
    }

    /// One stereo sample through `stages` all-pass stages; `phase` is the LFO's
    /// position in turns. Returns the phased (wet) signal.
    @inline(__always)
    func tick(_ inputLeft: Float, _ inputRight: Float, phase: Double, stages: Int) -> (Float, Float) {
        let sweep = Float(sin(2 * .pi * phase))
        let frequency = 300 * powf(20, 0.5 + 0.5 * sweep)
        // First-order all-pass coefficient for that frequency (bilinear transform).
        let warped = tanf(Float.pi * min(frequency, sampleRate * 0.45) / sampleRate)
        let coefficient = (warped - 1) / (warped + 1)
        var signalLeft = inputLeft + feedbackLeft * 0.55
        var signalRight = inputRight + feedbackRight * 0.55
        for stage in 0..<min(stages, Self.maximumStages) {
            let passedLeft = coefficient * signalLeft + statesLeft[stage]
            statesLeft[stage] = signalLeft - coefficient * passedLeft
            signalLeft = passedLeft
            let passedRight = coefficient * signalRight + statesRight[stage]
            statesRight[stage] = signalRight - coefficient * passedRight
            signalRight = passedRight
        }
        feedbackLeft = softClip(signalLeft)
        feedbackRight = softClip(signalRight)
        return ((inputLeft + signalLeft) * 0.55, (inputRight + signalRight) * 0.55)
    }
}
