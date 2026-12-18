import SwiftUI

struct Track: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var artist: String
    var album: String
    var genre: String
    var bpm: Double
    var duration: Double
    var key: String
    var rating: Int
    var colorID: Int
    var comment: String
    var filePath: String
    var analysisPath: String?
    var artworkPath: String?
    var dateAdded: String
    var bitrate: Int
    var playCount: Int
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

enum CueKind: Hashable, Sendable {
    case memory
    case hot(Int)
}

struct CuePoint: Hashable, Sendable {
    var kind: CueKind
    var time: Double
    var loopEnd: Double?
    var colorIndex: Int?
    var comment: String
}

enum PlaylistKind: Hashable, Sendable {
    case folder, playlist, smart
}

struct PlaylistNode: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var kind: PlaylistKind
    var seq: Int
    var parentID: String
    var children: [PlaylistNode]?
    var trackIDs: [String] = []
    var smartList: SmartList?

    var systemImage: String {
        switch kind {
        case .folder: return "folder"
        case .playlist: return "music.note.list"
        case .smart: return "gearshape"
        }
    }
}

enum RekordboxPalette {
    /// rekordbox track colours (djmdColor IDs 1…8).
    static func trackColor(_ id: Int) -> Color? {
        switch id {
        case 1: return Color(red: 0.97, green: 0.45, blue: 0.80) // Pink
        case 2: return Color(red: 0.95, green: 0.20, blue: 0.24) // Red
        case 3: return Color(red: 1.00, green: 0.55, blue: 0.10) // Orange
        case 4: return Color(red: 0.98, green: 0.86, blue: 0.15) // Yellow
        case 5: return Color(red: 0.25, green: 0.85, blue: 0.35) // Green
        case 6: return Color(red: 0.20, green: 0.85, blue: 0.90) // Aqua
        case 7: return Color(red: 0.20, green: 0.45, blue: 1.00) // Blue
        case 8: return Color(red: 0.62, green: 0.35, blue: 0.95) // Purple
        default: return nil
        }
    }

    /// Default hot cue colours for pads A…H.
    static let hotCueDefaults: [Color] = [
        Color(red: 0.16, green: 0.88, blue: 0.40),
        Color(red: 0.16, green: 0.88, blue: 0.40),
        Color(red: 0.16, green: 0.88, blue: 0.40),
        Color(red: 0.16, green: 0.88, blue: 0.40),
        Color(red: 0.16, green: 0.88, blue: 0.40),
        Color(red: 0.16, green: 0.88, blue: 0.40),
        Color(red: 0.16, green: 0.88, blue: 0.40),
        Color(red: 0.16, green: 0.88, blue: 0.40),
    ]

    /// A subset of rekordbox's hot cue colour table, indexed by `ColorTableIndex`.
    static let hotCueTable: [Color] = [
        Color(red: 0.16, green: 0.88, blue: 0.40), Color(red: 0.95, green: 0.20, blue: 0.24),
        Color(red: 1.00, green: 0.55, blue: 0.10), Color(red: 0.98, green: 0.86, blue: 0.15),
        Color(red: 0.20, green: 0.45, blue: 1.00), Color(red: 0.20, green: 0.85, blue: 0.90),
        Color(red: 0.62, green: 0.35, blue: 0.95), Color(red: 0.97, green: 0.45, blue: 0.80),
    ]

    static func hotCueColor(slot: Int, colorIndex: Int?) -> Color {
        if let index = colorIndex, index > 0 { return hotCueTable[index % hotCueTable.count] }
        return hotCueDefaults[slot % hotCueDefaults.count]
    }

    static func deckAccent(_ deck: Int) -> Color {
        switch deck {
        case 0: return Color(red: 0.25, green: 0.62, blue: 1.00)
        case 1: return Color(red: 1.00, green: 0.55, blue: 0.20)
        case 2: return Color(red: 0.30, green: 0.88, blue: 0.55)
        default: return Color(red: 0.93, green: 0.40, blue: 0.85)
        }
    }
}

enum TimeFormat {
    static func minutesSeconds(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func precise(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "00:00.0" }
        let value = max(0, seconds)
        let m = Int(value) / 60
        let s = Int(value) % 60
        let tenths = Int((value - floor(value)) * 10)
        return String(format: "%02d:%02d.%d", m, s, tenths)
    }
}
