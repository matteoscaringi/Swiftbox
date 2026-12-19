import Foundation
import Observation

@Observable @MainActor
/// The rekordbox library the app shows, reloaded in the background.
final class RekordboxLibrary {
    /// Where loading the library is.
    enum LoadState: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    private(set) var tracks: [Track] = []
    private(set) var tracksByID: [String: Track] = [:]
    private(set) var playlists: [PlaylistNode] = []
    private(set) var cues: [String: [CuePoint]] = [:]
    private(set) var state: LoadState = .idle
    private(set) var lastLoaded: Date?
    @ObservationIgnored private var playlistIndex: [String: PlaylistNode] = [:]

    var localTrackCount: Int { tracks.filter { !$0.isStreaming }.count }

    /// Reads the library again in the background and swaps it in when it's read.
    func reload(root: URL, passphrase: String) async {
        if state == .loading { return }
        state = .loading
        do {
            let snapshot = try await Task.detached(priority: .userInitiated) {
                try LibraryLoader.load(root: root, passphrase: passphrase)
            }.value
            tracks = snapshot.tracks
            tracksByID = Dictionary(
                snapshot.tracks.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first },
            )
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

    /// The playlist (or folder) with this ID.
    func playlist(_ id: String) -> PlaylistNode? { playlistIndex[id] }

    /// Every playlist in sidebar order, folders included (for browsing from the controller).
    var flattenedPlaylists: [PlaylistNode] {
        var result: [PlaylistNode] = []
        /// Adds `nodes` and their children, depth first.
        func walk(_ nodes: [PlaylistNode]) {
            for node in nodes {
                result.append(node)
                if let children = node.children { walk(children) }
            }
        }
        walk(playlists)
        return result
    }

    /// Adds `nodes` and all their children to `playlistIndex`, by ID.
    private func index(_ nodes: [PlaylistNode]) {
        for node in nodes {
            playlistIndex[node.id] = node
            if let children = node.children { index(children) }
        }
    }
}
