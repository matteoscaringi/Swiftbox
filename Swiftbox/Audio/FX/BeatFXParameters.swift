import Foundation

/// Beat FX values the audio thread reads.
struct BeatFXParameters: Sendable {
    var type: BeatFXType = .echo
    /// The effect's length in beats.
    var beats: Double = 0.75
    var level: Float = 0.5  // LEVEL/DEPTH 0 … 1
    /// FX ON.
    var on = false
    /// The tempo the effect follows.
    var bpm: Double = 120
    /// The channel the effect is on.
    var target: BeatFXTarget = .master
    /// Bumped to re-align the effect's LFO/gate to the beat: `phase` is the
    /// master deck's beat position at that moment.
    var phaseGeneration = 0
    var phase: Double = 0
}
