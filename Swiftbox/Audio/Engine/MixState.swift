import Foundation

/// Values the audio thread reads every buffer. Written from the main thread.
///
/// Swiftbox always mixes the decks itself, as rekordbox does with the FLX10:
/// the master goes to outputs 1-2 and the headphones (what's cued) to 3-4.
final class MixState: @unchecked Sendable {
    var deckGain: [Float] = [1, 1, 1, 1]  // trim × fader × crossfader
    var deckCueGain: [Float] = [1, 1, 1, 1]  // pre-fader (trim only)
    /// Each channel's headphone CUE.
    var deckCue: [Bool] = [false, false, false, false]
    /// The master volume (linear), when the FLX10 isn't setting it.
    var masterGain: Float = 1
    var headphoneMix: Float = 0  // 0 = cue only … 1 = master only
    /// The FLX10 sets the master volume (MASTER LEVEL) and blends the master into
    /// the headphones (HEADPHONES MIX) itself, so the master goes out at full
    /// level and the headphones output carries only what's cued.
    var hardwareMonitor = false
    /// MASTER CUE: the master in the headphones too.
    var masterCue = false
    /// The device's first output channel for the master (0-based; the pair starts here).
    var masterChannel = 0
    /// The device's first output channel for the headphones (0-based).
    var cueChannel = 2
}
