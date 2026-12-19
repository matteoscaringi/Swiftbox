import SwiftUI

/// Settings › Library: where the rekordbox library is, its database key, and
/// reloading it.
struct LibrarySettings: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                LabeledContent("Status") {
                    switch app.library.state {
                    case .loaded:
                        Text(
                            "\(app.library.tracks.count) tracks (\(app.library.localTrackCount) local) · \(app.library.flattenedPlaylists.count) playlists"
                        )
                    case .loading: Text("Loading…")
                    case .failed(let message): Text(message).foregroundStyle(.red)
                    case .idle: Text("Not loaded")
                    }
                }
                if let date = app.library.lastLoaded {
                    LabeledContent("Last read", value: date.formatted(date: .omitted, time: .standard))
                }
                Toggle(
                    "Reload automatically when rekordbox changes the library",
                    isOn: $app.settings.autoReload,
                )
                Button("Reload Now") { Task { await app.reloadLibrary() } }
            } header: {
                Text("rekordbox library")
            } footer: {
                Text(
                    "Swiftbox reads rekordbox's own master.db and analysis files, and never writes to them. Hot cues you set in Swiftbox last for the session only."
                )
            }

            Section("Location") {
                TextField("rekordbox folder", text: $app.settings.rekordboxPath)
                    .font(.system(.body, design: .monospaced))
                Button("Use Default") { app.settings.rekordboxPath = LibraryLoader.defaultRoot.path }
            }

            Section {
                SecureField("Database key", text: $app.settings.databaseKey)
                Button("Reset to rekordbox 6/7 Key") {
                    app.settings.databaseKey = SQLCipherDecryptor.rekordboxKey
                }
            } header: {
                Text("Database key")
            } footer: {
                Text("master.db is encrypted with SQLCipher. The default key works for rekordbox 6 and 7.")
            }
        }
        .formStyle(.grouped)
    }
}
