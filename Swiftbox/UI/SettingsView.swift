import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "slider.horizontal.3") }
            LibrarySettings().tabItem { Label("Library", systemImage: "music.note.house") }
            AudioSettings().tabItem { Label("Audio", systemImage: "hifispeaker.2") }
            ControllerSettings().tabItem { Label("Controller", systemImage: "dial.medium") }
        }
        .frame(width: 680, height: 560)
    }
}

private struct GeneralSettings: View {
    @Environment(AppState.self) private var app
    @State private var cacheSize = 0

    var body: some View {
        @Bindable var app = app
        Form {
            Section("Waveforms") {
                Picker("Colour mode", selection: $app.settings.waveformStyle) {
                    ForEach(WaveformStyle.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(app.settings.waveformStyle == .rgb
                     ? "RGB: colour shows the frequency balance (red = low, green = mid, blue = high), from rekordbox's PWV5 analysis."
                     : "3-Band: low (blue), mid (orange) and high (white) drawn as layers, from rekordbox's PWV7 analysis.")
                    .font(.caption).foregroundStyle(.secondary)
                LabeledContent("Zoom") {
                    Slider(value: $app.settings.zoomSeconds, in: 2...40) { Text("Zoom") }
                    Text("\(Int(app.settings.zoomSeconds)) s").monospacedDigit().frame(width: 40)
                }
            }
            Section {
                Toggle("Separate stems automatically when a track loads", isOn: $app.settings.autoSeparateStems)
                Picker("Run separation on", selection: $app.settings.stemCompute) {
                    ForEach(StemComputeChoice.allCases) { Text($0.rawValue).tag($0) }
                }
                LabeledContent("Model", value: StemService.shared.isModelInstalled ? "HT-Demucs (Core ML)" : "Not installed")
                LabeledContent("Cache") {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(cacheSize), countStyle: .file))
                    Button("Clear") {
                        StemService.shared.clearCache()
                        cacheSize = 0
                    }
                }
            } header: {
                Text("Stems")
            } footer: {
                Text("Stems are separated with Meta's HT-Demucs model in Core ML and cached on disk. The Neural Engine runs this model in fp16, which audibly degrades the stems, so the GPU is the default.")
            }
            .onAppear { cacheSize = StemService.shared.cacheSize }

            Section {
                Toggle("Show the FX strip", isOn: $app.settings.showFX)
                Toggle("Apply Color FX in Swiftbox with the controller mixer", isOn: $app.settings.colorFXWithControllerMixer)
            } header: {
                Text("Effects")
            } footer: {
                Text("With the controller mixer, the FLX10 mixes the decks itself. Swiftbox still applies Color FX to each deck before sending it to the controller. Turn this off if your controller already filters the channel when you turn its CFX knob. Beat FX on MASTER runs on every deck with the controller mixer, so its tails stop when a channel fader closes.")
            }

            Section("Decks") {
                Picker("Layout", selection: $app.settings.deckCount) {
                    Text("2 Decks").tag(2)
                    Text("4 Decks").tag(4)
                }
                .pickerStyle(.segmented)
                Toggle("Show software mixer", isOn: $app.settings.showMixer)
                Toggle("Quantize cues and loops (all decks)", isOn: $app.settings.quantize)
                Toggle("Key lock on by default", isOn: $app.settings.keyLockDefault)
                Picker("Default tempo range", selection: $app.settings.defaultTempoRange) {
                    Text("±6%").tag(6.0)
                    Text("±8%").tag(8.0)
                    Text("±10%").tag(10.0)
                    Text("±16%").tag(16.0)
                    Text("WIDE").tag(100.0)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct LibrarySettings: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                LabeledContent("Status") {
                    switch app.library.state {
                    case .loaded:
                        Text("\(app.library.tracks.count) tracks (\(app.library.localTrackCount) local) · \(app.library.flattenedPlaylists.count) playlists")
                    case .loading: Text("Loading…")
                    case .failed(let message): Text(message).foregroundStyle(.red)
                    case .idle: Text("Not loaded")
                    }
                }
                if let date = app.library.lastLoaded {
                    LabeledContent("Last read", value: date.formatted(date: .omitted, time: .standard))
                }
                Toggle("Reload automatically when rekordbox changes the library", isOn: $app.settings.autoReload)
                Button("Reload Now") { Task { await app.reloadLibrary() } }
            } header: {
                Text("rekordbox library")
            } footer: {
                Text("Swiftbox reads rekordbox's own master.db and analysis files, and never writes to them. Hot cues you set in Swiftbox last for the session only.")
            }

            Section("Location") {
                TextField("rekordbox folder", text: $app.settings.rekordboxPath)
                    .font(.system(.body, design: .monospaced))
                Button("Use Default") { app.settings.rekordboxPath = LibraryLoader.defaultRoot.path }
            }

            Section {
                SecureField("Database key", text: $app.settings.databaseKey)
                Button("Reset to rekordbox 6/7 Key") { app.settings.databaseKey = SQLCipherDecryptor.rekordboxKey }
            } header: {
                Text("Database key")
            } footer: {
                Text("master.db is encrypted with SQLCipher. The default key works for rekordbox 6 and 7.")
            }
        }
        .formStyle(.grouped)
    }
}

private struct AudioSettings: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        Form {
            Section("Output device") {
                Picker("Device", selection: Binding(
                    get: { app.currentDevice?.uid ?? "" },
                    set: { uid in if let device = app.devices.first(where: { $0.uid == uid }) { app.selectDevice(device) } })) {
                    ForEach(app.devices) { device in
                        Text("\(device.name) (\(device.summary))").tag(device.uid)
                    }
                }
                Picker("Buffer size", selection: $app.settings.bufferFrames) {
                    ForEach([64, 128, 256, 512, 1024], id: \.self) { frames in
                        let ms = Double(frames) / (app.currentDevice?.sampleRate ?? 44_100) * 1000
                        Text("\(frames) samples (\(String(format: "%.1f", ms)) ms)").tag(frames)
                    }
                }
                if let error = app.audioError {
                    Text(error).foregroundStyle(.red)
                }
            }

