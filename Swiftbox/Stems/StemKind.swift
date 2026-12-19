import Foundation

/// The four stems, in the order HT-Demucs outputs them.
enum StemKind: Int, CaseIterable, Identifiable, Sendable {
    // Order of HT-Demucs' outputs.
    case drums = 0
    case bass, other, vocals

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .drums: return "DRUMS"
        case .bass: return "BASS"
        case .other: return "INST"
        case .vocals: return "VOCAL"
        }
    }
}
