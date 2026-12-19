import Foundation

/// Reads rekordbox's own library (`master.db` + `share/PIONEER`) directly.
enum LibraryLoader {
    /// Where rekordbox keeps its library: ~/Library/Pioneer/rekordbox.
    static var defaultRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Pioneer/rekordbox")
    }

    /// Reads the library from rekordbox's folder `root`: decrypts `master.db` into a
    /// temporary file, reads it and deletes the copy. rekordbox's files are only read.
    static func load(root: URL, passphrase: String) throws -> LibrarySnapshot {
        let source = root.appendingPathComponent("master.db")
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw SQLiteError(message: "No rekordbox library found at \(source.path)")
        }
        let snapshotURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("swiftbox-master-\(UUID().uuidString).db")
        // If deleting fails, the snapshot is in the temporary folder, which macOS empties.
        defer { try? FileManager.default.removeItem(at: snapshotURL) }

        try SQLCipherDecryptor.decrypt(database: source, passphrase: passphrase, to: snapshotURL)
        return try read(snapshot: snapshotURL, share: root.appendingPathComponent("share"))
    }

    // MARK: - Reading the snapshot

    /// rekordbox keeps deleted rows with this flag set; they're skipped.
    private static let notDeleted = "IFNULL(rb_local_deleted, 0) = 0"

    /// Reads everything from the decrypted copy. `share` is rekordbox's
    /// `share` folder, where the analysis files and artwork are.
    private static func read(snapshot: URL, share: URL) throws -> LibrarySnapshot {
        let database = try SQLiteDatabase(path: snapshot.path)
        var tracks = try readTracks(database, share: share)
        // Streaming-only entries (Spotify, Beatport…) can't be played offline: hide them.
        tracks.removeAll { $0.isStreaming }
        try readMyTags(database, into: &tracks)
        let cues = try readCues(database)
        let playlists = try readPlaylists(database, tracks: tracks)
        return LibrarySnapshot(tracks: tracks, playlists: playlists, cues: cues)
    }

    /// Every track, with its artist, album, genre and key names.
    private static func readTracks(_ database: SQLiteDatabase, share: URL) throws -> [Track] {
        var tracks: [Track] = []
        try database.forEachRow(
            """
            SELECT c.ID, c.Title, a.Name, al.Name, g.Name, c.BPM, c.Length, k.ScaleName, c.Rating,
                   c.ColorID, c.Commnt, c.FolderPath, c.AnalysisDataPath, c.ImagePath, c.created_at,
                   c.BitRate, c.DJPlayCount
            FROM djmdContent c
            LEFT JOIN djmdArtist a ON a.ID = c.ArtistID
            LEFT JOIN djmdAlbum al ON al.ID = c.AlbumID
            LEFT JOIN djmdGenre g ON g.ID = c.GenreID
            LEFT JOIN djmdKey k ON k.ID = c.KeyID
            WHERE IFNULL(c.rb_local_deleted, 0) = 0
            """
        ) { row in
            /// A path inside `share`, or `nil` when the column is empty.
            func sharePath(_ column: Int32) -> String? {
                row.string(column).flatMap { $0.isEmpty ? nil : share.appendingPathComponent($0).path }
            }
            tracks.append(
                Track(
                    id: row.text(0),
                    title: row.text(1).trimmingCharacters(in: .whitespaces),
                    artist: row.text(2).trimmingCharacters(in: .whitespaces),
                    album: row.text(3),
                    genre: row.text(4),
                    bpm: Double(row.int(5)) / 100,  // stored as BPM × 100
                    duration: Double(row.int(6)),
                    key: row.text(7),
                    rating: row.int(8),
                    colorID: Int(row.text(9)) ?? 0,
                    comment: row.text(10),
                    filePath: row.text(11),
                    analysisPath: sharePath(12),
                    artworkPath: sharePath(13),
                    dateAdded: String(row.text(14).prefix(10)),  // "2024-05-01 …" → the date
                    bitrate: row.int(15),
                    playCount: row.int(16),
                )
            )
        }
        return tracks
    }

    /// Adds each track's My Tags (older libraries have no My Tag table).
    private static func readMyTags(_ database: SQLiteDatabase, into tracks: inout [Track]) throws {
        guard database.tableExists("djmdSongMyTag") else { return }
        var tags: [String: Set<String>] = [:]
        try database.forEachRow("SELECT ContentID, MyTagID FROM djmdSongMyTag WHERE \(notDeleted)") { row in
            tags[row.text(0), default: []].insert(SmartList.normalizeID(row.text(1)))
        }
        for index in tracks.indices {
            tracks[index].myTagIDs = tags[tracks[index].id] ?? []
        }
    }

    /// Every track's hot cues and memory cues, by track ID.
    private static func readCues(_ database: SQLiteDatabase) throws -> [String: [CuePoint]] {
        var cues: [String: [CuePoint]] = [:]
        try database.forEachRow(
            """
            SELECT ContentID, InMsec, OutMsec, Kind, ColorTableIndex, Comment
            FROM djmdCue WHERE \(notDeleted)
            """
        ) { row in
            let kindNumber = row.int(3)
            // rekordbox stores hot cues A…H as Kind 1,2,3,5,6,7,8,9 (4 is skipped).
            let kind: CueKind
            switch kindNumber {
            case 0: kind = .memory
            case 1...3: kind = .hot(kindNumber - 1)
            case 4...9: kind = .hot(kindNumber - 2)
            default: return
            }
            let outMilliseconds = row.int(2)
            cues[row.text(0), default: []].append(
                CuePoint(
                    kind: kind,
                    time: Double(row.int(1)) / 1000,
                    loopEnd: outMilliseconds > 0 ? Double(outMilliseconds) / 1000 : nil,
                    colorIndex: row.isNull(4) ? nil : row.int(4),
                    comment: row.text(5),
                )
            )
        }
        return cues
    }

    /// The playlist tree: folders, playlists (with their tracks, in order) and
    /// intelligent playlists (with the tracks that match them).
    private static func readPlaylists(_ database: SQLiteDatabase, tracks: [Track]) throws -> [PlaylistNode] {
        let membership = try readPlaylistTracks(database)
        let localIDs = Set(tracks.map(\.id))
        var nodes: [String: PlaylistNode] = [:]
        var childrenOf: [String: [String]] = [:]
        try database.forEachRow(
            """
            SELECT ID, Seq, Name, Attribute, ParentID, SmartList FROM djmdPlaylist WHERE \(notDeleted)
            """
        ) { row in
            var node = playlistNode(row)
            switch node.kind {
            case .smart:
                node.smartList = row.string(5).flatMap(SmartList.parse)
                if let smartList = node.smartList {
                    node.trackIDs = tracks.filter { smartList.matches($0) }.map(\.id)
                }
            case .playlist:
                node.trackIDs = (membership[node.id] ?? []).filter { localIDs.contains($0) }
            case .folder:
                break
            }
            nodes[node.id] = node
            childrenOf[node.parentID, default: []].append(node.id)
        }
        return children(of: "root", nodes: nodes, childrenOf: childrenOf)
    }

    /// Which tracks are in which playlist, in order: track IDs by playlist ID.
    private static func readPlaylistTracks(_ database: SQLiteDatabase) throws -> [String: [String]] {
        var membership: [String: [String]] = [:]
        try database.forEachRow(
            """
            SELECT PlaylistID, ContentID FROM djmdSongPlaylist WHERE \(notDeleted) ORDER BY PlaylistID, TrackNo
            """
        ) { row in
            membership[row.text(0), default: []].append(row.text(1))
        }
        return membership
    }

    /// One row of djmdPlaylist as a node, without its tracks or children.
    private static func playlistNode(_ row: SQLiteDatabase.Row) -> PlaylistNode {
        // Attribute: 1 a folder, 4 an intelligent playlist, else a playlist.
        let kind: PlaylistKind
        switch row.int(3) {
        case 1: kind = .folder
        case 4: kind = .smart
        default: kind = .playlist
        }
        return PlaylistNode(
            id: row.text(0),
            name: row.text(2),
            kind: kind,
            order: row.int(1),
            parentID: row.text(4),
            children: nil,
        )
    }

    /// The playlists in folder `parentID`, in rekordbox's order, each folder
    /// with its own children.
    private static func children(
        of parentID: String,
        nodes: [String: PlaylistNode],
        childrenOf: [String: [String]],
    ) -> [PlaylistNode] {
        (childrenOf[parentID] ?? [])
            .compactMap { nodes[$0] }
            .sorted { $0.order < $1.order }
            .map { node in
                var node = node
                if node.kind == .folder {
                    node.children = children(of: node.id, nodes: nodes, childrenOf: childrenOf)
                }
                return node
            }
    }
}
