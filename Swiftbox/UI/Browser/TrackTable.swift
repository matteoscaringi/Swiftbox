import SwiftUI

/// The tracks of the selected playlist, sortable, draggable onto a deck.
struct TrackTable: View {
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

            TableColumn("Title", value: \.displayTitle) { track in titleCell(track) }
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

            TableColumn("Rating", value: \.rating) { track in ratingStars(track) }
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

    // MARK: - Cells

    /// The title, with a cloud for a streaming track (which can't be played).
    private func titleCell(_ track: Track) -> some View {
        HStack(spacing: 6) {
            if track.isStreaming {
                Image(systemName: "cloud")
                    .foregroundStyle(.secondary)
                    .help("Streaming track — not playable offline")
            }
            Text(track.displayTitle)
                .foregroundStyle(track.isStreaming ? .secondary : .primary)
        }
    }

    /// The rating as five stars, the rated ones filled.
    private func ratingStars(_ track: Track) -> some View {
        HStack(spacing: 1) {
            ForEach(0..<5, id: \.self) { star in
                Image(systemName: star < track.rating ? "star.fill" : "star")
                    .font(.system(size: 8))
                    .foregroundStyle(star < track.rating ? Color.yellow : Color.secondary.opacity(0.4))
            }
        }
    }
}
