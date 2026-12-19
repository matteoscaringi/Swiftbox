/// The voice's per-sample maths (audio thread): reading between samples, and
/// giving each stem part its own gain and FX send.
extension DeckVoice {
    /// Every part separately (drums, bass, vocals and the rest, "other"), each
    /// at its gain, split between the effects and past them by the FX send.
    /// `stemChannels` is StemData's: drums L/R, bass L/R, vocals L/R.
    @inline(__always)
    static func splitParts(
        _ stemChannels: [UnsafeMutablePointer<Float16>],
        at index: Int,
        fraction: Float,
        mix: (left: Float, right: Float),
        gains: StemLevels,
        fxSend: StemLevels,
    ) -> (effects: (Float, Float), dry: (Float, Float)) {
        let drumsLeft = interpolate(stemChannels[0], at: index, fraction: fraction)
        let drumsRight = interpolate(stemChannels[1], at: index, fraction: fraction)
        let bassLeft = interpolate(stemChannels[2], at: index, fraction: fraction)
        let bassRight = interpolate(stemChannels[3], at: index, fraction: fraction)
        let vocalsLeft = interpolate(stemChannels[4], at: index, fraction: fraction)
        let vocalsRight = interpolate(stemChannels[5], at: index, fraction: fraction)
        let otherLeft = mix.left - drumsLeft - bassLeft - vocalsLeft
        let otherRight = mix.right - drumsRight - bassRight - vocalsRight
        // How loud each part is through the effects, and past them.
        let throughEffects = gains * fxSend
        let pastEffects = gains - throughEffects
        let effects = (
            throughEffects.mix(drums: drumsLeft, bass: bassLeft, other: otherLeft, vocals: vocalsLeft),
            throughEffects.mix(drums: drumsRight, bass: bassRight, other: otherRight, vocals: vocalsRight),
        )
        let dry = (
            pastEffects.mix(drums: drumsLeft, bass: bassLeft, other: otherLeft, vocals: vocalsLeft),
            pastEffects.mix(drums: drumsRight, bass: bassRight, other: otherRight, vocals: vocalsRight),
        )
        return (effects, dry)
    }

    /// The parts at their gains, all through the effects. The mix is other +
    /// drums + bass + vocals, so the mix at the "other" gain, plus each stored
    /// stem at its gain's difference from that, gives every part its own gain.
    @inline(__always)
    static func mixParts(
        _ stemChannels: [UnsafeMutablePointer<Float16>],
        at index: Int,
        fraction: Float,
        mix: (left: Float, right: Float),
        gains: StemLevels,
    ) -> (Float, Float) {
        let drumsDifference = gains.drums - gains.other
        let bassDifference = gains.bass - gains.other
        let vocalsDifference = gains.vocals - gains.other
        let left =
            gains.other * mix.left
            + drumsDifference * interpolate(stemChannels[0], at: index, fraction: fraction)
            + bassDifference * interpolate(stemChannels[2], at: index, fraction: fraction)
            + vocalsDifference * interpolate(stemChannels[4], at: index, fraction: fraction)
        let right =
            gains.other * mix.right
            + drumsDifference * interpolate(stemChannels[1], at: index, fraction: fraction)
            + bassDifference * interpolate(stemChannels[3], at: index, fraction: fraction)
            + vocalsDifference * interpolate(stemChannels[5], at: index, fraction: fraction)
        return (left, right)
    }

    /// The sample between `index` and `index + 1`, `fraction` of the way along.
    @inline(__always)
    static func interpolate(
        _ samples: UnsafeMutablePointer<Float>,
        at index: Int,
        fraction: Float,
    ) -> Float {
        samples[index] + (samples[index + 1] - samples[index]) * fraction
    }

    /// The stem sample between `index` and `index + 1`, `fraction` of the way along.
    @inline(__always)
    static func interpolate(
        _ samples: UnsafeMutablePointer<Float16>,
        at index: Int,
        fraction: Float,
    ) -> Float {
        let start = Float(samples[index])
        return start + (Float(samples[index + 1]) - start) * fraction
    }
}
