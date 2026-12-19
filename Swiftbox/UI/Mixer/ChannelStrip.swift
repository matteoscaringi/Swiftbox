import SwiftUI

/// One deck's mixer channel: TRIM, EQ and COLOR knobs, level meter, channel
/// fader, headphones CUE and crossfader assign.
struct ChannelStrip: View {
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
                Button {
                    deck.headphoneCue.toggle()
                } label: {
                    Image(systemName: "headphones")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(deck.headphoneCue ? .black : .secondary)
                        .frame(width: 28, height: 18)
                        .background(
                            deck.headphoneCue
                                ? AnyShapeStyle(Color.orange.gradient) : AnyShapeStyle(Color.clear),
                            in: Capsule(),
                        )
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
