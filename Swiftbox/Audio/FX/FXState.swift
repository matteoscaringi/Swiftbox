import Foundation

/// The DDJ-FLX10's six Sound Color FX, in the order of its buttons.
/// The deck's COLOR knob drives the chosen one: centre = off, LOW / HI give
/// the two variations.
enum ColorFXType: Int, CaseIterable, Codable, Identifiable, Sendable {
    case space, dubEcho, crush, pitch, noise, filter

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .space: return "SPACE"
        case .dubEcho: return "D.ECHO"
        case .crush: return "CRUSH"
        case .pitch: return "PITCH"
        case .noise: return "NOISE"
        case .filter: return "FILTER"
        }
    }

    var help: String {
        switch self {
        case .space: return "Reverb. LOW: darker (low-pass) tail. HI: brighter (high-pass) tail."
        case .dubEcho: return "Dub echo, ¾ beat. LOW: darker repeats. HI: thinner repeats. Further = more feedback."
        case .crush: return "Bit and sample-rate reduction. LOW: with low-pass. HI: with high-pass."
        case .pitch: return "Pitch shift. LOW: down to −1 octave. HI: up to +1 octave. PARAM sets the grain size."
        case .noise: return "Filtered white noise. LOW: low-pass. HI: high-pass."
        case .filter: return "LOW: low-pass. HI: high-pass. PARAM sets the resonance."
        }
    }
}

/// The DDJ-FLX10's 14 Beat FX, in the order of its FX select knob.
enum BeatFXType: Int, CaseIterable, Codable, Identifiable, Sendable {
    case lowCutEcho, echo, mtDelay, spiral, reverb, trans, enigmaJet,
         flanger, phaser, stretch, slipRoll, roll, mobiusSaw, mobiusTriangle

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .lowCutEcho: return "LOW CUT ECHO"
        case .echo: return "ECHO"
        case .mtDelay: return "MT DELAY"
        case .spiral: return "SPIRAL"
        case .reverb: return "REVERB"
        case .trans: return "TRANS"
        case .enigmaJet: return "ENIGMA JET"
        case .flanger: return "FLANGER"
        case .phaser: return "PHASER"
        case .stretch: return "STRETCH"
        case .slipRoll: return "SLIP ROLL"
        case .roll: return "ROLL"
        case .mobiusSaw: return "MOBIUS ⩘"
        case .mobiusTriangle: return "MOBIUS ⋀"
        }
    }

    var help: String {
        switch self {
        case .lowCutEcho: return "Echo with the low end cut from the repeats, so the bass stays clean."
        case .echo: return "Repeats that fade out, synced to the beat."
        case .mtDelay: return "Multi-tap delay: four repeats inside the beat length, alternating left and right."
        case .spiral: return "High-feedback echo; changing the beat bends the pitch of the repeats."
        case .reverb: return "Reverb. The beat setting is the size (%)."
        case .trans: return "Cuts the sound in and out on the beat."
        case .enigmaJet: return "Flanger and phaser combined for a jet-engine sweep."
        case .flanger: return "Flanger swept over the beat length."
        case .phaser: return "Phaser swept over the beat length."
        case .stretch: return "Time-stretch: slows the sound down without changing its pitch, with a grainy 90s timestretch sound. DEPTH sets how much."
        case .slipRoll: return "Loops the beat length from the moment it's switched on. Changing the beat re-captures the loop."
        case .roll: return "Loops the beat length from the moment it's switched on. Changing the beat shortens the loop."
        case .mobiusSaw: return "Endlessly rising pitch (Shepard tone) over the beat length."
        case .mobiusTriangle: return "Pitch rises and falls over the beat length."
        }
    }

    /// Effects whose tail keeps ringing after FX is switched off.
    var hasTail: Bool { [.lowCutEcho, .echo, .mtDelay, .spiral, .reverb].contains(self) }

    /// The values the BEAT ◀ ▶ buttons step through.
    var beatChoices: [Double] {
        switch self {
        case .reverb: return [0.2, 0.4, 0.6, 0.8, 1.0]                     // size, shown as %
        case .enigmaJet, .flanger, .phaser: return [0.5, 1, 2, 4, 8, 16, 32, 64]
        case .mobiusSaw, .mobiusTriangle: return [1, 2, 4, 8, 16, 32]
        case .trans: return [1.0 / 16, 1.0 / 8, 0.25, 0.5, 0.75, 1, 2, 4, 8, 16]
        case .stretch: return [1.0 / 16, 1.0 / 8, 0.25, 0.5, 1]           // grain length
        case .slipRoll, .roll: return [1.0 / 16, 1.0 / 8, 0.25, 0.5, 1, 2, 4]
        default: return [1.0 / 16, 1.0 / 8, 0.25, 0.5, 0.75, 1, 2, 4, 8, 16]
        }
    }

    var defaultBeats: Double {
        switch self {
        case .reverb: return 0.6
        case .enigmaJet, .flanger, .phaser: return 16
        case .mobiusSaw, .mobiusTriangle: return 8
        case .trans: return 0.25
        case .stretch: return 1.0 / 8
        case .slipRoll, .roll: return 0.5
        case .mtDelay: return 1
        default: return 0.75
        }
    }

    var levelTitle: String { hasTail ? "LEVEL" : "DEPTH" }

    /// How the beat value is shown.
    func valueText(_ beats: Double) -> String {
        if self == .reverb { return "\(Int((beats * 100).rounded()))%" }
        switch beats {
        case 1.0 / 16: return "1/16"
        case 1.0 / 8: return "1/8"
        case 0.25: return "1/4"
        case 0.5: return "1/2"
        case 0.75: return "3/4"
        default: return beats == beats.rounded() ? String(Int(beats)) : String(format: "%.2f", beats)
        }
    }
}

