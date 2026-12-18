import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            PerformanceView()
                .fixedSize(horizontal: false, vertical: true)
            BrowserView()
                .frame(minHeight: 150, maxHeight: .infinity)
        }
        .background(Backdrop())
        .toolbar { MainToolbar() }
        .navigationTitle("")
        .overlay(alignment: .top) {
            if let toast = app.toast {
                Text(toast)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: Capsule())
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.smooth, value: app.toast)
    }
}

/// Deep, softly lit background so the Liquid Glass panels have something to refract.
struct Backdrop: View {
    var body: some View {
        LinearGradient(colors: [Color(white: 0.085), Color(white: 0.045)], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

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
            Toggle(isOn: quantize) { Text("Q").font(.system(size: 12, weight: .bold)) }
                .help("Quantize cues and loops to the beat grid")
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
                Section("Routing: \(app.routingMode.rawValue)") {}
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
    private var quantize: Binding<Bool> {
        Binding(get: { app.settings.quantize }, set: { app.settings.quantize = $0 })
    }
}

struct MasterTempoBadge: View {
    @Environment(AppState.self) private var app

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            HStack(spacing: 6) {
                Text("MASTER").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                if let master = app.masterDeck, master.isLoaded {
                    Text(String(format: "%.1f", master.currentBPM))
                        .font(.system(.callout, design: .rounded).weight(.semibold).monospacedDigit())
                    Text("\(master.number)")
                        .font(.caption2.bold())
                        .padding(.horizontal, 5)
                        .background(master.accent.opacity(0.8), in: Capsule())
                } else {
                    Text("—").font(.callout.monospacedDigit())
                }
            }
            .padding(.horizontal, 8)
        }
    }
}

struct ControllerBadge: View {
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(app.controllerConnected ? Color.green : Color.secondary.opacity(0.5))
                .frame(width: 7, height: 7)
                .shadow(color: app.controllerConnected ? .green : .clear, radius: 4)
            Text(app.controllerConnected ? "DDJ-FLX10" : "No Controller")
                .font(.callout)
                .foregroundStyle(app.controllerConnected ? .primary : .secondary)
        }
        .padding(.horizontal, 8)
        .help(app.midiInputs.isEmpty ? "No MIDI inputs" : "MIDI inputs: " + app.midiInputs.joined(separator: ", "))
    }
}
