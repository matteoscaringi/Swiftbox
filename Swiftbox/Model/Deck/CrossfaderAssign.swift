import Foundation

/// Which side of the crossfader a deck is on (CROSSFADER ASSIGN on the FLX10).
enum CrossfaderAssign: String, CaseIterable, Codable, Identifiable {
    case sideA = "A"
    case thru = "THRU"
    case sideB = "B"
    var id: String { rawValue }
}
