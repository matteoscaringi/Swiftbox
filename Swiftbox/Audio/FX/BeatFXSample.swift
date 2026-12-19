/// One stereo sample on its way through a Beat FX, with what every effect
/// needs to know about it.
struct BeatFXSample {
    /// The dry left sample.
    let left: Float
    /// The dry right sample.
    let right: Float
    /// ON/OFF, ramped (0 off … 1 on).
    let onRamp: Float
    /// LEVEL/DEPTH (0…1).
    let depth: Float
    /// The effect's length in samples.
    let length: Float
    /// The effect's length in beats.
    let beats: Double

    /// The dry signal blended toward the wet one by `amount` (0 dry … 1 wet).
    func blend(_ wetLeft: Float, _ wetRight: Float, amount: Float) -> (Float, Float) {
        (left + (wetLeft - left) * amount, right + (wetRight - right) * amount)
    }
}
