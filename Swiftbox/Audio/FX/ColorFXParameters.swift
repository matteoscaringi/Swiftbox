import Foundation

/// Per-deck Color FX values the audio thread reads.
struct ColorFXParameters: Sendable {
    var type: ColorFXType = .filter
    var amount: Float = 0  // −1 … 1, 0 = off
    var parameter: Float = 0.5  // 0 … 1
    /// The deck's BPM, for the tempo-synced effects (D.ECHO).
    var bpm: Float = 120
    /// Off while no Sound Color FX button is lit: the COLOR knob does nothing.
    var enabled = true
}
