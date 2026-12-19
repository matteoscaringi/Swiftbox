import SwiftUI

/// The on-screen mixer: a channel strip per deck, the crossfader, and the master
/// and headphone knobs when the FLX10 isn't setting them.
struct MixerView: View {
    @Environment(AppState.self) private var app
    let decks: [Deck]

    var body: some View {
        @Bindable var app = app
        // The FLX10 sets the master volume and blends the headphones itself.
        let hardwareMonitor = app.hardwareMonitoring

        VStack(spacing: 10) {
            HStack {
                Text("MIXER").font(.system(size: 10, weight: .heavy)).foregroundStyle(.secondary)
                Spacer()
                Text("SOFTWARE")
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .glassEffect(.regular.tint(Color.blue.opacity(0.3)), in: Capsule())
                    .help(
                        hardwareMonitor
                            ? "Swiftbox mixes the decks: master on outputs 1-2, what's cued on 3-4. The FLX10's MASTER LEVEL, HEADPHONES MIX and HEADPHONES LEVEL set the volumes."
                            : "Swiftbox mixes internally: master on outputs 1-2, headphones on 3-4."
                    )
            }

            HStack(alignment: .top, spacing: decks.count > 2 ? 6 : 12) {
                ForEach(decks) { deck in
                    ChannelStrip(deck: deck, compact: decks.count > 2)
                }
            }

            HStack(spacing: 8) {
                if !hardwareMonitor {
                    Knob(value: $app.masterVolume, label: "MST", tint: .white, bipolar: false, size: 22)
                }
                Text("A").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                Slider(value: $app.crossfader, in: 0...1)
                    .controlSize(.mini)
                    .onTapGesture(count: 2) { app.crossfader = 0.5 }
                Text("B").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                if !hardwareMonitor {
                    Knob(value: $app.headphoneMix, label: "CUE", tint: .yellow, bipolar: false, size: 22)
                        .help("Headphones: cue ↔ master")
                }
            }
        }
        .padding(12)
        .frame(width: decks.count > 2 ? 350 : 200)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14))
    }
}
