import SwiftUI

struct BrowserView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(spacing: 0) {
            PlaylistSidebar()
                .frame(width: 250)
            Divider().opacity(0.4)
            VStack(spacing: 0) {
                BrowserHeader()
                TrackTable()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }
}

private struct PlaylistSidebar: View {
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

private struct BrowserHeader: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(app.currentListTitle).font(.headline)
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if app.library.state == .loading { ProgressView().controlSize(.small) }
            Button {
                Task { await app.reloadLibrary() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.glass)
            .help("Reload rekordbox library (⌘R)")

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search", text: $app.searchText)
                    .textFieldStyle(.plain)
                    .frame(width: 200)
                if !app.searchText.isEmpty {
                    Button { app.searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .glassEffect(.regular, in: Capsule())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var status: String {
        switch app.library.state {
        case .idle: return "rekordbox library"
        case .loading: return "Reading rekordbox library…"
        case .failed(let message): return message
        case .loaded:
            let count = app.currentTracks.count
            return "\(count) track\(count == 1 ? "" : "s") · rekordbox library"
        }
    }
}

private struct TrackTable: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        Table(of: Track.self, selection: $app.selectedTrackID, sortOrder: $app.sortOrder) {
            TableColumn("") { track in
                Circle()
                    .fill(track.trackColor ?? .clear)
                    .frame(width: 7, height: 7)
            }
            .width(12)

            TableColumn("Title", value: \.displayTitle) { track in
                HStack(spacing: 6) {
                    if track.isStreaming {
                        Image(systemName: "cloud").foregroundStyle(.secondary).help("Streaming track — not playable offline")
                    }
                    Text(track.displayTitle)
                        .foregroundStyle(track.isStreaming ? .secondary : .primary)
                }
            }
            .width(min: 160, ideal: 280)

            TableColumn("Artist", value: \.artist)
                .width(min: 100, ideal: 180)

            TableColumn("BPM", value: \.bpm) { track in
                Text(track.bpm > 0 ? String(format: "%.2f", track.bpm) : "")
                    .monospacedDigit()
            }
            .width(60)

            TableColumn("Key", value: \.key) { track in
                Text(track.key).foregroundStyle(CamelotKey.color(track.key))
            }
            .width(44)

            TableColumn("Time", value: \.duration) { track in
                Text(track.durationText).monospacedDigit()
            }
            .width(50)

            TableColumn("Rating", value: \.rating) { track in
                HStack(spacing: 1) {
                    ForEach(0..<5, id: \.self) { star in
                        Image(systemName: star < track.rating ? "star.fill" : "star")
                            .font(.system(size: 8))
                            .foregroundStyle(star < track.rating ? Color.yellow : Color.secondary.opacity(0.4))
                    }
                }
            }
            .width(64)

            TableColumn("Genre", value: \.genre)
                .width(min: 70, ideal: 110)

            TableColumn("Added", value: \.dateAdded)
                .width(80)
        } rows: {
            ForEach(app.currentTracks) { track in
                TableRow(track)
                    .draggable(track.id)
            }
        }
        .scrollContentBackground(.hidden)
        .contextMenu(forSelectionType: Track.ID.self) { ids in
            if let id = ids.first {
                ForEach(app.decks) { deck in
                    Button("Load to Deck \(deck.number)") { app.load(trackID: id, into: deck.id) }
                }
            }
        } primaryAction: { ids in
            if let id = ids.first { app.loadToFreeDeck(id) }
        }
    }
}
