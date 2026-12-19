import SwiftUI

/// The window's toolbar: decks, waveform style, mixer, FX, audio output and the
/// controller's status.
struct MainToolbar: ToolbarContent {
    @Environment(AppState.self) private var app

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .font(.system(size: 13, weight: .semibold))
                Text("Swiftbox").font(.system(size: 13, weight: .semibold))
            }
            .padding(.horizontal, 6)
        }

        ToolbarItemGroup(placement: .principal) {
            Picker("Decks", selection: deckCount) {
                Text("2 Decks").tag(2)
                Text("4 Decks").tag(4)
            }
            .pickerStyle(.segmented)
            .fixedSize()

            Picker("Waveform", selection: waveformStyle) {
                ForEach(WaveformStyle.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .help("Waveform colours: RGB or 3-Band (⇧⌘W)")
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Toggle(isOn: showFX) { Label("FX", systemImage: "sparkles") }
                .help("Show the Beat FX and Color FX strip")
            Toggle(isOn: showMixer) { Label("Mixer", systemImage: "slider.vertical.3") }
                .help("Show the software mixer")

            MasterTempoBadge()

            Menu {
                Section("Output") {
                    ForEach(app.devices) { device in
                        Button {
                            app.selectDevice(device)
                        } label: {
                            if device.id == app.currentDevice?.id {
                                Label("\(device.name) — \(device.summary)", systemImage: "checkmark")
                            } else {
                                Text("\(device.name) — \(device.summary)")
                            }
                        }
                    }
                }
            } label: {
                Label(app.currentDevice?.name ?? "No Output", systemImage: "hifispeaker")
            }
            .help(app.audioError ?? "Audio output")

            ControllerBadge()

            SettingsLink { Label("Settings", systemImage: "gearshape") }
        }
    }

    private var deckCount: Binding<Int> {
        Binding(get: { app.settings.deckCount }, set: { app.settings.deckCount = $0 })
    }
    private var waveformStyle: Binding<WaveformStyle> {
        Binding(get: { app.settings.waveformStyle }, set: { app.settings.waveformStyle = $0 })
    }
    private var showFX: Binding<Bool> {
        Binding(get: { app.settings.showFX }, set: { app.settings.showFX = $0 })
    }

    private var showMixer: Binding<Bool> {
        Binding(get: { app.settings.showMixer }, set: { app.settings.showMixer = $0 })
    }
}
