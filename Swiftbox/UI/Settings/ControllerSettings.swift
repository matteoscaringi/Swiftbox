import SwiftUI

/// Settings › Controller: the FLX10's status, the jog wheels, the MIDI mapping
/// and the MIDI monitor.
struct ControllerSettings: View {
    @Environment(AppState.self) private var app
    /// The text the mapping list is filtered by.
    @State private var filter = ""
    /// Whether jog calibration is counting ticks.
    @State private var calibrating = false

    var body: some View {
        @Bindable var app = app
        Form {
            Section("Status") {
                LabeledContent("DDJ-FLX10", value: app.controllerConnected ? "Connected" : "Not connected")
                LabeledContent(
                    "MIDI inputs",
                    value: app.midiInputs.isEmpty ? "None" : app.midiInputs.joined(separator: ", "),
                )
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

            monitorSection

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
                Text(
                    "The defaults follow Pioneer's DDJ MIDI layout. If a control does nothing, open the MIDI monitor, click Learn and move the control."
                )
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Sections

    /// The last MIDI messages received, and what each one is mapped to.
    private var monitorSection: some View {
        @Bindable var app = app
        return Section {
            Toggle("Show incoming MIDI", isOn: $app.monitorEnabled)
            if app.monitorEnabled {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(app.midiLog) { entry in
                            HStack {
                                Text(entry.message.text).font(.system(size: 11, design: .monospaced))
                                Spacer()
                                Text(
                                    entry.binding.map { "Deck \($0.deck + 1) · \($0.title)" }
                                        ?? "unmapped"
                                )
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
    }

    /// Every binding, sorted (decks, then global controls) and filtered by `filter`.
    private var filteredBindings: [ControlBinding] {
        let all = FLX10Mapping.defaults().keys.sorted {
            (
                $0.action.isGlobal ? 9 : $0.deck, ControlAction.allCases.firstIndex(of: $0.action) ?? 0,
                $0.index,
            )
                < (
                    $1.action.isGlobal ? 9 : $1.deck, ControlAction.allCases.firstIndex(of: $1.action) ?? 0,
                    $1.index,
                )
        }
        guard !filter.isEmpty else { return all }
        return all.filter {
            $0.title.localizedCaseInsensitiveContains(filter)
                || "deck \($0.deck + 1)".contains(filter.lowercased())
        }
    }

    /// Starts jog calibration, or ends it and saves the ticks counted for one turn.
    /// Fewer than 32 ticks means the jog wasn't turned, so the old value stays.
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
