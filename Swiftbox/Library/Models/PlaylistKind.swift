import Foundation

/// A folder, a playlist or an intelligent playlist.
enum PlaylistKind: Hashable, Sendable {
    case folder, playlist, smart
}
