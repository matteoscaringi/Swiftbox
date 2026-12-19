import Foundation

/// One beat of rekordbox's beat grid.
struct Beat: Sendable {
    var time: Double
    var number: Int  // 1…4 within the bar
    var bpm: Double
}
