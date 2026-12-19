import Foundation

/// How waveforms are coloured: rekordbox's RGB or 3-Band.
enum WaveformStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case rgb = "RGB"
    case threeBand = "3-Band"
    var id: String { rawValue }
}
