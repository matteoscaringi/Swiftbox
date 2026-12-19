import Foundation

/// Color FX and Beat FX: what the UI and the controller call.
extension FXPart {
    /// The stems this part covers (INST is everything but drums and vocals).
    var stems: [StemKind] {
        switch self {
        case .vocal: return [.vocals]
        case .drums: return [.drums]
        case .inst: return [.bass, .other]
        }
    }
}
