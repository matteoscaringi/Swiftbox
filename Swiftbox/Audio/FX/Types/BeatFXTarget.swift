import Foundation

/// The channel Beat FX is on (CH SELECT): a deck or the master.
enum BeatFXTarget: Int, CaseIterable, Codable, Identifiable, Sendable {
    case deck1, deck2, deck3, deck4, master
    var id: Int { rawValue }
    /// "1"…"4", or "M" for the master.
    var title: String { self == .master ? "M" : "\(rawValue + 1)" }
}