            Section {
                Picker("Mixer", selection: $app.settings.routing) {
                    ForEach(RoutingChoice.allCases) { Text($0.rawValue).tag($0) }
                }
                LabeledContent("Active", value: app.routingMode.rawValue)
            } header: {
                Text("Routing")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Controller mixer: deck 1 → outputs 1-2, deck 2 → 3-4, deck 3 → 5-6, deck 4 → 7-8. Set the FLX10's channel input switches to USB. The FLX10 then does EQ, faders, crossfader and headphone cue in hardware.")
                    Text("Software mixer: Swiftbox mixes. Master → outputs 1-2, headphones → 3-4. Use this for the Mac's speakers or any other interface.")
                    Text("Automatic picks the controller mixer when an FLX10 with 8 or more outputs is connected.")
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct ControllerSettings: View {
    @Environment(AppState.self) private var app
    @State private var filter = ""
    @State private var calibrating = false

    var body: some View {
        @Bindable var app = app
        Form {
            Section("Status") {
                LabeledContent("DDJ-FLX10", value: app.controllerConnected ? "Connected" : "Not connected")
                LabeledContent("MIDI inputs", value: app.midiInputs.isEmpty ? "None" : app.midiInputs.joined(separator: ", "))
            }

            Section {
                Toggle("Vinyl mode (touch the jog top to scratch)", isOn: $app.settings.vinylMode)
                Toggle("Invert tempo slider", isOn: $app.settings.invertTempoSlider)
                LabeledContent("Jog resolution") {
                    Text("\(Int(app.settings.jogTicksPerRevolution)) ticks/rev").monospacedDigit()
                    Button(calibrating ? "Done" : "Calibrate…") { toggleCalibration() }
                }
                if calibrating {
                    Text("Turn a jog wheel exactly one full revolution, then click Done.")
                        .font(.caption).foregroundStyle(.orange)
                }
            } header: {
                Text("Jog wheels")
            }

            Section {
                Toggle("Show incoming MIDI", isOn: $app.monitorEnabled)
                if app.monitorEnabled {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(app.midiLog) { entry in
                                HStack {
                                    Text(entry.message.text).font(.system(size: 11, design: .monospaced))
                                    Spacer()
                                    Text(entry.binding.map { "Deck \($0.deck + 1) · \($0.title)" } ?? "unmapped")
                                        .font(.caption)
                                        .foregroundStyle(entry.binding == nil ? .orange : .secondary)
                                }
                            }
                        }
                    }
                    .frame(height: 120)
                }
            } header: {
                Text("MIDI monitor")
            }

            Section {
                TextField("Filter", text: $filter)
                let _ = app.bindingsVersion
                ForEach(filteredBindings) { binding in
                    HStack {
                        Text(binding.action.isGlobal ? "Global" : "Deck \(binding.deck + 1)")
                            .font(.caption).foregroundStyle(.secondary).frame(width: 50, alignment: .leading)
                        Text(binding.title)
                        Spacer()
                        Text(app.controller.address(for: binding)?.text ?? "—")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Button(app.learning == binding ? "Move a control…" : "Learn") {
                            app.startLearning(app.learning == binding ? nil : binding)
                        }
                        .controlSize(.small)
                        .tint(app.learning == binding ? .orange : nil)
                    }
                }
                Button("Reset to FLX10 Defaults", role: .destructive) { app.resetMapping() }
            } header: {
                Text("Mapping")
            } footer: {
                Text("The defaults follow Pioneer's DDJ MIDI layout. If a control does nothing, open the MIDI monitor, click Learn and move the control.")
            }
        }
        .formStyle(.grouped)
    }

    private var filteredBindings: [ControlBinding] {
        let all = FLX10Mapping.defaults().keys.sorted {
            ($0.action.isGlobal ? 9 : $0.deck, ControlAction.allCases.firstIndex(of: $0.action) ?? 0, $0.index)
                < ($1.action.isGlobal ? 9 : $1.deck, ControlAction.allCases.firstIndex(of: $1.action) ?? 0, $1.index)
        }
        guard !filter.isEmpty else { return all }
        return all.filter { $0.title.localizedCaseInsensitiveContains(filter) || "deck \($0.deck + 1)".contains(filter.lowercased()) }
    }

    private func toggleCalibration() {
        if calibrating {
            let ticks = abs(app.controller.calibrationTicks)
            app.controller.calibratingJog = false
            if ticks > 32 { app.settings.jogTicksPerRevolution = ticks.rounded() }
        } else {
            app.controller.calibrationTicks = 0
            app.controller.calibratingJog = true
        }
        calibrating.toggle()
    }
}
