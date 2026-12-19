import Foundation

/// The rekordbox library: loading, reloading when rekordbox changes it, the
/// current track list and loading tracks into decks.
extension AppState {
    // MARK: - Library

    /// Reads the rekordbox library again, and shows a message if that fails.
    func reloadLibrary() async {
        let root = URL(fileURLWithPath: settings.rekordboxPath)
        libraryStamp = Self.modificationDate(root)
        await library.reload(root: root, passphrase: settings.databaseKey)
        if case .failed(let message) = library.state { showToast(message) }
    }

    /// Reloads the library when rekordbox has changed it (and auto reload is on).
    func checkLibraryChanged() async {
        guard settings.autoReload, library.state != .loading else { return }
        let stamp = Self.modificationDate(URL(fileURLWithPath: settings.rekordboxPath))
        if let stamp, stamp != libraryStamp {
            await reloadLibrary()
        }
    }

    /// When rekordbox last wrote its database (`master.db` or its write-ahead log).
    static func modificationDate(_ root: URL) -> Date? {
        let files = ["master.db", "master.db-wal"].map { root.appendingPathComponent($0).path }
        return files.compactMap {
            // A file that isn't there (rekordbox has no log open) has no date.
            (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date
        }.max()
    }

    /// The tracks of the list selected in the sidebar, filtered by the search text
    /// and sorted as the table is.
    var currentTracks: [Track] {
        var tracks: [Track]
        let selection = sidebarSelection ?? Self.collectionID
        if selection == Self.collectionID {
            tracks = library.tracks
        } else if let node = library.playlist(selection) {
            tracks = node.trackIDs.compactMap { library.tracksByID[$0] }
        } else {
            tracks = []
        }
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            tracks = tracks.filter {
                $0.displayTitle.localizedCaseInsensitiveContains(query)
                    || $0.artist.localizedCaseInsensitiveContains(query)
                    || $0.album.localizedCaseInsensitiveContains(query)
                    || $0.genre.localizedCaseInsensitiveContains(query)
                    || $0.key.localizedCaseInsensitiveContains(query)
            }
        }
        if !sortOrder.isEmpty { tracks.sort(using: sortOrder) }
        return tracks
    }

    /// The name of the list selected in the sidebar.
    var currentListTitle: String {
        let selection = sidebarSelection ?? Self.collectionID
        if selection == Self.collectionID { return "Collection" }
        return library.playlist(selection)?.name ?? "Collection"
    }

    /// Loads a track into deck `index`, unless that deck is playing.
    func load(trackID: Track.ID, into index: Int) {
        guard let track = library.tracksByID[trackID], index < decks.count else { return }
        let deck = decks[index]
        if deck.isPlaying {
            showToast("Deck \(deck.number) is playing — pause it before loading.")
            return
        }
        deck.load(track, cues: library.cues[track.id] ?? [], style: settings.waveformStyle)
        if let error = deck.loadError { showToast(error) }
    }

    /// Double-click / Return: first visible deck that isn't playing.
    func loadToFreeDeck(_ trackID: Track.ID) {
        if let deck = visibleDecks.first(where: { !$0.isPlaying && !$0.isLoaded })
            ?? visibleDecks.first(where: { !$0.isPlaying })
        {
            load(trackID: trackID, into: deck.id)
        } else {
            showToast("All decks are playing.")
        }
    }
}
