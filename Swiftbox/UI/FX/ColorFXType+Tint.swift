import SwiftUI

/// The colour each Color FX is shown in.
extension ColorFXType {
    /// The effect's colour when it is on.
    var tint: Color {
        switch self {
        case .space: return Color(red: 0.45, green: 0.62, blue: 1.0)
        case .dubEcho: return Color(red: 0.62, green: 0.48, blue: 1.0)
        case .pitch: return Color(red: 0.3, green: 0.85, blue: 0.85)
        case .noise: return Color(red: 0.95, green: 0.85, blue: 0.4)
        case .crush: return Color(red: 1.0, green: 0.5, blue: 0.35)
        case .filter: return Color(red: 0.4, green: 0.9, blue: 0.5)
        }
    }
}
