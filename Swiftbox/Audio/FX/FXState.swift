import Foundation

/// rekordbox's six Color FX. The deck's CFX knob drives the chosen one:
/// centre = off, turning left and right give the two variations.
enum ColorFXType: Int, CaseIterable, Codable, Identifiable, Sendable {
    case space, dubEcho, sweep, noise, crush, filter

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .space: return "SPACE"
        case .dubEcho: return "DUB ECHO"
        case .sweep: return "SWEEP"
        case .noise: return "NOISE"
        case .crush: return "CRUSH"
        case .filter: return "FILTER"
        }
    }

    var help: String {
        switch self {
        case .space: return "Reverb. Left: darker (low-pass) tail. Right: brighter (high-pass) tail."
        case .dubEcho: return "Tape-style echo, ¾ beat. Left: darker repeats. Right: thinner repeats. Further = more feedback."
        case .sweep: return "Left: gate that tightens the sound. Right: band-pass sweep."
        case .noise: return "Filtered white noise. Left: low-pass. Right: high-pass."
        case .crush: return "Bit and sample-rate reduction. Left: with low-pass. Right: with high-pass."
        case .filter: return "Left: low-pass. Right: high-pass. PARAM sets the resonance."
        }
    }
}

/// Beat-synced effects of the Beat FX unit.
enum BeatFXType: Int, CaseIterable, Codable, Identifiable, Sendable {
    case delay, echo, pingPong, spiral, reverb, flanger, phaser, filter, trans, roll

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .delay: return "DELAY"
        case .echo: return "ECHO"
        case .pingPong: return "PING PONG"
        case .spiral: return "SPIRAL"
        case .reverb: return "REVERB"
        case .flanger: return "FLANGER"
        case .phaser: return "PHASER"
        case .filter: return "FILTER"
        case .trans: return "TRANS"
        case .roll: return "ROLL"
        }
    }

    /// Effects whose tail keeps ringing after FX is switched off.
    var hasTail: Bool { [.delay, .echo, .pingPong, .spiral, .reverb].contains(self) }

    /// The beat lengths the ◀ ▶ buttons step through.
    var beatChoices: [Double] {
        switch self {
        case .reverb: return [0.25, 0.5, 0.75, 1, 2, 4]           // room size, not time
        case .flanger, .phaser, .filter: return [0.5, 1, 2, 4, 8, 16, 32]
        case .trans, .roll: return [1.0 / 16, 1.0 / 8, 0.25, 0.5, 1, 2]
        default: return [1.0 / 16, 1.0 / 8, 0.25, 0.5, 0.75, 1, 2, 4, 8, 16]
        }
    }

    var defaultBeats: Double {
        switch self {
        case .reverb: return 1
        case .flanger, .phaser, .filter: return 16
        case .trans: return 0.25
        case .roll: return 0.5
        default: return 0.75
        }
    }

    var levelTitle: String { hasTail ? "LEVEL" : "DEPTH" }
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
