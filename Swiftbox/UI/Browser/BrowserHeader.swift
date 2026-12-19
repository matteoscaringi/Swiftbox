import SwiftUI

/// Above the track list: the list's title and status, the reload button and the
/// search field.
struct BrowserHeader: View {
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
                    Button {
                        app.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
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
