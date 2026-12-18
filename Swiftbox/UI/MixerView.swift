import SwiftUI

struct MixerView: View {
    @Environment(AppState.self) private var app
    let decks: [Deck]

    var body: some View {
        @Bindable var app = app
        let hardware = app.routingMode == .controllerMixer

        VStack(spacing: 10) {
            HStack {
                Text("MIXER").font(.system(size: 10, weight: .heavy)).foregroundStyle(.secondary)
                Spacer()
                Text(hardware ? "FLX10 HW" : "SOFTWARE")
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .glassEffect(.regular.tint((hardware ? Color.green : Color.blue).opacity(0.3)), in: Capsule())
                    .help(hardware
                          ? "Each deck plays on its own FLX10 USB channel; the controller's mixer does EQ, faders and headphone cue. These controls mirror the hardware."
                          : "Swiftbox mixes internally: master on outputs 1-2, headphones on 3-4.")
            }

            HStack(alignment: .top, spacing: decks.count > 2 ? 6 : 12) {
                ForEach(decks) { deck in
                    ChannelStrip(deck: deck, compact: decks.count > 2)
                }
            }
            .opacity(hardware ? 0.75 : 1)

            HStack(spacing: 8) {
                if !hardware {
                    Knob(value: $app.masterVolume, label: "MST", tint: .white, bipolar: false, size: 22)
                }
                Text("A").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                Slider(value: $app.crossfader, in: 0...1)
                    .controlSize(.mini)
                    .onTapGesture(count: 2) { app.crossfader = 0.5 }
                    .disabled(hardware)
                Text("B").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                if !hardware {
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

private struct ChannelStrip: View {
    @Bindable var deck: Deck
    var compact: Bool

    var body: some View {
        let knob: CGFloat = compact ? 24 : 27
        HStack(alignment: .top, spacing: 4) {
            VStack(spacing: 4) {
                Knob(value: $deck.trim, label: "TRIM", tint: .white, size: knob)
                Knob(value: $deck.eqHigh, label: "HI", tint: deck.accent, size: knob)
                Knob(value: $deck.eqMid, label: "MID", tint: deck.accent, size: knob)
                Knob(value: $deck.eqLow, label: "LOW", tint: deck.accent, size: knob)
                Knob(value: $deck.filter, label: "CFX", tint: .purple, size: knob)
            }
            VStack(spacing: 6) {
                Text("\(deck.number)")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(deck.accent)
                Button { deck.headphoneCue.toggle() } label: {
                    Image(systemName: "headphones")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(deck.headphoneCue ? .black : .secondary)
                        .frame(width: 28, height: 18)
                        .background(deck.headphoneCue ? AnyShapeStyle(Color.orange.gradient) : AnyShapeStyle(Color.clear), in: Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Capsule())
                .help("Headphone cue")
                HStack(spacing: 3) {
                    LevelMeter(deck: deck, height: compact ? 120 : 140)
                    VerticalFader(value: $deck.fader, tint: deck.accent, height: compact ? 120 : 140)
                }
                Menu {
                    Picker("Crossfader", selection: $deck.crossfaderAssign) {
                        ForEach(CrossfaderAssign.allCases) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Text(deck.crossfaderAssign.rawValue).font(.system(size: 9, weight: .bold))
                }
                .menuStyle(.button)
                .buttonStyle(.glass)
                .controlSize(.mini)
                .fixedSize()
                .help("Crossfader assign")
            }
        }
    }
}
