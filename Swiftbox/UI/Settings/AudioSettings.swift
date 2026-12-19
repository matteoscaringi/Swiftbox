import SwiftUI

/// Settings › Audio: the output device, its routing and the buffer size.
struct AudioSettings: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        Form {
            Section("Output device") {
                Picker(
                    "Device",
                    selection: Binding(
                        get: { app.currentDevice?.uid ?? "" },
                        set: { uid in
                            if let device = app.devices.first(where: { $0.uid == uid }) {
                                app.selectDevice(device)
                            }
                        },
                    ),
                ) {
                    ForEach(app.devices) { device in
                        Text("\(device.name) (\(device.summary))").tag(device.uid)
                    }
                }
                Picker("Buffer size", selection: $app.settings.bufferFrames) {
                    ForEach([64, 128, 256, 512, 1024], id: \.self) { frames in
                        let milliseconds = Double(frames) / (app.currentDevice?.sampleRate ?? 44_100) * 1000
                        Text("\(frames) samples (\(String(format: "%.1f", milliseconds)) ms)").tag(frames)
                    }
                }
                if let error = app.audioError {
                    Text(error).foregroundStyle(.red)
                }
            }

            Section {
                LabeledContent("Master", value: "Outputs 1-2")
                LabeledContent("Headphones", value: "Outputs 3-4")
            } header: {
                Text("Routing")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(
                        "Swiftbox mixes the decks with the FLX10's faders, TRIM, EQ and crossfader, as rekordbox does. Set the FLX10's channel INPUT switches to PC."
                    )
                    Text(
                        "With the FLX10, its MASTER LEVEL knob sets the master volume, and HEADPHONES MIX and LEVEL set the headphones: Swiftbox sends what's cued (and the master with MASTER CUE). With other interfaces Swiftbox's own master and headphones-mix knobs do this."
                    )
                }
            }
        }
        .formStyle(.grouped)
    }
}
