import Foundation
import Observation

struct LibrarySnapshot: Sendable {
    var tracks: [Track]
    var playlists: [PlaylistNode]
    var cues: [String: [CuePoint]]
}

/// Reads rekordbox's own library (`master.db` + `share/PIONEER`) directly.
enum LibraryLoader {
    static var defaultRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Pioneer/rekordbox")
    }

    static func load(root: URL, passphrase: String) throws -> LibrarySnapshot {
        let source = root.appendingPathComponent("master.db")
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw SQLiteError(message: "No rekordbox library found at \(source.path)")
        }
        let snapshotURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("swiftbox-master-\(UUID().uuidString).db")
        defer { try? FileManager.default.removeItem(at: snapshotURL) }

        try SQLCipherDecryptor.decrypt(database: source, passphrase: passphrase, to: snapshotURL)
        return try read(snapshot: snapshotURL, share: root.appendingPathComponent("share"))
    }

    private static func read(snapshot: URL, share: URL) throws -> LibrarySnapshot {
        let db = try SQLiteDatabase(path: snapshot.path)
        let notDeleted = "IFNULL(rb_local_deleted, 0) = 0"

        // Tracks
        var tracks: [Track] = []
        try db.forEachRow("""
            SELECT c.ID, c.Title, a.Name, al.Name, g.Name, c.BPM, c.Length, k.ScaleName, c.Rating,
                   c.ColorID, c.Commnt, c.FolderPath, c.AnalysisDataPath, c.ImagePath, c.created_at,
                   c.BitRate, c.DJPlayCount
            FROM djmdContent c
            LEFT JOIN djmdArtist a ON a.ID = c.ArtistID
            LEFT JOIN djmdAlbum al ON al.ID = c.AlbumID
            LEFT JOIN djmdGenre g ON g.ID = c.GenreID
            LEFT JOIN djmdKey k ON k.ID = c.KeyID
            WHERE IFNULL(c.rb_local_deleted, 0) = 0
            """) { row in
            let analysis = row.string(12).flatMap { $0.isEmpty ? nil : share.appendingPathComponent($0).path }
            let artwork = row.string(13).flatMap { $0.isEmpty ? nil : share.appendingPathComponent($0).path }
            tracks.append(Track(
                id: row.text(0),
                title: row.text(1).trimmingCharacters(in: .whitespaces),
                artist: row.text(2).trimmingCharacters(in: .whitespaces),
                album: row.text(3),
                genre: row.text(4),
                bpm: Double(row.int(5)) / 100,
                duration: Double(row.int(6)),
                key: row.text(7),
                rating: row.int(8),
                colorID: Int(row.text(9)) ?? 0,
                comment: row.text(10),
                filePath: row.text(11),
                analysisPath: analysis,
                artworkPath: artwork,
                dateAdded: String(row.text(14).prefix(10)),
                bitrate: row.int(15),
                playCount: row.int(16)))
        }

        // Streaming-only entries (Spotify, Beatport…) can't be played offline: hide them.
        tracks.removeAll { $0.isStreaming }
        let localIDs = Set(tracks.map(\.id))

        // My Tags
        if db.tableExists("djmdSongMyTag") {
            var tags: [String: Set<String>] = [:]
            try db.forEachRow("SELECT ContentID, MyTagID FROM djmdSongMyTag WHERE \(notDeleted)") { row in
                tags[row.text(0), default: []].insert(SmartList.normalizeID(row.text(1)))
            }
            for i in tracks.indices { tracks[i].myTagIDs = tags[tracks[i].id] ?? [] }
        }

        // Cues
        var cues: [String: [CuePoint]] = [:]
        try db.forEachRow("""
            SELECT ContentID, InMsec, OutMsec, Kind, ColorTableIndex, Comment
            FROM djmdCue WHERE \(notDeleted)
            """) { row in
            let kindValue = row.int(3)
            // rekordbox stores hot cues A…H as Kind 1,2,3,5,6,7,8,9 (4 is skipped).
            let kind: CueKind
            switch kindValue {
            case 0: kind = .memory
            case 1...3: kind = .hot(kindValue - 1)
            case 4...9: kind = .hot(kindValue - 2)
            default: return
            }
            let outMs = row.int(2)
            cues[row.text(0), default: []].append(CuePoint(
                kind: kind,
                time: Double(row.int(1)) / 1000,
                loopEnd: outMs > 0 ? Double(outMs) / 1000 : nil,
                colorIndex: row.isNull(4) ? nil : row.int(4),
                comment: row.text(5)))
        }

        // Playlist membership
        var membership: [String: [String]] = [:]
        try db.forEachRow("""
            SELECT PlaylistID, ContentID FROM djmdSongPlaylist WHERE \(notDeleted) ORDER BY PlaylistID, TrackNo
            """) { row in
            membership[row.text(0), default: []].append(row.text(1))
        }

        // Playlist tree
        var nodes: [String: PlaylistNode] = [:]
        var childrenOf: [String: [String]] = [:]
        try db.forEachRow("""
            SELECT ID, Seq, Name, Attribute, ParentID, SmartList FROM djmdPlaylist WHERE \(notDeleted)
            """) { row in
            let id = row.text(0)
            let kind: PlaylistKind
            switch row.int(3) {
            case 1: kind = .folder
            case 4: kind = .smart
            default: kind = .playlist
            }
            var node = PlaylistNode(id: id, name: row.text(2), kind: kind, seq: row.int(1),
                                    parentID: row.text(4), children: nil)
            switch kind {
            case .smart:
                node.smartList = row.string(5).flatMap(SmartList.parse)
                if let smart = node.smartList {
                    node.trackIDs = tracks.filter { smart.matches($0) }.map(\.id)
                }
            case .playlist:
                node.trackIDs = (membership[id] ?? []).filter { localIDs.contains($0) }
            case .folder:
                break
            }
            nodes[id] = node
            childrenOf[node.parentID, default: []].append(id)
        }

        func build(_ id: String) -> PlaylistNode? {
            guard var node = nodes[id] else { return nil }
            if node.kind == .folder {
                node.children = (childrenOf[id] ?? [])
                    .compactMap { nodes[$0] }
                    .sorted { $0.seq < $1.seq }
                    .compactMap { build($0.id) }
            }
            return node
        }
        let roots = (childrenOf["root"] ?? [])
            .compactMap { nodes[$0] }
            .sorted { $0.seq < $1.seq }
            .compactMap { build($0.id) }

        return LibrarySnapshot(tracks: tracks, playlists: roots, cues: cues)
    }
}

