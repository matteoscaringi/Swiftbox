import Foundation

/// The deck's channel on the mixer: TRIM, EQ, fader and Color FX, pushed to
/// the audio engine.
extension Deck {
    /// Trim knob → linear gain: −24 dB at the bottom (silent in the last 1 %),
    /// 0 dB at the centre, +9 dB at the top.
    var trimGain: Float {
        if trim < 0.01 { return 0 }
        let decibels = trim < 0.5 ? -24 * (1 - trim / 0.5) : 9 * (trim - 0.5) / 0.5
        return Float(pow(10, decibels / 20))
    }

    /// EQ knob → gain in dB: −26 dB at the bottom (a full cut in the last 2 %),
    /// flat at the centre, +6 dB at the top.
    private func eqDecibels(_ value: Double) -> Float {
        if value < 0.02 { return -96 }  // kill
        if value < 0.5 { return Float(-26 * (1 - value / 0.5)) }
        return Float(6 * (value - 0.5) / 0.5)
    }

    /// Sends the EQ to the deck's audio chain and the Color FX to its processor.
    func applyMixer() {
        guard let chain else { return }
        chain.setEQ(low: eqDecibels(eqLow), mid: eqDecibels(eqMid), high: eqDecibels(eqHigh))
        pushColorFX()
    }

    /// CFX knob (0…1, centre 0.5) → −1…1 with a small centre dead zone, so a
    /// hardware knob resting a hair off-centre leaves the sound untouched.
    var colorFXAmount: Float {
        let knob = Float((filter - 0.5) * 2)
        let deadZone: Float = 0.03
        guard abs(knob) > deadZone else { return 0 }
        return (knob - (knob > 0 ? deadZone : -deadZone)) / (1 - deadZone)
    }

    /// Sends the COLOR knob's amount and whether Color FX is on to the audio engine.
    func pushColorFX() {
        let amount = colorFXAmount
        let active = colorFXSwitchedOn
        fxState?.setColorFX(id) {
            $0.amount = amount
            $0.enabled = active
        }
    }
}
