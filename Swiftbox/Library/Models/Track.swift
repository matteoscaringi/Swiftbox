import SwiftUI

/// A track in the rekordbox library (`djmdContent`), with what Swiftbox shows of it.
struct Track: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var artist: String
    var album: String
    var genre: String
    var bpm: Double
    var duration: Double
    /// The key as rekordbox shows it (Camelot, Open Key or classic, as set there).
    var key: String
    /// Stars, 0…5.
    var rating: Int
    /// rekordbox's track colour (1…8; 0 for none).
    var colorID: Int
    var comment: String
    /// The audio file's path; not a path (no leading "/") for streaming tracks.
    var filePath: String
    /// rekordbox's analysis file (`ANLZ0000.DAT`), with `.EXT` and `.2EX` beside it.
    var analysisPath: String?
    /// The artwork rekordbox extracted, if any.
    var artworkPath: String?
    /// When the track was added to rekordbox, as rekordbox stores it ("2024-05-01").
    var dateAdded: String
    var bitrate: Int
    var playCount: Int
    /// The track's My Tags (for intelligent playlists).
    var myTagIDs: Set<String> = []

    /// Streaming tracks (Spotify, Beatport, …) have no local file Swiftbox can play.
    var isStreaming: Bool { !filePath.hasPrefix("/") }
    var fileURL: URL? { isStreaming ? nil : URL(fileURLWithPath: filePath) }

    var displayTitle: String {
        if !title.isEmpty { return title }
        return fileURL?.deletingPathExtension().lastPathComponent ?? filePath
    }

    var trackColor: Color? { RekordboxPalette.trackColor(colorID) }
    var durationText: String { TimeFormat.minutesSeconds(duration) }
}
