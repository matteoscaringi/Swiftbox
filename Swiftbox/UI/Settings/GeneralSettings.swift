import SwiftUI

/// Settings › General: deck layout and defaults, waveforms, the mixer and FX
/// strips, and stem separation and its cache.
struct GeneralSettings: View {
    @Environment(AppState.self) private var app
    /// The stem cache's size on disk, in bytes, read when the tab appears.
    @State private var cacheSize = 0
    /// Why clearing the stem cache failed, shown in an alert.
    @State private var clearError: String?

    var body: some View {
        Form {
            waveformsSection
            stemsSection
            Section {
                @Bindable var app = app
                Toggle("Show the FX strip", isOn: $app.settings.showFX)
            } header: {
                Text("Effects")
            }
            decksSection
        }
        .formStyle(.grouped)
    }

    // MARK: - Sections

    /// The waveform colours and zoom.
    private var waveformsSection: some View {
        @Bindable var app = app
        return Section("Waveforms") {
            Picker("Colour mode", selection: $app.settings.waveformStyle) {
                ForEach(WaveformStyle.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(
                app.settings.waveformStyle == .rgb
                    ? "RGB: colour shows the frequency balance (red = low, green = mid, blue = high), from rekordbox's PWV5 analysis."
                    : "3-Band: low (blue), mid (orange) and high (white) drawn as layers, from rekordbox's PWV7 analysis."
            )
            .font(.caption).foregroundStyle(.secondary)
            LabeledContent("Zoom") {
                Slider(value: $app.settings.zoomSeconds, in: 2...40) { Text("Zoom") }
                Text("\(Int(app.settings.zoomSeconds)) s").monospacedDigit().frame(width: 40)
            }
        }
    }

    /// Stem separation: when, on which hardware, and the cache.
    private var stemsSection: some View {
        @Bindable var app = app
        return Section {
            Toggle(
                "Separate stems automatically when a track loads",
                isOn: $app.settings.autoSeparateStems,
            )
            Picker("Run separation on", selection: $app.settings.stemCompute) {
                ForEach(StemComputeChoice.allCases) { Text($0.rawValue).tag($0) }
            }
            LabeledContent(
                "Model",
                value: StemService.shared.isModelInstalled ? "HT-Demucs (Core ML)" : "Not installed",
            )
            LabeledContent("Cache") {
                Text(ByteCountFormatter.string(fromByteCount: Int64(cacheSize), countStyle: .file))
                Button("Clear") { clearStemCache() }
            }
        } header: {
            Text("Stems")
        } footer: {
            Text(
                "Stems are separated with Meta's HT-Demucs model in Core ML and cached on disk. The Neural Engine runs this model in fp16, which audibly degrades the stems, so the GPU is the default."
            )
        }
        .onAppear { cacheSize = StemService.shared.cacheSize }
        .alert(
            "Couldn't clear the stem cache",
            isPresented: Binding(get: { clearError != nil }, set: { if !$0 { clearError = nil } }),
        ) {
            Button("OK") { clearError = nil }
        } message: {
            Text(clearError ?? "")
        }
    }

    /// The deck layout and the decks' defaults.
    private var decksSection: some View {
        @Bindable var app = app
        return Section("Decks") {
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

    // MARK: - Actions

    /// Deletes the cached stems and shows the new size, or why it failed.
    private func clearStemCache() {
        do {
            try StemService.shared.clearCache()
        } catch {
            clearError = error.localizedDescription
        }
        cacheSize = StemService.shared.cacheSize
    }
}
