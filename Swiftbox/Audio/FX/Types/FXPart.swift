import Foundation

/// The FLX10's FX PART SELECT: which parts of a stem-separated track the
/// Color FX and Beat FX apply to. Order = the controller's buttons.
enum FXPart: Int, CaseIterable, Identifiable, Sendable {
    case vocal, drums, inst

    var id: Int { rawValue }

    /// The button's label.
    var title: String {
        switch self {
        case .vocal: return "VOCAL"
        case .drums: return "DRUMS"
        case .inst: return "INST"
        }
    }
}
