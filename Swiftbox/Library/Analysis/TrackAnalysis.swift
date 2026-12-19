import Foundation

/// What rekordbox's analysis files hold for a track: its beat grid and waveform.
struct TrackAnalysis: Sendable {
    var beats: [Beat] = []
    var waveform: WaveformData?
}
