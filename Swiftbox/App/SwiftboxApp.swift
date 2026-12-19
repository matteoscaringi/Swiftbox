import SwiftUI

@main
/// The app: the main window, Settings and the menu commands, sharing one `AppState`.
struct SwiftboxApp: App {
    @State private var app = AppState()

    var body: some Scene {
        Window("Swiftbox", id: "main") {
            ContentView()
                .environment(app)
                .frame(minWidth: 1180, minHeight: 760)
                .preferredColorScheme(.dark)
                .task { await app.start() }
        }
        .defaultSize(width: 1480, height: 940)
        .windowToolbarStyle(.unified)
        .commands {
            CommandMenu("Library") {
                Button("Reload rekordbox Library") { Task { await app.reloadLibrary() } }
                    .keyboardShortcut("r", modifiers: [.command])
            }
            CommandMenu("Decks") {
                Picker(
                    "Waveform",
                    selection: Binding(
                        get: { app.settings.waveformStyle },
                        set: { app.settings.waveformStyle = $0 },
                    ),
                ) {
                    ForEach(WaveformStyle.allCases) { Text($0.rawValue).tag($0) }
                }
                Button("Toggle RGB / 3-Band") {
                    app.settings.waveformStyle = app.settings.waveformStyle == .rgb ? .threeBand : .rgb
                }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                Divider()
                Button("2 Decks") { app.settings.deckCount = 2 }.keyboardShortcut("2", modifiers: [.command])
                Button("4 Decks") { app.settings.deckCount = 4 }.keyboardShortcut("4", modifiers: [.command])
                Divider()
                Button("Zoom In") { app.zoomWaveforms(by: 1 / 1.4) }
                    .keyboardShortcut("+", modifiers: [.command])
                Button("Zoom Out") { app.zoomWaveforms(by: 1.4) }
                    .keyboardShortcut("-", modifiers: [.command])
            }
        }

        Settings {
            SettingsView()
                .environment(app)
                .preferredColorScheme(.dark)
        }
    }
}