@Observable @MainActor
final class RekordboxLibrary {
    enum LoadState: Equatable {
        case idle, loading, loaded, failed(String)
    }

    private(set) var tracks: [Track] = []
    private(set) var tracksByID: [String: Track] = [:]
    private(set) var playlists: [PlaylistNode] = []
    private(set) var cues: [String: [CuePoint]] = [:]
    private(set) var state: LoadState = .idle
    private(set) var lastLoaded: Date?
    @ObservationIgnored private var playlistIndex: [String: PlaylistNode] = [:]

    var localTrackCount: Int { tracks.filter { !$0.isStreaming }.count }

    func reload(root: URL, passphrase: String) async {
        if state == .loading { return }
        state = .loading
        do {
            let snapshot = try await Task.detached(priority: .userInitiated) {
                try LibraryLoader.load(root: root, passphrase: passphrase)
            }.value
            tracks = snapshot.tracks
            tracksByID = Dictionary(snapshot.tracks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            playlists = snapshot.playlists
            cues = snapshot.cues
            playlistIndex = [:]
            index(snapshot.playlists)
            lastLoaded = Date()
            state = .loaded
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func playlist(_ id: String) -> PlaylistNode? { playlistIndex[id] }

    /// Every playlist in sidebar order, folders included (for browsing from the controller).
    var flattenedPlaylists: [PlaylistNode] {
        var result: [PlaylistNode] = []
        func walk(_ nodes: [PlaylistNode]) {
            for node in nodes {
                result.append(node)
                if let children = node.children { walk(children) }
            }
        }
        walk(playlists)
        return result
    }

    private func index(_ nodes: [PlaylistNode]) {
        for node in nodes {
            playlistIndex[node.id] = node
            if let children = node.children { index(children) }
        }
    }
}
