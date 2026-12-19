import Foundation

/// The DDJ-FLX10's six Sound Color FX, in the order of its buttons.
/// The deck's COLOR knob drives the chosen one: centre = off, LOW / HI give
/// the two variations.
enum ColorFXType: Int, CaseIterable, Codable, Identifiable, Sendable {
    case space, dubEcho, crush, pitch, noise, filter

    var id: Int { rawValue }

    /// The name on the FLX10's button.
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

    /// What the effect does, for the button's tooltip.
    var help: String {
        switch self {
        case .space: return "Reverb. LOW: darker (low-pass) tail. HI: brighter (high-pass) tail."
        case .dubEcho:
            return "Dub echo, ¾ beat. LOW: darker repeats. HI: thinner repeats. Further = more feedback."
        case .crush: return "Bit and sample-rate reduction. LOW: with low-pass. HI: with high-pass."
        case .pitch:
            return "Pitch shift. LOW: down to −1 octave. HI: up to +1 octave. PARAM sets the grain size."
        case .noise: return "Filtered white noise. LOW: low-pass. HI: high-pass."
        case .filter: return "LOW: low-pass. HI: high-pass. PARAM sets the resonance."
        }
    }
}