enum BeatFXTarget: Int, CaseIterable, Codable, Identifiable, Sendable {
    case deck1, deck2, deck3, deck4, master
    var id: Int { rawValue }
    var title: String { self == .master ? "M" : "\(rawValue + 1)" }
}

/// Per-deck Color FX values the audio thread reads.
struct ColorFXParams: Sendable {
    var type: ColorFXType = .filter
    var amount: Float = 0          // −1 … 1, 0 = off
    var parameter: Float = 0.5     // 0 … 1
    var bpm: Float = 120
    var enabled = true
}

/// Beat FX values the audio thread reads.
struct BeatFXParams: Sendable {
    var type: BeatFXType = .echo
    var beats: Double = 0.75
    var level: Float = 0.5         // LEVEL/DEPTH 0 … 1
    var on = false
    var bpm: Double = 120
    var target: BeatFXTarget = .master
    /// Bumped to re-align the effect's LFO/gate to the beat: `phase` is the
    /// master deck's beat position at that moment.
    var phaseGeneration = 0
    var phase: Double = 0
    var enabled = true
}

/// Shared between the main thread (writes) and the audio thread (reads a copy each buffer).
final class FXState: @unchecked Sendable {
    private let lock = UnfairLock()
    private var colorFX = [ColorFXParams](repeating: ColorFXParams(), count: 4)
    private var beatFX = BeatFXParams()

    func setColorFX(_ deck: Int, _ update: (inout ColorFXParams) -> Void) {
        lock.withLock { update(&colorFX[deck]) }
    }

    func setBeatFX(_ update: (inout BeatFXParams) -> Void) {
        lock.withLock { update(&beatFX) }
    }

    /// Audio thread: copies the current values (short critical section, no allocation).
    @inline(__always) func snapshot(colorFX out: UnsafeMutablePointer<ColorFXParams>, beatFX: inout BeatFXParams) {
        lock.lock()
        for i in 0..<4 { out[i] = colorFX[i] }
        beatFX = self.beatFX
        lock.unlock()
    }
}
