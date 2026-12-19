import SwiftUI

/// The colour each stem is drawn in.
extension StemKind {
    /// The stem's colour on its pad.
    var color: Color {
        switch self {
        case .vocals: return Color(red: 1.0, green: 0.78, blue: 0.22)
        case .other: return Color(red: 0.36, green: 0.86, blue: 0.52)
        case .bass: return Color(red: 1.0, green: 0.38, blue: 0.36)
        case .drums: return Color(red: 0.36, green: 0.62, blue: 1.0)
        }
    }
}
