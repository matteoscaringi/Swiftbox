import Foundation

/// Beat lengths as text.
extension Double {
    /// A beat length as the FLX10 shows it: ¼, ½, 1, 2…
    var beatText: String {
        switch abs(self) {
        case 0.25: return "¼"
        case 0.5: return "½"
        default: return String(Int(abs(self)) * (self < 0 ? -1 : 1))
        }
    }
}
