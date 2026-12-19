import Foundation

/// Everything read from the library at once: tracks, playlists and cues.
struct LibrarySnapshot: Sendable {
    var tracks: [Track]
    /// The playlist tree's top level.
    var playlists: [PlaylistNode]
    /// Every track's cues, by track ID.
    var cues: [String: [CuePoint]]
}
