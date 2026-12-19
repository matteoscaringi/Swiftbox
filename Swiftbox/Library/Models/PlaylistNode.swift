import Foundation

/// A folder or playlist in the sidebar, with its children or its tracks.
struct PlaylistNode: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var kind: PlaylistKind
    /// The playlist's position among its siblings (rekordbox's `Seq`).
    var order: Int
    /// The folder it's in ("root" at the top).
    var parentID: String
    /// A folder's contents; `nil` for a playlist.
    var children: [PlaylistNode]?
    /// A playlist's tracks, in order.
    var trackIDs: [String] = []
    /// An intelligent playlist's rules.
    var smartList: SmartList?

    var systemImage: String {
        switch kind {
        case .folder: return "folder"
        case .playlist: return "music.note.list"
        case .smart: return "gearshape"
        }
    }
}
