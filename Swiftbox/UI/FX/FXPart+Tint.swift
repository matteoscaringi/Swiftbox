import AppKit
import SwiftUI

/// The colour each FX Part Select button is shown in.
extension FXPart {
    /// The FLX10's ring colours: VOCAL green, DRUMS blue, INST red.
    var tint: Color {
        switch self {
        case .vocal: return Color(red: 0.35, green: 0.95, blue: 0.6)
        case .drums: return Color(red: 0.3, green: 0.7, blue: 1.0)
        case .inst: return Color(red: 1.0, green: 0.4, blue: 0.35)
        }
    }
}
