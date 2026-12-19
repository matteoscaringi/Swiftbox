import SwiftUI

/// The collection and rekordbox's playlist tree, beside the track list.
struct PlaylistSidebar: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        List(selection: $app.sidebarSelection) {
            Label("Collection", systemImage: "square.stack.3d.up")
                .badge(app.library.tracks.count)
                .tag(AppState.collectionID)

            Section("Playlists") {
                OutlineGroup(app.library.playlists, children: \.children) { node in
                    Label(node.name, systemImage: node.systemImage)
                        .badge(node.kind == .folder ? 0 : node.trackIDs.count)
                        .font(.system(size: 12.5))
                        .tag(node.id)
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .overlay(alignment: .bottom) {
            if app.browserFocus == .playlists {
                Text("Browsing playlists").font(.caption2).foregroundStyle(.secondary).padding(6)
            }
        }
    }
}
